# Handoff

## Done
- WP0.1 skeleton, licences, brand gate, CI workflows. WP0.2 Swift 6.2.3 at `~/toolchains/swift`; InboxCore tests pass locally.
- Both remotes exist and hold the same history.

- WP0.3 build half: probe app + extension, Beacon app icon (`tools/make_app_icon.py`), `.github/workflows/testflight.yml`.

- WP1.3 app spine (written without a Mac, proven only by CI and the vector tests; nothing of it has run on a phone): `InboxCore` logic
  (ids, planner, sealed push, ntfy wire, local policy, inbox items, relay DTOs) passes every vector in `Packages/InboxCore/Tests/Vectors`
  byte for byte on Linux; the extension opens the seal and builds the alert; the app pairs, registers, shows the list, "Send a test".
  First-run UI test with screenshots (artifact `screens`) runs in `ios.yml` job `ui` against the in-app fake server.
  Not yet: live ntfy stream and journal catch-up (WP2.3), database (WP2.2, the list is a JSON file for now), `http` buttons, background delete/clear,
  themes. The checks WP1.4 must do on the phone are rows D1 to D12 in `docs/DEVICE-TEST.md`.

- Pre-device review fixes: registration is one send at a time and rebuilt from current state before every send or retry; every keychain write in setup is checked (failure keeps setup open with the reason); no action headers or bodies in App Group files; "Send a test" matches the returned sequence number and a `-test` topic.

- Phase 2 data layer (WP2.1 to 2.4; Linux tests pass, the app side compiles only in CI; nothing has run on a phone):
  `InboxCore` has revisions (insert/replace/revive/tombstone/clear), bundling and day sections, hue maths, all ntfy event types, attachment rules,
  `SeqLedger`/`StreamPlan`/`JournalPlan` and `RegistrationPlan`/`RulesBuilder`. `InboxStore` (GRDB) holds the schema (migration `v1`), queries, FTS5 search,
  observation, retention and attachment state. Product `InboxSync` (same package) holds the `SyncEngine` (extension files, relay journal, ntfy poll for new
  topics, one live stream, receipts), the `RegistrationCoordinator` (registration with revisions, queued while the relay is unreachable) and the
  `AttachmentCoordinator`. The app plugs in the real network, folder, keychain and a background `URLSession` (`App/AppServices.swift`, `App/GatewayClient.swift`).
  UI is still plain: inbox with All/Unread/Important and search, channels with mute and lower-only priority rules, message detail with file state
  and Open/Save/Share, Settings (retention, auto-download), away line, "older messages missing" notes. Device rows P-D13 to D24 in `docs/DEVICE-TEST.md` are untested.
  Not yet: `http` buttons, background delete/clear from the extension, themes and the real design (phase 3).

- Phase 3 design (WP3.1 to 3.6; compiles and is screenshotted only in CI; nothing has run on a phone): the theme runtime (`App/Theme`, 40 themes from
  `Resources/themes.json`, two slots plus match-system, Increase Contrast and Reduce Transparency through `Theme.adjusted`), the design system
  (`App/DesignSystem`: tokens, Manrope titles, cached backdrop, cards with a lit rim, icon tiles, pills, chips, states, toasts, scroll telemetry) and every
  main screen (`App/Screens`: Inbox, Channels, one channel, Customise, Alert rules, message sheet with files, Search, Settings hub with seven pages).
  Pure decisions are in `InboxCore` (`ChannelColour`, `InboxLayout`, `Display`, `AlertRules`, `MarkdownBlocks`) with Linux tests. Channel pictures are
  re-rendered into `Avatars/<topic>.png` at 256 px by `AvatarRenderer.refresh`. `docs/design/mock-check.md` compares each screen with the mocks, row by row.
  Not yet: first-run QR setup (WP3.7), `http` buttons (WP4.1), PDF first-page thumbnails, the inbox filter icon of the mock.
  Device checks: custom picture on the next alert, Quick Look/Save/Share of a PDF, log, zip and big video, glass look under Increase Contrast and
  Reduce Transparency, scroll frame stats (Settings > Diagnostics > Measure scrolling), and the lock-screen communication-style alert.

- Phase 3 finish (CI run 48922354872 green, screenshots and scroll numbers from it): Search tab shows its field (UI test asserts it); large titles are SemiBold 34/40
  like the mock; every screen was measured against the mock in both themes (`docs/design/mock-check.md`, script `tools/mock/measure.py`, side-by-side images in
  `docs/design/mock-check/`); what still differs is listed there with reasons (thinner unread wash for contrast, stock sheet and tab bar, test set-up).
  120 fps work from the smooth-scroll note is in (`docs/DESIGN.md` Performance rules): CI prints the built Info.plist `CADisableMinimumFrameDurationOnPhone` (true),
  Equatable rows, `ImageCache` with prefetch, scroll flag, quantised chrome, one ticker that waits while scrolling, store/search/layout off the main thread.
  `UITests/ScrollPerformanceTests` flings Inbox and Channels with 500 fixture messages in its own CI step (artifact `scroll-perf`). Simulator numbers (60 Hz display, indicative only):
  Inbox 58 fps average (min 55), worst frame 83 ms, 2.5 % hitch time; Channels 58 fps (min 52), worst 95 ms, 2.1 %; Xcode printed only the clock metric,
  not scroll deceleration or hitch ratio (those need a phone). The phone check is D25 (p95 <= 8.3 ms, no frame >= 50 ms, first fling <= 20 ms), untested.

