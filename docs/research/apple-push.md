# Pulser: Apple push, signing and ntfy research (2026-12-10, iOS 27.2)

Legend: every claim has a URL. `[UNVERIFIED]` = not confirmed from a primary page. `[SNIPPET]` = Apple forum thread seen only as a search snippet (forum pages are bot-gated). `[INFERENCE]` = my reasoning.
Base for Apple docs: UN = https://developer.apple.com/documentation/usernotifications/

## Q1. APNs provider API (relay -> Apple)
Sending: UN/sending-notification-requests-to-apns
- Hosts: `api.push.apple.com:443` (production), `api.sandbox.push.apple.com:443` (development). Port 2197 also allowed. HTTP/2, TLS 1.2+.
- Reuse one connection for hours or days. Send an HTTP/2 PING after about an hour idle. Do an uncached DNS lookup before each new connection. Spread load over several connections. Do not send PRIORITY frames.
- Rapid connect/disconnect cycles can be treated as a denial-of-service attack: UN/troubleshooting-push-notifications
- Payload max 4096 bytes (VoIP 5120). No compressed JSON.
- Headers:
  - `apns-push-type` (`alert`, `background`, ...): a missing or mismatched value may drop or delay the push.
  - `apns-id`: a UUID.
  - `apns-expiration`: `0` = one attempt, nothing stored. A future date = APNs stores and retries until then. Best effort.
  - `apns-priority`: 10 immediate (default), 5 power-aware, 1 lowest. Background pushes must be 5.
  - `apns-topic`: the bundle ID.
  - `apns-collapse-id`: max 64 bytes.
- HPACK tip: encode `:path` and `authorization` as literals without indexing.
- Delivery guarantee: NONE. Best effort, may reorder. APNs stores only ONE notification per app per device while offline; "in most cases the latest" but not guaranteed. Storage up to 30 days, depending on `apns-expiration`. Priority 5 and 1 can be grouped into bursts, throttled or not delivered. Same page.
- Metrics: "Stored - Device Offline" category, 30-day default TTL, and "your app may need to synchronize with your application server": UN/viewing-the-status-of-push-notifications-using-metrics-and-apns
- Quick consecutive sends can overwrite each other (one queued notification per device): UN/troubleshooting-push-notifications

JWT: UN/establishing-a-token-based-connection-to-apns
- ES256, header `alg`+`kid`, claims `iss` (Team ID) and `iat`.
- Refresh no more often than every 20 min and no less often than every 60 min. Older than 1 h gives 403 `ExpiredProviderToken`. A new token used more than once per 20 min on a connection gives 429 `TooManyProviderTokenUpdates`.
- Team-scoped keys: max 2 per environment, can be limited to sandbox or production. Apple recommends separate keys per environment; older both-environment keys still work.
- A connection is bound to the team and key of its first push. If a key is revoked, close and reopen all connections.
- Until a valid token is posted, only one stream is allowed.

Errors: UN/handling-notification-responses-from-apns
- 200 ok. 400 BadDeviceToken / DeviceTokenNotForTopic / BadTopic / BadExpirationDate / BadPriority / InvalidPushType / PayloadEmpty / BadCollapseId / TopicDisallowed / IdleTimeout and others.
- 403 ExpiredProviderToken, InvalidProviderToken, MissingProviderToken, UnrelatedKeyIdInToken, BadEnvironmentKeyIdInToken, BadCertificate*, Forbidden.
- 404 BadPath. 405 MethodNotAllowed. 413 PayloadTooLarge.
- 410 `Unregistered` or `ExpiredToken` with a millisecond `timestamp`. Delete that token and stop sending.
- 429 `TooManyProviderTokenUpdates` or `TooManyRequests`.
- 500 InternalServerError. 503 ServiceUnavailable or Shutdown. A GOAWAY frame carries a JSON `reason`.
- Do NOT retry BadDeviceToken, DeviceTokenNotForTopic, Forbidden, ExpiredToken, Unregistered, PayloadTooLarge. Retry 5xx with back-off; Apple's text mentions about 15 minutes.
- Too many 4xx makes APNs disconnect the provider; BadDeviceToken does it sooner.
- `apns-unique-id` is returned only in the development environment (for the Push Notifications Console).

