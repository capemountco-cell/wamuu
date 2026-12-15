// Apple push (APNs) for WAMU. The server sends a push the moment Plaid reports a new charge or a
// partner writes a note, so the phone hears about it without being opened.
//
// Secrets (all optional; without them nothing is sent and the phone keeps its own notifications):
//   APNS_KEY      contents of the AuthKey_XXXXXXXXXX.p8 file from developer.apple.com (Keys)
//   APNS_KEY_ID   the key's 10-character Key ID
//   APNS_TEAM_ID  your Apple developer Team ID
//   APNS_TOPIC    the app's bundle ID (default com.wamu.app)
//   APNS_SANDBOX  "true" only for apps run from Xcode; ad hoc and TestFlight builds use production

export type PushPrefs = { myActivity: boolean; partnerActivity: boolean; messages: boolean; transfers: boolean };

export const DEFAULT_PREFS: PushPrefs = { myActivity: true, partnerActivity: true, messages: true, transfers: true };

export type PushMessage = {
  title: string;
  body: string;
  /// Opens this transaction's thread when the notification is tapped.
  transactionId?: string;
  /// Groups notifications in Notification Center.
  thread?: string;
};

export type PushResult = "sent" | "unregistered" | "failed" | "off";

export function pushConfigured(): boolean {
  return Boolean(Deno.env.get("APNS_KEY") && Deno.env.get("APNS_KEY_ID") && Deno.env.get("APNS_TEAM_ID"));
}

export function parsePrefs(value: unknown): PushPrefs {
  const raw = typeof value === "object" && value !== null ? (value as Record<string, unknown>) : {};
  return {
    myActivity: raw.myActivity !== false,
    partnerActivity: raw.partnerActivity !== false,
    messages: raw.messages !== false,
    transfers: raw.transfers !== false,
  };
}

/// A device token is 32 bytes or more, sent as hex.
export function isDeviceToken(value: unknown): value is string {
  return typeof value === "string" && /^[0-9a-fA-F]{64,200}$/.test(value);
}

function base64url(bytes: Uint8Array): string {
  return btoa(String.fromCharCode(...bytes)).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
}

function pemToDer(pem: string): Uint8Array<ArrayBuffer> {
  const body = pem.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  return Uint8Array.from(atob(body), (c) => c.charCodeAt(0));
}

let cachedJwt: { token: string; issuedAt: number } | null = null;

/// Apple accepts a provider token for up to an hour and refuses new ones more often than every 20 minutes.
async function providerToken(): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cachedJwt && now - cachedJwt.issuedAt < 45 * 60) return cachedJwt.token;
  const keyPem = (Deno.env.get("APNS_KEY") ?? "").replaceAll("\\n", "\n");
  const key = await crypto.subtle.importKey("pkcs8", pemToDer(keyPem), { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const encoder = new TextEncoder();
  const header = base64url(encoder.encode(JSON.stringify({ alg: "ES256", kid: Deno.env.get("APNS_KEY_ID") })));
  const claims = base64url(encoder.encode(JSON.stringify({ iss: Deno.env.get("APNS_TEAM_ID"), iat: now })));
  const signature = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, encoder.encode(`${header}.${claims}`));
  const token = `${header}.${claims}.${base64url(new Uint8Array(signature))}`;
  cachedJwt = { token, issuedAt: now };
  return token;
}

