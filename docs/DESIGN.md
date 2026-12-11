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
- Type: Manrope for the large title, hero name and display; SF text styles (Dynamic Type) for everything else. Card title callout semibold, body subheadline, meta 13.
- Motion: short springs and fades; no shimmer. Haptics: selection on choices, success on copy.

## Channels
- 12 hues, derived per theme in OKLCH (`ChannelColour`): glyph colour, tile fill, card wash, page wash. Hue index 0-11, names in `Hue.names`.
- A channel has a symbol, an emoji or a picture; the picture is scaled to fill, 256 px, opaque, and is also the alert avatar (`Avatars/<topic>.png`).

## Cards and rows
- Card: fill + hairline + lit rim; an unread card has a channel-coloured wash and a dot at its top-leading corner; stacked slivers show a bundle.
- Priority pills: Low, High, Urgent only (normal has none).
- States (PLAN 6.3): empty, loading skeleton (no shimmer), offline with "as of N min ago" and Retry, error, permission denied, history incomplete.

## Rules for new screens
- Take colours from `@Environment(\.theme)`, sizes from `Space`/`Size`/`Radius`; no raw values (the brand gate enforces it).
- Rows are `Equatable` and get pre-built models from `App/Models`; decisions live in `InboxCore` with a Linux test.
- Add an accessibility identifier for anything a UI test must find; add the screen to `tour` in `UITests/Support.swift`.

## Performance rules (smooth scrolling)
Each rule is copied from an app that already scrolls at 120 fps; the techniques are listed in `/data/home/tmp/pulser-smooth-scroll.md`.
- `CADisableMinimumFrameDurationOnPhone` is on, so the phone may run 120 Hz (Marquee, HomeLabber).
- Rows are `Equatable` pre-built models in lazy lists with stable ids; no store read in a list body (Marquee, Stashy).
- One minute ticker for every time on screen; times and Markdown are prepared in the row model (Stashy).
- Images are downsampled off the main thread, cached with a cost, read synchronously from the cache (HomeLabber GlyphCache).
- Scroll state is a plain flag, not observed (Marquee ScrollChrome).
- No blur or shadow inside scrolling content; the backdrop is static and cached.
- ScrollMonitor (Settings > Diagnostics) reports p95, hitch % and severe frames.
Not yet done: prefetching next rows, and the 500-message fling UI test with `XCTOSSignpostMetric.scrollDecelerationMetric`.
