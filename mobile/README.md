# WAMU for iPhone

A native SwiftUI app (iOS 17+) for couples to see both partners' bank accounts in one place, get warned before an
account goes overdrawn, spot subscriptions and strange charges, and talk through any transaction in its own thread.

```
mobile/
  ios/                  SwiftUI app, generated with XcodeGen (project.yml)
    Wamu/               App source: SwiftData models, sync, Plaid Link, screens
    WamuCore/           Swift package with the money logic (subscriptions, anomalies, overdraft forecast, alerts)
    WamuTests/          App-level tests (sync merge, sample household, bill schedule)
  server/supabase/      The WAMU API: one Supabase Edge Function plus its SQL schema
```

## How it fits together

- **Plaid stays on the server.** The app asks the `wamu-api` edge function for a Link token, opens Plaid Link (LinkKit 7),
  and sends the one-time public token back. The server exchanges it, keeps the access token, and syncs balances and
  transactions with `/transactions/sync`. The phone only ever holds a random device token (stored in the Keychain).
- **Couples share a household.** One partner creates a household and gets a six-letter code; the other joins with it.
  Both see every account, with an owner badge (you, partner, or joint). Any account can be marked joint.
- **Threads.** Swipe right on a transaction (or tap it) to open its conversation. Messages sync through the server and
  the thread polls every few seconds while it is open.
- **Smart alerts** run on-device after every sync, including iOS background refresh: overdraft forecast for the next
  14 days, low balance, duplicate charges, unusually large charges, large first-time merchants, new subscriptions,
  price increases, bills due soon, and large deposits. They are delivered as local notifications.
- **Sample household.** "Explore a sample household" fills the app with four months of realistic data so every screen
  can be tried without a bank.

## Server setup

The function is deployed as `wamu-api` (verify JWT off; it authenticates devices itself). It needs these secrets in
Supabase (Project Settings, Edge Functions, Secrets):

| Secret | Value |
| --- | --- |
| `PLAID_CLIENT_ID` | From the Plaid dashboard |
| `PLAID_SECRET` | The secret for the environment you use |
| `OPENAI_API_KEY` | Lets the server write overdraft and low-balance alerts in plain words. Optional: without it the app uses its own wording |
| `OPENAI_MODEL` | Optional, defaults to `gpt-5-mini` |
| `PLAID_ENV` | `sandbox` (default) or `production` |
| `PLAID_REDIRECT_URI` | Optional; only for OAuth banks with a universal link |

Apply `server/supabase/sql/001_wamu_schema.sql` once. All tables use row level security with no policies, so only the
function (service role) can reach them. `GET /health` reports whether Plaid is configured.

## Building

CI (`.github/workflows/ios.yml`) runs on a GitHub macOS runner: `swift test` for WamuCore, `xcodegen generate`,
the app tests on a simulator, then an unsigned Release build packaged as `WAMU.ipa` (Payload/Wamu.app zipped) and
uploaded as the `WAMU-ipa` artifact. Install it with Sideloadly, which signs it with your Apple ID.

## Me and Together

- **Me** is the first tab: only the accounts that are yours, safe-to-spend until your next paycheck, what you spent this month, and your checking forecast. "Hide amounts" masks the numbers.
- **Together** is the shared ledger. Split a transaction from Activity (swipe left, Split) or from its thread (Split menu); the other person's share is added to who-owes-whom. Amounts and dots use the color of whoever paid; a row someone commented on shows the commenters' photos. Settle up marks every split so far as paid back.
- **Profile** (tap your photo on Me): pick a photo and a color. The two of you can never have the same color; photos are shrunk to a 256 px JPEG before they are synced.

Server routes: `POST /profile`, `POST /split`, `POST /settle`. Schema: `supabase/sql/002_profiles_and_splits.sql`.
