# Pulser research: ntfy iOS app, rewrite, server push pieces

Researched 2026-12-10 from shallow clones (deleted afterwards). Tags: `[INFERENCE]` = my reading, not proven by running anything. Paths are relative to each repo root:
`ios/` = binwiederhier/ntfy-ios (HEAD 5349f1e, v1.9.0), `server/` = binwiederhier/ntfy (HEAD 8669d8f, v2.38.4), `rewrite/` = ct3huang/ntfy-ios (copy of dehlen/ntfy-ios), `nextgen/` = harshitethic/ntfy-ios-NextGen (HEAD e09687d).

## TL;DR

1. **Licences are friendly.** iOS app = MIT (Copephobia), server = Apache-2.0 / GPLv2 dual, rewrite = Apache-2.0. A private fork that later goes public only needs to keep the notices (see Q1).
2. **Fork the official iOS app** (not the rewrite). The rewrite is a 2-day, 22-commit prototype, needs iOS 26.2, still uses Firebase, and its original repo (`dehlen/ntfy-ios`) is now deleted (404).
3. **New find: `ntfy-ios-NextGen` (MIT fork of the official app).** It already fixes the exact action-button bugs that matter to you (button race, http status feedback, `clear`). Use it as a vetted reference to copy fixes from (MIT allows it, keep both notices).
4. **Action buttons in the official app are only half-working today** (4 concrete bugs in Q3). All fixable in the app, no server change.
5. **Firebase is easy to rip out** of the official app: 3 files touch it (`AppDelegate.swift`, `SubscriptionManager.swift`, `Helpers.swift`/`AppMain.swift`). The Notification Service Extension (NSE) and Core Data store can stay.
6. **The ntfy server has no direct-APNs or webhook hook.** The helper must subscribe over the normal API (`/<t1,t2,...>/json`, Bearer token, `since=<last id>`, dedupe by id). One extra option is the `upstream-base-url` trick (Q5, `[INFERENCE]`).
7. **The helper must send a fully formed APNs alert** (real title/body, `mutable-content`, thread id, interruption level, collapse id) and the app's NSE adds category/attachments. Details in Q7.
8. **Two things Apple needs from you:** time-sensitive entitlement (the official app does not declare it, so its "time-sensitive" priority 4 likely does nothing) and the critical-alerts entitlement (needs an Apple request form).

---

## Q1. Licences