Device token and environment
- Never cache tokens; request a fresh one at every launch. Tokens change on restore, reinstall, new device: UN/registering-your-app-with-apns
- `aps-environment` is set from the provisioning profile: development profile = `development` (sandbox host); production profile and TestFlight = `production`: https://developer.apple.com/documentation/bundleresources/entitlements/aps-environment
- An ad hoc profile giving `production` (host `api.push.apple.com`) is `[INFERENCE]`; Apple does not say it explicitly. The relay should store the environment WITH each token (the app reports `aps-environment` from its own entitlements) and pick the host per token. A wrong host gives 400 BadDeviceToken.

## Q2. Payload design
Keys: UN/generating-a-remote-notification
- `aps`: `alert` (title, subtitle, body, loc keys), `badge`, `sound` (string or dictionary), `thread-id`, `category`, `content-available`, `mutable-content`, `target-content-id`, `interruption-level` (`passive`, `active`, `time-sensitive`, `critical`), `relevance-score` (0-1), `filter-criteria` (Focus filter).
- Critical sound dictionary: `{"critical":1,"name":...,"volume":0-1}`.
- Custom sounds must be in the app bundle or `Library/Sounds`. Do not put secrets in the payload; encrypt and decrypt in the NSE.

NSE (Notification Service Extension): UN/modifying-content-in-newly-delivered-notifications, UN/unnotificationserviceextension
- Needs `mutable-content: 1` plus an `alert` with title/subtitle/body. Not used for silent, sound-only or badge-only pushes.
- About 30 seconds in `didReceive`, then `serviceExtensionTimeWillExpire()`. If the content handler is never called, the original content is shown.
- 24 MB memory limit: [SNIPPET] https://developer.apple.com/forums/thread/806789 and https://developer.apple.com/forums/thread/807554 (not in a primary doc page).
- Practical design: the relay sends a complete, correct alert (title, body, sound, level, category, thread-id). The NSE only enriches (avatar, text swap). If the NSE fails, the user still sees a correct notification. `[INFERENCE]`, but follows from "original content is shown".
- The 4 KB cap is the same as ntfy's 4,096-byte message limit, so very long messages must be truncated by the relay with a "fetch more" fallback. `[INFERENCE]`

