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
| D1 | Push arrives on the locked phone, sealed (relay test button) | alert shows the real text, not "New notification" | untested |
| D2 | Channel picture on lock screen, banner and Notification Center | per-channel coloured tile with glyph on all three | untested |
| D3 | Title folded into the body; sender name is the channel; no second "subtitle" line | title text once, in the body | untested |
| D4 | Several alerts from one channel | stack into one group per channel | untested |
| D5 | Priority 4 and 5 under a Focus | time-sensitive alert breaks through; 4 and 5 differ as planned | untested |
| D6 | Priority 1 and 2 | arrive silently | untested |
| D7 | Phone restarted, push before first unlock | "New notification" is shown, text repaired after unlock | untested |
| D8 | Relay restarted, then a push | registration survives or the app re-registers on opening | untested |
| D9 | App force-quit, then a push | alert still arrives; opening the app imports it | untested |
| D10 | Two different button sets, tap a button from a cold start | right buttons per alert; `view` opens the link, `copy` copies | untested |
| D11 | Time from relay send to alert on the phone (home and away) | recorded in seconds | untested |
| D12 | Away from home: status line, then back home | "Away from home" line, then history and registration catch up | untested |

Signing key backup: Nitin saved the key, both App Store Connect keys and the certificate in Vaultwarden ("Apple developer keys", 2026-12-11); the server and NAS copies of the key were deleted. The only other working copy is the GitHub secret `DIST_CERT_P12`.

## Delivery through the relay (HomeLabber 1.33.0, Pulser build after WP1.3), 2026-12-11

| # | Check | Result |
|---|---|---|
| R1 | Pairing with a one-time code, registration, "Send a test" while locked | **Pass** 16:17: arrived, opened on the phone (sealed), relay → Apple in 207 ms |
| R2 | Real ntfy messages on `beastnas-server` (priorities 5, 3, 2) | **Pass**: relay → Apple in 64–67 ms each |
| R3 | Urgent (5) breaks through Do Not Disturb | **Fail, then pass.** First try all three were held ("While in Do Not Disturb"): the Focus had Time Sensitive Notifications **off**. After Nitin turned it on, a new urgent message showed on the locked screen labelled TIME SENSITIVE under "Priority Notifications". The communication-style alert does not block it. First run must tell the user to allow Time Sensitive in each Focus (PLAN 6.3) |
| R4 | Normal (3) and low (2) stay quiet during Do Not Disturb | **Pass** (held in "While in Do Not Disturb") |
| R5 | iOS notification summaries | iOS 27 summarised the stacked Pulser alerts into one italic line. Settings › Notifications › Pulser › Summarize Notifications can turn it off; Pulser's first run should mention it |
| R6 | Per-channel picture | not yet: every channel shows the default bell until the app writes channel avatars (phase 3) |

Gate G1 (urgent alerts break through Focus): **met**, with the Focus setting above.