| Repo | Licence | Evidence |
|---|---|---|
| ntfy-ios (official) | **MIT**, "Copyright (c) 2022 Copephobia" | `ios/LICENSE`; README credits Copephobia (original author), now maintained by Philipp C. Heckel |
| ntfy server | **Apache-2.0 + GPLv2** (dual, pick either) | `server/LICENSE`, `server/LICENSE.GPLv2` |
| rewrite (dehlen) | **Apache-2.0** (per repo copy; original deleted, can't re-verify) | `rewrite/LICENSE` |
| NextGen fork | MIT | `nextgen/LICENSE`, GitHub API says MIT |
| ntfy+ (Revisor01/ntfy-plus-ios) | **AGPL-3.0**: avoid copying code from it | `plus/LICENSE` |
| `ios/ntfy/Assets/emojis.json` | looks like GitHub gemoji data (MIT) `[INFERENCE]` | same field names (`aliases`, `ios_version`) |

What a private fork that may go public must do:
- **MIT (official app code you keep):** keep the "Copyright (c) 2022 Copephobia" line and the MIT permission text in every copy or "substantial portion". Add your own line above it ("Copyright (c) 2026 Nitin ..."). Easiest: keep `LICENSE` as-is plus an in-app "Open source licences" screen (NextGen has `nextgen/ntfy/Utils/OpenSourceLicenses.swift` to copy the idea from). Private or public makes no difference for MIT.
- **Apache-2.0 (only if you copy server or rewrite code):** keep the licence text, keep per-file notices, mark files you changed, carry over a `NOTICE` file if the source has one. Mixing MIT + Apache in one app is allowed.
- **Branding:** the ntfy name, logo and app icon (`ios/ntfy/Assets/Assets.xcassets/AppIcon.appiconset`) are not covered by "keep the notice". Replace them for Pulser (you are redesigning anyway). Do not call the app or helper "ntfy".
- Rewrite repo copies the official app's structure/comments (e.g. `~poll` "See ntfy server if ever changed", same `Message.from(userInfo)` shape) but ships no MIT notice: it looks like a derivative relicensed as Apache `[INFERENCE]`. Another reason not to build on it.

## Q2. Official iOS app (v1.9.0 on `main`; release notes list iOS 1.7.0 shipped May 2026, 1.8.0 and later "unreleased")

**Size/shape.** About 6.4k lines of Swift, 2 MB repo, SwiftUI + UIKit app delegate, Core Data. Doc `server/docs/internal/ios.md` is an excellent map (targets, push diagrams, Core Data ER, polling table), read it first.

**Targets** (`ios/ntfy.xcodeproj/project.pbxproj`, hand-maintained, no XcodeGen):
- `ntfy` (`io.heckel.ntfy`), `ntfyNSE` (`io.heckel.ntfy.ntfyNSE`, `com.apple.usernotifications.service`, principal class `NotificationService`), `ntfyTests` (Swift Testing, ~44 tests: Store, Notification, Subscription, migration, helpers, NotificationContent).
- Deployment target **iOS 15.0** (app, NSE, tests), `SWIFT_VERSION 5.0`, version 1.9.0 build 11, device family iPhone+iPad.
- **Only dependency: `firebase-ios-sdk` via SwiftPM** (`FirebaseMessaging`, resolved 9.6.0 plus grpc/abseil etc., pbxproj + `Package.resolved`). Removing it makes builds much lighter.
- CI: `.github/workflows/ci.yml` (macos-26, Xcode 26.6, SwiftLint, simulator tests with a dummy Firebase plist, `scripts/dummy-firebase-plist.sh`).

**Config knobs for renaming.** Build setting `APP_BASE_URL = "https://ntfy.sh"` (pbxproj ~l.646) feeds `AppBaseURL` in both Info.plists, read by `ntfy/Utils/Config.swift`. Bundle IDs and App Group `group.io.heckel.ntfy` are hard-coded in pbxproj + both `.entitlements` + code `[INFERENCE: grep "io.heckel"]`; NextGen moved these into `Configuration/Base.xcconfig` (`APP_BUNDLE_ID`, `APP_GROUP_ID`, `APP_KEYCHAIN_GROUP`) which is the pattern to copy for "name easy to change".
Info.plist: `UIBackgroundModes=remote-notification`, `NSAllowsArbitraryLoads=true` (app + NSE; self-signed/http servers, can be tightened since yours is https), `FirebaseAppDelegateProxyEnabled=false`.
Entitlements (app + NSE the same): `aps-environment=development`, `com.apple.developer.usernotifications.critical-alerts`, App Group. **No time-sensitive entitlement** (grep returns nothing in any entitlements/pbxproj). Apple requires that capability for the `timeSensitive` interruption level, so priority-4 pushes probably are treated as normal ones `[INFERENCE]`.

**Storage** (`ios/ntfy/Persistence/`): Core Data model `ntfy.xcdatamodeld`, 3 versions (current "Model 3"), SQLite file `ntfy.sqlite` in the App Group container (`Store.swift` init ~l.40-70); `NSPersistentStoreRemoteChange` merges NSE writes into the app (`hardRefresh()`).
- `Notification`: id (unique), time, title, message, priority 1-5, tags, click, `actions` (JSON string), attachment* fields. No `sequence_id`, no `icon`, no read-state beyond unread flag.
- `Subscription`: baseUrl+topic (unique), lastNotificationId, customDisplayName, criticalAlerts (-1 global / 0 off / 1 on).
- `User`: baseUrl (unique), username, **password in plain text in Core Data** (`Store.saveUser`), not Keychain.
- `Preference`: defaultBaseUrl, attachmentAutoDownloadMaxSize, criticalAlertsEnabled. NSE reads `criticalAlertsAuthorized` from shared `UserDefaults`.

**Auth to a self-hosted server: Basic only.** `BasicUser.toHeader()` (`ApiService.swift` ~l.169-176) builds `Authorization: Basic base64(user:pass)`; add-subscription flow requires both username and password non-empty (`SubscriptionAddView.swift:146`, `UserEditorView.swift:115-124`), checks with `GET /<topic>/auth`. No Bearer/`tk_` token UI: sending a token as password does not work (server only treats an *empty username* + token-password as a token). One user per server base URL, shared by all topics.

**Every Firebase/FCM use** (all must be replaced):
- `AppDelegate.swift`: `FirebaseApp.configure()` l.20; `Messaging.messaging().apnsToken = deviceToken` l.146 (APNs token handed to FCM); `MessagingDelegate.messaging(_:didReceiveRegistrationToken:)` l.243-274 subscribes FCM topic `~poll` and re-subscribes every saved subscription; `didReceiveRemoteNotification` l.99-142 only handles topic `~poll` background wakeups.
- `SubscriptionManager.swift`: subscribe/unsubscribe FCM topic when adding/removing a subscription.
- `Helpers.swift:238-248`: `firebaseTopic(baseUrl, topic)` = plain topic name if the server is `AppBaseURL` (ntfy.sh), else `sha256("<baseUrl>/<topic>")` (`topicHash`). So **FCM topics for self-hosted = SHA-256 hex hash**, never the real name.
- `AppMain.swift` imports Firebase.
- `GoogleService-Info.plist` is gitignored and supplied by the builder (CI uses a dummy).

**How a push arrives today** (matches `server/docs/internal/ios.md`):
1. Your ntfy server (`upstream-base-url: https://ntfy.sh`) POSTs only `/<sha256(baseurl/topic)>` + header `X-Poll-ID: <message id>` to ntfy.sh (no message content leaves your server).
2. ntfy.sh converts that into an FCM *topic* message with an APNs alert: `event=poll_request`, `poll_id`, body "New message", `mutable-content=1`. FCM relays to APNs.
3. NSE `ntfyNSE/NotificationService.swift` (`didReceive` ~l.17-45): `Message.from(userInfo:)` (`ios/ntfy/Persistence/Notification.swift:217-260`). For `poll_request` → `Store.findSubscriptionMatch(forPollRequestTopic:preferredBaseUrl:)` (`Store.swift` ~l.305-358; matches `urlHash()` or plain topic, prefers `base_url` in the payload, then default server, then first) → `ApiService.poll` = `GET <base>/<topic>/json?poll=1&id=<poll_id>` with Basic auth, 30 s timeout (`ApiService.swift` l.9-53) → `handleMessage`.
4. `handleMessage`: saves the notification to Core Data (only if a subscription exists, otherwise leaves the push as is), then `content.modify(message:baseUrl:)` (`ios/ntfy/Utils/NotificationContent.swift` l.5-76) and `attachImageIfNeeded` (l.78-150). `serviceExtensionTimeWillExpire` delivers a best-effort "New message".
- If the topic is readable anonymously (or the server has no auth), the server sends the real `message` directly in the same FCM format (full custom data below) and no fetch is needed. With deny-all auth you always get the `poll_request` path (`server/server/server_firebase.go` `toPollRequest` l.374-382; Nitin's server is deny-all).

**What `modify()` does:** title = message title or `topicShortUrl`; emoji tags prefixed to title (or body); `threadIdentifier = topicUrl(baseUrl, topic)`; priority → `interruptionLevel`/`relevanceScore`: 1 → passive 0; 2 → passive 0.25; 3 → active 0.5; 4 → timeSensitive 0.75; 5 → critical + `defaultCritical` sound only if the user enabled critical alerts and it is authorized, else timeSensitive; `userInfo = message.toUserInfo()` + `base_url`; actions category (Q3). Attachment images are downloaded in the NSE (ephemeral session, 20 s, Basic auth) into the App Group (`AttachmentFileStore`); non-image attachments are summarised in the body.
- **Click URL:** only a direct tap on the notification opens `click` (`AppDelegate.userNotificationCenter(didReceive)` l.210-239). Foreground presentation `[.banner,.sound]` (l.199). No badge handling (official app never sets one; NextGen added it).
- **Not handled:** `message_delete`/`message_clear` events (a deleted/cleared message stays on the phone); `sequence_id` (updates do not replace the earlier notification); `icon`; markdown `content_type`; priority filtering; pause; Bearer tokens; WebSocket/SSE (only one-shot `poll=1` requests: after subscribe, on list appear, pull-to-refresh, `~poll` wake which no longer arrives).
- Probable bug `[INFERENCE]`: `poll`/`saveNotifications` (`Store.swift` ~l.493-545) don't filter by `event`, so replaying a `message_delete`/`message_clear` line from the cache may save an empty notification. Filter on `event == "message"` in your fork.

**Broken or missing vs Android** (`ios/docs/FEATURE_PARITY.md` dated 2023, partly stale; `docs/TECHNICAL_LIMITATIONS.md`; `server/docs/internal/ios.md` "Gotchas"): no instant delivery without relay (no foreground service on iOS), no pause, priority filtering partial, click action only on direct tap, no share-to-topic, no logging UI; self-hosted is "reliable only with `upstream-base-url`". Server doc says attachments/auth now work (they do in 1.9.0).

## Q3. Action buttons

**Model (server side, authoritative).** `server/model/model.go` `Action`: `id` (random 10-char, assigned by server on parse), `action` (`view`/`broadcast`/`http`/`copy`), `label`, `clear` (bool), `url`, `method` (default POST for http), `headers` (map), `body`, `intent`/`extras` (Android broadcast), `value` (copy). Rules in `server/action/action.go`: **max 3 actions** (`actionsMax = 3`), `label` required, `url` required for view/http, `value` for copy, body not allowed with GET/HEAD. Publish by `Actions:` header (short DSL `view, Label, URL, clear=true; http, ...`) or JSON `actions:[…]`. Delivery: NDJSON/WS/SSE carry `actions` array; the FCM path serialises it as a **JSON string** custom key `actions` (`server_firebase.go:258-264`). Docs: `server/docs/publish.md` "Action buttons" (l.1160-2400+). Docs claim iOS supports `view` and `http`, not `copy`/`broadcast`. `clear=true` is meant to dismiss/mark-read the notification after tapping.

**What the official iOS app does today:**
- `ios/ntfy/Persistence/Notification.swift:263-272` `Action` struct (id, action, label, url, method, headers, body, clear). `Actions.swift` l.4 `supportedActions = ["view","http"]` → `copy` and `broadcast` are **silently dropped** at parse time.
- Buttons on the lock screen/banner: `NotificationContent.swift` `configureNotificationActions` (l.163-183): up to 4 (`prefix(4)`; server max is 3 anyway), each `UNNotificationAction(identifier: action.id, title: label, options: [.foreground])`, all in **one global category `"ntfyActions"`**, re-registered from inside the NSE/app via `getNotificationCategories` → `setNotificationCategories`. Messages without actions get `categoryIdentifier = ""`.
- Tap handling: `AppDelegate.userNotificationCenter(didReceive)` finds the action whose `id == response.actionIdentifier` and calls `ActionExecutor.execute` (`ios/ntfy/Utils/ActionExecutor.swift`): `view` → `UIApplication.shared.open(url)`; `http` → `URLSession.shared.dataTask` with method/headers/body.
- In-app: `NotificationRowView.swift:95-104` shows a `.borderedProminent` button per parsed action, same executor.

**What is wrong (verified in code unless tagged):**
1. **Global category race.** One category id for every notification, overwritten asynchronously from the NSE with no completion callback. Buttons can be missing on first display, and an older notification still on screen shows the *newest* notification's buttons; their ids then don't match, so `didReceive` finds no action and falls through to just opening the topic `[INFERENCE for the visible effect, the shared id and async write are in code]`.
2. **`http` has no feedback.** No status-code check (a 401/500 counts as success), no UI result, only a log line. Uses `URLSession.shared` (dies if the app is suspended mid-request), not the server's auth, not a background session.
3. **`clear` is parsed but never read.** The notification is never dismissed/marked read.
4. **Every button uses `.foreground`**, so even a quiet "turn light off" HTTP action launches the app.
5. `copy` and `broadcast` don't exist on iOS; `broadcast` is Android-only by definition, `copy` is implementable (needs the app foreground for the clipboard).
6. If the NSE fails or times out, there are no buttons at all (the APNs payload has no category) `[INFERENCE]`.

**What NextGen already fixed** (`nextgen/CHANGES-vs-upstream.md` entries 2026-07-10/11/12, code in `nextgen/ntfy/Utils/NotificationContent.swift` l.295-380 and `ActionExecutor.swift`): per-action-set category id `ntfyActions.<sha256(id+label list)[:8]>` (SHA-256 on purpose, so app and NSE agree), registration with read-back + 3 s timeout before the NSE hands over the content, garbage-collection of categories not tied to delivered notifications (needed because the server mints a fresh action `id` per message, so ids are effectively unique), http status check + success/failure local notification (`HTTPActionResult`), `clear` → `removeDeliveredNotifications`, auth injection for URLs on the server's own host with redirect-credential stripping (`ServerCredentialRedirectDelegate`). Still `.foreground` for all buttons and still no `copy`.

**What a correct implementation needs (for Pulser):**
- Category per action set, registered before `contentHandler` runs (copy the NextGen approach). Keep the category list bounded (GC against delivered notifications) and re-register on app launch. Alternative if you want truly dynamic buttons: a Notification Content Extension can set `notificationActions` at display time `[INFERENCE, not tried]`.
- **Show at most 3** (server limit) and use `.foreground` only for `view` and `copy`. For `http` use no `.foreground` (add `.authenticationRequired` for risky ones, `.destructive` for red ones) so it runs in the background from `didReceive`.
- Run the HTTP call on a background `URLSession` configuration (or `beginBackgroundTask`) and call the response `completionHandler` only after the request finishes; default POST; apply `method`/`headers`/`body`; treat non-2xx as failure; add the user's Bearer token only when the URL host equals the subscription's server; do not follow redirects with credentials.
- Feedback: on result post a local notification or update the delivered notification ("Done" / "Failed: 403"), and in the in-app card show spinner then tick/cross. Persist action state in Core Data so the in-app buttons reflect "done".
- `clear=true`: `removeDeliveredNotifications(withIdentifiers:)` + mark read in Core Data (+ optionally `PUT <topic>/<sequence_id>/clear` to tell other devices `[INFERENCE: matches server semantics docs/publish.md l.4173]`).
- Add `copy` (`UIPasteboard.general.string`, foreground) ; show `broadcast` as unsupported (hide it).
- In-app buttons on the message card for **all** actions even when the push had none (e.g. missed the NSE).
- Security: `http` actions can contain secrets in `headers`/`body` and the message ends up in APNs payload and local DB; treat as sensitive.

## Q4. Community rewrite (dehlen/ntfy-ios)

- **`github.com/dehlen/ntfy-ios` is 404 today** (clone, raw, API). Cached search data said Apache-2.0, 5 stars, 1 fork, created 2026-01-21. I analysed the copy `ct3huang/ntfy-ios` (22 commits, all by David von Knobelsdorff, 2026-01-21 to 01-22, same shape).
- **Architecture** (good bones): Swift 6, **iOS 26.2 minimum** (`IPHONEOS_DEPLOYMENT_TARGET = 26.2`), SwiftData with App Group, **Keychain** credentials (`ntfyCore/Sources/ntfyCore/UserStore.swift`; uses `group.*` as keychain access group, entitlement not checked `[INFERENCE]`), a local SwiftPM package `ntfyCore`, DI via protocols, xcconfig-based identity. About 4.5k lines, **no tests**, `demo.mov` makes the repo 190 MB.
- **Still needs Firebase** (`firebase-ios-sdk` 12.8.0: `FirebaseApp.configure`, `~poll`, `subscribe(toTopic:)`) with the same NSE poll-request design.
- **Self-hosted push is wrong:** for a non-default server it subscribes the FCM topic `"<serviceURL>/<topic>"` (`TopicSubscription.subscriptionTopic`), which is not a legal FCM topic name and not the SHA-256 hash the server forwards, so poll-request pushes can't match `[INFERENCE from comparing with `Helpers.swift:244` and `server.go:forwardPollRequest`]`.
- **Features:** `view` + `http` actions parsed only (README TODO: "Add support for http actions", "Test Firebase remote notifications"); in-app rows show only `view` actions; one global category `"ntfyActions"` set with `setNotificationCategories([category])`, which **replaces all categories**; no attachments, no critical alerts, no `sequence_id`, no clear.
- **Verdict:** nice modern structure, but a 2-day prototype whose upstream vanished. It has no capability the official app lacks.

Also seen (not recommended as a base): `Revisor01/ntfy-plus-ios` (AGPL-3.0, iOS 27+, SSE + Firebase, token auth, widget). `harshitethic/ntfy-ios-NextGen` (MIT, see Q3/Q6).

## Q5. Server side (v2.38.x)

**How the server pushes to iOS** (`server/server/server_firebase.go`, `server/server/server.go`):
- `dispatch` (`server.go` l.1070-1104) fans out a published message to: live subscribers, Firebase (if `firebase-key-file` set; `X-Firebase: no` disables per message), `forwardPollRequest` (if `upstream-base-url` set), email, Twilio call, Web Push.
- **FCM topic** = `m.Topic` for ntfy.sh itself; for self-hosted via upstream it is `sha256(baseURL + "/" + topic)` computed by the *upstream* call: `forwardPollRequest` (`server.go` l.1358-1388) = `POST <upstream>/<sha256hex(config.BaseURL + "/" + topic)>`, empty body, headers `User-Agent: ntfy/<ver>`, `X-Poll-ID: <message id>`, optional `Authorization: Bearer <upstream-access-token>`, 10 s timeout. Not fired for UnifiedPush topics. Settings `server/server.yml` l.378-393.
- `toFirebaseMessage` (l.199-289): data keys `id,time,event,topic,sequence_id,priority,tags,click,icon,title,message,content_type,encoding`, plus `actions` (JSON string), `attachment_name/_type/_size/_expires/_url`, `poll_id`. Events: `message`, `poll_request`, plus background-only `keepalive`/`open`/`message_delete`/`message_clear`.
- APNs alert config `createAPNSAlertConfig` (l.313-330): `aps.mutable-content = 1`, `aps.alert{title, body (truncated to 100 chars)}`, custom data = all keys above. **No sound, no thread-id, no interruption-level, no category, no collapse-id, no badge, no priority header**; the NSE sets those. Background config (l.337-354): `apns-push-type: background`, `apns-priority: 5`, `content-available: 1`. FCM payload limit 4000 bytes (`maybeTruncateFCMMessage`, sets `truncated=1`).
- If the server has auth and anonymous read is denied for the topic, a `message` is converted to `poll_request` (empty title/message, "New message", `poll_id` kept) (`toPollRequest` l.374-382). That is why Nitin's deny-all server always needs the NSE fetch in the official flow.
- Keepalive pushes to `~poll` are disabled (FIXME #677, `runFirebaseKeepaliver` ~l.2258-2282): the iOS background wake no longer happens.
- **No direct APNs, no generic outgoing webhook/forward.** Other side-effect targets: SMTP email, Twilio call, Web Push. Web Push needs VAPID keys and a **host allow-list** (`server_webpush.go` l.55-92: FCM, Mozilla, `web.push.apple.com`, ...), so a helper cannot register as a web-push endpoint.
- **Option, `[INFERENCE]`, not tested:** set `upstream-base-url: https://<helper>` on the server. It is a standard documented option (no fork). Then every published message makes the server `POST /<topic-hash>` with `X-Poll-ID` to the helper, which would act as a "doorbell": it learns hash + message id and can fetch the message with its own token. Downsides: needs a one-line server config change (you said the server stays as is), you must map hash to topic yourself, and it is fire-and-forget (10 s timeout, no retry), so the helper still needs the subscribe stream as the reliable path. Best used only as an optional extra "wake" signal.

**Subscribe API for a helper** (`server/docs/subscribe/api.md`, handlers `server.go` l.1656-1990):
- Endpoints: `GET /<topic1,topic2,...>/json` (NDJSON, recommended), `/sse`, `/raw`, `/ws` (WebSocket; server pings every `keepalive-interval`, default 45 s). Comma list is deduped, **max 150 topics per connection** (`subscribeTopicsLimit`, `server.go:185`).
- Stream starts with `{"event":"open"}`, then replay for `since`, then live; `keepalive` events every 45 s (use as liveness check, reconnect if silent >~2 min). Idle connections must pass any reverse proxy (set read timeout >45 s; Caddy is fine).
- **`since=`:** `all`, `latest`, `none`, a message ID, a unix timestamp, or a duration (`10m`). Default for a stream is none; for `poll=1` it is all (`parseSince` l.2094-2122). Add `scheduled=1` to also see delayed messages. **An unknown or expired `since=<id>` resolves to "from the beginning" = full retained history** (`message/cache.go` `ResolveMarker`/`MessagesAfterMarker` l.279-345; `server_tail.go:77` only protects IDs the node delivered) → the helper **must dedupe by `id`** and persist the last seen id per topic.
- Cache: `cache-duration` default 12 h (`config.go:23`); replay is capped at 10 MB per topic (`X-Messages-Truncated: 1`) and counts toward the daily bandwidth budget (docs "Replay limits"). Raise `cache-duration` if the helper may be down longer.
- **Message schema** (docs table): `id, time, expires, event (open|keepalive|message|message_delete|message_clear|poll_request), topic, sequence_id, message, title, tags[], priority 1-5, click, icon, actions[], attachment{name,url,type,size,expires}, content_type, encoding`. If `sequence_id` is absent the message's own `id` is its sequence. `message_delete` / `message_clear` are real events published via `DELETE|PUT /<topic>/<sequence_id>[/clear]` (`server.go` l.1271-1307) and are stored in the cache, so replays contain them.
- **Auth** (`server_auth.go` l.67-85): `Authorization: Bearer tk_<29 chars>`, or Basic, or `?auth=<base64url-raw of the full header value>` (needed for browser WS only). Auth failures are rate-limited (burst 30, 1/min replenish, `config.go:114-115`); abuse-ban feed is optional (needs a ban file, off by default).
- **Limits** (`config.go:104-106`): `visitor-subscription-limit` 30 simultaneous subscriptions per visitor (key = user id when authenticated, else IP; a multi-topic connection counts as 1), request limit burst 60 refilling 1 per 5 s (applies to HTTP requests, not to messages inside a stream), connection reconnect storms count here. Back off exponentially.
- **Many topics, one user:** `ntfy token add <user>`, `ntfy access <user> '<pattern>' read-only`; ACL patterns allow `*` wildcards (`docs/config.md` l.753-806) so a read-only helper user can be granted `*` (or `home_*`). **But there is no wildcard subscribe and no topic-listing endpoint**: the client must name every topic in the URL. So the app must tell the helper which topics to follow (registration call), or keep a fixed list in the helper config. (`GET /v1/account` returns synced web-app subscriptions only `[INFERENCE, not read in detail]`.) If >150 topics, open several connections (≤30 limit).

## Q6. Recommendation

**Fork the official `binwiederhier/ntfy-ios` (MIT) at v1.9.0.** Decisive reasons:
1. It already contains everything non-trivial that Pulser still needs: NSE, App Group + Core Data store, attachments, critical-alerts opt-in, priority mapping, poll/NDJSON parsing, 44 tests, CI. Firebase is a thin layer on top.
2. Clean provenance and licence (one MIT notice) and ~6.4k lines to audit. You redesign the UI anyway, so UI differences between forks don't matter, plumbing does.
3. The rewrite is a 2-day prototype on iOS 26.2 only, deleted upstream, still Firebase, fewer features. Writing a brand-new app is not worth it: the protocol part is ~300 lines (Q5 + Q7), but the hard part is NSE + shared store + attachments + categories, which the fork gives for free.
4. Alternative if you want to save time: fork `NextGen` instead (MIT, ~17k lines, already has Keychain, xcconfig identity, action fixes, badge, E2EE, tests). Cost: single publisher, 0 stars, history squashed in Oct 2026, hosted-service branding (default server `ntfy-me.com`) and E2EE code you don't need `[judgement]`. My pick: **official as base, cherry-pick NextGen's action/badge/xcconfig changes** (MIT, keep both notices).

**Keep verbatim (MIT notice stays):** `Notification.swift` wire types (`Message`, `MessageAttachment`, `Action`, `from(userInfo:)`/`toUserInfo`), `NotificationContent.swift` priority→interruption mapping and image attach logic, `ApiService.swift` poll/NDJSON parsing, `Store.swift` Core Data/App Group/remote-change pattern + migration, `AttachmentFileStore.swift`, `Helpers.swift` URL helpers, `EmojiManager`/`emojis.json`, `ntfyTests`.

**Rewrite or remove:**
- Remove: Firebase package, `GoogleService-Info.plist`, `FirebaseApp.configure`, `Messaging` delegate, `~poll`, `firebaseTopic`/`topicHash` FCM use, poll_request matching by hash (a plain topic name arrives from your helper instead).
- Replace: push registration (`registerForRemoteNotifications` → hex APNs token → upload to helper with app version, sandbox/production flag, topic list), auth (Bearer `tk_` token, stored in Keychain instead of Core Data), actions (Q3), settings UI, all views, icon, strings, bundle IDs/App Group via an xcconfig like NextGen's `Base.xcconfig`.
- Entitlements to set on your Apple team: Push Notifications, App Groups, time-sensitive notifications, optionally critical alerts (separate Apple request).

## Q7. What a direct-APNs design must replicate

The helper has Nitin's .p8 (team ID, key ID) and signs JWTs for `api.push.apple.com` (sandbox: `api.sandbox.push.apple.com`; the app's `aps-environment` decides which one a device token belongs to; store it per device). Suggested per-message push:

- **Headers:** `apns-topic: <Pulser bundle id>`; `apns-push-type: alert`; `apns-priority: 10` (5 for ntfy priority 1-2 so they are batched); `apns-expiration` = message `expires` (so a phone that is off doesn't get stale alerts); `apns-collapse-id` = `sequence_id` if present else `id` (≤64 bytes), so an update replaces the earlier banner (official app can't do this).
- **Payload:** `aps.alert{title, body}` with **real content** (truncate body to fit the 4096-byte limit, set `truncated:true` if cut), `aps.mutable-content: 1`, `aps.thread-id = "<server>/<topic>"` (grouping in Notification Center, same as `topicUrl`), `aps.interruption-level` and `aps.relevance-score` using the same table as `NotificationContent.modify` (passive/active/time-sensitive/critical), `aps.sound` default (critical alerts need `{critical:1, name, volume}` and the entitlement), optional `aps.badge` (helper can't know unread count; NSE computes it from the store, as NextGen does). Custom keys (outside `aps`): `id, topic, base_url/server_id, time, sequence_id, priority, tags, click, icon, content_type, actions (JSON string), attachment_*`. Setting level/relevance server-side means they still apply if the NSE crashes or times out (NSE can still override for the critical opt-in).
- **Real text vs NSE fetch:** with a helper you control, **send the real text** (no `poll_request`, no auth round-trip from the phone, works even if the NSE fails). Fallback: if the message was truncated or has big attachments, the NSE fetches `GET /<topic>/json?poll=1&id=<id>` as today.
- **Action buttons:** APNs can only pass a category *id* (`aps.category`), the buttons themselves must be registered on the device. So the NSE still builds the category from the `actions` custom key (Q3), per-action-set id, registered before `contentHandler`. Don't set `aps.category` from the helper unless it equals the NSE's id.
- **Updates/deletes/clears:** updates = collapse id above. `message_delete`/`message_clear` = send a silent push (`apns-push-type: background`, `apns-priority: 5`, `content-available: 1`, custom `event`+`sequence_id`) so the app calls `removeDeliveredNotifications` and marks it read; iOS throttles background pushes (a few per hour), so also reconcile on app open. Alternative simpler variant: alert push with `mutable-content` where the NSE removes the old delivered notification then suppresses itself `[INFERENCE: NSE can't drop a notification outright without a special entitlement, so prefer the background push]`.
- **Reconcile missed pushes** (APNs is best-effort, devices off, NSE killed): on app foreground/open, per subscription `GET /<topic>/json?poll=1&since=<lastNotificationId>` with the Bearer token (existing `SubscriptionListView.pollSubscriptions` + pull-to-refresh do this); `Core Data` unique id dedupes (`Store.saveNotifications`); handle `X-Messages-Truncated`; only events `message`, `message_delete`, `message_clear` matter. Keep server `cache-duration` generous.
- **Helper bookkeeping:** one long-lived multi-topic NDJSON stream per ≤150 topics, `since=<last id>` persisted per topic, dedupe by id (expired id → full replay), reconnect with backoff, treat `keepalive` as heartbeat; device table (token, env, topics, last seen); on APNs `410 Unregistered`/`400 BadDeviceToken` delete the device; JWT refresh every <60 min (APNs rejects tokens older than 1 h and refreshes more often than every 20 min); `apns-id` logging for debugging. Don't send an alert push for messages older than N minutes after a helper outage unless wanted `[design choice]`.
- **Security:** helper holds a read-only ntfy token (ACL `*`) and the .p8; app never gets either. Payload contents are visible to Apple's APNs (like Google today): for sensitive topics send "New message" and let the NSE fetch (per-topic flag).

## Evidence index

`ios/ntfy/App/AppDelegate.swift` (l.20, 99-148, 199-275) · `ios/ntfyNSE/NotificationService.swift` · `ios/ntfy/Utils/NotificationContent.swift` (5-76, 78-150, 163-183) · `ios/ntfy/Utils/ActionExecutor.swift`, `Actions.swift` · `ios/ntfy/Persistence/{Notification,Store,Subscription,SubscriptionManager}.swift` · `ios/ntfy/Utils/{ApiService,Helpers,Config}.swift` · `ios/ntfy/Views/Notifications/NotificationRowView.swift:95-104` · `ios/ntfy.xcodeproj/project.pbxproj` · `ios/docs/{FEATURE_PARITY,TECHNICAL_LIMITATIONS}.md` · `server/docs/internal/ios.md` · `server/server/{server_firebase,server,server_auth,server_webpush,server_tail,config}.go` · `server/action/action.go` · `server/model/model.go` · `server/message/cache.go` · `server/docs/{publish,config,releases}.md`, `docs/subscribe/api.md` · `rewrite/ntfyCore/Sources/ntfyCore/*` · `nextgen/CHANGES-vs-upstream.md`, `nextgen/ntfy/Utils/{NotificationContent,ActionExecutor}.swift`, `nextgen/Configuration/Base.xcconfig`.
