// WAMU API: a small server that keeps Plaid credentials off the phone and lets a couple
// share accounts, transactions and transaction chat threads.
//
// Required secrets: PLAID_CLIENT_ID, PLAID_SECRET. Optional: PLAID_ENV (sandbox | production, default sandbox).
// AI forecast insights need OPENAI_API_KEY (optional OPENAI_MODEL); see insights.ts.
// Apple push needs APNS_KEY, APNS_KEY_ID and APNS_TEAM_ID; see push.ts.
// SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are provided by the Supabase runtime.
import { createClient } from "npm:@supabase/supabase-js@2";
import { allowRequest, explainForecast, InsightError, parseBrief } from "./insights.ts";
import { type ActivityTxn, activityMessage, isDeviceToken, isTransfer, newsworthy, parsePrefs, type PushMessage, pushConfigured, sendPush } from "./push.ts";

const db = createClient(Deno.env.get("SUPABASE_URL") ?? "", Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "", {
  auth: { persistSession: false },
});

const PLAID_ENV = (Deno.env.get("PLAID_ENV") ?? "sandbox").trim().toLowerCase();
const PLAID_BASE = PLAID_ENV === "production" ? "https://production.plaid.com" : "https://sandbox.plaid.com";

class HttpError extends Error {
  constructor(public status: number, message: string) {
    super(message);
  }
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
}

async function sha256(text: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return Array.from(new Uint8Array(digest)).map((b) => b.toString(16).padStart(2, "0")).join("");
}

function randomToken(bytes = 32): string {
  const buf = crypto.getRandomValues(new Uint8Array(bytes));
  return btoa(String.fromCharCode(...buf)).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
}

function inviteCode(): string {
  const alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
  const buf = crypto.getRandomValues(new Uint8Array(6));
  return Array.from(buf).map((b) => alphabet[b % alphabet.length]).join("");
}

async function plaid<T>(path: string, body: Record<string, unknown>): Promise<T> {
  const clientId = Deno.env.get("PLAID_CLIENT_ID");
  const secret = Deno.env.get("PLAID_SECRET");
  if (!clientId || !secret) {
    throw new HttpError(503, "Bank linking is not configured on the server yet (missing Plaid keys).");
  }
  const res = await fetch(`${PLAID_BASE}${path}`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ client_id: clientId, secret, ...body }),
  });
  const data = await res.json();
  if (!res.ok) {
    console.error("plaid error", path, data);
    throw new HttpError(502, data.display_message ?? data.error_message ?? "Plaid request failed");
  }
  return data as T;
}

type Member = { id: string; name: string; household_id: string | null };

async function authenticate(req: Request): Promise<Member> {
  const header = req.headers.get("x-wamu-token") ?? req.headers.get("authorization")?.replace(/^Bearer\s+/i, "") ?? "";
  if (!header) throw new HttpError(401, "Missing token");
  const { data, error } = await db.from("wamu_members").select("id,name,household_id").eq("token_hash", await sha256(header)).maybeSingle();
  if (error) throw new HttpError(500, error.message);
  if (!data) throw new HttpError(401, "Unknown device. Please sign in again.");
  return data as Member;
}

function requireHousehold(member: Member): string {
  if (!member.household_id) throw new HttpError(409, "Create or join a household first.");
  return member.household_id;
}

async function householdDTO(householdId: string) {
  const { data: household } = await db.from("wamu_households").select("id,invite_code").eq("id", householdId).single();
  const { data: members } = await db.from("wamu_members").select("id,name,color,avatar,sharing_enabled").eq("household_id", householdId).order("created_at");
  return {
    id: household!.id,
    inviteCode: household!.invite_code,
    members: (members ?? []).map((m) => ({ id: m.id, name: m.name, color: m.color, avatar: m.avatar, sharingEnabled: m.sharing_enabled })),
  };
}

// ---------- Privacy ----------

type AccountRow = { id: string; member_id: string; is_joint: boolean } & Record<string, unknown>;

