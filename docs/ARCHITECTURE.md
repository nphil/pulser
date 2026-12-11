# Architecture (as built)

Skeleton stage: structure is in place, behaviour is not. Target layout and intent: `docs/PLAN.md` section 5.

## Targets (`project.yml`, XcodeGen; the `.xcodeproj` is generated in CI and never committed)

- `App`: SwiftUI app, iOS 27, iPhone only, Swift 6 with complete strict concurrency. Product name is `BRAND_NAME`; module name is `App`.
  Shows the display name read from its Info.plist. Embeds `NotificationService`.
- `NotificationService`: `app-extension` (`com.apple.usernotifications.service`), currently delivers content unchanged.
- `Shared/`: compiled into both targets (placeholder).
- Entitlements (push, time-sensitive, communication, App Group, keychain group) are declared in `project.yml`; the unsigned CI build
  passes `CODE_SIGN_ENTITLEMENTS=""`. Generated `Info.plist` and `.entitlements` files are gitignored.

## Packages

- `Packages/InboxCore`: Foundation only, tests run on Linux and macOS (`swift test`).
- `Packages/InboxStore`: GRDB (pinned exact 7.12.1) and `InboxCore`.

## Where identifiers live

Only `Config/Brand.xcconfig`: `BRAND_NAME` (shown on the phone, free to change) and the fixed identifiers (bundle id, extension id,
App Group, keychain group, URL scheme, team id value). `project.yml` reads them as build settings. `tools/check_brand.py` fails CI
if the brand word appears elsewhere (allowlist in the script). The `app` CI job checks the built app's `CFBundleDisplayName`
equals `BRAND_NAME`, which is how a rename is proven.

## CI

- GitHub `ios.yml`: `core` (both gates, `swift test` for both packages), `app` (unsigned Release build, IPA with the extension, artifact `App-ipa`).
- Forge `checks.yml`: both gates, plus `swift test` for InboxCore in a `swift:6.2` container (informative; see `docs/HANDOFF.md`).
