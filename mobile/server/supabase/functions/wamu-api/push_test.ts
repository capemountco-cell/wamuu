import { assert, assertEquals } from "jsr:@std/assert@1";
import { activityMessage, isDeviceToken, isTransfer, newsworthy, parsePrefs, sendPush } from "./push.ts";

const now = new Date("2026-12-14T12:00:00Z");
const txn = (over: Record<string, unknown>) => ({
  transaction_id: "t1",
  account_id: "a1",
  amount: 12.5,
  date: "2026-12-14",
  name: "COFFEE 123",
  merchant_name: "Blue Bottle",
  ...over,
});

Deno.test("recent, first-seen charges are news, transfers included", () => {
  const picked = newsworthy([
    txn({ transaction_id: "new" }),
    txn({ transaction_id: "old", date: "2026-11-01" }),
    txn({ transaction_id: "cashapp", personal_finance_category: { primary: "TRANSFER_IN" } }),
    txn({ transaction_id: "posted", pending_transaction_id: "p1" }),
  ], now);
  assertEquals(picked.map((t) => t.transaction_id).sort(), ["cashapp", "new"]);
  assert(isTransfer(picked.find((t) => t.transaction_id === "cashapp")!));
});

Deno.test("Cash App payments name the person", () => {
  const paid = activityMessage(txn({ amount: -1.75, merchant_name: null, name: "PMNT RCVD 12/15 CASH APP*NICHOLAS SHER" }), "You");
  assertEquals(paid.title, "You got $1.75");
  assertEquals(paid.body, "From Cash App · Nicholas Sher");
});

Deno.test("words for spending and deposits", () => {
  assertEquals(activityMessage(txn({}), "You").title, "You spent $12.50");
  assertEquals(activityMessage(txn({}), "You").body, "At Blue Bottle");
  const paid = activityMessage(txn({ amount: -2000, merchant_name: null, name: "ACME PAYROLL" }), "Sam");
  assertEquals(paid.title, "Sam got $2,000.00");
  assertEquals(paid.body, "From ACME PAYROLL");
  assertEquals(paid.thread, "activity-partner");
});

Deno.test("prefs default on and tokens must be hex", () => {
  assertEquals(parsePrefs(undefined), { myActivity: true, partnerActivity: true, messages: true, transfers: true });
  assertEquals(parsePrefs({ transfers: false }).transfers, false);
  assertEquals(parsePrefs({ messages: false }).messages, false);
  assert(isDeviceToken("ab".repeat(32)));
  assert(!isDeviceToken("not a token"));
});

Deno.test("sends a signed alert to Apple and spots dead tokens", async () => {
  const pair = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"]);
  const pkcs8 = new Uint8Array(await crypto.subtle.exportKey("pkcs8", pair.privateKey));
  const pem = `-----BEGIN PRIVATE KEY-----\n${btoa(String.fromCharCode(...pkcs8))}\n-----END PRIVATE KEY-----`;
  Deno.env.set("APNS_KEY", pem);
  Deno.env.set("APNS_KEY_ID", "KEY1234567");
  Deno.env.set("APNS_TEAM_ID", "TEAM123456");

  const realFetch = globalThis.fetch;
  const calls: { url: string; init: RequestInit }[] = [];
  let status = 200;
  globalThis.fetch = (input: string | URL | Request, init?: RequestInit) => {
    calls.push({ url: String(input), init: init ?? {} });
    return Promise.resolve(new Response(status === 200 ? null : JSON.stringify({ reason: "Unregistered" }), { status }));
  };
  try {
    const device = "ab".repeat(32);
    assertEquals(await sendPush(device, { title: "You spent $5.00", body: "At Cafe", transactionId: "t9" }), "sent");
    const { url, init } = calls[0];
    assertEquals(url, `https://api.push.apple.com/3/device/${device}`);
    const headers = new Headers(init.headers);
    assertEquals(headers.get("apns-topic"), "com.wamu.app");
    assertEquals(headers.get("apns-push-type"), "alert");
    const payload = JSON.parse(String(init.body));
    assertEquals(payload.aps.alert.title, "You spent $5.00");
    assertEquals(payload.aps["content-available"], 1);
    assertEquals(payload.transactionId, "t9");

    // The provider token is an ES256 JWT that Apple can verify with the key's public half.
    const jwt = (headers.get("authorization") ?? "").replace("bearer ", "");
    const [h, c, s] = jwt.split(".");
    const decode = (part: string) => Uint8Array.from(atob(part.replaceAll("-", "+").replaceAll("_", "/")), (ch) => ch.charCodeAt(0));
    assertEquals(JSON.parse(new TextDecoder().decode(decode(h))), { alg: "ES256", kid: "KEY1234567" });
    assertEquals(JSON.parse(new TextDecoder().decode(decode(c))).iss, "TEAM123456");
    assert(await crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, pair.publicKey, decode(s), new TextEncoder().encode(`${h}.${c}`)));

    assertEquals(await sendPush(device, null), "sent");
    assertEquals(new Headers(calls[1].init.headers).get("apns-push-type"), "background");

    status = 410;
    assertEquals(await sendPush(device, { title: "x", body: "y" }), "unregistered");
  } finally {
    globalThis.fetch = realFetch;
  }
});
