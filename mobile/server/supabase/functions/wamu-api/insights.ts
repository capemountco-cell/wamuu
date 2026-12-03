// Plain-language explanations of balance forecasts, written by an OpenAI model.
//
// The phone does the maths (balances, bills, paychecks and the exact day an account is projected
// to go negative) and sends only those figures here. The model only turns them into a short,
// friendly warning and one concrete suggestion. Any date the model writes must be one the phone
// sent; otherwise the reply is rejected and the phone keeps its own wording.
//
// Secrets: OPENAI_API_KEY (required for this route). Optional: OPENAI_MODEL (default gpt-5-mini),
// OPENAI_REASONING_EFFORT (default low; set to "none" to omit for non-reasoning models).

export type ForecastBrief = {
  today: string;
  accountName: string;
  owner: "mine" | "partner" | "joint";
  partnerName: string | null;
  risk: "overdrawn" | "high" | "low" | "none";
  availableNow: number;
  threshold: number;
  lowestBalance: number;
  lowestDate: string;
  firstBelowThresholdDate: string | null;
  firstNegativeDate: string | null;
  dailySpend: number;
  events: { date: string; name: string; amount: number }[];
  coverAccounts: { name: string; owner: string; available: number }[];
};

export type ForecastInsight = { headline: string; body: string; suggestion: string | null };

export class InsightError extends Error {
  constructor(public status: number, message: string) {
    super(message);
  }
}

const DAY = /^\d{4}-\d{2}-\d{2}$/;
const MONTHS = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"];

function text(value: unknown, max: number): string {
  return String(value ?? "").replace(/[\u0000-\u001f]/g, " ").trim().slice(0, max);
}

function money(value: unknown): number {
  const n = Number(value);
  if (!Number.isFinite(n) || Math.abs(n) > 10_000_000) throw new InsightError(400, "Invalid amount");
  return Math.round(n * 100) / 100;
}

function day(value: unknown, optional: boolean): string | null {
  if (optional && (value === null || value === undefined || value === "")) return null;
  const s = String(value ?? "");
  if (!DAY.test(s)) throw new InsightError(400, "Invalid date");
  return s;
}

/** Validates and trims what the phone sent. Only names, dates and amounts get through. */
export function parseBrief(body: Record<string, unknown>): ForecastBrief {
  const owner = String(body.owner);
  const risk = String(body.risk);
  if (!["mine", "partner", "joint"].includes(owner)) throw new InsightError(400, "Invalid owner");
  if (!["overdrawn", "high", "low", "none"].includes(risk)) throw new InsightError(400, "Invalid risk");
  const events = Array.isArray(body.events) ? body.events.slice(0, 20) : [];
  const cover = Array.isArray(body.coverAccounts) ? body.coverAccounts.slice(0, 4) : [];
  return {
    today: day(body.today, false)!,
    accountName: text(body.accountName, 60) || "Checking",
    owner: owner as ForecastBrief["owner"],
    partnerName: text(body.partnerName, 40) || null,
    risk: risk as ForecastBrief["risk"],
    availableNow: money(body.availableNow),
    threshold: money(body.threshold),
    lowestBalance: money(body.lowestBalance),
    lowestDate: day(body.lowestDate, false)!,
    firstBelowThresholdDate: day(body.firstBelowThresholdDate, true),
    firstNegativeDate: day(body.firstNegativeDate, true),
    dailySpend: money(body.dailySpend),
    events: events.map((e: Record<string, unknown>) => ({ date: day(e.date, false)!, name: text(e.name, 60), amount: money(e.amount) })),
    coverAccounts: cover.map((c: Record<string, unknown>) => ({ name: text(c.name, 60), owner: text(c.owner, 10), available: money(c.available) })),
  };
}

function allowedDays(brief: ForecastBrief): Set<string> {
  const days = [brief.today, brief.lowestDate, brief.firstBelowThresholdDate, brief.firstNegativeDate, ...brief.events.map((e) => e.date)];
  const out = new Set<string>();
  for (const d of days) {
    if (!d) continue;
    const [, m, dd] = d.split("-").map(Number);
    out.add(`${m}-${dd}`);
  }
  // Relative words are fine too; tomorrow is derived from today.
  const t = new Date(`${brief.today}T12:00:00Z`);
  t.setUTCDate(t.getUTCDate() + 1);
  out.add(`${t.getUTCMonth() + 1}-${t.getUTCDate()}`);
  return out;
}

