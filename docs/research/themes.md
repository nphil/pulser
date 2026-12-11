# Pulser themes: Helmarr study, Nitin's existing theme systems, and a 40-theme proposal

Legend: **[IMG]** observed in a screenshot, **[DEV]** stated by the developer, **[WEB]** stated by a store page or article, **[INF]** my inference.
Artifacts (also in `local://`): `pulser-themes.json` (40 themes, checked), `pulser-check_themes.py`, `pulser-build_themes.py`.

## Part A. Helmarr

### A0. Sources (material is thin: no theme gallery, no docs page on theming, no changelog page; release notes live on the App Store)
- Site https://helmarr.com/ (mirror https://helmarr.app/), blog https://helmarr.com/blog/ (9 SEO/how-to posts, none about theming).
- App Store https://apps.apple.com/us/app/helmarr/id1638624921: Florian Ernst, free + IAP (Pro $3.99/mo, Lifetime $34.99, Ultra $4.99/mo), **requires iOS 26**, iPhone/iPad/Mac/Vision, 4.7 stars (196 ratings), 2.5.1 (28 Jul 2026).
- Developer post (Reddit u/0xmort3m = the developer): https://www.reddit.com/r/selfhosted/comments/1v9r3y2/helmarr_25_and_the_summer_sale_are_now_live (2.5 release notes + replies). Launch post: https://www.reddit.com/r/selfhosted/comments/1pqoyqc/helmarr_is_now_available_on_the_apple_appstore. Beta article: https://noted.lol/helmarr-for-ios-26-beta-expanding. Discord exists (https://discord.gg/sJRqaXNtxs), not readable offline.
- Not found: any named theme list, any developer write-up of the gradient/glass implementation, any source code (closed source).

### A1. How theming works for the user
- **[WEB, App Store]** "Make It Your Own: Deep customization... Change accent colors, rearrange your tab bar, and set custom headers." "Look & Feel" is a Settings section (the 2.5 notes say the classic layout toggle is at Settings > Look & Feel).
- **[DEV, 2.5.0 notes]** "More customization. Choose your accent color and app icon, customize the background with **a custom mesh gradient or your own photo** and rearrange or hide tabs."
- **[DEV]** More app icons are the only perk of the "Ultra" subscription; nothing else is locked behind it.
- **[IMG]** There are **no named themes** visible. Instead the backdrop colour follows the *screen's service*: Home = indigo-violet, Calendar = indigo-violet, SABnzbd = gold-brown, Plex = dark amber-brown, Unraid = dark rust-brown, library item = blurred poster colours. So the "theme" is one user accent plus a per-area tint **[INF: per-service hue is built in; the user's accent drives Home; I could not confirm which settings change which screen]**.
- Light/dark: the app screenshots are all dark. The *website* has a Light/Dark toggle. I found **no statement or image of a light app theme** [unknown]. iOS 26 glass supports both, so a light mode probably exists; not verified.
- Custom themes: custom mesh gradient (user-defined) and a user photo background **[DEV]**. Number of preset gradients, names: not published.
- App-icon options: yes, several (incl. a "midnight gradient" icon, file name `icon_gradient_midnight` in the App Store art URL) **[WEB]**.

### A2. What visibly makes the backdrops and glass cards pleasing
Best 7 screenshots (downloaded; all 720x1561 phone captures from the official site; PNG copies sit beside the .webp):

| # | Local file (`/tmp/cs/38a8bb77eec3/helmarr/`) | Source URL | Shows |
|---|---|---|---|
| 1 | `home-overview.png` | https://helmarr.com/images/screenshots/helmarr-home-overview.webp | Home, indigo-violet field, widgets as glass cards |
| 2 | `calendar.png` | https://helmarr.com/images/screenshots/helmarr-calendar.webp | violet field + cards tinted by poster art |
| 3 | `media-detail.png` | https://helmarr.com/images/screenshots/helmarr-media-detail.webp | whole screen = blurred poster colours |
| 4 | `watch-statistics.png` | https://helmarr.com/images/screenshots/helmarr-watch-statistics.webp | same, scrolled; glass bars over it |
| 5 | `plex-dashboard.png` | https://helmarr.com/images/screenshots/helmarr-plex-dashboard.webp | amber-brown service tint |
| 6 | `unraid-server.png` | https://helmarr.com/images/screenshots/helmarr-unraid-server.webp | rust-brown service tint |
| 7 | `download-queue.png` | https://helmarr.com/images/screenshots/helmarr-download-queue.webp | gold, brightest backdrop, warm glow |

