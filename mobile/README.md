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
- **Push from the server.** Plaid's webhook tells the server the moment a bank has news. The server syncs, then sends
  an Apple push for each new charge or deposit (to its owner, and to the partner when the account is shared) and for
  each note on a transaction. Every push also wakes the app to refresh its data and alerts. This needs a build signed
  with a paid Apple developer account (see "Signed builds with push"). Without it the app posts these itself whenever
  iOS lets it refresh in the background, which can be hours apart.
- **Stay awake** (Settings, Background; on by default) keeps the app running by playing silence mixed with other
  audio, and checks the server every minute while closed, so news arrives without Apple push. It costs battery,
  ends when the app is swiped away, and a phone call can pause it until the app is opened again.
- **Smart alerts** run on-device after every sync, including iOS background refresh and push wake-ups: overdraft forecast for the next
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
| `APNS_KEY` | Apple push: the full contents of the `AuthKey_XXXXXXXXXX.p8` file (APNs key) |
| `APNS_KEY_ID` | The APNs key's 10-character Key ID |
| `APNS_TEAM_ID` | Your Apple developer Team ID |
| `APNS_TOPIC` | Optional; the app's bundle ID if it is not `com.wamu.app` |

Apply the files in `server/supabase/sql/` once each, in order (`005_push.sql` adds the push columns). All tables use row level security with no policies, so only the
function (service role) can reach them. `GET /health` reports whether Plaid and push are configured.

## Building

CI (`.github/workflows/ios.yml`) runs on a GitHub macOS runner: `swift test` for WamuCore, `xcodegen generate`,
the app tests on a simulator, then an unsigned Release build packaged as `WAMU.ipa` (Payload/Wamu.app zipped) and
uploaded as the `WAMU-ipa` artifact. Install it with Sideloadly, which signs it with your Apple ID.

## Signed builds with push

With a paid Apple Developer Program membership (an individual one is enough), CI builds an ad hoc `WAMU.ipa` signed
with your team. It installs on the iPhones registered in your account, lasts a year, and receives pushes. No Mac needed.

1. **Register both iPhones** at developer.apple.com, Certificates, Identifiers & Profiles, Devices. Each needs its
   UDID (Sideloadly, or the Apple Devices app on Windows, shows it with the phone plugged in).
2. **Make an App Store Connect API key**: appstoreconnect.apple.com, Users and Access, Integrations, Team Keys, role
   Admin. Download the `.p8` (only once) and note its Key ID and the Issuer ID above the list.
3. **Make an APNs key**: developer.apple.com, Keys, new key with Apple Push Notifications service. Download the `.p8`.
4. **GitHub secrets** (repo Settings, Secrets and variables, Actions): `ASC_KEY_P8` (the App Store Connect `.p8` file's
   contents), `ASC_KEY_ID`, `ASC_ISSUER_ID`, `APPLE_TEAM_ID` (Membership details). If `com.wamu.app` is taken, set a
   repository variable `WAMU_BUNDLE_ID` (e.g. `com.yourname.wamu`) and the Supabase secret `APNS_TOPIC` to match.
5. **Supabase secrets**: `APNS_KEY`, `APNS_KEY_ID`, `APNS_TEAM_ID` (above), and apply `005_push.sql`.
6. Run the workflow and install `WAMU.ipa` from the `WAMU-ipa` artifact over the air (e.g. diawi.com: upload, open
   the link on each iPhone in Safari). Do not re-sign it with Sideloadly, which would drop push.

A phone added later needs registering and a new build. In Settings the phone's notification switches are sent to the
server, which honours them; money alerts (overdraft, odd charges, bills) stay on the phone.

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
- **Settings**: notifications for your own activity, your partner's activity, transfers and payments, money alerts
  and notes, and Stay awake.

There is no splitting: the two of you share money as one household, whichever account it sits in. (The server still
has its old `/split` and `/settle` routes; the app no longer calls them.)

The look: a cream page, white cards with a thick beige border and a raised bottom edge, heavy rounded type, pastel
icon tiles and raspberry 3D buttons. The colours and card, button and chip styles live in `Wamu/Design/`.

Activity notifications are local, sent after a sync for new charges and deposits (never a linked account's history,
at most three per sync).

Server routes: `POST /profile`, `POST /split`, `POST /settle`. Schema: `supabase/sql/002_profiles_and_splits.sql`.