/// Accounts this person may see, and whether each one is shared. Your own accounts are always
/// yours to see. Your partner's account reaches you only when they shared it and both of you
/// turned on the joint view, so private accounts and their transactions never leave the server.
async function visibleAccounts(member: Member, householdId: string): Promise<{ rows: AccountRow[]; shared: Set<string> }> {
  const [{ data: accounts }, { data: members }] = await Promise.all([
    db.from("wamu_accounts").select("*").eq("household_id", householdId),
    db.from("wamu_members").select("id,sharing_enabled").eq("household_id", householdId),
  ]);
  const sharing = new Map<string, boolean>((members ?? []).map((m): [string, boolean] => [m.id, m.sharing_enabled]));
  const bothShare = (members ?? []).length === 2 && (members ?? []).every((m) => m.sharing_enabled);
  const rows: AccountRow[] = [];
  const shared = new Set<string>();
  for (const a of (accounts ?? []) as AccountRow[]) {
    const isShared = a.is_joint && bothShare && (sharing.get(a.member_id) ?? false);
    if (a.member_id === member.id || isShared) rows.push(a);
    if (isShared) shared.add(a.id);
  }
  return { rows, shared };
}

async function visibleAccountIds(member: Member, householdId: string): Promise<string[]> {
  return (await visibleAccounts(member, householdId)).rows.map((a) => a.id);
}

/// Throws unless the transaction belongs to an account this person can see.
async function requireVisibleTransaction(member: Member, householdId: string, transactionId: string) {
  const { data } = await db.from("wamu_transactions").select("account_id").eq("id", transactionId).eq("household_id", householdId).maybeSingle();
  if (!data || !(await visibleAccountIds(member, householdId)).includes(data.account_id)) throw new HttpError(404, "Transaction not found");
}

// ---------- Plaid sync ----------

type PlaidAccount = {
  account_id: string;
  name: string;
  official_name?: string | null;
  mask?: string | null;
  type: string;
  subtype?: string | null;
  balances: { current: number | null; available: number | null };
};

type PlaidTxn = {
  transaction_id: string;
  account_id: string;
  amount: number;
  date: string;
  name: string;
  merchant_name?: string | null;
  pending: boolean;
  pending_transaction_id?: string | null;
  personal_finance_category?: { primary?: string; detailed?: string } | null;
};

type Item = { id: string; household_id: string; member_id: string; access_token: string; institution: string | null; sync_cursor: string | null; webhook_set?: boolean };

const ITEM_COLUMNS = "id,household_id,member_id,access_token,institution,sync_cursor,webhook_set";
const WEBHOOK_URL = `${(Deno.env.get("SUPABASE_URL") ?? "").replace(/\/$/, "")}/functions/v1/wamu-api/plaid/webhook`;

async function upsertAccounts(item: Item, accounts: PlaidAccount[]) {
  if (accounts.length === 0) return;
  const { data: existing } = await db.from("wamu_accounts").select("id,is_joint").in("id", accounts.map((a) => a.account_id));
  const joint = new Map<string, boolean>((existing ?? []).map((a): [string, boolean] => [a.id, a.is_joint]));
  const rows = accounts.map((a) => ({
    id: a.account_id,
    item_id: item.id,
    household_id: item.household_id,
    member_id: item.member_id,
    name: a.official_name && a.name.length < 4 ? a.official_name : a.name,
    mask: a.mask ?? null,
    institution: item.institution,
    type: a.type,
    subtype: a.subtype ?? null,
    current_balance: a.balances.current,
    available_balance: a.balances.available,
    is_joint: joint.get(a.account_id) ?? false,
    updated_at: new Date().toISOString(),
  }));
  const { error } = await db.from("wamu_accounts").upsert(rows);
  if (error) throw new HttpError(500, error.message);
}