/// Sends one push. Alerts also wake the app (content-available) so it can refresh its data and alerts.
/// A message of null sends a quiet wake-up only, which iOS delivers when it sees fit.
export async function sendPush(deviceToken: string, message: PushMessage | null): Promise<PushResult> {
  if (!pushConfigured()) return "off";
  const host = Deno.env.get("APNS_SANDBOX") === "true" ? "api.sandbox.push.apple.com" : "api.push.apple.com";
  const payload: Record<string, unknown> = message
    ? {
      aps: {
        alert: { title: message.title, body: message.body },
        sound: "default",
        "content-available": 1,
        ...(message.thread ? { "thread-id": message.thread } : {}),
      },
      ...(message.transactionId ? { transactionId: message.transactionId } : {}),
    }
    : { aps: { "content-available": 1 } };
  try {
    const res = await fetch(`https://${host}/3/device/${deviceToken}`, {
      method: "POST",
      headers: {
        authorization: `bearer ${await providerToken()}`,
        "apns-topic": Deno.env.get("APNS_TOPIC") ?? "com.wamu.app",
        "apns-push-type": message ? "alert" : "background",
        "apns-priority": message ? "10" : "5",
        "content-type": "application/json",
      },
      body: JSON.stringify(payload),
    });
    if (res.ok) {
      await res.body?.cancel();
      return "sent";
    }
    const reason = await res.json().then((b) => String(b.reason ?? "")).catch(() => "");
    if (res.status === 410 || reason === "BadDeviceToken" || reason === "Unregistered" || reason === "DeviceTokenNotForTopic") {
      return "unregistered";
    }
    if (reason === "ExpiredProviderToken" || reason === "InvalidProviderToken") cachedJwt = null;
    console.error("apns", res.status, reason);
    return "failed";
  } catch (e) {
    console.error("apns", e);
    return "failed";
  }
}

export function formatMoney(amount: number): string {
  return new Intl.NumberFormat("en-US", { style: "currency", currency: "USD" }).format(amount);
}

export type ActivityTxn = {
  transaction_id: string;
  account_id: string;
  amount: number;
  date: string;
  name: string;
  merchant_name?: string | null;
  pending_transaction_id?: string | null;
  personal_finance_category?: { primary?: string } | null;
};

/// Cash App, Zelle and moves between accounts. They notify unless the person turned them off.
export function isTransfer(t: ActivityTxn): boolean {
  const primary = t.personal_finance_category?.primary ?? "";
  return primary === "TRANSFER_IN" || primary === "TRANSFER_OUT";
}

/// Which brand-new transactions are news: not the posted copy of a pending charge already
/// announced, and dated within the last three days (a bank's history is not news).
export function newsworthy(txns: ActivityTxn[], now = new Date()): ActivityTxn[] {
  const cutoff = new Date(now.getTime() - 3 * 86_400_000).toISOString().slice(0, 10);
  return txns
    .filter((t) => {
      if (t.pending_transaction_id) return false;
      return t.date >= cutoff;
    })
    .sort((a, b) => b.date.localeCompare(a.date));
}

/// "PMNT RCVD 12/15 CASH APP*NICHOLAS SHER" reads as "Cash App · Nicholas Sher" (as on the phone).
export function displayName(t: ActivityTxn): string {
  const merchant = (t.merchant_name ?? "").trim();
  if (merchant) return merchant;
  const at = t.name.toUpperCase().lastIndexOf("CASH APP*");
  if (at < 0) return t.name;
  const words = t.name.slice(at + 9).split(/[^A-Za-z]+/).filter(Boolean).slice(0, 2)
    .map((w) => w[0].toUpperCase() + w.slice(1).toLowerCase());
  return words.length > 0 ? `Cash App · ${words.join(" ")}` : "Cash App";
}

/// The words for one charge or deposit. Plaid amounts are positive for money out.
export function activityMessage(t: ActivityTxn, who: string): PushMessage {
  const merchant = displayName(t);
  const mine = who === "You";
  if (t.amount < 0) {
    return { title: `${who} got ${formatMoney(-t.amount)}`, body: `From ${merchant}`, transactionId: t.transaction_id, thread: mine ? "activity-mine" : "activity-partner" };
  }
  return { title: `${who} spent ${formatMoney(t.amount)}`, body: `At ${merchant}`, transactionId: t.transaction_id, thread: mine ? "activity-mine" : "activity-partner" };
}
