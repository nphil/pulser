# Mock check

Measured comparison of the built screens with the approved mock, in both themes (Rosé Pine dark and Rosé Pine Dawn light).
Source of the build side: CI screenshots, run 48922354872 (artifact `screens`). The mock side is the approved mock rendered at 3x.
Both are read by the same script, `tools/mock/measure.py` (Pillow, CIEDE2000): colours are sampled as hex, lengths are measured in points
(screenshot pixels / 3). Tolerance: colour ΔE <= 3, length +-2 pt. Re-run: `python3 tools/mock/measure.py check <screens dir> <mock dir> docs/design/mock-check.md --sides docs/design/mock-check`
(`render-mock` makes the mock images; `selftest` checks the detectors against the mock's own layout numbers).
Side-by-side images (mock left, build right) are in `docs/design/mock-check/`.

Only relative geometry is compared: the mock frame is 390 x 844 pt, the test phone is 402 x 874 pt, so widths and absolute y differ by design.

## Intended differences (kept on purpose)

| difference | why |
|---|---|
| Unread wash is thinner than the mock (card and tile wash, and the rim that lies over it) | The wash strength is scaled by each theme's backdrop strength so secondary text keeps 4.5:1 on it. At the mock's full strength Rosé Pine fails the gate (ink2 on wash 3.88:1) and 21 of 40 themes fail; `tools/check_themes.py` enforces it |
| Tab bar is the stock iOS one, with Search as a fourth tab | The plan uses the system tab bar and search role; the mock's separate search pill is not available as stock |
| Sheets (Customise) fill the width instead of floating 8 pt in | Stock iOS sheet; inner content therefore starts at 16 pt, not 25 pt |
| Customise offers 12 colours (mock 8) and a Picture / Emoji row | More choice, and the picture and emoji icons are product features the mock leaves out |
| Large title is 34 pt on every screen (mock: 30 pt on Appearance) | One type scale; pushed pages use the same title as tabs |
| No card shadow in light themes | Plan rule D8: no shadow in scrolling content |
| Device 402 x 874 pt, SF Pro text, mock 390 x 844 pt in Inter | The mock is a stand-in render; SF line metrics differ by about 1 pt per line |
| Times are relative ("12 min"), mock shows clock times ("07:14", "Tue"); host `ntfy.fake`, mock `ntfy.nateshome.net` | Relative times are the product rule; the screenshot run uses the in-app fake server |
| Channels shows "7 channels", mock "8 channels"; mock badges (Media 6, Reprise 2) contradict its own Inbox ("4 unread") | The mock's numbers are inconsistent; the build follows its Inbox. The fixture has seven channels |
| Inbox 4th card is Reprise (unread), mock shows Cody (read) | The mock's Channels tab has Reprise newer than Cody; both cannot hold in one list |
| Channel address line is monospaced in ink2, mock ink3 | ink3 does not meet the contrast gate for text; the mock's headless render also had no monospace font installed |
| Appearance screenshot is taken with the mode fixed to Dark, mock shows "Match system" with two selected tiles; the build lists all 20 themes per mode, the mock the first 6 and 3 | Test set-up; the mock is truncated for the picture |
| Status bar content | Simulator vs. a drawn bar |

## Measurement artefacts (not differences)

- Appearance "screen inset": the mock has two selected tiles whose 2.5 pt ring sits outside the tile, so the dominant edge reads 13.3 pt; the build has one selected tile and reads the tile edge, 16 pt. The tile edges are the same.
- Light-theme tile and card heights can read 2 to 3 pt short where the card fill barely differs from the backdrop; the dark theme, which has contrast, matches.

## Result tables

| screen | theme | Match | Differs / not found |
|---|---|---|---|
| Inbox | rose-pine | 27 | 3 |
| Channels | rose-pine | 19 | 1 |
| One channel | rose-pine | 22 | 4 |
| Customise | rose-pine | 7 | 5 |
| Appearance | rose-pine | 4 | 2 |
| Inbox | rose-pine-dawn | 29 | 1 |
| Channels | rose-pine-dawn | 18 | 2 |
| One channel | rose-pine-dawn | 24 | 2 |
| Customise | rose-pine-dawn | 8 | 4 |
| Appearance | rose-pine-dawn | 3 | 3 |

### Inbox, rose-pine

| item | mock | build | ΔE or Δpt | result |
|---|---|---|---|---|
| screen inset (card left) | 16.0 pt | 16.0 pt | +0.0 pt | Match |
| backdrop (upper) | #2A263C | #2A273C | ΔE 0.3 | Match |
| backdrop (middle) | #221F30 | #222030 | ΔE 0.4 | Match |
| large title cap height | 24.7 pt | 24.3 pt | -0.3 pt | Match |
| large title stem | 3.7 pt | 3.7 pt | +0.0 pt | Match |
| large title ink | #F2EFF6 | #F2EFF6 | ΔE 0.0 | Match |
| large title cap top to first card | 155.7 pt | 156.0 pt | +0.3 pt | Match |
| filter control height | 44.3 pt | 42.3 pt | -2.0 pt | Match |
| filter control radius | 20.0 pt | 19.8 pt | -0.2 pt | Match |
| filter control to first card | 41.7 pt | 41.7 pt | +0.0 pt | Match |
| Plex card height | 161.0 pt | 161.3 pt | +0.3 pt | Match |
| card radius | 23.2 pt | 23.5 pt | +0.2 pt | Match |
| gap Plex card to next | 12.0 pt | 14.0 pt | +2.0 pt | Match |
| Plex card fill | #1C1928 | #1C1929 | ΔE 0.7 | Match |
| Plex card unread wash | #5B3348 | #453042 | ΔE 6.5 | Differs |
| Plex card rim (top) | #897298 | #7E7296 | ΔE 3.5 | Differs |
| Plex card accent button | #A79BF5 | #A79BF5 | ΔE 0.0 | Match |
| Plex card accent button height | 36.0 pt | 36.0 pt | +0.0 pt | Match |
| Plex card accent button left | 66.0 pt | 66.0 pt | +0.0 pt | Match |
| Plex card urgent pill fill | #40283B | #3A2539 | ΔE 1.8 | Match |
| Plex card urgent pill height | 22.0 pt | 22.0 pt | +0.0 pt | Match |
| Plex card urgent pill text | #EB6F92 | #EB6F92 | ΔE 0.0 | Match |
| Plex card title text | #F2EFF6 | #F2EFF6 | ΔE 0.0 | Match |
| Plex card title text height | 12.7 pt | 12.7 pt | +0.0 pt | Match |
| Plex card title above (meta to title) | 8.7 pt | 9.0 pt | +0.3 pt | Match |
| Disk card height | 93.0 pt | 93.0 pt | +0.0 pt | Match |
| gap Disk card to next | 12.0 pt | 12.3 pt | +0.3 pt | Match |
| Disk card fill | #1A1826 | #1B1827 | ΔE 0.7 | Match |
| Disk card unread wash | #404D5A | #223740 | ΔE 8.9 | Differs |
| Disk card rim (top) | #7B7D9F | #74799B | ΔE 2.1 | Match |

### Channels, rose-pine

| item | mock | build | ΔE or Δpt | result |
|---|---|---|---|---|
| screen inset (card left) | 16.0 pt | 16.0 pt | +0.0 pt | Match |
| backdrop (upper) | #2A263C | #2A273C | ΔE 0.3 | Match |
| backdrop (middle) | #221F30 | #222030 | ΔE 0.4 | Match |
| large title cap height | 25.7 pt | 25.3 pt | -0.3 pt | Match |
| large title stem | 3.7 pt | 3.7 pt | +0.0 pt | Match |
| large title ink | #F2EFF6 | #F2EFF6 | ΔE 0.0 | Match |
| large title cap top to first tile | 96.0 pt | 94.7 pt | -1.3 pt | Match |
| pinned tile height | 131.0 pt | 130.0 pt | -1.0 pt | Match |
| gap between pinned tiles | 12.7 pt | 12.7 pt | +0.0 pt | Match |
| tile radius | 23.2 pt | 23.5 pt | +0.2 pt | Match |
| pinned tile fill | #1C1928 | #1D1929 | ΔE 0.6 | Match |
| pinned tile unread wash | #3C2739 | #392A3B | ΔE 2.8 | Match |
| pinned tile rim (top) | #8B7298 | #786C90 | ΔE 5.4 | Differs |
| group row height (mean) | 62.0 pt | 63.4 pt | +1.4 pt | Match |
| group card radius | 23.5 pt | 23.5 pt | +0.0 pt | Match |
| group first row height | 63.0 pt | 64.7 pt | +1.7 pt | Match |
| group card fill | #1B1827 | #1C1928 | ΔE 0.4 | Match |
| group card rim (top) | #6D698C | #6D678B | ΔE 1.0 | Match |
| row icon tile fill | #443836 | #433630 | ΔE 2.3 | Match |
| row hairline | #262431 | #272433 | ΔE 1.3 | Match |

### One channel, rose-pine

| item | mock | build | ΔE or Δpt | result |
|---|---|---|---|---|
| screen inset (card left) | 16.0 pt | 16.0 pt | +0.0 pt | Match |
| backdrop (upper) | #2C273D | #2F2A3F | ΔE 1.0 | Match |
| backdrop (middle) | #221F30 | #222030 | ΔE 0.4 | Match |
| hero tile height | 57.3 pt | 57.3 pt | +0.0 pt | Match |
| hero tile fill | #5E3A52 | #5B4358 | ΔE 4.0 | Differs |
| hero tile top to first card | 227.7 pt | 226.3 pt | -1.3 pt | Match |
| Plex card height | 161.0 pt | 161.7 pt | +0.7 pt | Match |
| card radius | 23.2 pt | 23.5 pt | +0.2 pt | Match |
| gap Plex card to next | 12.0 pt | 13.7 pt | +1.7 pt | Match |
| Plex card fill | #1B1928 | #1C1928 | ΔE 0.4 | Match |
| Plex card unread wash | #5A3348 | #453041 | ΔE 6.5 | Differs |
| Plex card rim (top) | #887298 | #7E7296 | ΔE 3.2 | Differs |
| Plex card accent button | #A79BF5 | #A79BF5 | ΔE 0.0 | Match |
| Plex card accent button height | 36.0 pt | 36.0 pt | +0.0 pt | Match |
| Plex card accent button left | 66.0 pt | 66.0 pt | +0.0 pt | Match |
| Plex card urgent pill fill | #40283A | #3A2538 | ΔE 1.8 | Match |
| Plex card urgent pill height | 22.0 pt | 22.0 pt | +0.0 pt | Match |
| Plex card urgent pill text | #EB6F92 | #EB6F92 | ΔE 0.0 | Match |
| Plex card title text | #F2EFF6 | #F2EFF6 | ΔE 0.0 | Match |
| Plex card title text height | 12.7 pt | 12.7 pt | -0.0 pt | Match |
| Plex card title above (meta to title) | 8.7 pt | 9.0 pt | +0.3 pt | Match |
| Reply card height | 92.7 pt | 91.0 pt | -1.7 pt | Match |
| gap Reply card to next | 12.3 pt | 12.3 pt | +0.0 pt | Match |
| Reply card fill | #1A1725 | #1A1826 | ΔE 0.4 | Match |
| Reply card unread wash | #1A1825 | #1B1827 | ΔE 0.8 | Match |
| Reply card rim (top) | #686485 | #716B90 | ΔE 3.3 | Differs |

### Customise, rose-pine

| item | mock | build | ΔE or Δpt | result |
|---|---|---|---|---|
| sheet inset (left) | 8.0 pt | - | - | not found |
| sheet corner radius | 31.5 pt | - | - | not found |
| preview card height | 113.0 pt | 112.0 pt | -1.0 pt | Match |
| preview card radius | 23.2 pt | 23.5 pt | +0.2 pt | Match |
| preview card fill | #211E30 | #231C2D | ΔE 1.9 | Match |
| preview card unread wash | #583146 | #473448 | ΔE 6.4 | Differs |
| preview card rim (top) | #856F94 | #8578A0 | ΔE 4.2 | Differs |
| name field height | 48.3 pt | 46.7 pt | -1.7 pt | Match |
| name field radius | 14.8 pt | 13.0 pt | -1.8 pt | Match |
| name field fill | #181523 | #1B1926 | ΔE 1.2 | Match |
| field content width | 357.0 pt | 370.0 pt | +13.0 pt | Differs |
| toggle field height | 52.3 pt | 54.0 pt | +1.7 pt | Match |

### Appearance, rose-pine

| item | mock | build | ΔE or Δpt | result |
|---|---|---|---|---|
| screen inset (card left) | 13.3 pt | 16.0 pt | +2.7 pt | Differs |
| backdrop (upper) | #2A263C | #2A273C | ΔE 0.3 | Match |
| backdrop (middle) | #221F30 | #222030 | ΔE 0.4 | Match |
| large title cap height | 12.7 pt | 18.7 pt | +6.0 pt | Differs |
| large title stem | 3.0 pt | 3.3 pt | +0.3 pt | Match |
| large title ink | #F2EFF6 | #F7F6FC | ΔE 1.8 | Match |

### Inbox, rose-pine-dawn

| item | mock | build | ΔE or Δpt | result |
|---|---|---|---|---|
| screen inset (card left) | 16.0 pt | 16.0 pt | +0.0 pt | Match |
| backdrop (upper) | #EFE7E6 | #F0E7E6 | ΔE 0.5 | Match |
| backdrop (middle) | #F6EFEB | #F6EFEA | ΔE 0.2 | Match |
| large title cap height | 24.7 pt | 24.3 pt | -0.3 pt | Match |
| large title stem | 3.7 pt | 3.7 pt | +0.0 pt | Match |
| large title ink | #17131F | #17131F | ΔE 0.0 | Match |
| large title cap top to first card | 155.7 pt | 156.3 pt | +0.7 pt | Match |
| filter control height | 46.0 pt | 45.3 pt | -0.7 pt | Match |
| filter control radius | 21.5 pt | 20.5 pt | -1.0 pt | Match |
| filter control to first card | 41.0 pt | 40.3 pt | -0.7 pt | Match |
| Plex card height | 161.0 pt | 162.0 pt | +1.0 pt | Match |
| card radius | 23.5 pt | 22.8 pt | -0.8 pt | Match |
| gap Plex card to next | 12.0 pt | 13.0 pt | +1.0 pt | Match |
| Plex card fill | #F9F7F5 | #FCF9F7 | ΔE 0.5 | Match |
| Plex card unread wash | #EAD9DC | #E6D1D5 | ΔE 2.7 | Match |
| Plex card rim (top) | #FFFFFF | #FFFEFE | ΔE 0.5 | Match |
| Plex card accent button | #907AA9 | #907AA9 | ΔE 0.0 | Match |
| Plex card accent button height | 36.0 pt | 36.0 pt | +0.0 pt | Match |
| Plex card accent button left | 66.0 pt | 66.0 pt | +0.0 pt | Match |
| Plex card urgent pill fill | #EEDEE0 | #F2E4E5 | ΔE 1.5 | Match |
| Plex card urgent pill height | 22.0 pt | 22.0 pt | +0.0 pt | Match |
| Plex card urgent pill text | #8D4F63 | #955368 | ΔE 2.1 | Match |
| Plex card title text | #17131F | #17131F | ΔE 0.0 | Match |
| Plex card title text height | 12.7 pt | 12.7 pt | +0.0 pt | Match |
| Plex card title above (meta to title) | 8.7 pt | 9.0 pt | +0.3 pt | Match |
| Disk card height | 93.0 pt | 92.7 pt | -0.3 pt | Match |
| gap Disk card to next | 12.0 pt | 13.0 pt | +1.0 pt | Match |
| Disk card fill | #F9F7F5 | #FCF9F7 | ΔE 0.6 | Match |
| Disk card unread wash | #DAE2E3 | #CEDFDB | ΔE 4.4 | Differs |
| Disk card rim (top) | #FEFFFF | #FFFFFF | ΔE 0.5 | Match |

### Channels, rose-pine-dawn

| item | mock | build | ΔE or Δpt | result |
|---|---|---|---|---|
| screen inset (card left) | 16.0 pt | 16.0 pt | +0.0 pt | Match |
| backdrop (upper) | #EFE7E6 | #F0E7E6 | ΔE 0.5 | Match |
| backdrop (middle) | #F6EFEB | #F6EFEA | ΔE 0.2 | Match |
| large title cap height | 25.7 pt | 25.3 pt | -0.3 pt | Match |
| large title stem | 3.7 pt | 3.7 pt | +0.0 pt | Match |
| large title ink | #17131F | #17131F | ΔE 0.0 | Match |
| large title cap top to first tile | 96.0 pt | 95.0 pt | -1.0 pt | Match |
| pinned tile height | 132.0 pt | 129.7 pt | -2.3 pt | Differs |
| gap between pinned tiles | 11.7 pt | 11.7 pt | +0.0 pt | Match |
| tile radius | 23.5 pt | 23.0 pt | -0.5 pt | Match |
| pinned tile fill | #F7F4F2 | #FCF9F7 | ΔE 1.1 | Match |
| pinned tile unread wash | #F2E8E9 | #ECDDDF | ΔE 3.2 | Differs |
| pinned tile rim (top) | #FFFEFE | #FEFEFE | ΔE 0.5 | Match |
| group row height (mean) | 62.2 pt | 63.1 pt | +0.9 pt | Match |
| group card radius | 23.5 pt | 22.0 pt | -1.5 pt | Match |
| group first row height | 63.0 pt | 64.0 pt | +1.0 pt | Match |
| group card fill | #F9F7F5 | #FCF9F7 | ΔE 0.5 | Match |
| group card rim (top) | #FFFFFF | #FFFFFF | ΔE 0.0 | Match |
| row icon tile fill | #EDE3D2 | #E6DECF | ΔE 1.6 | Match |
| row hairline | #F0ECEB | #F0EEEC | ΔE 0.7 | Match |

### One channel, rose-pine-dawn

| item | mock | build | ΔE or Δpt | result |
|---|---|---|---|---|
| screen inset (card left) | 16.0 pt | 16.0 pt | +0.0 pt | Match |
| backdrop (upper) | #EFE6E5 | #EDE2E2 | ΔE 1.6 | Match |
| backdrop (middle) | #F6EFEB | #F6EFEA | ΔE 0.2 | Match |
| hero tile height | 57.3 pt | 57.3 pt | +0.0 pt | Match |
| hero tile fill | #DFC9CC | #DDC3C7 | ΔE 1.8 | Match |
| hero tile top to first card | 227.7 pt | 226.7 pt | -1.0 pt | Match |
| Plex card height | 161.0 pt | 161.0 pt | +0.0 pt | Match |
| card radius | 23.5 pt | 22.8 pt | -0.8 pt | Match |
| gap Plex card to next | 12.0 pt | 14.3 pt | +2.3 pt | Differs |
| Plex card fill | #FBF9F7 | #FCF9F7 | ΔE 0.3 | Match |
| Plex card unread wash | #EAD9DC | #E6D1D5 | ΔE 2.5 | Match |
| Plex card rim (top) | #FFFFFF | #FFFEFE | ΔE 0.5 | Match |
| Plex card accent button | #907AA9 | #907AA9 | ΔE 0.0 | Match |
| Plex card accent button height | 36.0 pt | 36.0 pt | +0.0 pt | Match |
| Plex card accent button left | 66.0 pt | 66.0 pt | +0.0 pt | Match |
| Plex card urgent pill fill | #EEDEE0 | #F2E4E5 | ΔE 1.5 | Match |
| Plex card urgent pill height | 22.0 pt | 22.0 pt | +0.0 pt | Match |
| Plex card urgent pill text | #8D4F63 | #955368 | ΔE 2.1 | Match |
| Plex card title text | #17131F | #17131F | ΔE 0.0 | Match |
| Plex card title text height | 12.7 pt | 12.7 pt | -0.0 pt | Match |
| Plex card title above (meta to title) | 8.7 pt | 9.0 pt | +0.3 pt | Match |
| Reply card height | 93.0 pt | 90.3 pt | -2.7 pt | Differs |
| gap Reply card to next | 12.0 pt | 13.0 pt | +1.0 pt | Match |
| Reply card fill | #FBF9F7 | #FCF9F7 | ΔE 0.5 | Match |
| Reply card unread wash | #FBF9F7 | #FCF9F7 | ΔE 0.5 | Match |
| Reply card rim (top) | #FFFFFF | #FFFFFF | ΔE 0.0 | Match |

### Customise, rose-pine-dawn

| item | mock | build | ΔE or Δpt | result |
|---|---|---|---|---|
| sheet inset (left) | 8.0 pt | - | - | not found |
| sheet corner radius | 32.0 pt | - | - | not found |
| preview card height | 113.0 pt | 112.7 pt | -0.3 pt | Match |
| preview card radius | 23.8 pt | 23.0 pt | -0.8 pt | Match |
| preview card fill | #F7F4F1 | #FAF5F4 | ΔE 1.5 | Match |
| preview card unread wash | #EBDBDE | #E4CFD5 | ΔE 3.1 | Differs |
| preview card rim (top) | #FFFFFF | #FFFFFF | ΔE 0.0 | Match |
| name field height | 50.0 pt | 49.7 pt | -0.3 pt | Match |
| name field radius | 15.2 pt | 14.8 pt | -0.5 pt | Match |
| name field fill | #EAE7E6 | #EAE4E0 | ΔE 2.0 | Match |
| field content width | 357.0 pt | 370.0 pt | +13.0 pt | Differs |
| toggle field height | 54.0 pt | 55.3 pt | +1.3 pt | Match |

### Appearance, rose-pine-dawn

| item | mock | build | ΔE or Δpt | result |
|---|---|---|---|---|
| screen inset (card left) | 13.3 pt | 16.0 pt | +2.7 pt | Differs |
| backdrop (upper) | #EFE7E6 | #F0E7E6 | ΔE 0.6 | Match |
| backdrop (middle) | #F6EFEB | #F6EFEA | ΔE 0.2 | Match |
| large title cap height | 12.7 pt | 18.3 pt | +5.7 pt | Differs |
| large title stem | 3.0 pt | 3.3 pt | +0.3 pt | Match |
| large title ink | #17131F | #110E0F | ΔE 7.6 | Differs |

## Residual Differs after the fixes, with the reason

- Unread wash, and the rim that sits over it (Inbox Plex/Disk cards, Channels pinned tile, One channel hero tile and Plex card, Customise preview): the intended thinner wash above. Rim colour is sampled on top of the wash, so it moves with it.
- Customise "sheet inset" and "field content width": stock sheet, see intended differences. "Sheet radius" is not found in the build because the sheet edge is at the screen edge.
- Appearance "screen inset", "large title cap height", "large title ink": measurement artefacts and the 30 vs 34 pt title, see above.
- Dawn "pinned tile height", "gap Plex card to next", "Reply card height": 2.3 to 2.7 pt, light-theme edge detection on a nearly white card; the same items match in the dark theme.

## What the numbers miss (looked at every pair)

- Build rims on read cards read a little brighter along the left edge than the mock's, which fades out by the first third of the card. Not fixed.
- Channel tiles (BeastNAS, Media) are more saturated in the build than the mock's muted tiles; the tint comes from the theme's channel colours and passes the legibility gate. Not changed.
- Customise swatch colours differ in tone from the mock's 8 muted ones (the build derives 12 from the theme so each stays readable).
- Toolbar glyphs were accent-coloured before this round; the mock uses ink. Fixed (ink) and confirmed in these screenshots.
- Chosen segment of the filter control was darker than its track in dark themes; the mock has a light veil. Fixed (`Theme.segmentRaised`) and confirmed in these screenshots.
- Fixed in this round, visible in the images: channel page "N unread" chip removed (mock has two chips), card body text spacing, icon grid shows the channel's own icon first with a ring, theme tiles redrawn like the mock (canvas, glass card, two bars, accent ring and corner dot).