- Build 106 device test (2026-12-12, Nitin's iPhone, `docs/DEVICE-TEST.md` B1-B5): catch-up, attachments, themes, Focus break-through pass; scrolling is
  116-120 fps, p95 8.3 ms, no severe frame, but two flings had a ~29 ms frame, so D25's "first fling <= 20 ms" is not met.

- Polish round 1 (CI run 48941286844 (green); nothing of it has run on a phone yet, rows P1-P8): history imported by `SyncEngine` is stored read (`InboxStore.apply(historyIsRead:)`,
  cutoff = channel `addedAt` - 120 s, so only later messages are unread; existing unread rows are untouched, use "mark all read");
  `InboxCore/ChannelDefaults` gives known and unknown topics a friendly name, symbol and hue (stored at channel creation and by migration `v2-channel-defaults` for
  uncustomised rows; the name stays NULL so `displayName` resolves it; `SnapshotWriter` re-draws the alert avatar when the look changed, so the extension shows the same);
  `MessageText` cleans previews (leading "...", Markdown marks, whitespace) and hides ntfy's "You received a file" line next to a file; cards render inline
  Markdown, the sheet always uses `MarkdownView`; pictures open in `ImageViewer` (full screen, zoom, swipe to close, Share); the sheet has one Share (the file) and
  Copy, opens at large; theme tiles are pre-rendered bitmaps (`ThemeSwatch`); card thumbnails are cropped and rounded off the main thread by `ImageCache`
  (`Request.frame/radius`, fixed 160 pt slot, prefetch of the first 60 cards); Diagnostics shows `ScrollSummary` (verdict, fps, stutters, numbers underneath); the channel
  page header shows topic and host as small plain text. Perf fixtures now include picture messages. Simulator scroll numbers: 8 Inbox runs 53-60 fps, worst frame 77.6 ms (baseline before: 58 fps, worst 83 ms, 2.5 % hitches), 8 Channels runs 56-60 fps, worst 96.5 ms; the shared CI simulator is noisy and cannot show the phone's 29 ms frame, so D25 P7 on the phone decides. Screenshots: artifact `screens` of that run.

## Repository visibility (temporary)
GitHub `nphil/pulser` is PUBLIC for now, by Nitin's choice, so the CI Mac minutes are free. When development is done, make it private again:
`gh api -X PATCH repos/nphil/pulser -f visibility=private`. NateForge (`origin`) stays private. Never commit secrets; the repo holds none.

## In flight
- Build 104 (0.1.0) is uploaded and processed (VALID) in App Store Connect, uploaded 2026-12-11 with Nitin's go-ahead. Next: install it from TestFlight on his phone and run the push test.

## How to ship a TestFlight build (needs Nitin's go-ahead each time)
`gh workflow run testflight.yml -R nphil/pulser -f ref=main -f upload=false` archives, exports and verifies the IPA
(signatures, entitlements incl. `aps-environment` production) and asks Apple to validate it; `-f upload=true` also uploads.
Build number = run number + 100; version = newest `vX.Y.Z` tag's patch + 1 (0.1.0 with no tag). Secrets: `ASC_KEY_ID`,
`ASC_ISSUER_ID`, `ASC_KEY_P8` (Admin key; xcodebuild makes the App Store profiles with `-allowProvisioningUpdates`),
`DIST_CERT_P12`, `DIST_CERT_PASSWORD`. The probe in the app writes a challenge to the shared keychain, `Snapshot/probe.json`
and `Avatars/probe.png`; the extension (any push with `mutable-content`) reads them, builds the communication-style alert
and writes `Events/probe-<ms>.json`, which the app shows. Keychain queries leave the access group unset on purpose: the
default is the first `keychain-access-groups` entry, the shared group.

`gh workflow run asc-builds.yml -R nphil/pulser` lists the newest builds and their processing state (read-only; read the run log).
The export step retries three times because Apple's profile requests time out now and then. A new orientation rule applies: all four
`UISupportedInterfaceOrientations` are required even for an iPhone-only app (error 90474).

## Export compliance
`ITSAppUsesNonExemptEncryption` is `false` in the app's Info.plist. Reasoning: the app only uses the system's HTTPS
(URLSession) and Apple CryptoKit AES-GCM to protect its own data. Apple says to set `NO` when the app "only uses forms of
encryption that are exempt from export compliance documentation requirements", and calls encryption built into the OS
(HTTPS via URLSession) typically exempt (https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations,
https://developer.apple.com/documentation/bundleresources/information-property-list/itsappusesnonexemptencryption).
Caveat for Nitin: the same page says an app with exempt encryption might still owe the US government a year-end
self-classification report (https://www.bis.doc.gov/index.php/policy-guidance/encryption/4-reports-and-reviews/a-annual-self-classification);
he is responsible for that claim. If he decides the sealed pushes are not exempt, set the key to `true` and add the code Apple issues.

## Untested
- Forge `swift:6.2` step: image pulls; checkout is a plain clone (no Node in the image). Verified green on the forge (run 4205), so it is required.
- Phase 2 on a phone: live stream keepalive, journal catch-up at home, background downloads, Quick Look/Files/Share, reinstall keeping channels.
- Everything on a real phone: push token, keychain and App Group sharing, communication style, icon cropping.
- `altool` validate/upload route and automatic signing on the runner: first proven by the first dry run (see In flight).

## Next
- WP0.3 on the phone: install the TestFlight build, send a push by hand (token from the app), record the result in `docs/DEVICE-TEST.md`.
