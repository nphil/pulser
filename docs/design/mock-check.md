# Mock check (phase 3)

Mock on the left, CI screenshot (artifact `screens`, run 48888533349/48889639274 era code, then fixed in run 48895108808) on the right.
Side-by-sides (dark, Rosé Pine): `docs/design/mock-check/dark-*.png`. Light pairs were compared by eye the same way; the light mock board was not re-cropped into files.

Status: Match / Close / Differs. "Differs" rows marked FIXED were changed in run 48895108808 and are NOT yet re-looked at in a screenshot (the pairs above are from before the fixes).

| Screen | Item | Status | Note |
|---|---|---|---|
| Inbox | Layout/order | Match | summary, filter, TODAY, cards, bundle |
| Inbox | Large title weight | Differs, FIXED | looked thin; variable-font weight now set by trait. Run 48895108808 title still looks light: re-check |
| Inbox | Summary line size | Differs, FIXED | now a 15 pt row, not the small system subtitle |
| Inbox | Filter: count on All | Differs, FIXED | mock has none; counts are neutral |
| Inbox | TODAY trailing count | Differs, FIXED | removed |
| Inbox | Priority pills | Differs, FIXED | bolt / double chevron like the mock |
| Inbox | Meta "Uptime · now" | Differs, FIXED | dot added |
| Inbox | Bundle row | Differs, FIXED | chevron right; slivers removed (mock has none) |
| Inbox | Channel icons | Differs, FIXED | fixture bug (all bells) |
| Inbox | Top-right filter + "..." pill | Differs | only "..." built (no filter button) |
| Inbox | Tab bar | Close | stock iOS 27 bar: search sits inside the bar, icons filled; mock shows a separate round search button |
| Inbox | Card radius 24, inset 16, gaps 12, tile 40/12 | Match | by construction (tokens) |
| Channels | Subtitle, ALL CHANNELS count, badge colour, name size | Differs, FIXED | |
| Channels | Pinned tiles | Close | fixture now pins 2 like the mock |
| Channel | Meta shows channel name | Differs, FIXED | |
| Channel | Chips copy | Differs | mock "High and urgent / Breaks through Focus", ours "Alerts on / All read" |
| Customise | Done accent fill, tile backgrounds, alert-like preview | Differs, FIXED | |
| Customise | 12 colours vs mock 8 | Differs | ours is the full palette |
| Appearance | Large title + subtitle | Differs, FIXED | |
| Lock screen | Communication-style alert | Not checkable | only on a device |

Open defect: the Search tab shows no search field (UI tour fails at "The search field did not appear"; the only failing test in run 48895108808). Likely the search field is not attached to the tab's stack. Fix next.
Not sampled: hex values of backdrop/card/rim (no pixel sampling was done).
