# Device tests

Results from Nitin's iPhone. Anything not listed here is untested on hardware.

| # | Check | Pass criterion | Result |
|---|---|---|---|
| P1 | TestFlight install of the probe (0.1.0 build 104) | installs and opens | **Pass** 2026-12-11 |
| P2 | Notification permission and Apple token | permission granted, token shown | **Pass** 2026-12-11 |
| P3 | App and extension share the keychain item and the App Group file | both "yes" after a push | **Pass** 2026-12-11 13:11 |
| P4 | Push to the **locked** phone through Apple's production service (Push Notifications Console, `mutable-content: 1`, `time-sensitive`) | arrives | **Pass** 2026-12-11 13:11, labelled "TIME SENSITIVE", grouped by iOS 27 under "Priority Notifications" |
| P5 | Communication-style alert with the channel picture | the picture replaces the app icon | **Pass**: picture cropped to a circle, the app icon as a small badge on its lower right, sender name "Probe" shown in place of the title |
| P6 | Pushed title kept | title visible | **Fail (by design of iOS)**: the sender name replaces the title. Handled in PLAN 5.7 (title folded into the body) |
| P7 | A second upload arrives as an automatic update with data kept | new build installs by itself, probe data still there | untested (next upload) |
| P8 | Isabel installs from TestFlight | installs | untested (invite pending) |

Signing key backup: Nitin saved the key, both App Store Connect keys and the certificate in Vaultwarden ("Apple developer keys", 2026-12-11); the server and NAS copies of the key were deleted. The only other working copy is the GitHub secret `DIST_CERT_P12`.
