# Pulser

An iPhone notification app for nphil's self-hosted ntfy server, with a relay inside HomeLabber that sends to Apple directly
(no ntfy.sh, no Google). "Pulser" is a working name: it lives in one file and must stay easy to change.

**Status (2026-12-12): WP0.1 to WP3.6 written** (phase 3: theme runtime, design system, all main screens; screenshots in the CI artifact `screens`,
`docs/design/mock-check.md`). WP3.7 (QR first run) and WP3.8 are next. Nothing has run on a phone yet. See `docs/HANDOFF.md`.

**Reachability:** since 2026-12-10 the ntfy server (`ntfy.nateshome.net`) is internal-only, like HomeLabber: both answer only on
the home LAN and over Tailscale. Away from home the phone gets its alerts through Apple and nothing else (`docs/PLAN.md` section 3).
Do not re-publish either address; that is nphil's decision.

## Read first

1. `docs/PLAN.md`: decisions, specifications, work packages in order, gates. Execute it one package at a time.
2. `docs/research/marquee-ios.md`: how an iPhone app is built here with no Mac (CI, tests, screenshots, house rules).
3. `docs/research/ntfy-ios.md`: what is ported from ntfy's app and how ntfy's server behaves.
4. The other files in `docs/research/` when a work package names them.

## What is here now

| Path | What |
|---|---|
| `docs/PLAN.md` | the plan |
| `docs/ARCHITECTURE.md`, `docs/HANDOFF.md` | how the code is laid out now; what is done, in flight, untested |
| `Config/Brand.xcconfig`, `project.yml` | display name and fixed identifiers; XcodeGen project |
| `App/`, `NotificationService/`, `Shared/`, `UITests/` | the app, the extension (opens sealed pushes), code compiled into both, the first-run UI test |
| `Packages/InboxCore`, `Packages/InboxStore` | pure Swift logic (Linux-testable); GRDB database, sync engine, registration and attachment coordinators |
| `App/Theme`, `App/DesignSystem`, `App/Screens`, `App/Models`, `docs/DESIGN.md` | themes, design system, every screen, card models; the look and its rules |
| `tools/check_brand.py` | fails if the brand word appears outside the allowlist |
| `.github/workflows/`, `.gitea/workflows/` | Mac build (GitHub) and Linux checks (forge) |
| `docs/research/` | seven evidence files behind the plan (read-only reference) |
| `docs/design/mocks/` | the approved look: dark and light boards, a four-theme strip, icon options |
| `docs/design/helmarr-reference/` | two screenshots of the app whose backdrop and cards nphil likes |
| `Design/AppIcon/*.svg` | three icon concepts; **nphil chose Beacon** (`icon-beacon.svg`) |
| `Resources/themes.json` | the 40 themes nphil chose (20 dark, 20 light, popular palettes); passes `tools/check_themes.py` |
| `tools/check_themes.py`, `tools/build_themes.py` | contrast gate and the builder that produced the draft |
| `tools/mock/` | generator for the mock boards (static HTML rendered with headless Chromium) |

## Build, test, push

- Swift 6.2 is at `~/toolchains/swift/usr/bin` (add to `PATH`). Before every push touching the package:
  `swift test --package-path Packages/InboxCore --scratch-path $CODY_SCRATCH/inboxcore-build`, then delete that scratch dir.
  `InboxStore` needs the sqlite3 headers to test on Linux; CI tests it on the Mac. Without root, fetch `libsqlite3-dev` and `libsqlite3-0` with
  `apt-get download` into `$CODY_SCRATCH/sq`, extract them (`dpkg -x`), then
  `CPATH=$S/inc LIBRARY_PATH=$S/lib LD_LIBRARY_PATH=$S/lib swift test --package-path Packages/InboxStore --scratch-path $CODY_SCRATCH/store-build` (S = that folder).
- TestFlight: `gh workflow run testflight.yml -R nphil/pulser -f ref=main -f upload=false|true` (only with nphil's go-ahead for upload; `docs/HANDOFF.md`).
- App icon: `python3 tools/make_app_icon.py` regenerates `Resources/Assets.xcassets` from `Design/AppIcon/icon-beacon.svg` (needs Chromium + Pillow).
- Gates: `python3 -B tools/check_themes.py Resources/themes.json` and `python3 -B tools/check_brand.py`.
- iOS compiles happen only in GitHub Actions (`ios.yml`: `core`, then `app` (uploads `App-ipa`, unsigned, no entitlements) and `ui`
  (simulator UI test; screenshots in artifact `screens`)). UI tests launch the app with `-fakeServer YES`; add a screen by adding a `snap("NN-name")` step to `UITests/`.
- **Two remotes, every push goes to both:** `git push origin main && git push github main`
  (`origin` = NateForge `nphilip89/pulser`, `github` = private `nphil/pulser`, builds only). Never push while a `main` run on GitHub is running.

## Rules

- Follow `docs/PLAN.md` section 0. Keep `docs/HANDOFF.md` current once work starts.
- No Mac exists: every iOS compile is a CI run. Batch changes, read the whole failure, fix everything, push once.
- Decisions go in `Packages/InboxCore` as pure functions with a Linux test; views and the extension only perform effects.
- No raw colours, sizes or the brand name in views or code: theme roles, tokens and `Config/Brand.xcconfig` only.
- Nothing secret in the repo, logs, docs or memory: no tokens, keys or message text.
- Anything about real pushes, Focus, buttons, sound or frame rate is proven on nphil's phone and recorded in
  `docs/DEVICE-TEST.md`; never claimed from CI.
- Signed device builds, HomeLabber releases and changes to the ntfy server each need nphil's OK at the time.
- A change to how something works is finished only when the docs listed in `docs/PLAN.md` section 12 say so.
- **Batch everything (nphil's standing wish: efficient token use).** Read what a work package needs in one pass, make all its
  edits together, run its checks once at the end, and push once. Ask nphil grouped questions in one form, not one at a time
  (steps he must perform himself are still given one action at a time). Report once per work package, briefly.

## UI tests and screenshots (phase 3)

- `-fakeServer YES -fixtures YES` launches a paired phone with the mock-like messages (`App/Testing/Fixtures.swift`). Theme: `-theme.matchSystem NO -theme.fixedMode dark|light -theme.dark <id> -theme.light <id>`. States: `-fakeOffline`, `-fakeLoading`, `-fakeStoreProblem`, `-fakeIncomplete`, `-fakePermissionDenied`. Large text: `-UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityL`.
- To snap a new screen: give it accessibility ids, then add steps to `tour` in `UITests/Support.swift` (`snap("\(prefix)-NN-name")`). `ScreenshotTests` runs it in the two default themes, `AccessibilityScreenshotTests` with large text and Increase Contrast (CI switches it on in the simulator).
- `ThemeGalleryTests` launches once per theme in `Resources/themes.json` and snaps the Inbox (`gallery-<id>`). Shots are the `screens` artifact: `gh run download <id> -n screens -R nphil/pulser`.
