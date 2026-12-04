import { allowRequest, datesAreGrounded, parseBrief } from "./insights.ts";

function assert(condition: boolean, message: string): void {
  if (!condition) throw new Error(message);
}

const brief = parseBrief({
  today: "2026-12-03",
  accountName: "Joint Checking",
  owner: "joint",
  partnerName: "Sam",
  risk: "high",
  availableNow: 640.12,
  threshold: 100,
  lowestBalance: -212.4,
  lowestDate: "2026-12-14",
  firstBelowThresholdDate: "2026-12-11",
  firstNegativeDate: "2026-12-12",
  dailySpend: 31.5,
  events: [{ date: "2026-12-12", name: "Greenway Apartments", amount: -1800 }],
  coverAccounts: [{ name: "Rainy Day", owner: "mine", available: 4000 }],
});

Deno.test("dates the forecast contains are accepted", () => {
  assert(datesAreGrounded({ headline: "Joint checking may overdraw Fri, Dec 12", body: "Rent on Dec 12 takes it to -$212.40 by Dec 14.", suggestion: "Move $400 from Rainy Day by Dec 11." }, brief), "grounded dates rejected");
  assert(datesAreGrounded({ headline: "Heads up for tomorrow", body: "Rent lands on December 4th.", suggestion: null }, brief), "tomorrow rejected");
});

Deno.test("invented or numeric dates are rejected", () => {
  assert(!datesAreGrounded({ headline: "Overdraft on Dec 20", body: "x", suggestion: null }, brief), "invented date accepted");
  assert(!datesAreGrounded({ headline: "Overdraft 12/12", body: "x", suggestion: null }, brief), "numeric date accepted");
});

Deno.test("bad input is refused", () => {
  let threw = false;
  try {
    parseBrief({ ...brief, lowestDate: "next week" });
  } catch {
    threw = true;
  }
  assert(threw, "bad date accepted");
});

Deno.test("rate limit per member", () => {
  for (let i = 0; i < 3; i++) assert(allowRequest("m1", 1000 + i, 3), "limited too early");
  assert(!allowRequest("m1", 2000, 3), "limit not enforced");
  assert(allowRequest("m2", 2000, 3), "limit leaked across members");
});
