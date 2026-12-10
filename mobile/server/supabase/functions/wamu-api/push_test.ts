import { assert, assertEquals } from "jsr:@std/assert@1";
import { activityMessage, deliver, newNtfyTopic, parsePrefs, type PushTarget, type SendResult } from "./push.ts";

type Captured = { url: string; headers: Headers; body: Record<string, unknown> };

/// Runs `fn` with fetch answering from `reply`, and returns every request it made.
async function withFetch(reply: (url: string) => Response, fn: () => Promise<void>): Promise<Captured[]> {
  const seen: Captured[] = [];
  const original = globalThis.fetch;
  globalThis.fetch = (async (input: string | URL | Request, init?: RequestInit) => {
    const url = String(input);
    seen.push({ url, headers: new Headers(init?.headers), body: JSON.parse(String(init?.body ?? "{}")) });
    return reply(url);
  }) as typeof fetch;
  try {
    await fn();
  } finally {
    globalThis.fetch = original;
  }
  return seen;
}

function b64urlDecode(text: string): Uint8Array<ArrayBuffer> {
  const b64 = text.replaceAll("-", "+").replaceAll("_", "/") + "===".slice((text.length + 3) % 4);
  return Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));
}

Deno.test("prefs fall back to defaults and keep a sane threshold", () => {
  assertEquals(parsePrefs(null), { myActivity: true, partnerActivity: true, messages: true, alerts: true, lowBalance: 100 });
  const p = parsePrefs({ myActivity: false, lowBalance: 25, alerts: "yes" });
  assertEquals(p.myActivity, false);
  assertEquals(p.alerts, true);
  assertEquals(p.lowBalance, 25);
  assertEquals(parsePrefs({ lowBalance: -5 }).lowBalance, 100);
});

Deno.test("activity wording", () => {
  assertEquals(activityMessage("You", 42.5, "Trader Joe's", "FOOD_AND_DRINK", false), { title: "You spent $42.50", body: "At Trader Joe's · Food drink" });
  assertEquals(activityMessage("Sam", -1200, "ACME Payroll", null, true), { title: "Sam got $1,200.00", body: "From ACME Payroll · Pending" });
});

Deno.test("ntfy topics are long and private", () => {
  const a = newNtfyTopic();
  assert(/^wamu-[a-z2-9]{24}$/.test(a));
  assert(a !== newNtfyTopic());
});

Deno.test("ntfy delivery opens the transaction in WAMU", async () => {
  const target: PushTarget = { id: "1", member_id: "m", kind: "ntfy", address: "wamu-topic", apns_env: null, prefs: null };
  let ok = false;
  const seen = await withFetch(() => new Response("{}"), async () => {
    ok = (await deliver(target, { title: "You spent $5.00", body: "At Cafe", transactionId: "tx 1", thread: "activity-mine" })).ok;
  });
  assert(ok);
  assertEquals(seen[0].url, "https://ntfy.sh");
  assertEquals(seen[0].body.topic, "wamu-topic");
  assertEquals(seen[0].body.click, "wamu://transaction/tx%201");
});

Deno.test("APNs: signed ES256 token, then falls back to the other host for a development token", async () => {
  const pair = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"]);
  const pkcs8 = new Uint8Array(await crypto.subtle.exportKey("pkcs8", pair.privateKey));
  const pem = `-----BEGIN PRIVATE KEY-----\n${btoa(String.fromCharCode(...pkcs8))}\n-----END PRIVATE KEY-----`;
  Deno.env.set("APNS_KEY_ID", "KEY123");
  Deno.env.set("APNS_TEAM_ID", "TEAM456");
  Deno.env.set("APNS_PRIVATE_KEY", pem);
  Deno.env.set("APNS_ENV", "production");
  try {
    const target: PushTarget = { id: "1", member_id: "m", kind: "apns", address: "ab".repeat(32), apns_env: null, prefs: null };
    let result: SendResult = { ok: false };
    const seen = await withFetch(
      (url) => url.startsWith("https://api.push.apple.com")
        ? new Response(JSON.stringify({ reason: "BadDeviceToken" }), { status: 400 })
        : new Response(null, { status: 200 }),
      async () => {
        result = await deliver(target, { title: "Hi", body: "There", transactionId: "t1", thread: "alerts" });
      },
    );
    assert(result.ok);
    assertEquals(result.apnsEnv, "development");
    assertEquals(seen.length, 2);
    assertEquals(seen[1].url, `https://api.sandbox.push.apple.com/3/device/${"ab".repeat(32)}`);
    assertEquals(seen[1].headers.get("apns-topic"), "com.wamu.app");
    assertEquals(seen[1].headers.get("apns-push-type"), "alert");
    assertEquals(seen[1].body.transactionId, "t1");

    const jwt = String(seen[1].headers.get("authorization")).replace(/^bearer /, "");
    const [header, claims, signature] = jwt.split(".");
    assertEquals(JSON.parse(new TextDecoder().decode(b64urlDecode(header))), { alg: "ES256", kid: "KEY123" });
    assertEquals(JSON.parse(new TextDecoder().decode(b64urlDecode(claims))).iss, "TEAM456");
    const valid = await crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, pair.publicKey, b64urlDecode(signature),
      new TextEncoder().encode(`${header}.${claims}`));
    assert(valid);
  } finally {
    for (const key of ["APNS_KEY_ID", "APNS_TEAM_ID", "APNS_PRIVATE_KEY", "APNS_ENV"]) Deno.env.delete(key);
  }
});

Deno.test("APNs: an unregistered token is reported gone", async () => {
  const pair = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"]);
  const pkcs8 = new Uint8Array(await crypto.subtle.exportKey("pkcs8", pair.privateKey));
  Deno.env.set("APNS_KEY_ID", "K");
  Deno.env.set("APNS_TEAM_ID", "T");
  Deno.env.set("APNS_PRIVATE_KEY", btoa(String.fromCharCode(...pkcs8)));
  try {
    const target: PushTarget = { id: "1", member_id: "m", kind: "apns", address: "cd".repeat(32), apns_env: "development", prefs: null };
    let gone: boolean | undefined;
    await withFetch(() => new Response(JSON.stringify({ reason: "Unregistered" }), { status: 410 }), async () => {
      gone = (await deliver(target, { title: "Hi", body: "There", thread: "alerts" })).gone;
    });
    assertEquals(gone, true);
  } finally {
    for (const key of ["APNS_KEY_ID", "APNS_TEAM_ID", "APNS_PRIVATE_KEY"]) Deno.env.delete(key);
  }
});
