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
- **Instant alerts come from the server.** Plaid's webhook tells the server about new bank activity as soon as Plaid
  has it, and the server notifies straight away, with the app closed: new charges and deposits (yours, and your
  partner's on shared accounts), notes on transactions, and a checking balance under your threshold or below zero.
  It reaches the phone through Apple push (APNs, which needs a paid Apple developer account and the `WAMU-push.ipa`
  build) or through the free ntfy app (Settings, Instant alerts, then subscribe to the private topic shown). While
  the server can reach the phone, the phone stops posting its own copies of activity and notes.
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
| `APNS_KEY_ID`, `APNS_TEAM_ID`, `APNS_PRIVATE_KEY` | Optional, for WAMU's own notifications: an APNs auth key from the Apple developer site (Keys, with Apple Push Notifications), your Team ID, and the `.p8` file's contents |
| `APNS_BUNDLE_ID` | Optional, defaults to `com.wamu.app`; must match the bundle id the app was signed with |
| `APNS_ENV` | Optional: `development` (default, right for a sideloaded build) or `production`. The other is tried automatically |
| `NTFY_URL`, `NTFY_TOKEN` | Optional: a self-hosted ntfy server and its access token. Defaults to `https://ntfy.sh` |

Apply the files in `server/supabase/sql/` in order (`005_push.sql` adds the notification tables). All tables use row level security with no policies, so only the
function (service role) can reach them. `GET /health` reports whether Plaid is configured.

## Building

CI (`.github/workflows/ios.yml`) runs on a GitHub macOS runner: `swift test` for WamuCore, `xcodegen generate`,
the app tests on a simulator, then an unsigned Release build packaged as `WAMU.ipa` (Payload/Wamu.app zipped) and
uploaded as the `WAMU-ipa` artifact. Install it with Sideloadly, which signs it with your Apple ID.
`WAMU-push-ipa` is the same app carrying the `aps-environment` entitlement; sideload it with a paid Apple developer
account to get WAMU's own notifications (a free Apple ID cannot sign push, so use ntfy with `WAMU.ipa`).

## Screens

The look is playful and light: a white page, white cards with soft shadows, big tight headings and chunky
two-tone illustrated icons (`Design/FlatIcon.swift`), which are where the colour lives. Signals show as text or a
small dot: green = fine or money in, amber = worth a look, red = act now. Screens rise in, the coin bobs, the
balance line draws itself and calendar tiles pop in; all of it respects Reduce Motion where it loops.

- **Activity** (opens first; the big dark button in the middle of the tab bar): the account's balance now, what's
  pending, a two-week balance line and safe to spend, then every transaction with the balance it left behind. Pick
  one cash account or all of them; with all of them, filter by Everyone / you / your partner. Search and a filter
  menu (to review, flagged, with notes). Swipe right to add a note, left to mark reviewed.
- **Today** (left): the date, one sentence on what matters, safe to spend, up to three Important alerts with an
  action each, and the rest under Good to know. Accounts and Settings open from the top right.
- **Plan** (right): this month's bills as icon tiles on a calendar, paydays and tight days marked, what's next and
  price increases.
- **Settings**: notifications for your own activity, your partner's activity, money alerts and notes; and **Splitting**.

Splitting is **off** by default: shared money is simply joint. Turning it on (Settings, Shared money, with the joint
view on) brings back the Split swipe and menu, and a Together card on Home showing who owes whom.

Activity notifications come from the server for new charges and deposits (never a linked account's history, never
transfers between accounts or the posted copy of an announced pending charge, at most three per sync). When the server
cannot reach the phone, the app sends them itself after each sync instead.

Server routes: `POST /profile`, `POST /split`, `POST /settle`; notifications: `GET /push`, `POST /push/apns`,
`POST /push/ntfy`, `POST /push/prefs`, `POST /push/test`. Schema: `supabase/sql/002_profiles_and_splits.sql`.
