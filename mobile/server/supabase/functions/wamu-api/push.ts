// Server-side notifications. The server hears about new bank activity from Plaid's webhook the moment
// Plaid has it, so it, not the phone, sends the alert. Two ways to reach a phone:
//
//  - APNs (real WAMU notifications). Needs a paid Apple developer account: an APNs auth key (.p8) and an
//    app signed with the aps-environment entitlement (the WAMU-push.ipa build).
//    Secrets: APNS_KEY_ID, APNS_TEAM_ID, APNS_PRIVATE_KEY (the .p8 contents). Optional: APNS_BUNDLE_ID
//    (default com.wamu.app), APNS_ENV (development | production, default development, which is what a
//    sideloaded build signed with a development profile uses; the other one is tried if Apple refuses the token).
//  - ntfy (free). The phone gets a private random topic and subscribes to it in the ntfy app.
//    Optional: NTFY_URL (default https://ntfy.sh), NTFY_TOKEN for a server that needs a login.

export type PushPrefs = {
  myActivity: boolean;
  partnerActivity: boolean;
  messages: boolean;
  alerts: boolean;
  lowBalance: number;
};

export const DEFAULT_PREFS: PushPrefs = { myActivity: true, partnerActivity: true, messages: true, alerts: true, lowBalance: 100 };

export type PushTarget = { id: string; member_id: string; kind: "apns" | "ntfy"; address: string; apns_env: string | null; prefs: Partial<PushPrefs> | null };

export type PushMessage = {
  title: string;
  body: string;
  transactionId?: string | null;
  /// Groups related notifications on the lock screen.
  thread: string;
  urgent?: boolean;
};

export function parsePrefs(value: unknown): PushPrefs {
  const v = (value && typeof value === "object" ? value : {}) as Record<string, unknown>;
  const flag = (key: keyof PushPrefs) => (typeof v[key] === "boolean" ? (v[key] as boolean) : (DEFAULT_PREFS[key] as boolean));
  const low = Number(v.lowBalance);
  return {
    myActivity: flag("myActivity"),
    partnerActivity: flag("partnerActivity"),
    messages: flag("messages"),
    alerts: flag("alerts"),
    lowBalance: Number.isFinite(low) && low >= 0 && low <= 100_000 ? low : DEFAULT_PREFS.lowBalance,
  };
}

export function apnsConfigured(): boolean {
  return Boolean(Deno.env.get("APNS_KEY_ID") && Deno.env.get("APNS_TEAM_ID") && Deno.env.get("APNS_PRIVATE_KEY"));
}

export function ntfyServer(): string {
  return (Deno.env.get("NTFY_URL") ?? "https://ntfy.sh").trim().replace(/\/+$/, "");
}

/// A topic nobody can guess; ntfy topics are reachable by anyone who knows the name.
export function newNtfyTopic(): string {
  const alphabet = "abcdefghijkmnpqrstuvwxyz23456789";
  const buf = crypto.getRandomValues(new Uint8Array(24));
  return "wamu-" + Array.from(buf).map((b) => alphabet[b % alphabet.length]).join("");
}

// ---------- Wording ----------

export function money(amount: number): string {
  const sign = amount < 0 ? "-" : "";
  return `${sign}$${Math.abs(amount).toLocaleString("en-US", { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;
}

/// Plaid amounts are positive for money out, negative for money in.
export function activityMessage(who: string, amount: number, merchant: string, category: string | null, pending: boolean): { title: string; body: string } {
  const verb = amount < 0 ? "got" : "spent";
  const title = `${who} ${verb} ${money(Math.abs(amount))}`;
  const where = amount < 0 ? `From ${merchant}` : `At ${merchant}`;
  const extra = [category ? prettyCategory(category) : null, pending ? "Pending" : null].filter(Boolean).join(" · ");
  return { title, body: extra ? `${where} · ${extra}` : where };
}

export function prettyCategory(primary: string): string {
  const words = primary.toLowerCase().split("_").filter((w) => w !== "and");
  const text = words.join(" ");
  return text.charAt(0).toUpperCase() + text.slice(1);
}

// ---------- Delivery ----------

export type SendResult = { ok: boolean; gone?: boolean; apnsEnv?: string; error?: string };

export async function deliver(target: PushTarget, message: PushMessage): Promise<SendResult> {
  try {
    return target.kind === "apns" ? await sendAPNs(target, message) : await sendNtfy(target.address, message);
  } catch (e) {
    return { ok: false, error: e instanceof Error ? e.message : String(e) };
  }
}

async function sendNtfy(topic: string, message: PushMessage): Promise<SendResult> {
  const headers: Record<string, string> = { "Content-Type": "application/json" };
  const token = Deno.env.get("NTFY_TOKEN");
  if (token) headers.Authorization = `Bearer ${token}`;
  const res = await fetch(ntfyServer(), {
    method: "POST",
    headers,
    body: JSON.stringify({
      topic,
      title: message.title,
      message: message.body,
      priority: message.urgent ? 5 : 4,
      tags: [message.urgent ? "warning" : "moneybag"],
      click: message.transactionId ? `wamu://transaction/${encodeURIComponent(message.transactionId)}` : "wamu://open",
    }),
  });
  if (!res.ok) return { ok: false, error: `ntfy ${res.status}: ${(await res.text()).slice(0, 200)}` };
  await res.body?.cancel();
  return { ok: true };
}