/// live: ask the bank for balances right now (/accounts/balance/get) and nudge Plaid to fetch new
/// transactions; otherwise use the balances Plaid already has.
/// Pushes new charges and deposits to the household; wake: also nudge phones with nothing to show
/// (Plaid's webhook) so their data is fresh the next time they are opened.
async function syncItem(item: Item, live = false, wake = false) {
  if (!item.webhook_set && WEBHOOK_URL.startsWith("https://")) {
    try {
      await plaid("/item/webhook/update", { access_token: item.access_token, webhook: WEBHOOK_URL });
      await db.from("wamu_items").update({ webhook_set: true }).eq("id", item.id);
    } catch (e) {
      console.error("webhook update", e);
    }
  }
  if (live) {
    // Not every bank or plan supports an on-demand pull; the sync below still runs.
    await plaid("/transactions/refresh", { access_token: item.access_token }).catch((e) => console.error("transactions refresh", e));
  }
  let accounts: { accounts: PlaidAccount[] };
  try {
    accounts = live
      ? await plaid<{ accounts: PlaidAccount[] }>("/accounts/balance/get", { access_token: item.access_token })
      : await plaid<{ accounts: PlaidAccount[] }>("/accounts/get", { access_token: item.access_token });
  } catch (e) {
    if (!live) throw e;
    console.error("live balance", e);
    accounts = await plaid<{ accounts: PlaidAccount[] }>("/accounts/get", { access_token: item.access_token });
  }
  await upsertAccounts(item, accounts.accounts);
  const known = new Set(accounts.accounts.map((a) => a.account_id));

  let cursor = item.sync_cursor ?? undefined;
  let hasMore = true;
  let pages = 0;
  const arrived: ActivityTxn[] = [];
  let changes = 0;
  while (hasMore && pages < 20) {
    pages++;
    const page = await plaid<{ added: PlaidTxn[]; modified: PlaidTxn[]; removed: { transaction_id: string }[]; next_cursor: string; has_more: boolean }>(
      "/transactions/sync",
      { access_token: item.access_token, cursor, count: 500 },
    );
    const now = new Date().toISOString();
    const changed = [...page.added, ...page.modified].filter((t) => known.has(t.account_id));
    if (changed.length > 0) {
      const { data: existing } = await db.from("wamu_transactions").select("id,reviewed,split_percent,settled").in("id", changed.map((t) => t.transaction_id));
      const seen = new Set((existing ?? []).map((t) => t.id));
      arrived.push(...page.added.filter((t) => known.has(t.account_id) && !seen.has(t.transaction_id)));
      changes += changed.length;
      const reviewed = new Map<string, boolean>((existing ?? []).map((t): [string, boolean] => [t.id, t.reviewed]));
      const splits = new Map<string, { split_percent: number | null; settled: boolean }>(
        (existing ?? []).map((t): [string, { split_percent: number | null; settled: boolean }] => [t.id, { split_percent: t.split_percent, settled: t.settled }]),
      );
      const rows = changed.map((t) => ({
        id: t.transaction_id,
        account_id: t.account_id,
        household_id: item.household_id,
        amount: t.amount,
        date: t.date,
        name: t.name,
        merchant_name: t.merchant_name ?? null,
        category_primary: t.personal_finance_category?.primary ?? null,
        category_detailed: t.personal_finance_category?.detailed ?? null,
        pending: t.pending,
        reviewed: reviewed.get(t.transaction_id) ?? false,
        split_percent: splits.get(t.transaction_id)?.split_percent ?? null,
        settled: splits.get(t.transaction_id)?.settled ?? false,
        removed: false,
        updated_at: now,
      }));
      const { error } = await db.from("wamu_transactions").upsert(rows);
      if (error) throw new HttpError(500, error.message);
    }
    if (page.removed.length > 0) {
      changes += page.removed.length;
      await db.from("wamu_transactions").update({ removed: true, updated_at: now }).in("id", page.removed.map((r) => r.transaction_id));
    }
    cursor = page.next_cursor;
    hasMore = page.has_more;
  }
  await db.from("wamu_items").update({ sync_cursor: cursor ?? null }).eq("id", item.id);
  // A freshly linked bank's first sync is its history, never news.
  if (item.sync_cursor) {
    await announceActivity(item, newsworthy(arrived), wake && changes > 0).catch((e) => console.error("push activity", e));
  }
}

// ---------- Push ----------

type PushMember = { id: string; name: string; sharing_enabled: boolean; apns_token: string | null; push_prefs: unknown };

/// The household's people with what push needs. Empty when the push columns are not set up yet.
async function pushMembers(householdId: string): Promise<PushMember[]> {
  if (!pushConfigured()) return [];
  const { data, error } = await db.from("wamu_members").select("id,name,sharing_enabled,apns_token,push_prefs").eq("household_id", householdId);
  if (error) {
    console.error("push members (apply sql/005_push.sql)", error.message);
    return [];
  }
  return (data ?? []) as PushMember[];
}

