# Pulser: build plan

Status: **plan, nothing built yet** (2026-12-10, revision 2 after an independent review). "Pulser" is a working name (D2).
Audience: the agent that executes this, and nphil. Evidence for the claims is in `docs/research/*.md` (file and line
references there); this file states decisions and work, it does not repeat the research.

## 0. How to use this plan

1. Read this file, then `docs/research/marquee-ios.md` (the house way to build an iPhone app with no Mac) and
   `docs/research/ntfy-ios.md` (what is ported from ntfy). Read the other research files when a work package names them.
2. Work one package (section 9) at a time, in order. A package is done only when its **Acceptance** passes and its docs are updated.
3. Steps marked **nphil** need him: ask for exactly one action at a time, in plain words, and wait.
4. Never weaken a gate to get green. A failing gate is information: fix the cause or stop and report.
5. Keep `docs/HANDOFF.md` current (what is in flight, what is proven on the phone, what is untested). Delete its sections once shipped.
6. Anything tagged `[VERIFY]` is a belief that must be checked on the real phone, account or server before code depends on it.
7. The wire formats in sections 4.4 and 5.3 are contracts between two codebases. Change them only in both places, with the
   shared test vectors (section 10) updated in the same change.

## 1. Goal, non-goals, measures

**Goal.** An iPhone notification app for nphil's self-hosted ntfy server that he controls end to end:
his ntfy server (unchanged) → a relay inside HomeLabber → Apple → his app. No ntfy.sh, no Google Firebase.
Best-in-class look and feel, smooth at 120 Hz, important alerts break through Focus, routine ones stay silent.

**In scope:** the iPhone app, its notification extension, the relay inside HomeLabber with one clean settings page,
40 themes (20 dark, 20 light), channel names/icons/colours, action buttons that work, an app icon.

**Not in scope:** forking the ntfy server; an Android app (the official one already connects straight to his server);
App Store release (TestFlight is the delivery route and keeps that door open); iPad-specific layout (the phone layout must not break on iPad, nothing more).

**First usable version** = phases 0 to 3 plus WP4.1 (buttons), WP4.2 (files on alerts) and WP5.1 (relay health). It includes
each channel's own icon on its alerts (5.7) and file attachments of every type (5.8). Everything else follows it.

**Measures (shown with evidence, never asserted):**