Layer by layer, **[IMG]** unless marked. Pixel samples are from the images (sRGB).
1. **Backdrop is never flat and never bright.** It is a very dark, saturated hue with soft, large colour pools. Home: top `#2D1D47`, middle `#221C3E`..`#231D3F`, bottom `#332948`, edges (e.g. right side) `#2C204D` to `#352B50`. The mood is deep violet with a slightly lighter violet haze toward the corners and the bottom; no hard shapes, no visible banding. Plex: `#352914` top, `#271E11` centre, `#352D1B` bottom. Unraid: `#271A0A` top, `#26170F`..`#2B1C11` below, faint red-brown bloom lower right. Queue (SABnzbd): much lighter, `#574527` top, `#362A15` behind cards, `#5C4F31` and `#513923` at bottom. Brightness range is only about L 10 to 30 (dark pages) so white text always sits on a calm ground.
2. **Where the glows are** [IMG, approximate]: lighter pool at the very top and the bottom of the screen with a darker band in between (Home, Plex, Unraid); on the queue page the light pool is upper-left and lower-right with a dark middle. This is the "colour at the edges, calm behind the content" idea. **[INF]** It is a mesh-gradient or two or three large radial blobs of one hue, with the tab bar zone at the bottom getting a lighter tint.
3. **Detail pages:** the poster is blurred to a colour field behind the whole page (teal-grey top, brick-red patches left and right, grey-blue centre in Widow's Bay). The page body is therefore tinted by the artwork. **[INF]** heavy Gaussian blur of the poster, desaturated a little, dimmed. Cards on it use a darker neutral fill (`#454756`..`#2F3338` area), so text stays legible.
4. **Glass cards** (rounded rectangles, about 28 pt corner radius on a 390 pt screen, `.continuous` look): fill is translucent *darker* than the ground (e.g. over `#2C1E4A` the card interior is about `#251D3B`..`#272139`), i.e. a ~30–45 % black-violet tint, not a white frost. Edge: a **1 px hairline in a lighter tint of the page hue** (violet-lilac on Home/Calendar, amber on Plex/Queue, copper on Unraid), brighter along the top edge and fading at the bottom (**[INF]** a gradient stroke, top-lit). No visible drop shadow. Cards sit directly on the backdrop with ~16 pt side margins and ~12 pt gaps.
5. **Calendar rows:** each row card is lit **from inside by its own poster colour** (first row greenish-teal glow from the left, next two orange-brown glow from the left), fading to the neutral card colour on the right. **[INF]** a blurred poster used as the card background at low opacity. This is the single most "alive" detail in the set.
6. **Controls:** the pill buttons (Home chip, settings gear, calendar filters) and the bottom tab bar are the **iOS 26 Liquid Glass** material **[DEV: "heavily builds on liquid glass"]**: the bar is a wide capsule with a separate round "Services" glass button at the right; the selected tab is a lighter glass capsule, its icon tinted with the accent (violet on Home/Library, gold on Plex/Unraid pages: icon tint follows the page hue). Search field and inner pills use a slightly lighter fill and a thin lilac outline.
7. **Text:** white primary (`#F5F1F9`), secondary a desaturated tint of the page hue at ~60 % (grey-lilac / grey-tan); titles bold, rounded-ish SF. Contrast is protected mainly by the dark ground and dark card fills, not by shadows.
8. **Accent use:** small and purposeful: the selected tab glyph, progress bars (orange/blue/green per media type, gold in the queue), status pills (green/orange/red text on a same-hue 15 % fill with a same-hue outline), the selected calendar day (solid violet disc), small colour "pips" before widget titles (blue/orange/green). Accent is never a big fill.
9. **Why it reads as pleasing [INF]:** (a) one hue per screen, low lightness, so everything harmonises; (b) colour is placed at the edges and behind the glass so the glass has something to refract, which is exactly what iOS 26 glass needs; (c) cards are darker than the ground and edged with a light hairline, giving depth without shadows; (d) content colours (posters) bleed into the chrome, so the app looks different on every page; (e) accents are tiny.

### A3. What the developer says about the build
- **[DEV]** "Helmarr heavily builds on liquid glass and is **100% SwiftUI and Metal**" (reddit reply). "Wasn't the biggest fan of iOS26 glass, but the changes in iOS27 made it really great." 2.5 is "optimized for iOS 27".
- **[DEV]** "Helmarr is built from a handcrafted component library I built over the last 1.5 years" (a private "Fundament library"); AI writes ~10–15 % of UI glue code.
- **[DEV]** 2.5.0 had "bad performance bugs" (user report: janky scroll on iPhone 14 Pro); 2.5.1 hot-fixed, 2.5.2 targeted performance. **[INF]** the animated/blurred backdrop plus per-card blur is expensive; this is the cost to budget for.
- **[WEB, Noted]** needs iOS 26 because of "heavy use of the new glass UI elements".
- Not stated anywhere: MeshGradient use, material choices, blur radii. All numbers above come from pixels.

## Part B. Nitin's existing theme systems

### B1. Marquee iPhone, `/data/home/marquee-ios/` (the one to reuse; `main`, same file is byte-identical in the 8 marquee-android* checkouts)
- `Resources/themes.json` (28.7 kB): `{schema:"lucent-colour-roles/1", default:"rose-pine", roles:[20 names], themes:[{id,name,mode,colors:{20 roles}}]}`. Colours `#RRGGBB[AA]`.
- **40 themes, 20 dark / 20 light.** Dark: rose-pine, rose-pine-moon, midnight, noir, graphite, hc-dark, ember, curtain, amber, espresso, forest, moss, lagoon, fjord, solar, indigo, neon, plum, ash, sakura. Light: rose-pine-dawn, paper, stock, snow, sand, linen, mint, sage, sky, overcast, lavender, blush, peach, lemon, solar-day, stone, frost, aqua, hc-light, dune. Names are original; Fjord is Nord-like, Solar/Solar Day are Solarized-like (`docs/DESIGN.md` §5.6).
- Derivation: `docs/DESIGN.md` §5.1–5.4: views read roles only (`@Environment(\.theme)`, `App/Theme/Theme.swift`, `ThemeCatalog.swift`, `ThemeStore.swift`). Two slots (Light default Dawn, Dark default Rosé Pine) with "match system"; colour scheme = theme mode, tint = accent. Cards are *flat* `glass` fill + 1 pt `edge` rim, radius 24, no blur; only nav bars use system glass. Poster art is never tinted by the theme and the theme is never derived from art (so it stays provable). Dawn's accentInk/focus/warning were changed from Lucent to pass contrast (§5.4).
- Contrast gate: `tools/check_themes.py` (298 lines), CI-run, `RESULT: PASS`. Composites alpha first (ink/ink2 over sheet over canvas), WCAG 2.x ratios. Required: ink+ink2 ≥4.5 on canvas and sheet and on opaque sheet, ink on hero fade ≥4.5, accentInk/accent ≥4.5, accent and focus vs canvas ≥3, readable track (ink at .60) ≥3, plus an OKLab *distinctness* rule (no recolours of one another). Advisory: semantic roles, glass, scrim, over-video. §5.5.
- Increase Contrast and Reduce Transparency collapse translucent fills to opaque composites (§5.3).

### B2. HomeLabber iOS, `/data/home/Homelabber/app/ios/HomeLabber/Design/`
- `Theme.swift:15` enum `Theme`: 17 themes, each with dark and light `Palette` (declared as a hue walk): nebula, sunset, synthwave, rose, crimson, midnight, signal, frost, lagoon, aurora, moss, terminal, solar, ember, mocha, slate, mono. `Appearance` = system/light/dark (`:112`).
- `Palette` (`:138`): accent, accentSecondary, accentTertiary, **ramp[3]** (backdrop stops), background, **backgroundDeep**, surface, surfaceRaised, separator, textPrimary/Secondary/Tertiary, ~10 fixed-meaning status colours (running, stopped, warning, danger, publicNet, internalNet, wan, tunnel, vpn) and traffic lines. Hex via `rgb(0x…)`, ~306 literals. Dark: near-black tinted background; light: pastel ramp on near-white.
- **`Ambient.swift` is the Helmarr-like backdrop**: a 3x3 `MeshGradient` in the theme ramp (opacities like `ramp[1].opacity(.85)`..`deep`), interior points drifting on sin/cos with ~40 s period, redrawn at **10 fps** (`TimelineView`), frozen under Reduce Motion or Low Power Mode, no blur pass. Dark adds a bottom-up scrim (clear → deep@.28 at 42 % → deep@.80) so the colour breathes at the top and rows sit on deep; light adds a radial vignette. Header comment: Liquid Glass needs coloured content behind it or it reads as a grey rectangle. `ScreenBackdrop` applies it per screen.
- `Surfaces.swift:37` `GlassSurface`: iOS 26 `.glassEffect(Glass.regular.tint(tint@.55))`; fallback = material + tint@.28 + top-lit white hairline gradient (.22 → .04); *Reduce Transparency* = opaque `surface`/`surfaceRaised` + 1 pt separator. Default card radius 20.
- Contrast: **no automated check found** [only comments].

### B3. HomeLabber Android, `…/android/app/src/main/java/net/nateshome/homelabber/ui/theme/`
- `Palettes.kt:153` `AppPalettes`: 18 ids (grep), claimed "twenty": nebula, iris, synthwave, rose, flamingo, crimson, sunset, midnight, signal, storm, frost, lagoon, aurora, moss, terminal, solar, ember, mocha, slate, mono. Each = `PaletteSpec(primary, secondary, tertiary, background, glowA, glowB)` per light and dark (6 seeds). `toDarkScheme()/toLightScheme()` derive the full Material 3 scheme by mixing (e.g. `primaryContainer = primary.mix(bg, .62)`). `Theme.kt:26` provides backdrop gradient stops. Stated to match the iOS catalogue (it does not fully: 18 vs 17 ids). No contrast check seen.

### B4. Stashify dashboard, `/data/home/stashify/web/` (Svelte; best source for portable palettes)
- **42 themes**: 21 dark + 21 light. Dark: lucent-dark, rose-pine, rose-pine-moon, catppuccin-mocha/macchiato/frappe, tokyo-night, tokyo-night-storm, dracula, nord, gruvbox-dark, everforest-dark, solarized-dark, one-dark, monokai, night-owl, ayu-mirage, github-dark, kanagawa-wave, nightfox, material-palenight. Light: lucent-light, rose-pine-dawn, catppuccin-latte, tokyo-night-day, alucard, gruvbox-light, everforest-light, solarized-light, one-light, night-owl-light, ayu-light, github-light, kanagawa-lotus, dayfox, dawnfox, material-lighter, oxocarbon-light, flexoki-light, modus-operandi, papercolor-light, selenized-light.
- Pipeline: `themes/source/*.json` (6 files; each palette = `{id,name,family,scheme,sources:[raw upstream URLs],slots:{bg,bgDeep,bgRaised,fg,red,…,accent},official:{named colours},notes}`; official hexes are never edited, only the slot mapping) → `scripts/themes.mjs` (361 lines) → `src/styles/themes.generated.css` (`[data-theme=id]{--pal-canvas:…}`, 20 Lucent roles + `accent-fill`, `accent-fill-ink`, `accent-text`, `positive-text`…`info-text`) + `themes.generated.ts` + `themes/contrast-report.txt`. Role recipe: sheet = surface @E8, scrim = darkest @6B, glass = crust/deepest @66, glassRaised = overlay @8F, edge `#FFFFFF1F`, edgeRaised `#FFFFFF33`.
- Background: `src/styles/base.css:19` `--lu-wallpaper` = three radials over canvas: accent 15 % at (6 %, −10 %) 1100x640, live 8 % at (104 %, 0) 900x560, info 8 % at (50 %, 125 %) 1000x720.
- Contrast: `--check` exits non-zero; floors 4.5 text / 3 non-text on composited canvas, accent glow, sheet, glass, raised glass; **lightness-only OKLCH tuning** where an official colour cannot pass (logged as "tuned" per theme in the report: e.g. `accentText L+0.12`). The report lists ink/ink2/ink3/accent/accentInk/status/track/focusInk/ΔE00 per theme. All pass.

### B5. BlueShark Android, `/data/home/BlueShark/android/app/src/main/kotlin/dev/nphil/blueshark/ui/theme/`
- `Palettes.kt` (1613 lines): **20 families x light+dark = 40 Material 3 `ColorScheme`s**, default catppuccin: Catppuccin (Latte/Mocha), Nord, Dracula (Alucard/Dracula), Gruvbox, Solarized, Tokyo Night (Day/Night), Rosé Pine (Dawn/Main), Everforest, Kanagawa (Lotus/Wave), One, Monokai Pro, Ayu, Night Owl, Material Palenight, GitHub, Horizon, Synthwave '84, Zenburn, Cobalt2, Nightfox. Synthwave/Zenburn/Cobalt2 have a *fallback* light row.
- Format: Kotlin `lightColorScheme/darkColorScheme(...)` M3 roles (primary, onPrimary, containers, surface…). Documented with upstream URLs in `/data/home/BlueShark/docs/palettes.md` ("deterministic Material 3 adaptation"). No contrast checker found in the theme package.

### B6. LumaShow, `/data/home/LumaShow/lumashow/`
- `assets/lucent/palettes.json` (`lucent-palette-set/1`): **10 families, each with dark + light** = 20 variants: rose-pine (default), slate, sand, forest, ocean, plum, ember, sage, cocoa, monochrome; each has a one-line `mood`, `variants.{dark,light}.roles` (the 20 Lucent roles), `allPass`, `minRatio`, `checks`, and **`wallpaper`: Gaussian "clouds"** `{grid:[16,8], clouds:[{x,y,sigma,k,colour}]}` (e.g. 5 clouds, x/y in a 1000x500 frame, sigma 170–280, k .136–.34). Top-level `materials`: sheen peak .16/floor .05, backdrop blur 30 / saturation 1.25 / refraction 6, edge 1 px, depth 2/4, dark highlightRest .07/Raised .22, shadows. `rules[]` = {fg,bg,min,class(glance 7 / body 4.5 / hint 3),note}.
- Proof: `crates/appearance/src/contrast.rs` (694 lines) + `backdrop.rs`: composites every state/surface over **the extreme pixels of the wallpaper** (49 RGB-cube directions + luminance, ± dither level), worst case wins. The most rigorous of all the systems; the idea (check against the *extremes of the backdrop*) is what the Pulser checker below copies.

### B7. Lucent contract, `/data/agent/managed-skills/design-language/`
- `palettes/rose-pine/palette.json`: `base.{main,moon,dawn}` official Rosé Pine ingredient hexes + `roles.{dark,light}` (20 roles each). Dark: canvas `#191724`, sheet `#1F1D2EE8`, scrim `#120E1A6B`, glass `#120E1A66`, glassRaised `#2C263A8F`, edge `#FFFFFF1F`, edgeRaised `#FFFFFF33`, ink `#F2EFF6`, ink2 `…A8`, ink3 `…6B`, accent `#A79BF5`, accentInk `#17131F`, positive/info foam `#9CCFD8`, warning `#F6C177`, danger/live `#EB6F92`. Light: canvas `#FAF4ED`, glass `#FFFFFF85`, accent `#907AA9` (accentInk white fails; fixed in Marquee/Stashify).
- `languages/lucent/LANGUAGE.md` §2 Material system (L0 canvas, L1 sheet, L2 card, L−1 well, L3 raised control, L4 overlay; light from upper-left, `light.{x,y}={-.65,-.76}`, sheen 135°, one edge + at most one shadow, soft depth 2 px offset/4 blur, no card in a card). §3 colour: the 20-role contract; resolve against *composited* colour, WCAG luminance; `contrast.body=4.5`, `control=focus=3`, `large=3`, `distance=7` (TV only); raise surface opacity before moving ink; opaque sheet when the backdrop is uncontrolled; `track-readable` = ink at .60; scrim that must hide the page ≥ .97; cache and swap the theme atomically. §7 phone profile: 390x844 example, 4 columns/12 gutter/16 inset, type 48/24/16/14/12, 48 targets, rows 56, 3–5 destinations, **tiers T0–T2** (T2 allowed on phone; no auto motion previews).
- `tokens.json` keys: blur, contrast, focus, grid, highlight, layout, lift, light, material, motion, neumorphic, performance, profile, radius, scale, scrim, shadow, sheen, tier … (`profile.phone` at line 311). §12 exports a palette to an HA theme.

### B8. Summary table
| System | Themes (D/L) | Colour model | Backdrop | Glass | Contrast proof |
|---|---|---|---|---|---|
| Marquee iOS | 40 (20/20) | 20 Lucent roles | flat canvas | flat fills, system glass bars | `check_themes.py` in CI (composited, distinctness) |
| HomeLabber iOS | 17 x D+L | ramp+surfaces+status | animated 3x3 MeshGradient, 10 fps | iOS 26 glass, tinted | none |
| HomeLabber Android | 18 x D+L | 6 seeds → M3 | gradient stops | M3 surfaces | none |
| Stashify | 42 (21/21) | 20 roles + derived `*Text` | 3 radial glows | CSS glass | `themes.mjs --check`, auto OKLCH tuning |
| BlueShark | 20 x D+L = 40 | M3 ColorScheme | n/a | n/a | none |
| LumaShow | 10 x D+L = 20 | 20 roles | Gaussian cloud wallpaper | blur 30, sat 1.25 | extremes-of-wallpaper proof (Rust) |

## Part C. Proposal for Pulser

### C1. The 40 themes (20 dark + 20 light)
Strategy: take the Stashify set (official upstream hexes, role mapping already contrast-tuned), take Rosé Pine / Moon / Dawn **verbatim from Marquee** (= Lucent house roles) so the default matches the other apps, and add 3 originals from Marquee. Licences are the upstream *palette/theme repos'* licences **from memory, not re-verified online: confirm each before shipping**; colour values themselves are generally not copyrightable, but keep the attribution list in the app's Licences screen. Dropped on purpose: Monokai (no clear open licence), Modus (GPL tooling), Zenburn, Lucent duplicates.

Dark (D1 is the default):
| # | id | Name | Mood | Source | Licence |
|---|---|---|---|---|---|
| D1 | `rose-pine` | Rosé Pine | dusky violet and rose, house default | Marquee/Lucent | MIT |
| D2 | `rose-pine-moon` | Rosé Pine Moon | softer, lighter iris dusk | Marquee | MIT |
| D3 | `catppuccin-mocha` | Catppuccin Mocha | warm mauve pastels on cocoa-navy | Stashify | MIT |
| D4 | `catppuccin-macchiato` | Catppuccin Macchiato | mid-dark lavender-blue | Stashify | MIT |
| D5 | `catppuccin-frappe` | Catppuccin Frappé | dusty low-contrast blue-grey | Stashify | MIT |
| D6 | `tokyo-night` | Tokyo Night | neon city, deep indigo | Stashify | MIT |
| D7 | `tokyo-night-storm` | Tokyo Night Storm | stormier slate-blue | Stashify | MIT |
| D8 | `dracula` | Dracula | vivid purple and pink | Stashify | MIT |
| D9 | `nord` | Nord | arctic blue-grey | Stashify | MIT |
| D10 | `gruvbox-dark` | Gruvbox Dark | retro warm brown/orange | Stashify | MIT |
| D11 | `everforest-dark` | Everforest Dark | soft forest green-grey | Stashify | MIT |
| D12 | `kanagawa-wave` | Kanagawa Wave | ukiyo-e ink blue, persimmon | Stashify | MIT |
| D13 | `one-dark` | One Dark | Atom classic, calm blue-grey | Stashify | MIT |
| D14 | `ayu-mirage` | Ayu Mirage | dusk blue, golden accent | Stashify | MIT |
| D15 | `github-dark` | GitHub Dark | neutral, crisp, familiar | Stashify | MIT |
| D16 | `nightfox` | Nightfox | deep blue-teal night | Stashify | MIT |
| D17 | `material-palenight` | Material Palenight | purple-blue Material night | Stashify | MIT |
| D18 | `solarized-dark` | Solarized Dark | deep teal classic | Stashify | MIT |
| D19 | `noir` | Noir | true-black OLED, bone accent | **new** (Marquee) | original |
| D20 | `ember` | Ember | glowing orange on warm brown-black | **new** (Marquee) | original |

Light (L1 is Dawn, the default's partner for "match system"):
| # | id | Name | Mood | Source | Licence |
|---|---|---|---|---|---|
| L1 | `rose-pine-dawn` | Rosé Pine Dawn | warm parchment, iris accent | Marquee (3 fixes) | MIT |
| L2 | `catppuccin-latte` | Catppuccin Latte | creamy lavender light | Stashify | MIT |
| L3 | `tokyo-night-day` | Tokyo Night Day | cool daylight blue-grey | Stashify | MIT |
| L4 | `gruvbox-light` | Gruvbox Light | retro cream paper | Stashify | MIT |
| L5 | `everforest-light` | Everforest Light | pale sage and straw | Stashify | MIT |
| L6 | `solarized-light` | Solarized Light | warm cream, teal and orange | Stashify | MIT |
| L7 | `one-light` | One Light | Atom light, clean blue | Stashify | MIT |
| L8 | `ayu-light` | Ayu Light | bright white, orange accent | Stashify | MIT |
| L9 | `github-light` | GitHub Light | neutral, crisp, familiar | Stashify | MIT |
| L10 | `kanagawa-lotus` | Kanagawa Lotus | washi paper and ink | Stashify | MIT |
| L11 | `dayfox` | Dayfox | warm sand with teal-blue | Stashify | MIT |
| L12 | `dawnfox` | Dawnfox | soft rose-lavender morning | Stashify | MIT |
| L13 | `material-lighter` | Material Lighter | airy white, teal | Stashify | MIT |
| L14 | `flexoki-light` | Flexoki Light | inky paper, warm and readable | Stashify | MIT |
| L15 | `night-owl-light` | Night Owl Light | cool white, daylight owl | Stashify | MIT |
| L16 | `papercolor-light` | PaperColor Light | print-like muted red/blue | Stashify | MIT |
| L17 | `selenized-light` | Selenized Light | tuned-contrast cream | Stashify | MIT |
| L18 | `alucard` | Alucard | Dracula's cream-and-purple twin | Stashify | MIT |
| L19 | `oxocarbon-light` | Oxocarbon Light | IBM Carbon cool white | Stashify | Apache-2.0 |
| L20 | `paper` | Paper | newsprint white, ink-blue accent | **new** (Marquee) | original |

Only 3 of 40 are original because the well-known sets are what Nitin asked to favour; if more original themes are wanted, Marquee's `midnight, graphite, lagoon, plum, sakura` (dark) and `sand, mint, lavender, blush, sky` (light) are already contrast-proved Lucent sets. Catppuccin's four flavours: Mocha/Macchiato/Frappé are D3–D5 and Latte is L2, so the family is complete.

### C2. Theme file format (portable across Marquee, Stashify, LumaShow, HomeLabber)
Superset of Marquee's `lucent-colour-roles/1`: same 20 role names, same order, same `#RRGGBB[AA]` straight-alpha hex, so a Marquee or Stashify theme drops in unchanged; the new `backdrop` block is optional for those apps (they ignore it) and is **always derived from roles** (glow colours are role *names*, not hex), so a palette stays one source of truth.

Fields: `id` kebab-case, `name`, `mode` dark|light, `mood`, `licence`, `colors` (20 roles), `backdrop`:
- `deep` darkest ground (dark: canvas mixed 35 % to black; light: canvas), painted under glass.
- `glows[]` = large soft elliptical radial blooms `{colour: role, x, y, rx, ry, alpha}` in screen-fraction units (the Stashify wallpaper recipe: accent top-left, live top-right, info bottom). Used as the cheap (T0/T1) backdrop.
- `mesh` = 3x3 `MeshGradient` colour list as `"role/alpha"` or `"deep"` (the HomeLabber `Ambient.swift` arrangement). Used for the T2 animated backdrop.
- `veil` = functional scrim so rows sit on deep: dark `{top:0, mid:.28, bottom:.8}`, light `{radial:.45}`.
- `card` = `{radius:24, fillBlur:0, stroke:"edge", shadow:[x,y,blur,alpha]}`; glass is the `glass` role fill + 1 pt `edge` rim, top-lit; real iOS 26 `glassEffect` only on bars/chips (Marquee §6 rule: flat fills for content, system glass for navigation).
- `strength` ∈ (0,1] = global multiplier on every glow and mesh alpha, **solved by the builder** as the largest value whose composited worst case passes the checker (observed 0.33–1.00; default `rose-pine` 0.60).
- Runtime-only, not stored: `tint` (e.g. per-source or per-notification-app hue) may replace the accent glow colour at alpha ≤ `glows[0].alpha*strength`, which keeps the proof valid (Helmarr's per-service hue idea, kept provable the Marquee way).

Example (generated by `pulser-build_themes.py`, shortened only by whitespace):
```json
{ "schema": "lucent-colour-roles/1+pulser-backdrop/1", "default": "rose-pine",
  "roles": ["canvas","sheet","scrim","glass","glassRaised","edge","edgeRaised","ink","ink2","ink3","focus","focusInk","trackOff","accent","accentInk","positive","warning","danger","info","live"],
  "themes": [ {
    "id": "rose-pine", "name": "Rosé Pine", "mode": "dark",
    "mood": "Dusky violet and rose; the house default", "licence": "MIT",
    "colors": { "canvas": "#191724", "sheet": "#1F1D2EE8", "scrim": "#120E1A6B", "glass": "#120E1A66", "glassRaised": "#2C263A8F",
      "edge": "#FFFFFF1F", "edgeRaised": "#FFFFFF33", "ink": "#F2EFF6", "ink2": "#F2EFF6A8", "ink3": "#F2EFF66B",
      "focus": "#F2EDE8FA", "focusInk": "#17131F", "trackOff": "#FFFFFF29", "accent": "#A79BF5", "accentInk": "#17131F",
      "positive": "#9CCFD8", "warning": "#F6C177", "danger": "#EB6F92", "info": "#9CCFD8", "live": "#EB6F92" },
    "backdrop": { "deep": "#100F17", "strength": 0.6,
      "glows": [ {"colour":"accent","x":0.06,"y":-0.10,"rx":1.1,"ry":0.60,"alpha":0.22},
                 {"colour":"live","x":1.04,"y":0.0,"rx":0.9,"ry":0.55,"alpha":0.12},
                 {"colour":"info","x":0.5,"y":1.25,"rx":1.0,"ry":0.70,"alpha":0.12} ],
      "mesh": { "cols": 3, "rows": 3, "colours": ["accent/.55","info/.40","deep","live/.30","accent/.34","info/.26","deep","accent/.30","deep"] },
      "veil": { "top": 0.0, "mid": 0.28, "bottom": 0.8 },
      "card": { "radius": 24, "fillBlur": 0, "stroke": "edge", "shadow": [0, 6, 18, 0.25] },
      "motion": { "driftSeconds": 40, "fps": 10 } } } ] }
```
Rendering recipe for Pulser (a Helmarr-feel using only provable parts): paint `deep`; add the glows (or the mesh, drifting at 10 fps, frozen under Reduce Motion / Low Power as in HomeLabber) at `alpha*strength`; add the `veil`; cards = `glass` fill + 1 pt top-lit `edge` hairline, radius 24, no blur; bars/chips = iOS 26 Liquid Glass; accent only on selected tab glyph, progress, small pills. Under Reduce Transparency resolve `sheet/glass` to opaque composites over `canvas` (Marquee §5.3).

Notes from building the 40 (all in the file):
- Official light palettes ship a white `focus` ring (1.0:1 on cream); builder swaps to `ink@FA` with `canvas` as `focusInk` (what Marquee did for Dawn). 
- Stashify's extra derived roles (`accentText`, `dangerText`, … tuned in OKLCH L) are **not** stored; derive at runtime by mixing toward ink until 4.5:1 (Marquee §5.3 algorithm). The checker reports semantic glyph roles as advisory only.
- Rosé Pine here is the Lucent house version (accent `#A79BF5`, not the official iris `#C4A7E7`; the official one is Stashify's `rose-pine`). Info = positive in Lucent dark: keep icon + words.

### C3. Automatic contrast verification (Linux, Python 3 stdlib only)
Rule: composite everything (Lucent §3), test the worst backdrop. Grounds tested: flat `canvas`, `deep`, each glow at its scaled peak, all glows stacked, and every mesh stop at its scaled alpha. On each ground the surfaces tested are bare ground (page titles), `sheet`, `glass`, and `glassRaised` over `glass`. Required: `ink` and `ink2` ≥4.5 on every ground × surface; on flat grounds `accent`, readable track (ink@.60) ≥3 on every surface, `focus` ≥3; `accentInk`/accent and `focusInk`/focus ≥4.5; structure: exactly 20 dark + 20 light, default `rose-pine`, role names and order exactly Lucent's, unique ids. Advisory: semantic roles <3:1 as raw glyphs. Not covered (add later if needed): poster art under text (use the opaque-sheet rule), ink3 (hint-only), distinctness between themes (reuse Marquee's `check_themes.py` OKLab rule), Increase Contrast.

Run result (executed here on the generated file): **`RESULT: PASS (40 themes, 0 failing)`**. Before the strength solver, the same checker failed all 40 (text on the brightest mesh stops fell to 2.8–4.4:1; light-theme focus rings 1.0:1), so it does bite. Min over the set: ink on bare ground ≥5.0 (min), ink2 on sheet ≥5.4, accent on sheet ≥3.0 (lowest: ayu-light and solarized-light, 3.0).

Commands: `python3 pulser-build_themes.py pulser-themes.json` (needs the Stashify generated CSS and Marquee `themes.json` at their `/data/home/` paths; it rewrites focus where needed and solves `strength`), then `python3 pulser-check_themes.py pulser-themes.json` (exit 1 on any required failure; wire it into CI like Marquee's gate).

`pulser-check_themes.py` (57 lines, complete):
```python
#!/usr/bin/env python3
"""python3 check_themes.py pulser-themes.json  -> exit 1 if any required composited-contrast rule fails (Lucent s3)."""
import json, re, sys, math
BODY, CTRL = 4.5, 3.0
def P(s):
    m = re.fullmatch(r"#([0-9A-Fa-f]{6})([0-9A-Fa-f]{2})?", s); assert m, s
    h = m.group(1); return [int(h[i:i+2], 16)/255 for i in (0,2,4)], int(m.group(2),16)/255 if m.group(2) else 1.0
def over(fg, under, a=None):                      # composite straight-alpha fg over opaque rgb
    (c, al) = fg; al = al if a is None else a
    return [x*al + u*(1-al) for x, u in zip(c, under)]
def lin(c): return c/12.92 if c <= .04045 else ((c+.055)/1.055)**2.4
def Y(c): return .2126*lin(c[0]) + .7152*lin(c[1]) + .0722*lin(c[2])
def ratio(a, b): hi, lo = sorted((Y(a), Y(b)), reverse=True); return (hi+.05)/(lo+.05)
def check(t):
    R = {k: P(v) for k, v in t["colors"].items()}; bd = t["backdrop"]
    canvas = R["canvas"][0]; deep = P(bd["deep"])[0]
    grounds = {"canvas": canvas, "deep": deep}; stack = canvas
    k = bd.get("strength", 1.0)                      # global multiplier the builder solved for (<= 1)
    for g in bd["glows"]:
        col = R[g["colour"]][0]
        grounds["glow:"+g["colour"]] = over((col, 1), canvas, g["alpha"]*k); stack = over((col, 1), stack, g["alpha"]*k)
    grounds["glow:all"] = stack
    for tok in bd["mesh"]["colours"]:
        n, _, a = tok.partition("/")
        if n in R and a: grounds["mesh:"+tok] = over((R[n][0], 1), canvas, float(a)*k)
    fails, worst, warns = [], {}, []
    def need(name, r, floor):
        worst[name] = min(worst.get(name, 99), r)
        if r < floor: fails.append(f"{name} {r:.2f}<{floor}")
    for gn, g in grounds.items():
        surf = {"ground": g, "sheet": over(R["sheet"], g), "glass": over(R["glass"], g),
                "raised": over(R["glassRaised"], over(R["glass"], g))}          # raised card sits on a glass card
        for sn, s in surf.items():
            for ink in ("ink", "ink2"): need(f"{ink}/{sn}", ratio(over(R[ink], s), s), BODY)
            if gn not in ("canvas", "deep"): continue                            # controls sit on flat surfaces
            need(f"track/{sn}", ratio(over(R["ink"], s, .60), s), CTRL)           # readable slider track
            need(f"accent/{sn}", ratio(over(R["accent"], s), s), CTRL)            # accent as a control/glyph
            need(f"focus/{sn}", ratio(over(R["focus"], s), s), CTRL) if sn == "ground" else None
            for kk in ("positive", "warning", "danger", "info", "live"):          # advisory: use derived *Text for words
                r = ratio(over(R[kk], s), s); warns.append(f"{kk}/{sn} {r:.2f}") if r < CTRL else None
    acc = over(R["accent"], canvas)
    need("accentInk/accent", ratio(over(R["accentInk"], acc), acc), BODY)
    foc = over(R["focus"], canvas); need("focusInk/focus", ratio(over(R["focusInk"], foc), foc), BODY)
    return fails, worst, sorted(set(warns))
def main(path):
    d = json.load(open(path)); th = d["themes"]; bad = 0
    ids = [t["id"] for t in th]; assert len(set(ids)) == len(ids), "duplicate id"
    nd = sum(t["mode"] == "dark" for t in th); nl = sum(t["mode"] == "light" for t in th)
    if (nd, nl) != (20, 20) or d["default"] != "rose-pine": print(f"COVERAGE FAIL dark={nd} light={nl} default={d['default']}"); bad += 1
    for t in th:
        assert list(t["colors"]) == d["roles"], f"{t['id']}: roles must be exactly the 20 Lucent names, in order"
        f, w, wr = check(t); bad += bool(f)
        print(f"{'FAIL' if f else 'ok  '} {t['id']:<22} {t['mode']:<5} ink {w['ink/ground']:.1f} ink2 {w['ink2/sheet']:.1f} acc {w['accent/sheet']:.1f}"
              + (f"  !! {'; '.join(f[:4])}" if f else "") + (f"  [advisory {len(wr)}]" if wr else "") + f"  k={t['backdrop'].get('strength',1):.2f}")
    print(f"RESULT: {'PASS' if not bad else 'FAIL'} ({len(th)} themes, {bad} failing)"); return 1 if bad else 0
if __name__ == "__main__": sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "pulser-themes.json"))
```

### C4. Caveats
- Contrast is proven for the *file*; the real GPU render (Liquid Glass tint/refraction, Increase Contrast, the iOS 27 glass slider) must still be screenshot-checked on a device. Glass on top of glass reads flat (Marquee §5.2): keep chips solid.
- The default's `strength` is 0.60 and Rosé Pine Moon's 0.33 (its info/accent glows are bright against a light-ish canvas), so Moon's backdrop will look calmer than the others; raise by choosing lower glow alphas or a lighter ink rather than raising `strength` past the proof.
- Helmarr's calendar-card "poster glow" and blurred-art page backdrop have no theme equivalent here. For Pulser the analogue is a per-source (notification app) tint at the capped alpha; verify it with the same checker by treating the tint as a fourth glow.
- Licences are from memory (see C1).