async function deliver(member: PushMember, message: PushMessage | null) {
  if (!member.apns_token) return;
  if (await sendPush(member.apns_token, message) === "unregistered") {
    await db.from("wamu_members").update({ apns_token: null }).eq("id", member.id);
  }
}

function firstName(name: string): string {
  return name.trim().split(/\s+/)[0] || "Your partner";
}

/// Each new charge goes to its owner, and to the partner when the account is shared (the same rule
/// as the feed). At most three per person per sync; the rest are summed up in one.
async function announceActivity(item: Item, fresh: ActivityTxn[], wakeOthers: boolean) {
  const members = await pushMembers(item.household_id);
  if (members.every((m) => !m.apns_token)) return;
  const { data: accounts } = await db.from("wamu_accounts").select("id,member_id,is_joint").eq("item_id", item.id);
  const byId = new Map((accounts ?? []).map((a) => [a.id, a]));
  const bothShare = members.length === 2 && members.every((m) => m.sharing_enabled);
  await Promise.all(members.map(async (member) => {
    const prefs = parsePrefs(member.push_prefs);
    const mine = fresh.filter((t) => {
      const account = byId.get(t.account_id);
      if (!account) return false;
      if (isTransfer(t) && !prefs.transfers) return false;
      if (account.member_id === member.id) return prefs.myActivity;
      const owner = members.find((m) => m.id === account.member_id);
      return prefs.partnerActivity && account.is_joint && bothShare && (owner?.sharing_enabled ?? false);
    });
    if (mine.length === 0) {
      if (wakeOthers) await deliver(member, null);
      return;
    }
    for (const t of mine.slice(0, 3)) {
      const owner = members.find((m) => m.id === byId.get(t.account_id)?.member_id);
      await deliver(member, activityMessage(t, owner?.id === member.id ? "You" : firstName(owner?.name ?? "")));
    }
    if (mine.length > 3) {
      await deliver(member, { title: `${mine.length - 3} more transactions`, body: "Open WAMU to see them.", thread: "activity-mine" });
    }
  }));
}

/// A note on a transaction goes to the other person, if they can see that transaction.
async function announceMessage(author: Member, householdId: string, transactionId: string, text: string) {
  const others = (await pushMembers(householdId)).filter((m) => m.id !== author.id && m.apns_token);
  if (others.length === 0) return;
  const { data: txn } = await db.from("wamu_transactions").select("name,merchant_name").eq("id", transactionId).maybeSingle();
  const merchant = (txn?.merchant_name ?? "").trim() || txn?.name || "a transaction";
  for (const other of others) {
    if (!parsePrefs(other.push_prefs).messages) continue;
    const viewer: Member = { id: other.id, name: other.name, household_id: householdId };
    const visible = await requireVisibleTransaction(viewer, householdId, transactionId).then(() => true, () => false);
    if (!visible) continue;
    await deliver(other, { title: `${firstName(author.name)} on ${merchant}`, body: text.slice(0, 200), transactionId, thread: `thread-${transactionId}` });
  }
}

async function feed(member: Member, householdId: string, since: string | null) {
  const { rows: accounts, shared } = await visibleAccounts(member, householdId);
  const accountIds = accounts.map((a) => a.id);
  let txQuery = db.from("wamu_transactions").select("*").eq("household_id", householdId).in("account_id", accountIds).order("date", { ascending: false }).limit(2000);
  let msgQuery = db.from("wamu_messages").select("*").eq("household_id", householdId).order("created_at").limit(2000);
  if (since) {
    txQuery = txQuery.gt("updated_at", since);
    msgQuery = msgQuery.gt("created_at", since);
  }
  const [{ data: txns }, { data: allMessages }] = await Promise.all(
    accountIds.length > 0 ? [txQuery, msgQuery] : [Promise.resolve({ data: [] }), msgQuery],
  );
  // Keep only messages about transactions this person can see.
  const threadIds = [...new Set((allMessages ?? []).map((m) => m.transaction_id))];
  const { data: threadTxns } = threadIds.length > 0 && accountIds.length > 0
    ? await db.from("wamu_transactions").select("id").in("id", threadIds).in("account_id", accountIds)
    : { data: [] };
  const visibleThreads = new Set((threadTxns ?? []).map((t) => t.id));
  const messages = (allMessages ?? []).filter((m) => visibleThreads.has(m.transaction_id));
  return {
    household: await householdDTO(householdId),
    accounts: accounts.map((a) => ({
      id: a.id,
      ownerMemberId: a.member_id,
      name: a.name,
      mask: a.mask,
      institution: a.institution,
      type: a.type,
      subtype: a.subtype,
      currentBalance: a.current_balance === null ? null : Number(a.current_balance),
      availableBalance: a.available_balance === null ? null : Number(a.available_balance),
      isJoint: shared.has(a.id),
      shareRequested: a.is_joint,
    })),
    transactions: (txns ?? []).map((t) => ({
      id: t.id,
      accountId: t.account_id,
      amount: Number(t.amount),
      date: t.date,
      name: t.name,
      merchantName: t.merchant_name,
      categoryPrimary: t.category_primary,
      categoryDetailed: t.category_detailed,
      pending: t.pending,
      reviewed: t.reviewed,
      removed: t.removed,
      splitPercent: t.split_percent,
      settled: t.settled,
    })),
    messages: messages.map((m) => ({
      id: m.id,
      transactionId: m.transaction_id,
      memberId: m.member_id,
      body: m.body,
      createdAt: m.created_at,
    })),
    serverTime: new Date().toISOString(),
  };
}

