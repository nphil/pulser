# Design

How the app looks and how to keep it that way. The approved look is `docs/design/mocks/`; `docs/design/mock-check.md` says where the build differs.

## Principles
- Content first: cards on a calm backdrop; colour comes from the channel, not from chrome.
- Stock system bars (Liquid Glass tab bar, navigation bar, sheets); only their text is themed.
- Everything that scrolls is flat: no blur, no shadow, no live gradients.

## Themes
- 40 themes in `Resources/themes.json` (20 dark, 20 light). Two slots (one dark, one light) plus "Match system"; the choice is atomic.
- A theme is 20 colour roles plus a backdrop recipe. `Theme.adjusted` makes it opaque and raises edges under Increase Contrast / Reduce Transparency.
- Gate: `python3 -B tools/check_themes.py Resources/themes.json`. Constants in `Theme.swift` mirror the gate's; change both together.
- Backdrop: rendered once per theme and size by `BackdropCache`, shown as a static image.

## Tokens (`App/DesignSystem/Tokens.swift`)
- Spacing: 4 / 8 / 12 / 16 / 20 / 24 / 32 / 40; screen inset 16; card radius 24; icon tile 40 (radius 12); hero tile 64 (radius 19); control radius 14; touch target 44.
- Type: Manrope for the large title (SemiBold 600, 34/40, tracking -0.025 em, as in the mock), hero name and display; SF text styles (Dynamic Type) for everything else. Card title callout semibold, body subheadline, meta 13.
- Motion: short springs and fades; no shimmer. Haptics: selection on choices, success on copy.

## Channels
- 12 hues, derived per theme in OKLCH (`ChannelColour`): glyph colour, tile fill, card wash, page wash. Hue index 0-11, names in `Hue.names`.
- Defaults (`InboxCore/ChannelDefaults`): a built-in table maps common topics to a friendly name, SF Symbol and hue; other topics get a title-cased name and a symbol from tags or keywords (bell last). Applied only while the user has not customised the channel; the alert (extension) uses the same name and avatar.
- A channel has a symbol, an emoji or a picture; the picture is scaled to fill, 256 px, opaque, and is also the alert avatar (`Avatars/<topic>.png`).

## Cards and rows
- Text: previews go through `MessageText` (strip leading "..." / "…", Markdown marks, collapse whitespace); cards show inline Markdown; the sheet renders full Markdown. ntfy's automatic "You received a file: x" line is hidden next to a file.
- Pictures: a card thumbnail is a pre-cropped, pre-rounded bitmap in a fixed 160 pt slot (`ImageCache.Request.frame/radius`, no mask on the main thread); tapping a still picture opens `ImageViewer` (full screen, black, pinch / double-tap zoom, swipe down closes, Share).
- Theme tiles (Settings > Appearance) are static bitmaps drawn once per theme by `ThemeSwatch` (backdrop, card fill and rim, text, three swatches) and cached.
- Card: fill + hairline + lit rim; an unread card has a channel-coloured wash and a dot at its top-leading corner; stacked slivers show a bundle.
- Priority pills: Low, High, Urgent only (normal has none).
- States (PLAN 6.3): empty, loading skeleton (no shimmer), offline with "as of N min ago" and Retry, error, permission denied, history incomplete.

## Rules for new screens
- Take colours from `@Environment(\.theme)`, sizes from `Space`/`Size`/`Radius`; no raw values (the brand gate enforces it).
- Rows are `Equatable` and get pre-built models from `App/Models`; decisions live in `InboxCore` with a Linux test.
- Add an accessibility identifier for anything a UI test must find; add the screen to `tour` in `UITests/Support.swift`.

## Performance rules (smooth scrolling)
Each rule is copied from an app that already scrolls at 120 fps. The sources are in `/data/home/tmp/pulser-smooth-scroll.md` (outside the repo); every rule below names the app and file it came from. All of them are in the code.
- **120 Hz is unlocked.** `CADisableMinimumFrameDurationOnPhone: true` in `project.yml`; CI prints it from the built Info.plist and fails if it is not `true` (Marquee `project.yml`, Stashy `Info.plist`, HomeLabber `project.yml`).
- **Rows are `Equatable`, pre-built, with stable ids.** `CardModel`, `InboxDay`, `ChannelsLayout.Entry` are built off the main thread by `AppModel` and applied only when they changed; `.equatable()` on every row; no store read inside a list body (Marquee, Stashy).
- **Images: `ImageCache` (HomeLabber `GlyphCache`, Marquee `ImagePipeline`, Stashy `ImageCache`).** ImageIO downsample to the drawn pixel size on a background task; cost-limited `NSCache` (RAM/48, 128-256 MB); one task per key shared by every row that asks (in-flight dedupe); a synchronous cache read so a recycled row draws its picture in the first frame; `prefetch` of the next rows (2 workers, 48 max, background priority; Marquee `ArtPrefetcher`).
- **Scroll state is a plain flag, not observed.** `ScrollFlag` (a lock around a Bool); nothing re-renders when it flips (Stashy `BrowseScrollCoordinator`, Marquee `ScrollChrome`). The minute ticker waits while it is set.
- **Scroll-driven chrome is quantised.** `ScrollStep` moves in 4 pt steps and stops at its cap; the channel page's hero fade and title read it, never the raw offset (Marquee `ScrollChrome`).
- **No blur, material or shadow inside scrolling content.** Cards are flat fills with a rim; the backdrop is a cached static image; glass is only the system bars (Marquee `docs/DESIGN.md`, HomeLabber README). The light theme therefore has no card shadow (PLAN D8).
- **One relative-time ticker.** `MinuteTicker` republishes once a minute for every time on screen; times and Markdown are prepared in the row model (Stashy).
- **Heavy work off the main thread.** Store observation (GRDB `values(in:)`), sync parsing (`SyncEngine` is an actor), search, the downloads size, and the channel list layout all run off main (HomeLabber README: hitches clustered around payload handling).
- **ScrollMonitor** (Settings > Diagnostics, Marquee `ScrollMonitor`, HomeLabber `PerfMonitor`): a display link that runs only while a list moves, reports fps, p95/p99, hitch % and frames of 50 ms or more; gaps over a second are dropped (a suspended phone, not a slow frame). Pass mark on the phone: p95 <= 8.3 ms, no frame >= 50 ms, first fling <= 20 ms (`docs/DEVICE-TEST.md` D25).
- **Measured in CI.** `UITests/ScrollPerformanceTests.swift` flings the Inbox and Channels with 500 fixture messages (`-perfFixtures YES`) and records `XCTOSSignpostMetric.scrollDecelerationMetric` and hitch time; the numbers are in the `scroll-perf` artifact. The simulator is indicative only.
