# Device tests

Results from nphil's iPhone. Anything not listed here is untested on hardware.

| # | Check | Pass criterion | Result |
|---|---|---|---|
| P1 | TestFlight install of the probe (0.1.0 build 104) | installs and opens | **Pass** 2026-12-11 |
| P2 | Notification permission and Apple token | permission granted, token shown | **Pass** 2026-12-11 |
| P3 | App and extension share the keychain item and the App Group file | both "yes" after a push | **Pass** 2026-12-11 13:11 |
| P4 | Push to the **locked** phone through Apple's production service (Push Notifications Console, `mutable-content: 1`, `time-sensitive`) | arrives | **Pass** 2026-12-11 13:11, labelled "TIME SENSITIVE", grouped by iOS 27 under "Priority Notifications" |
| P5 | Communication-style alert with the channel picture | the picture replaces the app icon | **Pass**: picture cropped to a circle, the app icon as a small badge on its lower right, sender name "Probe" shown in place of the title |
| P6 | Pushed title kept | title visible | **Fail (by design of iOS)**: the sender name replaces the title. Handled in PLAN 5.7 (title folded into the body) |
| P7 | A second upload arrives as an automatic update with data kept | new build installs by itself, probe data still there | untested (next upload) |
| P8 | The partner installs from TestFlight | installs | untested (invite pending) |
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

Signing key backup: nphil saved the key, both App Store Connect keys and the certificate in Vaultwarden ("Apple developer keys", 2026-12-11); the server and NAS copies of the key were deleted. The only other working copy is the GitHub secret `DIST_CERT_P12`.

## Delivery through the relay (HomeLabber 1.33.0, Pulser build after WP1.3), 2026-12-11

| # | Check | Result |
|---|---|---|
| R1 | Pairing with a one-time code, registration, "Send a test" while locked | **Pass** 16:17: arrived, opened on the phone (sealed), relay → Apple in 207 ms |
| R2 | Real ntfy messages on `beastnas-server` (priorities 5, 3, 2) | **Pass**: relay → Apple in 64–67 ms each |
| R3 | Urgent (5) breaks through Do Not Disturb | **Fail, then pass.** First try all three were held ("While in Do Not Disturb"): the Focus had Time Sensitive Notifications **off**. After nphil turned it on, a new urgent message showed on the locked screen labelled TIME SENSITIVE under "Priority Notifications". The communication-style alert does not block it. First run must tell the user to allow Time Sensitive in each Focus (PLAN 6.3) |
| R4 | Normal (3) and low (2) stay quiet during Do Not Disturb | **Pass** (held in "While in Do Not Disturb") |
| R5 | iOS notification summaries | iOS 27 summarised the stacked Pulser alerts into one italic line. Settings › Notifications › Pulser › Summarize Notifications can turn it off; Pulser's first run should mention it |
| R6 | Per-channel picture | not yet: every channel shows the default bell until the app writes channel avatars (phase 3) |

Gate G1 (urgent alerts break through Focus): **met**, with the Focus setting above.

## Phase 2 (data layer; all untested on hardware)

| # | Check | Pass criterion | Result |
|---|---|---|---|
| D13 | Open the app at home after a day of pushes | inbox holds every message once; status line says "Connected to home." | untested |
| D14 | Turn Wi-Fi off, send 3 messages, turn it on | pushes arrive away; after home the journal adds nothing twice | untested |
| D15 | Phone away from home (mobile data, no Tailscale) | away line shows; messages still arrive by push; no error banner | untested |
| D16 | Delete and clear on the sender side | message disappears (delete) or becomes read (clear) after next sync | untested |
| D17 | Add a channel that already has history | its last days appear; a very long history shows "older messages could not be loaded" | untested |
| D18 | Send a message with a 5 MB PDF at home | file downloads by itself; Open shows it in Quick Look; Save and Share work | untested |
| D19 | Send a 200 MB video; lock the phone | download continues in the background; finished when reopened | untested |
| D20 | File on a different site | does not download until tapped; no token sent | untested |
| D21 | Change a channel mute or priority rule away from home | "waiting for home" shows; after home the relay has it (status page) | untested |
| D22 | Turn notification permission off then on | relay registration follows within one foreground | untested |
| D23 | Delete the app and reinstall; pair with a new code | channels and recent history come back | untested |
| D24 | Live ntfy stream stays up 30 minutes idle, then a message | arrives within seconds without reopening | untested |

| D25 | Settings > Diagnostics > Measure scrolling on the phone, in Inbox and Channels with a long list | p95 <= 8.3 ms (120 Hz frame is 8.33 ms), no frame >= 50 ms, the first fling after opening a screen has no frame over 20 ms. CI runs a simulator version (`UITests/ScrollPerformanceTests`, 500 fixture messages; indicative only), the phone is the judge | untested |

## Build 106 on nphil's iPhone, 2026-12-12 (about 00:00)

| # | Check | Result |
|---|---|---|
| B1 | Catch-up of 7 days on 6 channels | **Pass** |
| B2 | Picture and text-file attachments arrive and show | **Pass** |
| B3 | Theme switch | **Pass** |
| B4 | D25 scrolling: 116-120 fps, p95 8.3 ms, severe frames 0, hitches 0-2.3 %, worst frames 28.4 and 28.8 ms | **Pass** except the clause "first fling <= 20 ms": two flings had one frame of about 29 ms (thumbnail decoding and masking on the main thread). Fixed in polish round 1 (below); to re-measure |
| B5 | Urgent breaks through Sleep focus, normal stays quiet (Sleep: Apps none, People: the partner only, Time Sensitive on) | **Pass** |

Polish round 1 (build after 106), to check on the phone:

| # | Check | Pass criterion | Result |
|---|---|---|---|
| P1 | Pair or add a channel that has history | the history is read (no unread dot, no count); only messages that arrive afterwards are unread | untested |
| P2 | Channels with no custom name | known topics show their friendly name and symbol (Media, Home, Backups ...); the alert shows the same name and picture | untested |
| P3 | Message with `**bold**` or a leading "..." | the card and the sheet show bold text, no asterisks, no leading dots | untested |
| P4 | Tap a picture in the message sheet | full screen on black; pinch and double-tap zoom; swipe down closes; Share at the top | untested |
| P5 | Message sheet | one Share (for the file), Copy for text; opens tall; no "You received a file" line next to a file | untested |
| P6 | Settings > Appearance | each tile shows that theme's backdrop, card, text and three colour swatches | untested |
| P7 | D25 again with Inbox pictures | first fling has no frame over 20 ms | untested |
| P8 | Settings > Diagnostics > Measure scrolling | each run reads like "Smooth - 120 fps - 0 stutters" with its numbers underneath | untested |

