# Handoff

## Done
- WP0.1 skeleton, licences, brand gate, CI workflows. WP0.2 Swift 6.2.3 at `~/toolchains/swift`; InboxCore tests pass locally.
- Both remotes exist and hold the same history.

- WP0.3 build half: probe app + extension, Beacon app icon (`tools/make_app_icon.py`), `.github/workflows/testflight.yml`.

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
- Everything on a real phone: push token, keychain and App Group sharing, communication style, icon cropping.
- `altool` validate/upload route and automatic signing on the runner: first proven by the first dry run (see In flight).

## Next
- WP0.3 on the phone: install the TestFlight build, send a push by hand (token from the app), record the result in `docs/DEVICE-TEST.md`.