Filtering entitlement (drop a notification silently): https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.usernotifications.filtering
- Lets the NSE pass an empty `UNNotificationContent()` to suppress. Needs `apns-push-type: alert`. Needs an Apple request.
- The request form offers four use cases: end-to-end encrypted messaging, earthquake warnings, education alerts, healthcare alerts. A user of an on-call pager app reported none of them fit: [SNIPPET] https://developer.apple.com/forums/thread/854149 (form URL itself is login-walled).
- Whether a non-App-Store build can hold it: `[UNVERIFIED]`. Assume Pulser CANNOT rely on it.
- Substitutes, since the relay controls what is sent:
  - Do not send a push for messages that should not alert at all; reconcile on next open.
  - Quiet ones: `interruption-level: passive` and no `sound`. Banner-free, silent, appears in the list (https://developer.apple.com/documentation/usernotifications/unnotificationinterruptionlevel).
  - Silent data-only pushes (background) are unreliable, see below.

Background pushes: UN/pushing-background-updates-to-your-app
- `content-available: 1`, no alert/sound/badge, `apns-push-type: background`, `apns-priority: 5`. Do not send more than 2-3 per hour.
- Only the newest is held. If the user force-quits the app, held background pushes are discarded. Delivery is explicitly not guaranteed. 30 s of runtime.
- A launch from a background push has roughly 10 s including app start-up: [SNIPPET, Apple engineer] https://developer.apple.com/forums/thread/764912
- Daily power budget and throttling of silent pushes: https://developer.apple.com/forums/thread/745188 [SNIPPET]; also UN/troubleshooting-push-notifications
- Conclusion: never use background pushes as the reliability path. Use visible `alert` pushes + `mutable-content`. `[INFERENCE]`

## Q3. Actionable notifications and categories
Page: UN/declaring-your-actionable-notification-types
- Register categories at launch with `UNUserNotificationCenter.setNotificationCategories(_:)`. The payload `category` must match a registered identifier.
- `setNotificationCategories` REPLACES the whole set. Call it once, with the complete set (merge with `getNotificationCategories` if you ever add). https://developer.apple.com/documentation/usernotifications/unusernotificationcenter/setnotificationcategories(_:)
- Action identifiers must be unique across all categories. `UNTextInputNotificationAction` gives a reply field.
- Options: `.foreground` (opens app, asks unlock), `.destructive` (red), `.authenticationRequired` (unlock first): https://developer.apple.com/documentation/usernotifications/unnotificationactionoptions
- Display limits: up to 10 actions when space is unlimited, 2 when limited: https://developer.apple.com/documentation/usernotifications/unnotificationcategory
- `customDismissAction` reports dismissals to `didReceive response`.
- Action icons (SF Symbols): `UNNotificationActionIcon(systemImageName:)`, iOS 15+: WWDC21 https://developer.apple.com/videos/play/wwdc2021/10091/
- Dynamic actions per message: a category is fixed per identifier. For ntfy's up to 3 custom actions per message, use a small fixed set of categories (e.g. 0, 1, 2, 3 actions with titles read at tap time), or have the app re-register categories when it learns of new action labels. Titles are fixed at registration, so per-message titles need either per-message category IDs (replace-all risk) or generic labels. `[INFERENCE]`
- Can an NSE register a category just before display? Not documented: `[UNVERIFIED]`. Many developers report it works, but treat as unreliable.
- A tap runs `didReceive response` in the background (the app or extension is launched if not running). Always call the completion handler. Do not spend the time on unrelated work: https://developer.apple.com/library/archive/documentation/NetworkingInternet/Conceptual/RemoteNotificationsPG/SchedulingandHandlingLocalNotifications.html
- The exact time budget of a background action is not stated by Apple: `[UNVERIFIED]`. Use `beginBackgroundTask` or a background `URLSession` for the ntfy HTTP action; send the request promptly.
- Actions may run while the phone is locked, so files with `complete` protection are unavailable: UN/declaring-your-actionable-notification-types

## Q4. Per-notification avatars (Communication Notifications)
Page: UN/implementing-communication-notifications
- Enable capability "Communication Notifications". Add `INSendMessageIntent` to `NSUserActivityTypes` in Info.plist.
- In the NSE: build an `INPerson` with an `INImage` (avatar), build an `INSendMessageIntent`, donate an `INInteraction` (direction `.incoming`), then `content.updating(from: intent)` and call the content handler.
- Result: the sender's image is shown as the notification avatar, bigger app icon badge corner. WWDC21 https://developer.apple.com/videos/play/wwdc2021/10091/
- Such notifications can break through Scheduled Summary by default and can break through Focus, but only if that sender is allowed in the user's Focus (Siri learns from outgoing donations): same two pages.
- `INSendMessageIntentDonationMetadata`: `notifyRecipientAnyway` (needs `INFocusStatusCenter` authorization), `mentionsCurrentUser`, `isReplyToCurrentUser`.
- Warning for Pulser: a ntfy topic is not a person. Faking a person per topic makes Focus behaviour depend on Siri's learned contacts, which you cannot control. Use it only for avatars; use `time-sensitive` for breakthrough. `[INFERENCE]`
- Capability exists on the account's list: https://developer.apple.com/help/account/reference/supported-capabilities-ios
- Works in an ad hoc/sideloaded build? Capability availability suggests yes; not stated: `[UNVERIFIED]`.
- Avatar image must be available inside the NSE (download within the ~30 s, or from a shared cache in the App Group). ntfy's own icon field is Android-only (see Q9), so the relay should resolve the icon.

## Q5. Time Sensitive and Critical Alerts
Levels: https://developer.apple.com/documentation/usernotifications/unnotificationinterruptionlevel
- `.passive`: added to the list silently, no light-up, no sound.
- `.active`: default.
- `.timeSensitive`: may break through Scheduled Summary and Focus. The user can turn it off.
- `.critical`: bypasses Do Not Disturb and the mute switch. Needs an Apple-approved entitlement.

Time Sensitive
- Capability "Time Sensitive Notifications" is a normal capability (in the ADP list): https://developer.apple.com/help/account/reference/supported-capabilities-ios . Payload: `"interruption-level":"time-sensitive"`.
- User control: per app, "Time Sensitive Notifications" toggle in Settings > Notifications > app: https://support.apple.com/guide/iphone/change-notification-settings-iph7c3d96bab/ios
- In a Focus, the user can turn on Time Sensitive Notifications for all apps: https://support.apple.com/guide/iphone/turn-a-focus-on-or-off-iph1ec2ad5ba/ios (text seen on the Focus page: "Time Sensitive Notifications, which allows all apps to send time-sensitive notifications immediately").
- An app that does not declare the capability gets its `time-sensitive` pushes treated as active. `[UNVERIFIED]`
- Recommended mapping for ntfy: priority 5 and 4 -> `time-sensitive`; 3 -> `active`; 2 and 1 -> `passive`. `[INFERENCE]`; ntfy documents no iOS mapping (https://docs.ntfy.sh/publish/#message-priority).

Critical Alerts
- Entitlement `com.apple.developer.usernotifications.critical-alerts`: plays sound even if locked, muted or in DND; custom sound and volume possible: https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.usernotifications.critical-alerts
- `UNAuthorizationOptions.criticalAlert` is "a special entitlement issued by Apple": https://developer.apple.com/documentation/usernotifications/unauthorizationoptions/criticalalert
- Request form is login-walled (`/contact/request/notifications-critical-alerts-entitlement/`, not fetched). Eligibility is described by third parties as health, safety, security, emergency: https://newly.app/how-to/critical-alerts-entitlement (secondary). Apple's own wording: `[UNVERIFIED]`.
- Approval timing anecdote: [SNIPPET] https://developer.apple.com/forums/thread/794822
- Whether an Individual account on a sideloaded app can be granted it: `[UNVERIFIED]`. A pager-style personal alert app may be refused. Treat Critical as "apply, do not depend on".
- Fallback for "must wake me": `time-sensitive` + a loud custom sound (not muted by Focus if the user allows Time Sensitive; still silenced by the hardware mute switch). The mute switch point: Apple says critical alone bypasses it (unnotificationinterruptionlevel page above).
- Provisional authorization delivers quietly to the list: https://developer.apple.com/documentation/usernotifications/asking-permission-to-use-notifications . Not suitable for Pulser (needs real alerts), so ask for full authorization at first run.

## Q6. Background, freshness, delivered notifications, badge
- App gets about 5 s after `applicationDidEnterBackground` and more with `beginBackgroundTask`: https://developer.apple.com/documentation/uikit/extending-your-app-s-background-execution-time
- `BGAppRefreshTask`: about 30 s, system picks the time. More than 3 background pushes per hour is rate limited: https://developer.apple.com/documentation/backgroundtasks/choosing-background-strategies-for-your-app . The NSE is the documented way to get runtime tied to a visible push (same page).
- No persistent socket in the background. Apple has no page that says "impossible"; ntfy says iOS "heavily restricts background processing": https://docs.ntfy.sh/config/#ios-instant-notifications . So push via APNs is the only live path.
- Delivery behaviour:
  - Priority 10 alerts are the low-latency path. Priority 5 can be delayed or batched (Q1).
  - APNs holds one stored notification when the phone is offline, so on foreground the app MUST reconcile with the server by `since=<last id>` (Q9).
  - APNs devices use port 5223 on Wi-Fi with 443 fallback: UN/troubleshooting-push-notifications
- Low Power Mode and Background App Refresh effect on alert pushes: `[UNVERIFIED]` (alerts are normally unaffected; background fetch is).
- Force-quit: background pushes are discarded (Q2). Alert pushes still display. Whether the NSE still runs after force-quit is not stated in a primary page: `[UNVERIFIED]`.
- Delivered list: `getDeliveredNotifications` returns only items still in Notification Center; `removeDeliveredNotifications(withIdentifiers:)` removes them: https://developer.apple.com/documentation/usernotifications/unusernotificationcenter/getdeliverednotifications(completionhandler:)
- Notification identifier for removal = the request identifier. For a remote push, use `apns-collapse-id` (same ID replaces the visible notification on the device): https://developer.apple.com/documentation/usernotifications/sending-notification-requests-to-apns
- Badge: `setBadgeCount(_:)` on `UNUserNotificationCenter` (iOS 16+): https://developer.apple.com/documentation/usernotifications/unusernotificationcenter/setbadgecount(_:withcompletionhandler:). A payload `badge` needs a number the relay computes (unread count per device). Keep the unread count on the relay for correct numbers.

## Q7. Signing and distribution without a Mac
Accounts and certificates
- Certificate types: Apple Development, Apple Distribution. Only one distribution certificate of each type per team. Only the Account Holder or Admin can create distribution certificates: https://developer.apple.com/help/account/certificates/certificates-overview
- CSR: Apple documents Keychain Access; for non-Mac the `openssl req -new` route is used in practice. Apple shows openssl only for App License Delivery certs: https://developer.apple.com/help/account/certificates/create-a-certificate-signing-request . For Development/Distribution it is `[UNVERIFIED]` (widely used; third-party tooling, e.g. fastlane/zsign).
- Devices: max 100 per product family per membership year. Disabling does not free a slot; reset at renewal. Needs name and UDID: https://developer.apple.com/help/account/devices/devices-overview
- Ad hoc profile = App ID + one distribution certificate + registered devices: https://developer.apple.com/help/account/provisioning-profiles/create-an-ad-hoc-provisioning-profile
- Profile validity: typically not more than a year; contains `ProvisionedDevices`; entitlements in the profile act as an allowlist: https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles
- Capabilities in the iOS list: Push Notifications, Time Sensitive Notifications, Communication Notifications, App Groups, Siri, Background Modes, Data Protection. Critical Alerts and Filtering are NOT in it (separate request): https://developer.apple.com/help/account/reference/supported-capabilities-ios
- Some entitlements are only offered for some distribution types (development, ad hoc, ...); the App ID "Edit your App ID configuration" page shows which: https://developer.apple.com/help/account/reference/provisioning-with-managed-capabilities . Check each capability on the actual App ID before the first CI run.
- App IDs needed: app, NSE, (widgets later). All in one App Group. Register the group in Certificates, Identifiers & Profiles; each App ID needs the group enabled and its own profile. Exact help page for groups was not fetched: `[UNVERIFIED]` step list.

Building on GitHub macOS runners
- `xcodebuild archive` then export. Xcode's current names for export methods: "Release Testing" and "Debugging": https://developer.apple.com/documentation/xcode/distributing-apps-to-your-development-devices
- ExportOptions `method`: `ad-hoc` is deprecated in favour of `release-testing`; `app-store` became `app-store-connect`: secondary https://appforshare.io/blog/exportoptions-plist-release-testing , [SNIPPET] https://developer.apple.com/forums/thread/773749 . Not read from an Apple page. Both old names probably still work for now: `[UNVERIFIED]`.
- Without a Mac, put the distribution cert (.p12) and profiles in GitHub secrets and import them into a temporary keychain on the runner. Or `-allowProvisioningUpdates` with an App Store Connect API key: `[UNVERIFIED]` here (not fetched).

Installing
- Apple's documented OTA install is the `itms-services://?action=download-manifest&url=...` flow with an HTTPS site, a trusted certificate, an XML manifest, MIME types `application/octet-stream` (ipa) and `text/xml` (plist). Apple documents it for in-house (Enterprise) apps: https://support.apple.com/guide/deployment/distribute-proprietary-in-house-apps-depce7cefc4d/web
- The same flow with an ad hoc profile is widely used but NOT documented by Apple on that page: `[UNVERIFIED]`.
- Xcode's documented path is a cable, Device Hub or Apple Configurator: https://developer.apple.com/documentation/xcode/distributing-apps-to-your-development-devices
- Expiry: distribution profiles expire 12 months after issue. After that "the profile is removed and the app won't launch" (the page's text is for in-house; ad hoc is the same one-year concept per TN3125). Reinstall before expiry. Ad hoc profile ceilings are the same account-year limits.
- A development-signed build (Apple Development cert) uses the sandbox APNs host and `development` environment. Development profiles also expire in a year. Simpler: one account, one profile type. `[INFERENCE]`
- TestFlight is not used (no App Store Connect app record); if it were, builds expire after 90 days. `[UNVERIFIED]` here.

## Q8. Shared persistence between app and extensions
- Share data via an App Group container (`FileManager.containerURL(forSecurityApplicationGroupIdentifier:)`). The NSE writes the received message; the app reads it.
- `0xdead10cc`: iOS kills a process that holds a file lock or SQLite lock while suspended. Fix: take background time before writing; in an extension use `ProcessInfo.beginActivity(options:reason:)`: https://developer.apple.com/documentation/xcode/sigkill
- TN2408: https://developer.apple.com/library/archive/technotes/tn2408/_index.html
  - DELETE-journal databases die instantly if suspended while open. WAL databases are only killed when a write transaction is open at suspension.
  - Extensions cannot use `beginBackgroundTask`. Avoid file coordination in extensions.
- GRDB sharing guide (the most complete reference): https://swiftpackageindex.com/groue/grdb.swift/v7.12.0/documentation/grdb/databasesharing
  - Use `DatabasePool` (WAL), persistent WAL, `busyMode = .timeout`, `observesSuspensionNotifications` (experimental) with `Database.suspendNotification`/`resumeNotification`, and Darwin notifications as the cross-process "something changed" signal.
  - Its authors say sharing a database on iOS is "extremely difficult... almost impossible to test", and suggest plain files or IPC first.
- File protection: default is applied automatically if you set none (levels listed at https://developer.apple.com/documentation/uikit/encrypting-your-app-s-files ). Set explicitly `completeUntilFirstUserAuthentication`, which is readable after the first unlock until reboot: https://developer.apple.com/documentation/foundation/fileprotectiontype/completeuntilfirstuserauthentication . Pushes that arrive before first unlock after a reboot cannot write to `complete`-protected files.
- Real-world 0xdead10cc around notification taps: GitHub Zeitgleich/TeamCraft #2528 and #2179 (anecdotal, iOS 27.2.1).
- SwiftData/Core Data in extensions: Apple's sample shares one store via App Group (https://developer.apple.com/documentation/coredata/adopting-swiftdata-for-a-core-data-app), but `ModelContainer` creation across two processes has known failure modes (https://scottdriggers.com/blog/swiftdata-modelcontainer-creation-crash). NSE-specific guidance: `[UNVERIFIED]`.
- ntfy's own iOS app hit this class of bug (list not refreshing after NSE writes): https://docs.ntfy.sh/known-issues/
- Recommendation:
  1. SQLite (GRDB) in WAL mode in the App Group, with `completeUntilFirstUserAuthentication`, short transactions, no write open at suspension, `beginActivity` in the NSE, `beginBackgroundTask` in the app, Darwin notification to refresh the UI.
  2. Simpler fallback if risk feels high: one small JSON file per message (atomic write, name = ntfy message id) in an App Group "inbox" folder; the app imports and deletes them. No locks to hold at suspension. `[INFERENCE]`
  3. Either way, the server is the source of truth: on every foreground, fetch `since=<last id>` and de-duplicate by ntfy `id`.

## Q9. ntfy facts (docs.ntfy.sh, read 2026-12-10)
Versions: https://docs.ntfy.sh/releases/ - server v2.38.4 (Dec 8, 2026), Android 1.25.2, iOS app v1.7.0 (May 30, 2026).

Subscribe JSON message: https://docs.ntfy.sh/subscribe/api/#json-message-format
- Fields: `id`, `time`, `expires`, `event` (`open`, `keepalive`, `message`, `message_delete`, `message_clear`, `poll_request`), `topic`, `sequence_id`, `message`, `title`, `tags`, `priority`, `click`, `actions`, `attachment{name,url,type,size,expires}`.
- The documented subscribe schema does not list `icon` or `markdown`, so the relay should read them from the publish side only if it needs them. Whether the stream carries them: `[UNVERIFIED]`.
- Endpoints `/json`, `/sse`, `/raw`, `/ws`; up to 150 topics per subscription.
- Params: `poll`, `since` (duration, unix time, message ID, `all`, `latest`), `scheduled`. Filters: `id`, `message`, `title`, `priority` (any), `tags` (all).
- Replay is capped at 10 MB per topic (header `X-Messages-Truncated`), and replayed bytes count against the daily bandwidth (429).

Publish JSON (POST to the root URL): https://docs.ntfy.sh/publish/#publish-as-json
- `topic` (required), `message`, `title`, `tags`, `priority`, `actions`, `click`, `attach`, `markdown`, `icon`, `filename`, `delay`, `timezone`, `email`, `call`, `sequence_id`.

Priorities: https://docs.ntfy.sh/publish/#message-priority
- 5 max, 4 high (vibration, pop-over), 3 default, 2 low (no sound), 1 min (under the fold). Android-centric wording; no iOS mapping.

Tags: tags matching an emoji short code become emoji in the title: https://docs.ntfy.sh/emojis/

Per-platform support as stated in the docs (https://docs.ntfy.sh/publish/):
- Icons: Android only (JPEG or PNG, cached 24 h).
- Markdown: Android and web only.
- Update/clear/delete by sequence ID: Android and web only.
- Action buttons: Android, iOS, web. `broadcast` is Android only.
- Inference: Pulser has to do these itself, since iOS ntfy app does not. `[INFERENCE]`

Actions: https://docs.ntfy.sh/publish/#action-buttons
- Max 3. Types `view` (`label`, `url`, `clear`), `http` (`method` default POST, `headers`, `body`, `clear`; `clear` only on success), `copy` (`value`), `broadcast` (`intent`, `extras`).
- Pulser should send `http` actions from the app/extension and report failures to the user (a failed HTTP action is silent otherwise).

Update/clear/delete: https://docs.ntfy.sh/publish/#updating-deleting-notifications
- Update: publish with the same sequence ID. Clear: `PUT /<topic>/<sequence_id>/clear` (also `/read`). Delete: `DELETE /<topic>/<sequence_id>`.
- Server keeps messages append-only and emits `message_clear` and `message_delete` events. The relay can turn these into a push that removes the delivered notification (`removeDeliveredNotifications`) via a data-bearing alert, but the clear needs the app/NSE to run; no guaranteed way to remove a notification remotely without an app launch. `[INFERENCE]`

Auth: https://docs.ntfy.sh/publish/#authentication
- Basic, Bearer token (`tk_...`), `auth` query parameter (base64 Basic). Use HTTPS.
- Access control: https://docs.ntfy.sh/config/#access-control - `auth-default-access` (`read-write`, `read-only`, `write-only`, `deny-all`), roles admin/user, anonymous user `*`, topic patterns with `*` only, tokens via `ntfy token`.

Limits: https://docs.ntfy.sh/publish/#limitations
- Message 4,096 bytes, title 1 KB, tags 512 bytes, attachments 15 MB default, 500 MB per day per visitor. Longer text becomes an attachment.

Official iOS design: https://docs.ntfy.sh/config/#ios-instant-notifications
- Self-hosted server sets `upstream-base-url`. It forwards only a `poll_request` (topic = SHA256 of the topic URL) to ntfy.sh, which pushes a generic "New message" to the phone; the app then polls the self-hosted server for the real content. Without it delivery "can take hours".
- Known issues: https://docs.ntfy.sh/known-issues/ - list not refreshing after NSE writes, `base-url` mismatch, "New message" shown when the phone cannot reach the server.
- Pulser improves on this by having the relay push full content directly (4 KB), with a poll as backup.

## Surprises / recent changes
1. Filtering entitlement form lists four use cases only (encrypted messaging, earthquake, education, healthcare): https://developer.apple.com/forums/thread/854149 [SNIPPET]. A DIY ntfy client probably cannot get silent suppression. Quiet = `passive`, or do not push.
2. Apple's only documented OTA install flow is for in-house (Enterprise) profiles: https://support.apple.com/guide/deployment/distribute-proprietary-in-house-apps-depce7cefc4d/web . Ad hoc OTA is practice, not documented.
3. Xcode renamed export methods ("Release Testing", "Debugging", Device Hub): https://developer.apple.com/documentation/xcode/distributing-apps-to-your-development-devices
4. ntfy server 2.38.4 supports update/clear/delete by sequence ID, but the iOS app does not: https://docs.ntfy.sh/publish/
5. Icons and markdown are Android/web only in ntfy: same page.
6. Time Sensitive can be switched off per app and is user-controlled in each Focus: https://support.apple.com/guide/iphone/change-notification-settings-iph7c3d96bab/ios
7. Critical Alerts are explicitly an Apple-issued special entitlement: https://developer.apple.com/documentation/usernotifications/unauthorizationoptions/criticalalert
8. JWT rule is stricter than many libraries assume: refresh between 20 and 60 minutes, else 429 or 403: UN/establishing-a-token-based-connection-to-apns

## Open risks for a 100% reliability claim
1. APNs has no delivery guarantee; ordering is not guaranteed; only one message stored per device when offline (UN/sending-notification-requests-to-apns). Mitigation: unread reconciliation by `since=<last id>` on every launch and foreground; show "last synced" in the app. A "100%" claim is only defensible as "nothing lost once you open the app".
2. Burst: two quick messages while the phone is off can collapse to one. Mitigation: the relay sends a count and the app fetches the rest.
3. NSE has ~30 s and a reported 24 MB limit; if it fails, the original payload is shown. Mitigation: the relay's payload must be complete and correct without the NSE.
4. Silent suppression is probably unavailable (Q2). Mitigation: passive level plus no sound.
5. Critical Alerts are unlikely for this app type (Q5). Time Sensitive can be turned off by the user per app and Focus; the mute switch still silences Time Sensitive. Mitigation: in-app health check ("last push received", test push button).
6. Sideload profile expires within a year and the app then stops launching; 100-device limit is not a problem here. Mitigation: calendar reminder, CI workflow that rebuilds and reinstalls monthly (Q7).
7. Device token changes (restore, reinstall) and 410 responses: the app must re-register the token with the relay at every launch (Q1) and the relay must drop dead tokens. Wrong environment (sandbox token on production host) gives 400 BadDeviceToken.
8. JWT/connection handling in the relay: a stuck connection or an expired JWT silently stops all pushes. Mitigation: monitor 403/429, rotate JWT every ~40 min, reconnect on GOAWAY, send a heartbeat push.
9. `0xdead10cc` and NSE write failures can lose messages or crash the app on tap. Mitigation: WAL plus `beginActivity`, or file-per-message inbox; the server remains the source of truth.
10. File protection before first unlock after reboot: NSE may not read/write `complete` files. Use `completeUntilFirstUserAuthentication` and keep a minimum payload in the alert itself.
11. Not confirmed: Communication Notifications, Time Sensitive, or ad hoc `production` APNs host behaviour in a sideloaded build. Run one real-device test of each before claiming anything.
12. Relay itself is a single point of failure (server, Cloudflare, power). Mitigation: relay uptime monitoring and a dead-man alert from a second channel.