/** True when every "Dec 12" / "December 12th" style date in the text is one the phone sent. */
export function datesAreGrounded(insight: ForecastInsight, brief: ForecastBrief): boolean {
  const allowed = allowedDays(brief);
  const all = `${insight.headline} ${insight.body} ${insight.suggestion ?? ""}`.toLowerCase();
  const pattern = /\b(jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)[a-z]*\.?\s+(\d{1,2})(?:st|nd|rd|th)?\b/g;
  for (const match of all.matchAll(pattern)) {
    const month = MONTHS.indexOf(match[1].slice(0, 3)) + 1;
    if (!allowed.has(`${month}-${Number(match[2])}`)) return false;
  }
  // Numeric dates like 12/14 are not allowed at all; the prompt asks for "Fri, Dec 12" style.
  return !/\b\d{1,2}\/\d{1,2}\b/.test(all);
}

const SYSTEM_PROMPT = `You write short balance warnings for WAMU, an app a couple uses to share their bank accounts.
You receive a forecast the app has already calculated. Rules:
- Use only the numbers, names and dates given. Never invent or re-calculate a date or amount.
- Write dates like "Fri, Dec 12" using the given ISO dates. Say the exact day the account goes negative (firstNegativeDate) when there is one, otherwise the lowest day.
- Name the one or two bills that cause the dip.
- If a cover account has enough money, suggest moving a specific round amount from it before the day of the dip, enough to stay above the threshold. Otherwise suggest pausing or moving a named bill, or waiting for a named paycheck.
- Address the reader as "you". If owner is "partner", call it the partner's account using partnerName; if "joint", call it your joint account.
- Calm and practical, no exclamation marks, no emoji, no blame. Plain US English.
- headline: at most 60 characters. body: at most 220 characters. suggestion: at most 160 characters, or null if there is nothing useful to do.`;

const SCHEMA = {
  name: "forecast_insight",
  strict: true,
  schema: {
    type: "object",
    additionalProperties: false,
    required: ["headline", "body", "suggestion"],
    properties: {
      headline: { type: "string" },
      body: { type: "string" },
      suggestion: { type: ["string", "null"] },
    },
  },
};

// Per-isolate guard so one device cannot run up the OpenAI bill.
const recent = new Map<string, number[]>();
export function allowRequest(memberId: string, now = Date.now(), limit = 30, windowMs = 3_600_000): boolean {
  const hits = (recent.get(memberId) ?? []).filter((t) => now - t < windowMs);
  if (hits.length >= limit) {
    recent.set(memberId, hits);
    return false;
  }
  hits.push(now);
  recent.set(memberId, hits);
  return true;
}

export async function explainForecast(brief: ForecastBrief): Promise<ForecastInsight> {
  const key = Deno.env.get("OPENAI_API_KEY");
  if (!key) throw new InsightError(503, "AI insights are not configured on the server yet (missing OpenAI key).");
  const model = Deno.env.get("OPENAI_MODEL") ?? "gpt-5-mini";
  const effort = Deno.env.get("OPENAI_REASONING_EFFORT") ?? "low";

  const request: Record<string, unknown> = {
    model,
    messages: [
      { role: "system", content: SYSTEM_PROMPT },
      { role: "user", content: JSON.stringify(brief) },
    ],
    response_format: { type: "json_schema", json_schema: SCHEMA },
    max_completion_tokens: 2000,
  };
  if (effort !== "none") request.reasoning_effort = effort;

  const res = await fetch("https://api.openai.com/v1/chat/completions", {
    method: "POST",
    headers: { "Content-Type": "application/json", Authorization: `Bearer ${key}` },
    body: JSON.stringify(request),
    signal: AbortSignal.timeout(12_000),
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    console.error("openai error", res.status, data?.error?.message);
    throw new InsightError(502, "The AI service could not write this alert.");
  }
  const content = data?.choices?.[0]?.message?.content;
  let parsed: Record<string, unknown>;
  try {
    parsed = JSON.parse(String(content ?? ""));
  } catch {
    throw new InsightError(502, "The AI reply was not readable.");
  }
  const insight: ForecastInsight = {
    headline: text(parsed.headline, 80),
    body: text(parsed.body, 300),
    suggestion: parsed.suggestion === null ? null : text(parsed.suggestion, 200) || null,
  };
  if (!insight.headline || !insight.body) throw new InsightError(502, "The AI reply was empty.");
  if (!datesAreGrounded(insight, brief)) throw new InsightError(502, "The AI reply used a date the forecast did not contain.");
  return insight;
}