| Area | Target | Evidence |
|---|---|---|
| Relay speed | relay receives the message → Apple accepts it: median under 150 ms, 95 % under 500 ms | relay timestamps in milliseconds (ntfy's own time is whole seconds and cannot measure this) |
| End to end | publisher sends → the phone's extension has processed it: median under 2 s on Wi-Fi and LTE | a publisher ledger with millisecond times (WP5.5) against phone receipts. A receipt proves processing, not display: banners and Focus are checked by eye on the phone |
| Nothing lost | 7-day soak: every message in the publisher ledger is in the app within 5 s of opening it on home Wi-Fi or Tailscale; 0 lost, 0 visible duplicates; includes offline, away-from-home, reordered and duplicate cases | soak report (WP5.5) |
| Relay restart | no message lost across a HomeLabber restart inside the recovery window; late ones arrive marked late | relay tests + soak |
| Smoothness | scrolling a 2,000-message inbox on a cool ProMotion phone, Release build, Low Power Mode off: at least 90 % of frames within 9 ms, hitch time under 5 ms per second, no frame over 20 ms | ScrollMonitor log (WP5.4). A steady 60 Hz does not pass |
| Launch | cold start to a usable inbox (cached) under 400 ms | signpost log |
| Themes | 40 themes pass the contrast gate; every screen screenshot-checked in the two default themes, plus a 40-theme gallery | CI |

**The honest limit, to state whenever "100 %" comes up.** Apple gives no delivery guarantee, may reorder, and keeps only one
waiting notification per app while a phone is offline (`research/apple-push.md` Q1). Since 2026-12-10 the ntfy server and the
relay both answer only on the home network and Tailscale (section 3). So the promise is: *alerts arrive anywhere with their
full text; nothing is lost once the app is opened on home Wi-Fi or Tailscale, inside the recovery window; and loss can never
go unnoticed.* The **recovery window** is 7 days
(the relay's journal and the server's `NTFY_CACHE_DURATION=168h`). Older or never-stored history is shown as incomplete, not hidden.

## 2. Decisions

| # | Decision | Why |
|---|---|---|
| D1 | **New codebase on the house architecture, porting ntfy-ios's open-source parts**, not an edit of the upstream project. Ported (MIT, notice kept): wire types, priority mapping, attachment handling, emoji table, test cases. Action-button fixes are taken from `ntfy-ios-NextGen` (MIT). | Upstream is a hand-maintained Xcode project on iOS 15 with Firebase, Core Data, plain-text passwords and broken action buttons (`research/ntfy-ios.md` Q2, Q3). Every file would be replaced, and there is no Mac to open Xcode. The house setup is proven on Marquee Mobile. |
| D2 | **The display name is one setting; the installed identity never changes.** `Config/Brand.xcconfig` holds `BRAND_NAME` (what the phone shows) and, separately, the fixed identifiers (bundle id, App Group, keychain group, URL scheme, team id). Code modules have neutral names (`InboxCore`, `InboxStore`, target `App`, extension `NotificationService`). No user-facing string hard-codes the name. The relay is "Notification relay", token prefix `hlnr_`, route `/api/relay/v1`. `tools/check_brand.py` fails CI if the brand word appears outside an allowlist. | Renaming must be a one-line change. Changing the identifiers would make a different app (new install, new signing, lost data), so they stay. |
| D3 | iOS 27.0 minimum, iPhone only, Swift 6 with complete strict concurrency, SwiftUI + Observation, XcodeGen. | Same as Marquee Mobile; one code path, no availability branches. |
| D4 | **The extension never opens the database and never rewrites a shared file.** It writes one new immutable file per event into the App Group and reads snapshots that only the app writes. The app owns the SQLite database (GRDB) in its own container. | Sharing SQLite across processes causes the `0xdead10cc` kill and is "almost impossible to test"; read-modify-write of shared files loses data when two extension runs overlap (`research/apple-push.md` Q8). |
| D5 | **Sealed push, always (first version).** The relay encrypts each message for each phone; the extension decrypts on the device. Apple carries ciphertext, the alert level and the words "New notification". A plain-text mode is deferred (section 9, phase 6). | Nothing readable outside his stack, and decrypting locally needs no network fetch, so it is faster and more reliable than ntfy's "fetch from server" design. Action headers and bodies can hold secrets, another reason not to send plain text. |
| D6 | The relay decides what to send: per phone, per channel, per priority, by one shared rule table. Held-back messages are not pushed but stay in the relay's journal and appear in the app. | iOS cannot silently drop a notification on the phone without an entitlement Apple will not grant here (`research/apple-push.md` Q2). |
| D7 | **Per-phone journal with sequence numbers.** The relay records every event for every phone (pushed or held) for the recovery window. The phone tracks the last *contiguous* sequence number it holds and reads the rest of the journal when it can reach the relay; away from home it re-syncs from ntfy instead. | Makes Apple's limits recoverable and loss measurable. A sequence number alone cannot be looked up in ntfy, and a skipped *newest* push leaves no visible gap, hence the journal and the high-water mark. |
| D8 | Glass belongs to the system; content is still, tinted glass. Tab bar, toolbars and sheets are stock Liquid Glass. Cards are flat translucent fills with a 1 pt lit rim over a static themed backdrop. No blur and no shadows in scrolling content. | Apple's rule (glass on the control layer only, never glass on glass), Lucent's "still tinted glass", and the measured cost of per-item effects (`research/apple-ui.md` Q1, Lucent `LANGUAGE.md` section 10, `research/homelabber-ios.md` section 4). |
| D9 | Helmarr's two best ideas, in a provable form: (a) a deep single-hue backdrop with soft colour pools at the edges; (b) **unread cards are lit from within by their channel's colour, read cards go quiet.** | What nphil liked in Helmarr (`research/themes.md` A2, `docs/design/helmarr-reference/`). |
| D10 | Themes: `Resources/themes.json`, 20 Lucent colour roles per theme plus a `backdrop` block; two slots (one dark, one light) with "match system". Contrast proven by `tools/check_themes.py` in CI. | Same colour contract as Marquee Mobile and Stashify. Their themes lack the `backdrop` block: `tools/build_themes.py` derives it. |
| D11 | Code lives on NateForge (`nphilip89/pulser`, private). A private GitHub copy exists only to build, because only GitHub has Mac build machines (`runs-on: xcode-27`, as Marquee Mobile uses). **Needs nphil's OK.** | The forge has no Mac (`forge-migrate-repo` skill). |
| D12 | **TestFlight (nphil, 2026-12-11).** CI signs with nphil's Apple Distribution certificate and an App Store Connect API key, uploads to TestFlight, and nphil's and the partner's iPhones install and auto-update through the TestFlight app. Every upload needs his go-ahead at the time. | No device IDs, no yearly profile chores, automatic updates, Apple's own install route, and the same upload later becomes an App Store release. It is also the route his other apps can move to, one at a time, once this one proves it. |
| D13 | ntfy.sh stays configured on the server until the soak passes; then nphil decides whether to remove it. | The official app remains the fallback while this proves itself. |
| D14 | Credentials go only to the exact origin they belong to (scheme + host + port), never across a redirect. Anything else is fetched without credentials, with size and time limits. | A message's attachment or action URL is chosen by whoever published it. |

## 3. How it fits together

```
 apps on Unraid ──publish──▶ ntfy server (unchanged; home network and Tailscale only; keeps 7 days)
                                 │  one long-lived JSON stream, read-only token, re-joined from a time cursor
                                 ▼
                    Notification relay (inside HomeLabber)
                    journal (every event, every phone) → rule table → seal → send on a warm connection to Apple
                                 │
                                 ▼
                              Apple (APNs) ──▶ iPhone
                                                 │ notification extension: decrypt, name / level / buttons, write Events/<id>.json
                                                 ▼
                                               the app: imports Events/, reads the journal or ntfy, live stream while open
   phone ──HTTPS──▶ relay  : pair, register token + rules, read journal, send receipts
   phone ──HTTPS──▶ ntfy   : history, re-sync, attachments, publish, same-origin actions
                    both only on the home network or Tailscale; away from them everything queues and the app says so
```

**Reachability (changed 2026-12-10: nphil made ntfy internal-only).** `ntfy.nateshome.net` and HomeLabber both answer only on
the home LAN and over Tailscale; there is no public address. The app therefore has two states, decided by a 2-second probe of
the relay and re-checked whenever the network changes:
- **At home** (LAN, or Tailscale on): everything works.
- **Away:** alerts still arrive through Apple with their full text, icon and buttons, because the content rides inside the
  sealed push (D5). History, re-sync, rule changes, receipts, attachments, the rest of an over-long message, and any action
  whose address is inside the home network wait. The app shows one calm line ("Away from home. History catches up on home Wi-Fi
  or Tailscale.") and never a spinner or an error wall. The extension applies a mute locally by lowering the alert to silent.

Nothing may assume the phone can reach home at the moment a push arrives: every network step in the extension uses a 2-second
connect timeout and is skipped on failure.

## 4. Relay specification (HomeLabber, `src/lib/server/relay/`)

Read `research/homelabber-server.md` first. Work in a worktree from `origin/main` of `/data/home/Homelabber/app`.
The folder is self-contained: it receives the Apple sender, config, clock, logger and a `report()` callback by injection and imports
nothing from audit/alerts/approvals, so it can be lifted out later. One host adapter file wires it into HomeLabber.

### 4.1 Pieces

| File | Job |
|---|---|
| `types.ts` | DTOs, mirrored in `docs/GATEWAY-API.md` of the Pulser repo |
| `store.ts` | tables (4.2) and the one fan-out transaction |
| `subscriber.ts` | NDJSON stream(s) to ntfy for the union of all phones' topics (at most 150 per connection, split above that); a single connection does replay then live, so nothing falls between a poll and a stream; idle watchdog 120 s (ntfy keepalive is 45 s); reconnect with jittered backoff 1 s → 60 s; re-join with `since=<cursor time − 60 s>` and de-duplicate by event id (never `since=<id>`: an expired id replays the whole cache) |
| `planner.ts` | pure function: (event, phone rules and permissions, now) → `hold` or `push` with level, sound and expiry. Mirrored in `InboxCore`; both are tested against one vector file |
| `seal.ts` | the sealed format (4.4) and the size budget |
| `sender.ts` | sends queued journal rows through the injected Apple sender; at most 8 in flight; before each send it drops rows that are expired or superseded |
| `api.ts` | handlers (4.5) |
| `index.ts` | `startNotificationRelay()`, status, enable/disable; started from `hooks.server.ts` beside the other watchers |

Changes outside the folder, each with regression tests for the existing approval pushes:
- `apns.ts`: a `pushType` option (today hard-coded `alert`); a keepalive (HTTP/2 ping every 60 s while the relay is on) because the
  shared sender closes idle connections after 5 minutes and a cold connection adds a TLS handshake to the next alert; return
  Apple's `timestamp` on a 410. Its 50-minute provider token is already inside Apple's 20–60 minute rule.
- a gated connection `ntfy-relay` (the ntfy origin + a read-only token); a `hlnr_` device token modelled on the Marquee token (own
  table, own route allow-list in `hooks.server.ts`, never usable for MCP); `relay.*` actions in the alert table as `silent`.
- **The relay never writes an audit row for message traffic** (audit → alert → ntfy → relay would loop).
- **Health alerts use HomeLabber's own Apple push** (`notifyPhones`), never an ntfy topic the relay itself forwards.

### 4.2 Storage

| Table | Holds |
|---|---|
| `relay_pairing` | hash of a pairing code, expiry (10 min), used-at, optional allowed-topic patterns |
| `relay_device` | device id, token hash, name, bundle id, app version, Apple token + environment + **token generation** (a counter that rises whenever the Apple token changes), registration revision, state (`active` / `disabled` / `removed`), permissions, rules, wrapped sealing key + key id (and the previous key until its pushes expire), `next_seq`, `acked_seq`, timestamps, last error |
| `relay_cursor` | per topic: last event time and id |
| `relay_event` | per event: event id, topic, logical id, kind (`message` / `delete` / `clear`), ntfy time, expiry, received-at in ms, the event body wrapped with HomeLabber's master key. Kept 7 days |
| `relay_delivery` | per phone and sequence number: event id, notification id, decision (`push` / `hold`), level, state (`queued` / `sending` / `sent` / `failed` / `expired` / `superseded`), attempts, next attempt, token generation, absolute expiry, Apple's id, sent-at in ms, error. This is both the journal and the outbox. Kept 7 days |
| `relay_log` | the last 500 lines for the settings page (no message text) |

Config file `notification-relay.json`: enabled, late-after (15 min), skip-after (12 h), journal days (7).
Sealing keys and event bodies at rest are wrapped with HomeLabber's existing master key (`crypto.ts`); nothing is stored in clear.

### 4.3 Rules

- **One transaction per event** (crash-safe fan-out): insert `relay_event` (if it already exists, stop: duplicate) → for every
  active phone that follows the topic: plan, take `next_seq`, insert its `relay_delivery` row, mark that phone's older queued rows
  for the same notification id `superseded` → move the cursor → commit. On start-up, rows left in `sending` go back to `queued`.
  A resend reuses the same notification id, so Apple replaces the banner instead of adding one. Exactly-once banners cannot be
  promised by anyone; replace-on-resend is the guarantee.
- **Identifiers.** Event id = ntfy `id`. Logical id = ntfy `sequence_id` if present, else `id`, scoped to (origin, topic).
  **Notification id** = first 32 hex of SHA-256(device id + origin + topic + logical id): used as `apns-collapse-id` and as the
  on-device notification identifier. It is opaque (Apple learns nothing) and two topics that both use `sequence_id=backup` cannot collide.
  Thread id = first 16 hex of SHA-256(origin + topic).
- **Rule table (one model, versioned, used by the relay, the extension and the app):** for each priority 1–5 a phone-wide default
  and optional per-channel override of `none` (do not push), `passive`, `active`, `timeSensitive` or `critical`, plus a sound name
  or none; per channel `muteUntil`. Defaults: 5 → timeSensitive + urgent sound; 4 → timeSensitive + default sound; 3 → active +
  default sound; 2 and 1 → passive, no sound. The planner clamps to what the phone reports as allowed (`timeSensitive` → `active`
  if the user turned it off; `critical` only when the phone reports the entitlement **and** the user's permission).
- **Apple headers:** `apns-push-type: alert`, `apns-priority: 10`, `apns-topic` = the phone's bundle id (must be in the relay's
  allowed list), `apns-collapse-id` = notification id, `apns-expiration` = the row's absolute expiry =
  min(ntfy `expires`, relay received time + 24 h).
- **Late and stale:** an event older than 15 min when it is planned is pushed as `passive`, no sound, flagged `late`; older than
  12 h is `hold`. The extension may only *lower* the relay's level, never raise it.
- **Updates, clears, deletes:** an update is a new event with the same logical id (its push replaces the banner; the app keeps the
  newest revision by event time and ignores older ones, also after a delete). `clear` means read and dismiss; `delete` means remove.
  For both the relay sends one background push (`apns-push-type: background`, `apns-priority: 5`, `content-available: 1`,
  the sealed event) and journals it; the app handles it in `didReceiveRemoteNotification` (background mode `remote-notification`)
  and again on its next sync, because Apple may drop background pushes.
- **Token hygiene:** a 410 or `BadDeviceToken` (in both environments) disables the phone only if the failed row's token generation
  is the current one. Registering an Apple token that another row holds removes the older row. A phone that reports notifications
  switched off is set `disabled` (its events are still journalled as `hold`).

### 4.4 Sealed push, version 1 (contract with `InboxCore`)

```
{ "aps": { "alert": { "body": "New notification" }, "mutable-content": 1,
           "interruption-level": "time-sensitive", "relevance-score": 1,
           "thread-id": "<16 hex>", "sound": "default" },        // sound omitted for passive
  "v": 1, "s": 1042, "k": "<key id>", "n": "<nonce>", "c": "<ciphertext+tag>" }
```
- Cipher: AES-256-GCM. Key: 32 random bytes made on the phone, sent once at registration over TLS. Nonce: 12 fresh random
  bytes per encryption. `n` and `c` are base64url without padding; `c` = ciphertext followed by the 16-byte tag.
- Authenticated data (not encrypted): the UTF-8 string `1|<device id>|<s>|<k>`. A push replayed to another phone or sequence fails to open.
- Plaintext: compact UTF-8 JSON `{e,t,l,ts,ti,m,p,tg,cl,ic,ct,ac,at,x,lv,la,tr}` = event id, topic, logical id, time, title,
  message, priority, tags, click, icon, content type, actions, attachment, expiry, effective level, late flag, truncated flag.
  The exact field table lives in `docs/GATEWAY-API.md`.
- Size: build the **final serialized request body** and measure it. If it exceeds 4,000 bytes (Apple's limit is 4,096), shorten
  the message text, set `tr`, and repeat. When `tr` is set the phone fetches the full text from ntfy by event id as soon as it
  is at home (section 3); until then the card ends with "more at home".
- **Tail (optional field `tl`, sent from WP5.3; a phone that does not know it ignores it):** up to 5 earlier pushes to this
  phone from the last 24 h, newest first, each `[sequence, event id, topic, priority, title cut to 60 characters]`. It lets the
  phone notice and show alerts Apple dropped, with no network. The size loop drops the tail before it shortens the message.
- `mutable-content: 1` and a non-empty alert are mandatory: without them iOS does not run the extension.
- Key rotation: a new key gets a new key id; the relay keeps the previous key until every push sealed with it has expired.
- If the extension cannot open a push (no key before the first unlock after a reboot, or a bug), the phone shows "New notification"
  at the right level; the app repairs the entry on its next sync.

### 4.5 API (`/api/relay/v1`; full shapes in `docs/GATEWAY-API.md`, written in WP1.1)

| Call | Auth | Purpose and limits |
|---|---|---|
| `POST /pair` | pairing code | Single use, 10 min life, 5 tries per minute per address. Body: code, device id, device name. Reply: a `hlnr_` token bound to that device id |
| `PUT /devices/{id}` | device token | Whole registration, idempotent, at most 64 KB and 150 topics: registration **revision** (a rising number; an older one is ignored), app version, bundle id, Apple token + environment, permissions, sealing key + key id, ntfy origin, rule table. The ntfy origin must equal the `ntfy-relay` connection's origin; the bundle id must be in the allowed list. Each topic is checked with ntfy (`GET /<topic>/auth`, relay token) and against the pairing's allowed patterns. Reply: accepted and rejected topics, high-water sequence, server time |
| `GET /devices/{id}/journal?after=<seq>&limit=200` | device token | Sealed entries after a sequence number, pushed or held, plus the high-water mark |
| `POST /devices/{id}/receipts` | device token | Last contiguous sequence held, and up to 500 items (sequence, event id, processed-at ms, how it arrived) |
| `POST /devices/{id}/test` | device token | A test push at a chosen level; 6 per minute |
| `DELETE /devices/{id}` | device token | Forget the phone; its queued rows are cancelled |
| `GET /devices/{id}/status` | device token | Secret-free status |

Every device route checks that the token belongs to that device id. Session-only routes for the web page (no token reaches
them): status, on/off, make a pairing code, remove a phone, allowed bundle ids. An MCP read tool `relay_status` returns the
secret-free status. Changing `ntfy-relay` is approval-gated like `ntfy`; the on/off switch is audited at `silent`.

### 4.6 Where it shows in HomeLabber ("one clean spot")

- **Web:** Settings › Monitoring › **Notification relay** (after "Audit alerts"), one page in the Exposure-watch pattern:
  1. one status sentence with a dot ("On. Following 9 channels for 1 phone. Last alert 2 min ago, sent in 0.2 s."),
  2. the on/off switch,
  3. Phones (name, app version, last seen, anything waiting, "Send test", "Remove") and "Add a phone" (a pairing code, shown once),
  4. Recent activity (last 20: sent, held back and why, failed and why),
  5. a closed "Details" for the numbers. A badge on the Settings menu only when something is wrong.
- **Connections:** card `ntfy-relay`. The Apple key is the existing `apns` connection.
- Nothing is added to the Approvals checklist. A row in the HomeLabber iPhone and Android apps is phase 6.

## 5. App specification

### 5.1 Layout of the repo

```
Config/Brand.xcconfig        display name and the fixed identifiers (D2)
project.yml                  XcodeGen; targets App, NotificationService, UITests
App/                         AppMain, RootView, Brand, Theme, DesignSystem, Navigation, Inbox, Channels, Message,
                             Search, Settings, Onboarding, Push, Sync, Diagnostics, Testing (#if DEBUG)
NotificationService/         the extension (thin: calls Shared)
Shared/                      compiled into both: SharedFiles (App Group protocol), NotificationComposer, CategoryRegistry
Packages/InboxCore/          Foundation only, tested on Linux: ntfy wire types, parsing, sealed format, rule table and planner,
                             revisions, bundling, gateway DTOs, theme and colour maths, formatting
Packages/InboxStore/         GRDB database: schema, migrations, queries, full-text search, observation
Resources/                   themes.json, Fonts (Manrope), Assets.xcassets, Sounds, Licences
UITests/                     XCUITest + UITests/FakeServer fixtures (fake ntfy and fake relay through a URLProtocol)
tools/                       check_themes.py, build_themes.py, check_brand.py, make_app_icon.py, ui-shards.py, mock/
docs/                        PLAN, ARCHITECTURE, DESIGN, GATEWAY-API, DEVICE-TEST, HANDOFF, research/, design/
```

Rule carried from Marquee: decisions are pure functions in `InboxCore` with a Linux test; views and the extension only perform effects.

### 5.2 Identifiers (Apple team `76F5N56S53`)

App `net.nateshome.pulser`; extension `net.nateshome.pulser.NotificationService`; App Group `group.net.nateshome.pulser`;
keychain access group `$(AppIdentifierPrefix)net.nateshome.pulser.shared` **on both targets**; URL scheme `pulser`.
Capabilities: Push Notifications, Time Sensitive Notifications, Communication Notifications, App Groups (app); App Groups
(extension). All are set up once in WP0.3 so the profiles are made once. Critical Alerts is a separate request to Apple and is
never assumed. Background mode: `remote-notification`. Info.plist `NSUserActivityTypes` lists `INSendMessageIntent` (5.7).

### 5.3 Data and the App Group protocol

- **Database (app only), tables:** `server`, `gateway`, `channel`, `message` (+ FTS5 `message_fts`), `action_state`, `outbox`, `kv`.
  `channel` holds what nphil customises: name, icon (`symbol:<name>`, `emoji:<char>` or `image:<file>`), hue (one of 12 named hues), pinned,
  order, rule overrides, mute-until, sound, show-icon-on-alerts, action policy, and a per-topic sync cursor.
  `message` is keyed by (origin, topic, logical id) and keeps the newest revision: event id, event time, read time, deleted flag,
  how it arrived, its relay sequence number. An older revision never overwrites a newer one, and never revives a deleted message.
- **Keychain (shared group, `AfterFirstUnlockThisDeviceOnly`):** device id (survives a reinstall), sealing key, relay token,
  ntfy token. Never in the database, UserDefaults, logs or files.
- **App Group files** (protection `completeUntilFirstUserAuthentication`):

  | Path | Writer | Rule |
  |---|---|---|
  | `Events/<event id>.json` | extension | new file only, never rewritten; the app deletes it *after* its database transaction commits |
  | `Receipts/<uuid>.json` | extension | new file only; the app deletes it after the relay accepted the receipt |
  | `Categories/<category id>.json` | extension or app | new file only (a button-set definition) |
  | `Snapshot/channels.json`, `Snapshot/state.json` | **app only** | atomic replace: names, icons, rules, badge base, known logical ids of unread items, last contiguous sequence |
  | `Avatars/<channel id>.png` | app only | the picture shown on that channel's alerts (5.7); atomic replace |
  | `Attachments/<event id>` | extension | new file only: a file the extension already downloaded for an alert preview; the app moves it into its own store (5.8) |

- **Badge:** the true number is the count of distinct unread messages in the database (a setting chooses important-only or all).
  The extension's estimate is the snapshot's number plus new event files whose logical id is not already unread; the app corrects
  it whenever it runs.
- **Retention:** messages older than 30 days are deleted (setting: 7 / 30 / 90 days / keep).

### 5.4 Sync

On launch and every return to the foreground, in this order:
1. Import `Events/`.
2. Probe the relay (2 s). **Away:** stop here, show the away line (section 3), and try again when the network changes.
3. Send queued registration and receipts, then read the journal after the last contiguous sequence number until the high-water
   mark. This recovers everything, including held-back and never-cached messages.
4. Open **one** stream to ntfy for all channels with `since=<oldest per-topic cursor − 60 s>` (replay, then live on the same
   connection); de-duplicate by event id; apply revisions. A newly added channel starts from `since=all` for that topic.
   If ntfy reports truncated replay (`X-Messages-Truncated`) or a cursor is older than the recovery window, mark that channel
   "history may be incomplete before <time>".
5. Close the stream in the background. A background refresh task may run steps 1–4 opportunistically; it is never relied on.

Parsing and database writes happen off the main thread; screens observe the database and receive ready-made row models.
Registration is versioned (a rising revision); the app shows when a rule change is still waiting to reach the relay.

### 5.5 The notification extension

1. Decode the push and open the seal with the key for `k` from the shared keychain. If that fails, return the content unchanged.
2. Look up the channel in `Snapshot/channels.json`: friendly name, icon, rules.
3. Compose: sender = the channel (name and picture, 5.7), subtitle = message title, body = message; emoji tags as ntfy does;
   level and sound from the push, lowered (never raised) by a local mute or rule; notification identifier = the notification id.
4. Write `Events/<event id>.json` and `Receipts/<uuid>.json`.
5. Action buttons: find or register the category for this set (5.6) before handing the content back.
6. File on the alert (5.8): when at home and the file is a picture, GIF, audio or video inside Apple's preview limits, download
   it (2 s to connect, 20 s in all), attach it and save it as `Attachments/<event id>`. Otherwise the body's last line names the
   file ("Attached: report.pdf, 2.4 MB"). Never fail the alert because of a file.
7. Badge estimate (5.3).
8. Gap fill (WP5.3): from the push's own tail anywhere, and from ntfy when at home.
9. Always finish inside the time limit; on expiry deliver what is ready. All file work inside `ProcessInfo.performExpiringActivity`.

### 5.6 Action buttons (ntfy `view`, `http`, `copy`; `broadcast` is Android-only and hidden)

- **Categories.** A permanent category `actions.open` with one "Actions…" button (opens the message's actions in the app) is
  registered at every launch: it is the fallback. A category per set of buttons has id `a.<12 hex>` (SHA-256 over each button's
  kind, label and flags) and button identifiers `<category id>.0`, `.1`, `.2` (Apple requires them unique across categories).
  The registry is the union of `Categories/*.json`; the app re-registers all of it at launch. The extension merges a new set into
  the current set (never replaces it), reads it back (up to 3 s), and falls back to `actions.open` if that fails. A category is
  only dropped when no delivered notification uses it and it is not among the 64 most recent.
  `[VERIFY]` in the first device build that registration from the extension is reliable.
- **Safety** (whoever can publish to a topic chooses the method, address, headers and body):
  `view` and `copy` open the app. `http` runs in the background from the notification **only** when the channel has "Run actions
  from alerts" on (off by default), the phone is unlocked (`.authenticationRequired`), and the destination origin is one nphil
  approved for that channel. Otherwise the button opens the app on a confirmation showing method and address; approving can
  remember that origin. A tap is bound to the message revision it was shown with. After a timeout (15 s) nothing is retried
  automatically: the result is "unknown, check and try again". The ntfy token is added only for the channel's own origin (D14).
- **Results are visible:** the button shows working → done or failed on the card and in the message sheet, and a quiet local
  notification reports the outcome ("Restart Plex: done" / "Restart Plex failed: 403"). Non-2xx is a failure. `clear=true`
  dismisses and marks read only on success.

### 5.7 Channel icons on alerts (first usable version)

nphil wants each channel's alerts to look like they come from their own app. iOS always draws the installing app's icon on a
notification; the one supported way to show another picture is a **communication-style notification**: the picture is shown
large and the app's own icon becomes a small badge on its corner (`research/apple-push.md` Q4). That badge cannot be removed.
Every alert uses this style.

- **Avatar file.** The app renders `Avatars/<channel id>.png` (256 px, square, opaque, full bleed) whenever a channel's icon or
  colour changes, and for every channel at first run. Symbol or emoji: a solid tile in the channel's hue at a fixed lightness
  (chosen so a white glyph meets 3:1) with the glyph in white, centred inside the middle 62 %, like an app icon. It does not
  change with the theme. Picture: the picture scaled to fill. **Seen on the phone 2026-12-11: iOS crops it to a circle** and puts
  the app's icon as a small rounded badge on its lower right; keep everything important inside the middle 62 %.
- **Custom picture.** Customise offers symbol, emoji or **Picture** (from Photos or Files, or pasted). It is stored at 512 px in
  the app's own container and rendered to the avatar file.
- **Extension.** Build an `INPerson` (handle = channel id, display name = channel name, image = the avatar file's data), an
  incoming `INSendMessageIntent` whose conversation id is the thread id, donate the interaction, then
  `content.updating(from: intent)`. If the avatar is missing or the update throws, deliver the plain notification
  (title = channel name). Never download a picture in the extension for this: it only reads the file.
- **Text layout (seen on the phone 2026-12-11, probe build 104).** The sender name (channel name) replaces the alert title; the
  pushed title ("Test") was not shown, only the body. So the extension composes: sender = channel name; if the message has a
  title, the body is set to the message title, a line break, then the message (try `subtitle` once in WP1.3 and keep it only if
  it shows). iOS 27 grouped the alert under "Priority Notifications" with a "TIME SENSITIVE" label: expected, record per alert.
- **Switches.** "Channel icons on alerts" in Settings › Notifications (on) and "Show this icon on alerts" per channel (on).
  Off means the plain style with the app's own icon.
- **To check on the phone (WP1.4):** the picture shows on the lock screen, as a banner and in Notification Center; alerts still
  stack per channel; time-sensitive alerts still break through Focus; channels may appear as "people" in a Focus's allowed list,
  which is acceptable (it lets a Focus allow one channel) but must be recorded.
- **Several apps in one channel** (for example the media channel) share that channel's picture until WP4.5, or until the
  channel is split into one topic per app on the server.

### 5.8 File attachments (first usable version; every file type)

ntfy attaches a file to a message in two ways: uploaded to the ntfy server (`…/file/<id>`, needs the token, deleted by the
server after its expiry time), or a link to a file elsewhere (`attach`). Either can be any type. The push carries only the
file's name, type, size, expiry and address (4.4, field `at`): a file never travels through Apple.

- **No size limit in the app.** The only limits are the server's (nphil's settings, last bullet), Apple's for the *preview on
  an alert*, and free space on the phone.
- **On a card and in the message sheet (WP3.4):** a picture, GIF or video shows as a thumbnail (16:10, radius 14, name and size
  on a small solid pill); anything else as a chip (type glyph, name, size, state glyph). Tap opens it in Quick Look (pictures,
  video, audio, PDF, text and logs, office documents and whatever else iOS can show). A type iOS cannot show opens the share
  sheet instead. Menu: Save to Files, Save to Photos (pictures and video), Share, Copy (pictures and text), Remove download.
- **Download.** At home the app downloads every new attachment by itself during sync, whatever its size, on a background
  `URLSession` (it resumes and finishes even if the app is closed), so files are on the phone before nphil leaves. A setting can
  narrow this (Always / Under 25 MB / Only when I tap). Away from home, files on the ntfy server wait and say "available at
  home". Files elsewhere download on tap, without credentials (D14); "Load files from other sites automatically" is off by
  default, because a publisher-chosen address can reveal when and where a message was opened.
- **States:** not downloaded (size shown), downloading (progress, cancel), ready, waiting for home, expired on the server
  (with the time), failed (reason, Retry). Never a spinner without an end.
- **On the alert (WP4.2):** step 6 of 5.5. Apple's limits for alert previews are about 10 MB for a picture, 5 MB for audio and
  50 MB for video `[VERIFY]` the current numbers; they do not limit opening the file in the app.
- **Storage.** `Attachments/<event id>/<safe name>` in the app's own container, protection
  `completeUntilFirstUserAuthentication`, excluded from device backup. A file is deleted with its message (retention) or by
  "Clear downloaded files" in Settings › Data, which shows the space used. No separate cap.
- **Safety.** D14 for credentials. File names are sanitised (no path parts). The type is taken from the file's content as well
  as the declared type. Nothing is opened automatically or run; Quick Look and the share sheet are the only ways out.
- **Sending a file from the phone** comes with compose (6.3).
- **Server settings (nphil's OK; done with the other ntfy commands in WP1.2).** Measured 2026-12-10: files are deleted
  **3 hours** after upload (`NTFY_ATTACHMENT_EXPIRY_DURATION=3h`), at most 15 MB per file and 5 GB in total. Of 8 files sent in
  the last 7 days (all on `marquee-logs`, text and JPEG, up to 5.1 MB) 6 were already gone. With ntfy internal-only, a file sent
  while the phone is away would vanish before the phone gets home. **nphil (2026-12-10): the size limits stay as they are for
  now (15 MB per file, 5 GB in total).** Still to ask him in WP1.2, as one yes/no: keep files as long as messages (168h) instead
  of 3 hours. If the limits are ever raised, raise ntfy's per-sender storage and daily transfer limits to match `[VERIFY]` their
  names and defaults in the ntfy docs first (`visitor-attachment-total-size-limit`, `visitor-attachment-daily-bandwidth-limit`).

## 6. Design specification

Mocks approved by nphil are the target: `docs/design/mocks/` (dark and light boards, a four-theme strip, icon options).
`tools/mock/gen.py` regenerates them. The device must match the mock (Lucent owner rule 9): compare CI screenshots side by side.
`docs/DESIGN.md` (WP3.8) records the built system in the Marquee `DESIGN.md` shape. One deliberate difference from the mock:
the light-theme cards carry **no shadow** (rule D8); their rim and a slightly more opaque fill carry the edge.

### 6.1 Character

A calm inbox that glows where it matters. Operate-mode UI: familiar iOS structure, precise spacing, almost no decoration.
The personality is the theme, the backdrop and the lit cards. Accent colour covers under about 10 % of any screen.

### 6.2 Structure (stock iOS, per the HIG)

Tab bar: **Inbox**, **Channels**, **Settings**, plus the system search tab. Each tab has its own navigation stack; large titles on
tab roots, inline titles deeper. Sheets for self-contained tasks (customise a channel, alert rules, message detail, add channel).
Swipe actions, context menus, pull to refresh and the edge-swipe back gesture are the system's own.

### 6.3 Screens

| Screen | What it shows | Notes |
|---|---|---|
| **Inbox** | Summary line ("4 unread · 2 need attention"), one segmented filter (All / Unread / Important), messages grouped by day. A message with a file shows it on the card (5.8) | A run of messages from one channel collapses into one card with "5 more from Media" (tap to expand). Swipe: read/unread, delete. Long-press: copy, share, mute channel, open channel |
| **Channels** | Pinned channels as large tiles (name, last message, unread count), the rest as rows in one group (icon, name, last message, time, unread count or mute glyph) | "+" adds a channel; edit mode reorders and pins; swipe a row to mute |
| **One channel** | Large icon, friendly name, the real topic and server in small monospaced text, two status chips (what alerts, whether it breaks through Focus), then its messages | The backdrop takes the channel's colour. Bell menu: mute for 1 hour / until tomorrow / until I turn it back on. "…" menu: Customise, Alert rules, Mark all read, Send a test, Clear history, Remove |
| **Customise** (sheet) | Live preview card, name, icon (curated SF Symbols by category, any emoji, or a picture), 12 colours, "Show this icon on alerts" | Changes apply instantly and everywhere, including to new alerts |
| **Alert rules** (sheet) | "Alert me for": Everything / High and urgent / Urgent only / Nothing. "Quiet messages": show silently / keep in the app only. Sound. "Break through Focus for urgent". "Run actions from alerts" | Presets over the one rule table (4.3). One line of plain explanation under each; a "waiting to reach the relay" note when unsynced |
| **Message** (sheet) | Full text (Markdown), time, priority, tags, its file (thumbnail or chip; opens in Quick Look; Save, Share), link, action buttons, "Copy", "Share" | Medium and large detents |
| **Search** | Messages by text, channel, priority, date | Local full-text index |
| **Settings** | Hub of one-line rows with a status chip, each opening one focused page: Servers, Delivery (relay reachable, last alert, anything waiting, test), Notifications (defaults, badge), Appearance, Data (retention, when files download, downloaded files and the space they use), Diagnostics, About and licences | HomeLabber/Marquee pattern: never one endless scroll |
| **Appearance** | Match system / Light / Dark; a dark-theme grid and a light-theme grid (3 columns, drawn from each theme's own colours, selected = ring + check); "Channel glow on cards"; app icon | Theme change is instant and atomic |
| **First run** | 1 Connect (server address + token, relay address + pairing code). 2 Allow notifications (what each level does, and the two iOS switches that matter). 3 Pick channels. 4 Send a test | Short, one screen per step |
| **Lock screen** | The channel's picture (with the app's small badge on its corner), channel name, message title, body, action buttons | 5.7 |

States to design for every list: first run (teaches the next action), empty, loading (static skeleton, no shimmer),
offline (last good content + "as of 5 min ago" + Retry), error that stays on screen, permission denied, history incomplete.

### 6.4 Materials and colour (the recipe behind the mocks)

- **Backdrop** (one static image per theme and size, cached; never recomputed while scrolling): base = the theme's `deep` mixed
  15 % toward its accent (dark) or `canvas` mixed 5 % toward accent (light); three soft elliptical glows from `backdrop.glows`
  (accent top-left, live top-right, info bottom) at `alpha × strength` (dark × 1.9, light × 1.25); a bottom-up veil in dark,
  a soft centre lift in light. **`tools/check_themes.py` must model exactly this recipe**; if a theme fails, lower that theme's
  `strength`, never the gate.
- **Card:** fill = `glass` role; 1 pt rim as a gradient, lit at the top-left (accent mixed 35 % toward white at 50 % opacity in
  dark; white in light), fading to `edge`; radius 24 continuous. No blur, no shadow, no card inside a card.
  Rows inside a group card are transparent with a hairline that starts after the icon.
- **Unread = lit:** a radial wash of the channel's colour from the leading top corner (dark 36 %, light 24 %, scaled by the
  theme's `strength` and covered by the contrast gate) plus an accent dot on the icon tile. **Read = quiet:** no wash, title in
  `ink2` at medium weight. State never relies on colour alone (dot, weight, VoiceOver "unread").
- **Icon tile:** rounded square (40 pt, radius 12; 64 pt in the channel header), fill = channel colour at 19 % (dark) / 16 % (light),
  glyph in the channel colour. Channel colour = one of 12 named hues resolved per theme in OKLCH (fixed hue; lightness and chroma
  chosen for the theme's mode so the glyph meets 3:1 on its tile).
- **Priority:** a small pill with glyph and word: "Urgent" (danger tone), "High" (warning tone); low is a small down-arrow in `ink3`;
  default shows nothing. Never a full-colour card.
- **System chrome:** tab bar, toolbar buttons and sheets are stock Liquid Glass; only tint (= accent) and title font are themed.
  Chips inside content are solid, never glass. Check both ends of the iOS 27 glass slider (clear and tinted) in WP3.8.
- **Accessibility:** Reduce Transparency and Increase Contrast swap translucent fills for opaque composites, raise rims to 3:1
  and switch the channel wash off (port `Theme.adjusted` from Marquee). Dynamic Type everywhere; layouts reflow at accessibility
  sizes; targets 48 pt; VoiceOver labels read like "Uptime, urgent, Plex is down, now, unread, 2 actions".

### 6.5 Type, spacing, motion (ported from Marquee Mobile `App/DesignSystem/`)

- Manrope for the large title and titles (SemiBold 34, SemiBold 24/28, tight tracking); SF for everything else through system text
  styles. Tabular numerals for counts and times. No hard-coded sizes or colours in views: tokens and theme roles only.
- Space 4/8/12/16/20/24/32/40; screen inset 16; radii sheet 28, card 24, tile 20, row 18, control 14, pill.
- Motion: press scale 0.97 in 90 ms; overlays in 220 ms / out 180 ms; one critically damped spring (260 ms) for everything that
  moves with a finger; a new message slides in from the top of the list; nothing loops at rest. Reduce Motion: 120 ms fades only.
- Haptics: selection tick on filter and theme changes, success only after the server confirms an action, error on failure;
  one shared, pre-warmed set of generators behind a user switch.
- Copy: sentence case, few words, no instructions that restate the obvious; status is always glyph + word.

### 6.6 Themes

`Resources/themes.json` holds 40 themes (20 dark, 20 light), Rosé Pine default with Rosé Pine Dawn as its light partner.
The file in the repo is the popular-palette set (Catppuccin, Tokyo Night, Nord, Gruvbox, Everforest, Kanagawa, One, Ayu, GitHub,
Dracula, Solarized and others, plus three originals) and passes the gate. **nphil chose this set (2026-12-10).** Before
shipping, re-check each palette's licence online (`research/themes.md` C1 lists them from memory) and show them on the Licences page.
Add to the gate what Marquee's script already has and the draft lacks: the distinctness rule (no two themes that look alike) and
the channel-wash check (text over the strongest wash still passes 4.5:1).

### 6.7 App icon

**nphil chose Beacon** (`Design/AppIcon/icon-beacon.svg`: a ring with one unread dot). The other two concepts stay in the folder for reference.
`tools/make_app_icon.py` renders the chosen one to the asset catalog: default, dark and tinted (grey-scale) 1024 px PNGs,
full bleed with no rounded corners, rasterised with headless Chromium on the server (as the mocks are).

## 7. Performance and reliability rules (binding)

Performance (from `research/homelabber-ios.md` section 4 and `research/marquee-ios.md` section 5):

1. `CADisableMinimumFrameDurationOnPhone = true`. Smoothness is claimed only from frame statistics measured on the phone.
2. Rows are plain-value, `Equatable` views fed ready-made models (formatted strings, parsed Markdown, colours) built off the main thread.
3. Never read fast-changing state in a screen or list `body`; only in the leaf that shows it.
4. No blur, no live material, no shadow and no looping animation inside scrolling content. The backdrop is one cached image.
5. Images: decode at the drawn pixel size off the main thread, memory + disk cache, in-flight de-duplication, synchronous memory hit.
6. Lists page from the database (200 rows, then older on demand); inserting a message never reloads the list.
7. At most one `TimelineView` on a screen, throttled to 30 fps or less; relative times ("12 min") tick once a minute from one source.
8. Port Marquee's `ScrollMonitor`; the Diagnostics page shows the last scroll's numbers and can post them to a topic nphil chooses
   (never by default, and never to a topic the app itself displays).

Reliability:

1. Inside the recovery window nothing is lost once the app runs at home (LAN or Tailscale): the journal or ntfy fills every
   gap, de-duplicated by event id and ordered by revision. Away from home, alerts arrive in full and the tail in each push
   (4.4) recovers dropped ones.
2. The relay commits an event, all phones' rows and the cursor in one transaction, then sends.
3. One warm HTTP/2 connection to Apple, kept alive by pings; reconnect on GOAWAY; Apple's "do not retry" errors are never retried.
4. The phone re-reports its registration at every launch when anything changed or after 12 h, with a rising revision.
5. Every failure is visible in one of two places: the relay page in HomeLabber or Settings › Delivery in the app. No silent stops.
6. Nothing secret is logged on either side: no tokens, no keys, no message text.

## 8. Build, CI, signing, install

- **No Mac.** Follow `research/marquee-ios.md` sections 1 and 2: XcodeGen in CI, pinned Xcode, compile errors surfaced as
  annotations, version from the newest tag, `[skip ci]` / `[skip ui]`, batch fixes into one push, never push while a `main` run is in progress.
- **Forge (`.gitea/workflows/checks.yml`, Linux):** theme gate, brand gate, `swift test` for `InboxCore` in a Swift container
  `[VERIFY]` the forge runners can pull one.
- **GitHub copy (`.github/workflows/ios.yml`, `runs-on: xcode-27` `[VERIFY]` the label works for the new repo):**
  `core` (gates + `swift test` for both packages) → `app` (unsigned Release build as the compile check; the IPA must contain
  `PlugIns/NotificationService.appex`) → `ui` (XCUITest against the fake server; every screen in Rosé Pine and Dawn, a 40-theme
  gallery, then an accessibility pass with Increase Contrast and large text).
- **TestFlight build (`testflight.yml`, manual, one named commit):** a temporary keychain with the certificate (`.p12`); an App
  Store Connect API key (`.p8`, key id, issuer id) so `xcodebuild -allowProvisioningUpdates` creates and renews the App Store
  profiles itself; build number = run number (must rise on every upload); archive; export with method `app-store-connect` and
  upload. Verify the exported IPA first and fail otherwise: both signatures valid; entitlements on the app (`aps-environment`
  production, time-sensitive, communication notifications, App Group, keychain group) and on the extension (App Group, keychain
  group). `ITSAppUsesNonExemptEncryption` is answered in Info.plist so uploads are not held for the export question
  `[VERIFY]` which answer applies to sealed pushes that use AES-GCM for the app's own data.
- **His go-ahead (settled 2026-12-11).** GitHub refused a required reviewer on `nphil/pulser` ("the billing plan does not
  support" it), so the rule is procedural: the agent asks, nphil says go, then the agent starts `testflight.yml` by hand. The
  signing secrets are repository secrets. The private signing key was made on the server (`~/.local/share/pulser-signing/`,
  mode 0700, never printed or committed) with its request; Apple's certificate matches it and is valid until 2027-12-11. The
  server copy is deleted once nphil's Vaultwarden backup is confirmed.
- **Local loop for agents:** a Swift 6.2+ toolchain under `~/toolchains/swift`; run `swift test --package-path Packages/InboxCore`
  before every push that touches it (about 30 s on Marquee).
- **Install and update:** the TestFlight app. nphil and the partner are **internal testers** (users of his App Store Connect team,
  so no beta review) `[VERIFY]` that an Individual account can add the partner as a user with a limited role; if not, she is an
  external tester and the first build of each version waits for Apple's beta review. TestFlight's "Automatic Updates" is turned
  on for the app on both phones.
- **Renewal.** Each TestFlight build expires after 90 days: upload at least every 60 days (a reminder, WP5.6). The certificate
  expires 2027-12-11: nphil makes a new one about 3 weeks before; profiles renew themselves through the API key.

## 9. Work packages

Each package lists Acceptance. "CI green" means the forge checks and the GitHub `core` + `app` jobs.

### Phase 0: foundations and the signing proof

| WP | Work | Acceptance |
|---|---|---|
| 0.1 | Create `nphilip89/pulser` on the forge and the private GitHub build copy (after nphil's OK); skeleton per 5.1 with an empty app, the extension target, both packages, licences (MIT + the ntfy-ios notice), CI workflows, brand gate | CI green; `check_brand.py` passes; changing `BRAND_NAME` on a branch changes the name on the built app's Info.plist and nothing else |
| 0.2 | Swift toolchain on the server; `swift test` runs for `InboxCore` | A trivial test passes on Linux locally and in CI |
| 0.3 | **nphil, one step at a time.** Done 2026-12-11: iPhone registered (`00008150-001A0CDE3AD8401C`), App Group, both App IDs with capabilities and the group, Apple Distribution certificate (matches the server's key). Still to do: an App Store Connect API key (Admin role, `.p8` + key id + issuer id); the app record in App Store Connect for `net.nateshome.pulser`; the partner added as an internal tester; secrets uploaded to GitHub; the Vaultwarden backup of the `.p12`. A signed **probe build** through TestFlight: the app shows its Apple token and writes a challenge into the shared keychain and App Group, plus one test avatar; its extension, on any push, reads all three, shows the alert in the communication style with that avatar (5.7), and writes what it found into `Events/`. nphil sends one test push from Apple's Push Notifications Console with a payload the agent prepares (`mutable-content: 1`, production) `[VERIFY]` the console is available to his account | Installed from TestFlight on both phones, then a second upload arrives as an automatic update with data kept. With the phone **locked**, the test push arrives showing the test picture as its icon; a screenshot records the picture's shape and where the name, title and body appear. The app afterwards shows that the extension read the keychain item and the App Group file. Entitlements verified on the exported IPA |

### Phase 1: prove delivery (highest risk first)

| WP | Work | Acceptance |
|---|---|---|
| 1.1 | Relay core (4.1–4.5): store and the fan-out transaction, subscriber against a fake ntfy (reconnect, catch-up, duplicate ids, expired cursor, 150-topic split), planner vectors, sealing vectors shared with `InboxCore`, sender against the existing fake Apple (410 with an old token generation, wrong environment, 429, 5xx, superseded and expired rows), pairing and device-scoped tokens, journal API | `npm run check` and `npm test` green in the HomeLabber worktree, including the existing approval-push tests; crash-injection test: killing the process at each step of the fan-out loses and duplicates nothing in the journal; `docs/GATEWAY-API.md` written |
| 1.2 | Relay page, `ntfy-relay` connection, MCP `relay_status`, HomeLabber docs (`CLAUDE.md` map, `design-notes/notification-relay.md`, seed docs). **nphil approves** the ntfy changes: a read-only `relay` user on `*` with a token, a phone user with a token, and the attachment settings in 5.8 (keep files 7 days; his per-file and total limits). Release HomeLabber (**nphil's OK**) | Page screenshots with the relay off and on, dark and light; with the real `ntfy-relay` connection the relay follows a test topic and journals a message published with `curl` (no phone needed yet); a file uploaded with `curl` is still downloadable the next day |
| 1.3 | App spine: plain first-run form (server + token, relay + pairing code), registration, the extension (5.5 steps 1–5, 7, 9) including `actions.open`, per-set categories and channel icons (5.7) for symbol and emoji icons, a plain list importing `Events/`, "Send a test" | CI green; UI test covers the form and the list against the fake server; sealing vectors pass in `InboxCore` |
| 1.4 | **Device proof with nphil** (`docs/DEVICE-TEST.md`, numbered checks with pass criteria): arrives while locked; sealed text shows correctly; each channel's own icon shows on the lock screen, as a banner and in Notification Center, and alerts still stack per channel; priority 4–5 break through a Focus with Time Sensitive on; priority 1–2 arrive silently; "New notification" appears before the first unlock after a reboot and repairs itself; relay restart loses nothing; behaviour after force-quit; two alerts with different buttons each show their own buttons, and a button tapped from a cold start reaches the app; publisher-to-phone times | Every check has a recorded result. **Gate G1: nphil confirms urgent alerts break through Focus** (his original goal) **and that alerts carry their channel's icon** |

### Phase 2: data and sync

| WP | Work | Acceptance |
|---|---|---|
| 2.1 | `InboxCore`: port wire types, lenient decoding, emoji tags, the rule table and planner, revisions, bundling (runs of one channel), the 12-hue colour maths, gateway DTOs; port ntfy-ios's test cases | Linux tests green, including every ntfy event type, malformed input, an update after a delete, two topics sharing a `sequence_id` |
| 2.2 | `InboxStore`: schema 5.3, migrations, queries for each screen, FTS, observation, retention | Tests green on the Mac runner; 10,000-message insert and a paged query stay under set budgets |
| 2.3 | Sync engine 5.4 (events import, journal, one replay-then-live stream, per-topic cursors, incomplete-history marking) | Fake-server tests: cold sync, incremental, duplicate, update, delete, clear, offline then back, a publish during reconnect, truncated replay, a channel added later |
| 2.4 | Rules → registration with revisions, queued when the relay is unreachable; relay and extension both enforce; token change, permission switched off, reinstall | Tests on both sides; on the phone a muted channel stays silent, a held-back message is not pushed and still appears in the app |

### Phase 3: design system and screens

| WP | Work | Acceptance |
|---|---|---|
| 3.1 | Theme runtime, tokens, typography, motion, haptics (ported from Marquee), backdrop, card, icon tile, pills, buttons; extend `check_themes.py` (6.4, 6.6) | Gate passes for 40 themes; a component gallery screenshot per default theme |
| 3.2 | Inbox | Screenshots match the mock in Rosé Pine and Dawn at default and large text; states in 6.3 covered |
| 3.3 | Channels, add channel, Customise (symbol, emoji or picture; the avatar file is re-rendered on every change), Alert rules | same, plus a device check that a custom picture appears on the next alert |
| 3.4 | One channel, Message sheet (Markdown), file attachments in the app (5.8: thumbnail and chip, every state, automatic download at home, Quick Look, Save, Share). Add an attachment card and a file chip to the mock board first | same, plus fake-server tests for each state and a device check that a PDF, a text log, a zip and a 200 MB video each open or save |
| 3.5 | Search | same |
| 3.6 | Settings hub and pages, Appearance with the theme grids | same, plus the 40-theme gallery |
| 3.7 | First run, launch screen, app icon (nphil's pick); **QR setup (nphil, 2026-12-11: setting up the partner and others must be seamless)**: on HomeLabber's relay page, "Add a phone" asks for a name and ticks which channels that person gets, then shows a QR code. Scanning it with the iPhone camera opens Pulser (universal link or `pulser://setup`) already filled in: relay address, one-time pairing code, ntfy server, and that person's own ntfy login, which HomeLabber holds encrypted per person and hands over only inside the pairing reply (never in the QR). The person only taps "Allow notifications" and sees a test alert. Needs: relay API (pairing reply carries ntfy origin, login and channel list), relay page, a per-person ntfy login (`<name>-phone`, read access to the chosen channels only; creating it needs nphil's OK on the server), the app's scanner/URL handler. Must be on home Wi-Fi or Tailscale while scanning | same, plus a device check: a second iPhone set up by scan alone in under a minute |
| 3.8 | `docs/DESIGN.md`; add the app to the Lucent adoption ledger (`skill://design-language`) with language version, profile, tier and evidence | **Gate G2: nphil reviews the screenshot set beside the mocks** |

### Phase 4: notification polish

| WP | Work | Acceptance |
|---|---|---|
| 4.1 | Action buttons complete (5.6), including the safety rules | Device checks: right buttons on every alert, approved background `http` with a visible result, unapproved one asks first, `clear`, `copy`, failure and timeout shown |
| 4.2 | Files on alerts (5.5 step 6, 5.8) | Device checks: at home a JPEG shows on the alert and is not downloaded twice; a PDF alert names the file; a file sent while away says "available at home" and downloads by itself on return; an expired file says so; a file on another site downloads on tap without credentials |
| 4.3 | Badge; reading in the app clears the matching alerts; updates replace, clears dismiss, deletes remove (background push + sync) | Device checks, including with the app force-quit |
| 4.4 | Sounds (a small bundled set); a written Critical Alerts request for nphil to submit if he wants it | Sounds selectable per channel; the request text is in `docs/` |
| 4.5 | An icon per app inside a shared channel: a message's own ntfy `icon` (fetched per D14 by the app and cached, never by the extension), or a rule on the channel (title or tag contains … → name and picture) | Device check: two apps publishing to one channel show different names and pictures |

### Phase 5: hardening

| WP | Work | Acceptance |
|---|---|---|
| 5.1 | Relay health: backoff, 429 handling, connection and token health, a self-check that alerts through HomeLabber's own Apple push when sending has failed for 2 min (one alert per change of state) | Fault-injection tests |
| 5.2 | Receipts, contiguous acknowledgement and delivery numbers on the relay page and in Settings › Delivery | Numbers match a hand-timed test |
| 5.3 | Gap fill in the extension. **Anywhere:** the relay starts sending the tail (4.4); when a push's sequence number is beyond the last contiguous one, the extension posts the tail's alerts that the phone does not already hold as local notifications (late ones silent). **At home:** it also fetches from ntfy since the last cursor and runs the planner. Best effort: a lost *newest* push is only recovered by the next push or by opening the app at home | Device check on mobile data with Tailscale off: airplane mode, publish 5, back online: all 5 appear without opening the app. Repeated on home Wi-Fi |
| 5.4 | Performance pass on the phone against section 1; fix what misses | ScrollMonitor numbers recorded in `DEVICE-TEST.md` |
| 5.5 | 7-day soak beside the official app. A publisher script writes a ledger (id, millisecond time) and includes bursts of 50, updates, deletes, a relay restart, an hour offline | Soak report against section 1 |
| 5.6 | Cut-over decision with nphil (remove `NTFY_UPSTREAM_BASE_URL` or keep it; ask who else uses the official app); reminders for the 60-day upload and the certificate's expiry | His choice recorded |

### Phase 6: extras (each optional, in this order)

6.1 Outside watchdog: Uptime Kuma on the VPS plus a stand-alone copy of the relay's sender, so "home is unreachable" reaches the
phone when home is down; the home Kuma watches the VPS one. ·
6.2 A relay row in the HomeLabber iPhone and Android apps (Settings › Monitoring, status chip, short detail screen). ·
6.3 Compose and publish from the app, with a photo or file attached (replaces the retired PushNote). ·
6.4 Moved into WP3.7 (QR setup, nphil 2026-12-11). ·
6.5 Widgets, a Control Center "mute for an hour", Shortcuts, and a Focus filter that tells the relay which channels to hold. ·
6.6 The partner's iPhone as a real user (her own pairing and channels; her install comes free with TestFlight in WP0.3). ·
6.7 Removed: rule changes cannot travel over ntfy now that it is internal-only. Tailscale on the phone is the way to reach home. ·
6.8 Plain-text push mode. · 6.9 Slow backdrop drift (10 fps, off by default). ·
6.10 A built-in library of service logos to pick a channel picture from (check each logo's licence first). ·
6.11 **Public release (idea, not planned work).** Only the app's publisher can push to an App Store app, so self-hosters cannot run this relay with their own Apple key. The route is ntfy's own design: nphil runs one public relay; a user's ntfy server adds one line, `upstream-base-url: https://<public relay>`; the server then sends only a "new message on topic hash X" signal, the relay wakes the phone, and the phone fetches the text from the user's own server (no sealed content, no HomeLabber). Users set up: install, enter server and login (or scan a QR code), add that line. HomeLabber's relay stays nphil's private, richer path. ·
6.12 **Lessons from the ntfy Android app (nphil, 2026-12-11).** Android keeps a socket (WebSocket or JSON stream) open all day in a foreground service; iOS suspends apps, so the relay plus Apple push is our equivalent and the in-app stream (5.4) only runs while open. Worth borrowing, in priority order: (a) **Keep alerting until seen** for urgent channels: the relay re-sends the alert every N minutes (default 5, max 3 times) until the phone reports it opened or was acknowledged; uses the journal and receipts, no new transport. (b) **Share to Pulser** share extension + a "My devices" channel (`nitin-share`), alongside compose (6.3), including "send later" via ntfy's `Delay` header. (c) Per-channel "auto-delete after" and "minimum priority to alert" in Alert rules (exists as lower-only override; surface it as a simple picker). (d) A Connection page in Diagnostics: relay reachable, stream connected, last event per channel, reconnect count, like Android's connection status. Not borrowed: the always-on background connection (impossible on iOS) and UnifiedPush (Android only).

## 10. Testing summary

- **Linux, seconds:** `InboxCore`, theme gate, brand gate, relay unit tests.
- **Mac CI:** `InboxStore`, the compile check, UI tests with screenshots (two default themes × default and accessibility pass; 40-theme gallery).
- **Phone only (`docs/DEVICE-TEST.md`):** everything about real pushes, Focus, the extension, buttons, sounds, badge, frame rate.
  Each check is numbered, has a pass criterion, and says "untested on hardware" until nphil has run it. Never claimed from CI.
- **Shared vectors** (`Packages/InboxCore/Tests/Vectors/`, copied into the HomeLabber worktree by a script that fails on drift):
  sealed pushes (key, nonce, device, sequence → exact bytes), planner cases (event + rules + permissions + time → decision),
  identifier cases (notification id, thread id).

## 11. Risks and open questions

| Risk or question | Handling |
|---|---|
| Registering button categories from the extension may be unreliable | Checked in the first real device build (WP1.4); `actions.open` fallback always present |
| TestFlight builds use Apple's production push host | The phone reports its environment; the relay uses production and retries sandbox once only if Apple says the token is for the other host |
| TestFlight signing and upload from CI have no house precedent | Proven first (WP0.3) with a probe build before anything else is built on it |
| Communication-style alerts (channel icons) may change stacking, Focus lists or text layout, and are unproven on a sideloaded build | Checked in the probe build (WP0.3) and again in WP1.4; a global and a per-channel switch fall back to the plain style |
| Time Sensitive is user-controlled per app and per Focus; the mute switch still silences it | First run explains both switches; Critical Alerts only if Apple grants it |
| GRDB on Linux is not officially supported | `InboxStore` tests run on the Mac runner; only `InboxCore` must build on Linux |
| Mac build minutes on a private GitHub repository | Batch pushes, `[skip ui]`, path filters; report the first week's usage |
| The relay is a new way into HomeLabber | Device-scoped tokens, single-use pairing, pinned ntfy origin and bundle ids, size and rate limits, no token reaches the web routes |
| Away from home without Tailscale the phone reaches neither ntfy nor the relay (ntfy became internal-only on 2026-12-10, nphil's decision) | Alerts still arrive in full because the content rides in the sealed push; everything else queues and the app says so (section 3); the tail recovers dropped alerts (WP5.3); an action aimed at a home address reports "can't reach home" |
| ntfy messages published with caching off, or older than 7 days | Recoverable only from the relay journal, and only inside 7 days; shown as incomplete beyond that |
| Files live on the ntfy server, which is internal-only and deletes them after 3 hours today | Keep files 7 days (5.8, WP1.2); the app downloads them by itself whenever it is at home; away from home a file waits and says so |
| Other iPhones using the official ntfy app stop getting pushes if ntfy.sh is removed | Ask before WP5.6 |

**nphil's choices (2026-12-10):** the look in `docs/design/mocks/` is approved; icon = Beacon; themes = the popular-palette set;
code on NateForge with a private GitHub copy used only for building (D11 confirmed); the server creates the signing key, hands it
to the build machine's secrets, and nphil keeps a backup copy in Vaultwarden (the agent never prints it and deletes its own copy
once the backup is confirmed).

**The Vaultwarden backup is a guided step in WP0.3.** nphil has not stored a key file there before. Walk him through it one
action at a time: the agent puts the key file (a `.p12`) and its password where he can download them once (a private,
time-limited link on his own network); in Vaultwarden's web page he makes a new item of type "Secure note" named for the app,
pastes the password into the note, saves, then opens the item's Attachments and adds the file. He confirms he can see both;
only then does the agent delete its copy and the link.

## 12. Docs kept current

`AGENTS.md` (map and rules), `README.md`, `docs/ARCHITECTURE.md`, `docs/DESIGN.md`, `docs/GATEWAY-API.md`, `docs/DEVICE-TEST.md`,
`docs/HANDOFF.md`; in HomeLabber: `CLAUDE.md`, `design-notes/notification-relay.md`, seed docs. A change to how something works
is finished only when these say so.