const APNS_HOSTS: Record<string, string> = {
  development: "https://api.sandbox.push.apple.com",
  production: "https://api.push.apple.com",
};

async function sendAPNs(target: PushTarget, message: PushMessage): Promise<SendResult> {
  if (!apnsConfigured()) return { ok: false, error: "APNs keys are not set on the server" };
  const preferred = target.apns_env === "production" || target.apns_env === "development"
    ? target.apns_env
    : ((Deno.env.get("APNS_ENV") ?? "development").trim().toLowerCase() === "production" ? "production" : "development");
  const first = await postAPNs(preferred, target.address, message);
  if (first.ok || first.reason !== "BadDeviceToken") return first.ok ? { ok: true, apnsEnv: preferred } : { ok: false, gone: first.gone, error: first.reason };
  // A development build's token is refused by the production host and the other way round.
  const other = preferred === "production" ? "development" : "production";
  const second = await postAPNs(other, target.address, message);
  return second.ok ? { ok: true, apnsEnv: other } : { ok: false, gone: second.gone || second.reason === "BadDeviceToken", error: second.reason };
}

async function postAPNs(env: string, token: string, message: PushMessage): Promise<{ ok: boolean; gone?: boolean; reason?: string }> {
  const aps: Record<string, unknown> = {
    alert: { title: message.title, body: message.body },
    sound: "default",
    "thread-id": message.thread,
  };
  const res = await fetch(`${APNS_HOSTS[env]}/3/device/${token}`, {
    method: "POST",
    headers: {
      authorization: `bearer ${await apnsJWT()}`,
      "apns-topic": (Deno.env.get("APNS_BUNDLE_ID") ?? "com.wamu.app").trim(),
      "apns-push-type": "alert",
      "apns-priority": "10",
      "content-type": "application/json",
    },
    body: JSON.stringify({ aps, ...(message.transactionId ? { transactionId: message.transactionId } : {}) }),
  });
  if (res.ok) {
    await res.body?.cancel();
    return { ok: true };
  }
  const reason = String(((await res.json().catch(() => ({}))) as { reason?: string }).reason ?? `HTTP ${res.status}`);
  return { ok: false, gone: res.status === 410 || reason === "Unregistered", reason };
}

let cachedJWT: { token: string; at: number } | null = null;

/// Apple accepts a provider token for up to an hour and refuses one refreshed more than every 20 minutes.
async function apnsJWT(): Promise<string> {
  if (cachedJWT && Date.now() - cachedJWT.at < 40 * 60 * 1000) return cachedJWT.token;
  const keyId = Deno.env.get("APNS_KEY_ID")!.trim();
  const teamId = Deno.env.get("APNS_TEAM_ID")!.trim();
  const pem = Deno.env.get("APNS_PRIVATE_KEY")!.replace(/\\n/g, "\n");
  const der = Uint8Array.from(atob(pem.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "")), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const iat = Math.floor(Date.now() / 1000);
  const unsigned = `${b64url(JSON.stringify({ alg: "ES256", kid: keyId }))}.${b64url(JSON.stringify({ iss: teamId, iat }))}`;
  // WebCrypto returns the raw r||s signature, which is the form JWT's ES256 wants.
  const signature = new Uint8Array(await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(unsigned)));
  const token = `${unsigned}.${b64url(signature)}`;
  cachedJWT = { token, at: Date.now() };
  return token;
}

function b64url(input: string | Uint8Array): string {
  const bytes = typeof input === "string" ? new TextEncoder().encode(input) : input;
  return btoa(String.fromCharCode(...bytes)).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
}