// ---------- Router ----------

async function route(req: Request): Promise<Response> {
  const url = new URL(req.url);
  const path = url.pathname.replace(/^.*\/wamu-api/, "") || "/";
  const method = req.method;
  const body = method === "POST" ? await req.json().catch(() => ({})) : {};

  if (method === "GET" && path === "/health") {
    return json({ ok: true, plaidConfigured: Boolean(Deno.env.get("PLAID_CLIENT_ID") && Deno.env.get("PLAID_SECRET")), plaidEnv: PLAID_ENV, aiConfigured: Boolean(Deno.env.get("OPENAI_API_KEY")), pushConfigured: pushConfigured() });
  }

  // Plaid calls this when an item has new transactions. It carries no member token, so it only
  // makes the server fetch from Plaid for that item; the request body itself is never stored.
  if (method === "POST" && path === "/plaid/webhook") {
    const itemId = typeof body.item_id === "string" ? body.item_id : "";
    if (itemId) {
      const { data: item } = await db.from("wamu_items").select(ITEM_COLUMNS).eq("plaid_item_id", itemId).maybeSingle();
      if (item) {
        await syncItem(item as Item, false, true).catch((e) => console.error("webhook sync", e));
      }
    }
    return json({ ok: true });
  }

  if (method === "POST" && path === "/register") {
    const name = String(body.name ?? "").trim().slice(0, 40);
    if (!name) throw new HttpError(400, "Name is required");
    const token = randomToken();
    const { data, error } = await db.from("wamu_members").insert({ name, token_hash: await sha256(token) }).select("id").single();
    if (error) throw new HttpError(500, error.message);
    return json({ memberId: data.id, token });
  }

  const member = await authenticate(req);

  if (method === "GET" && path === "/me") {
    return json({ memberId: member.id, name: member.name, household: member.household_id ? await householdDTO(member.household_id) : null });
  }

  if (method === "POST" && path === "/profile") {
    const update: Record<string, string | null> = {};
    if (typeof body.color === "string") {
      if (!/^#[0-9a-fA-F]{6}$/.test(body.color)) throw new HttpError(400, "Color must look like #RRGGBB");
      update.color = body.color.toUpperCase();
    }
    if (body.clearAvatar === true) {
      update.avatar = null;
    } else if (typeof body.avatar === "string") {
      // A 256 px JPEG is about 20 KB; refuse anything far larger so the household feed stays light.
      if (body.avatar.length > 120_000 || !/^[A-Za-z0-9+/=]+$/.test(body.avatar)) throw new HttpError(400, "Photo is too large or not a JPEG.");
      update.avatar = body.avatar;
    }
    if (Object.keys(update).length > 0) {
      const { error } = await db.from("wamu_members").update(update).eq("id", member.id);
      if (error) throw new HttpError(500, error.message);
    }
    return json(member.household_id ? await householdDTO(member.household_id) : { ok: true });
  }

  if (method === "POST" && path === "/household") {
    if (member.household_id) return json(await householdDTO(member.household_id));
    for (let attempt = 0; attempt < 5; attempt++) {
      const { data, error } = await db.from("wamu_households").insert({ invite_code: inviteCode() }).select("id").single();
      if (!error && data) {
        await db.from("wamu_members").update({ household_id: data.id }).eq("id", member.id);
        return json(await householdDTO(data.id));
      }
    }
    throw new HttpError(500, "Could not create household");
  }

  if (method === "POST" && path === "/household/join") {
    const code = String(body.code ?? "").trim().toUpperCase();
    const { data: household } = await db.from("wamu_households").select("id").eq("invite_code", code).maybeSingle();
    if (!household) throw new HttpError(404, "That invite code was not found.");
    const { count } = await db.from("wamu_members").select("id", { count: "exact", head: true }).eq("household_id", household.id);
    if ((count ?? 0) >= 2 && member.household_id !== household.id) throw new HttpError(409, "This household already has two people.");
    await db.from("wamu_members").update({ household_id: household.id }).eq("id", member.id);
    return json(await householdDTO(household.id));
  }

  const householdId = requireHousehold(member);

  if (method === "POST" && path === "/plaid/link-token") {
    const redirect = Deno.env.get("PLAID_REDIRECT_URI");
    const data = await plaid<{ link_token: string }>("/link/token/create", {
      client_name: "WAMU",
      user: { client_user_id: member.id },
      products: ["transactions"],
      transactions: { days_requested: 180 },
      country_codes: ["US"],
      language: "en",
      ...(redirect ? { redirect_uri: redirect } : {}),
      ...(WEBHOOK_URL.startsWith("https://") ? { webhook: WEBHOOK_URL } : {}),
    });
    return json({ linkToken: data.link_token });
  }

  if (method === "POST" && path === "/plaid/exchange") {
    const publicToken = String(body.publicToken ?? "");
    if (!publicToken) throw new HttpError(400, "publicToken is required");
    const exchange = await plaid<{ access_token: string; item_id: string }>("/item/public_token/exchange", { public_token: publicToken });
    let institution: string | null = null;
    try {
      const itemInfo = await plaid<{ item: { institution_id?: string | null } }>("/item/get", { access_token: exchange.access_token });
      if (itemInfo.item.institution_id) {
        const inst = await plaid<{ institution: { name: string } }>("/institutions/get_by_id", {
          institution_id: itemInfo.item.institution_id,
          country_codes: ["US"],
        });
        institution = inst.institution.name;
      }
    } catch (e) {
      console.error("institution lookup failed", e);
    }
    const { data: item, error } = await db
      .from("wamu_items")
      .upsert({ household_id: householdId, member_id: member.id, plaid_item_id: exchange.item_id, access_token: exchange.access_token, institution }, { onConflict: "plaid_item_id" })
      .select("id,household_id,member_id,access_token,institution,sync_cursor")
      .single();
    if (error) throw new HttpError(500, error.message);
    try {
      await syncItem(item as Item);
    } catch (e) {
      // New items often need a moment before transactions are ready; the next sync picks them up.
      console.error("initial sync", e);
    }
    return json(await feed(member, householdId, null));
  }

  if (method === "POST" && path === "/sync") {
    const { data: items } = await db.from("wamu_items").select(ITEM_COLUMNS).eq("household_id", householdId);
    const live = body.live === true;
    const errors: string[] = [];
    await Promise.all(((items ?? []) as Item[]).map(async (item) => {
      try {
        await syncItem(item, live);
      } catch (e) {
        const message = e instanceof Error ? e.message : String(e);
        errors.push(`${item.institution ?? "Your bank"}: ${message}`);
      }
    }));
    const result = await feed(member, householdId, typeof body.since === "string" ? body.since : null);
    return json({ ...result, errors });
  }

  if (method === "GET" && path === "/feed") {
    return json(await feed(member, householdId, url.searchParams.get("since")));
  }

  // The phone's Apple push token and which pushes this person wants. pushEnabled tells the phone
  // whether the server will send them, so it knows whether to keep posting its own notifications.
  if (method === "POST" && path === "/push/register") {
    if (!pushConfigured()) return json({ pushEnabled: false });
    const token = body.token === null ? null : body.token;
    if (token !== null && !isDeviceToken(token)) throw new HttpError(400, "Not a push token");
    if (token !== null) {
      // A phone belongs to one person: if this phone was someone else's before, stop sending them its pushes.
      await db.from("wamu_members").update({ apns_token: null }).eq("apns_token", token).neq("id", member.id);
    }
    const { error } = await db.from("wamu_members").update({ apns_token: token, push_prefs: parsePrefs(body.prefs) }).eq("id", member.id);
    if (error) {
      console.error("push register (apply sql/005_push.sql)", error.message);
      return json({ pushEnabled: false });
    }
    return json({ pushEnabled: token !== null });
  }

  if (method === "POST" && path === "/messages") {
    const text = String(body.body ?? "").trim();
    const transactionId = String(body.transactionId ?? "");
    if (!text || !transactionId) throw new HttpError(400, "transactionId and body are required");
    await requireVisibleTransaction(member, householdId, transactionId);
    const { data, error } = await db
      .from("wamu_messages")
      .insert({ household_id: householdId, transaction_id: transactionId, member_id: member.id, body: text.slice(0, 2000) })
      .select("*")
      .single();
    if (error) throw new HttpError(500, error.message);
    await announceMessage(member, householdId, transactionId, data.body).catch((e) => console.error("push message", e));
    return json({ id: data.id, transactionId: data.transaction_id, memberId: data.member_id, body: data.body, createdAt: data.created_at });
  }

  if (method === "POST" && path === "/review") {
    await requireVisibleTransaction(member, householdId, String(body.transactionId ?? ""));
    const { error } = await db
      .from("wamu_transactions")
      .update({ reviewed: Boolean(body.reviewed), updated_at: new Date().toISOString() })
      .eq("id", String(body.transactionId ?? ""))
      .eq("household_id", householdId);
    if (error) throw new HttpError(500, error.message);
    return json({ ok: true });
  }

  if (method === "POST" && path === "/split") {
    const percent = body.percent === null || body.percent === undefined ? null : Math.round(Number(body.percent));
    if (percent !== null && (!Number.isFinite(percent) || percent < 1 || percent > 100)) throw new HttpError(400, "Split must be 1 to 100 percent");
    await requireVisibleTransaction(member, householdId, String(body.transactionId ?? ""));
    const { error } = await db
      .from("wamu_transactions")
      .update({ split_percent: percent, settled: false, updated_at: new Date().toISOString() })
      .eq("id", String(body.transactionId ?? ""))
      .eq("household_id", householdId);
    if (error) throw new HttpError(500, error.message);
    return json({ ok: true });
  }

  if (method === "POST" && path === "/settle") {
    const { error } = await db
      .from("wamu_transactions")
      .update({ settled: true, updated_at: new Date().toISOString() })
      .eq("household_id", householdId)
      .in("account_id", await visibleAccountIds(member, householdId))
      .not("split_percent", "is", null)
      .eq("settled", false);
    if (error) throw new HttpError(500, error.message);
    return json({ ok: true });
  }

  if (method === "POST" && path === "/accounts/ownership") {
    const { error } = await db
      .from("wamu_accounts")
      .update({ is_joint: Boolean(body.isJoint), updated_at: new Date().toISOString() })
      .eq("id", String(body.accountId ?? ""))
      .eq("household_id", householdId)
      .eq("member_id", member.id);
    if (error) throw new HttpError(500, error.message);
    return json({ ok: true });
  }

  if (method === "POST" && path === "/sharing") {
    const { error } = await db.from("wamu_members").update({ sharing_enabled: Boolean(body.enabled) }).eq("id", member.id);
    if (error) throw new HttpError(500, error.message);
    return json(await householdDTO(householdId));
  }

  if (method === "POST" && path === "/insights/forecast") {
    if (!allowRequest(member.id)) throw new HttpError(429, "Too many AI requests. Try again later.");
    return json(await explainForecast(parseBrief(body)));
  }

  if (method === "POST" && path === "/leave") {
    await db.from("wamu_items").delete().eq("member_id", member.id);
    await db.from("wamu_members").delete().eq("id", member.id);
    return json({ ok: true });
  }

  throw new HttpError(404, "Not found");
}

Deno.serve(async (req) => {
  try {
    return await route(req);
  } catch (e) {
    if (e instanceof HttpError || e instanceof InsightError) return json({ error: e.message }, e.status);
    console.error(e);
    return json({ error: "Server error" }, 500);
  }
});
