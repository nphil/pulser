# Pulser: Apple UI research (primary Apple sources; fetched Dec 2026)
Tags: [UNVERIFIED] = no Apple primary source seen. [3P] = third-party source.
Short answer: the plan is feasible. The one hard limit: a FREE Apple account cannot do Push, Siri, Time Sensitive (see Q5).

## 0. Which SDK / OS is current
- iOS 27 shipped 2026-09-14: https://images.apple.com/newsroom/2026/09/major-updates-for-apples-software-platforms-are-now-available
- Xcode 27.2 = Swift 6.4 + iOS 27.2 SDK, needs macOS Tahoe 26.6+: https://developer.apple.com/documentation/xcode-release-notes/xcode-27_2-release-notes
- Xcode 27.3 RC exists (iOS 27.3 SDK): https://developer.apple.com/documentation/xcode-release-notes/xcode-27_3-release-notes
- iOS 27 supports iPhone 11 and later; App Store Connect will require the iOS 27 SDK from April 2027 [3P]: https://air.build/blog/ios-27-features-for-developers/
- Real xcodebuild/actool/Icon Composer need macOS. Linux alternative: xtool (SwiftPM, no Xcode project): https://xtool.sh/documentation/xtool/ ; app extensions supported: https://raw.githubusercontent.com/xtool-org/xtool/main/Documentation/xtool.docc/Appex.md
- xtool icon = one PNG via `iconPath` in xtool.yml (ideally 1024x1024): https://raw.githubusercontent.com/xtool-org/xtool/main/Documentation/xtool.docc/Control.md ; `.xcassets` compile support is an OPEN, unmerged PR (Oct 2026): https://github.com/xtool-org/xtool/pull/325
- xtool prefixes the bundle ID when signing with a free account: same Control.md link.

## 1. HIG essentials
Two layers (most important idea)
- UI layer = bars, tabs, controls, sheets = glass, keep standard. Content layer = where brand/colour/background live. https://developer.apple.com/videos/play/wwdc2026/251/
- Move colour out of solid bars into scroll content so glass picks it up; use accent sparingly; no logo in chrome: same session.
- Glass is for the functional layer only; do NOT put it on content (lists, cards). Use standard materials (ultra-thin/thin/regular/thick) in content. HIG Materials (changed 2025-09-09): https://developer.apple.com/design/human-interface-guidelines/materials
- Never glass-on-glass. Regular vs Clear never mixed. Clear only when: over media-rich content, a dim layer is acceptable, and content above is bold/bright. https://developer.apple.com/videos/play/wwdc2025/219/
- => Pulser "glass-style cards": use `.regular`/`.ultraThinMaterial` fills for cards in content; reserve `glassEffect` for floating controls. Apple's wording makes glass cards a deviation. Decision for Main.
- Exception: transient interactive elements (sliders/toggles) may use glass: Materials page above.

Navigation
- Tab bar: navigation only, never actions; no More/overflow tab; do not hide/disable tabs; badges only for critical info; avoid tab label colours close to content backgrounds. HIG Tab bars (changed 2026-06-08): https://developer.apple.com/design/human-interface-guidelines/tab-bars
- Tab bar can minimise on scroll and host a bottom accessory; search can be a trailing search tab: same page + https://developer.apple.com/videos/play/wwdc2025/323/
- Search: place at bottom if room; search as a tab, or toolbar; local filtering = inline. HIG Search fields (2026-06-08): https://developer.apple.com/design/human-interface-guidelines/search-fields
- Toolbars: reduce backgrounds/tint, let content layer colour them, one `.prominent` trailing primary action, about 3 groups max. HIG Toolbars (2025-12-16): https://developer.apple.com/design/human-interface-guidelines/toolbars
- Sheets: Cancel leading, Done trailing; medium+large detents; grabber; swipe to dismiss. HIG Sheets (2026-03-24): https://developer.apple.com/design/human-interface-guidelines/sheets
- iOS 26+ partial sheets are inset with a glass background that turns opaque at full height; remove custom `presentationBackground`: https://developer.apple.com/videos/play/wwdc2025/323/
- Lists: text is best scanned in rows; use a collection for many images; grouped style for sections; no index with trailing controls. https://developer.apple.com/design/human-interface-guidelines/lists-and-tables
- Titles/typography: use built-in text styles; custom fonts must scale with Dynamic Type (WWDC26 251 above). Typography page (2025-12-16): https://developer.apple.com/design/human-interface-guidelines/typography
- SF Symbols 27: 7,000+ symbols, Draw On/Off, Variable Draw, gradient rendering, 4 rendering modes (mono/hierarchical/palette/multicolor): https://developer.apple.com/sf-symbols/
- Custom per-topic icons: SF Symbols or emoji both fine [INFERENCE]; custom symbols importable per the symbols page.

Colour, themes, backgrounds, contrast
- Glass has no inherent colour; tint sparingly, only for primary action/status; colour the background not the symbols. HIG Color (2025-12-16): https://developer.apple.com/design/human-interface-guidelines/color
- Over colourful backgrounds prefer monochrome toolbars/tab bars: same page.
- Every custom colour needs light, dark and Increase Contrast variants; keep the top-of-scroll resting state legible: same page.
- Contrast 4.5:1 for text up to 17 pt; offer higher contrast with Increase Contrast. Text must scale to at least 200%. Touch targets 44x44 pt (28 minimum). Reduce Motion: tighten springs, cut zoom. HIG Accessibility (2025-06-09): https://developer.apple.com/design/human-interface-guidelines/accessibility
- Scroll edge effect blurs/dims content under bars; remove your own darkening behind bar items or it fights the effect: https://developer.apple.com/videos/play/wwdc2025/323/
- Theme advice for 40 themes: each theme must supply a legible dark scrim/contrast pair; test with the iOS 27 Liquid Glass slider (see Q6) and Increase Contrast. [INFERENCE from the rules above]

## 2. SwiftUI glass APIs
- Core: `glassEffect(_:in:)` (default `.regular`, Capsule), `Glass` = `.regular/.clear/.identity`, `.tint(_)`, `.interactive(_)`; `GlassEffectContainer(spacing:)`, `glassEffectID(_:in:)`, `glassEffectUnion`, `GlassEffectTransition`; `.buttonStyle(.glass)` / `.glassProminent`. https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views ; https://developer.apple.com/documentation/swiftui/glass
- Introduced June 2025 (iOS 26): https://developer.apple.com/documentation/updates/swiftui (June 2025 section). Exact per-symbol minimum OS pages not re-checked: [UNVERIFIED] but iOS 26+ is implied.
- Glass cannot sample other glass; nearby glass in different containers gives inconsistent results, so group in one `GlassEffectContainer`: https://developer.apple.com/videos/play/wwdc2025/323/
- Cost: Apple says too many effects/containers degrade performance; limit glass on screen. The container renders its effects together for speed: https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views . No numeric cost published [UNVERIFIED].
- Reduce Transparency makes glass frostier and hides more of what is behind; Increase Contrast makes elements near black/white with a border; Reduce Motion lowers effects and removes elasticity. All automatic for standard glass: https://developer.apple.com/videos/play/wwdc2025/219/
- Custom opaque fills break the glass look; use `.tint` instead (same session 219).
- `backgroundExtensionEffect()`: mirrors and blurs content into safe-area edges; use one, with discretion: https://developer.apple.com/documentation/swiftui/view/backgroundextensioneffect()
- `scrollEdgeEffectStyle(_:for:)` default automatic, `.hard` for pinned accessory headers; `safeAreaBar` registers custom bars: https://developer.apple.com/videos/play/wwdc2025/219/ and updates page above.
- `ConcentricRectangle` for corners that follow the screen/container: session 323 above.

Where a themed gradient/mesh sits
- Put it in the content layer behind a `ScrollView`/`List` (e.g. `.background { MeshGradient/LinearGradient }.ignoresSafeArea()`), and let the system bars sit on top. WWDC26 251: colour belongs in scroll content so glass picks it up: https://developer.apple.com/videos/play/wwdc2026/251/
- Keep the background static or very slow; the glass samples it every frame (see Q3).
- Do not draw a custom bar background; use scroll edge effect + `backgroundExtensionEffect` for hero art.
- `MeshGradient` is iOS 18+: https://developer.apple.com/documentation/swiftui/meshgradient

## 3. 120 Hz performance
Refresh rate
- ProMotion iPhones: 13 Pro and later, 17 and later, Air. Range 10-120 Hz. System handles pacing for SwiftUI/UIKit/CAAnimation; you cannot force a rate. https://developer.apple.com/documentation/quartzcore/optimizing-iphone-and-ipad-apps-to-support-promotion-displays
- Without `CADisableMinimumFrameDurationOnPhone`=YES, Core Animation will not use rates above 60 Hz and `CADisplayLink` is throttled. Add the key (needed for custom drawing/animation hints). Same doc + https://developer.apple.com/documentation/bundleresources/information-property-list/cadisableminimumframedurationonphone
- Whether plain SwiftUI scrolling hits 120 Hz without the key: not stated by Apple [UNVERIFIED]. Add the key anyway.
- System disables faster rates in Low Power Mode or when the device is hot; apps must work at any rate (same doc). Exact "60 Hz cap" wording only in [3P] press, so treat as "reduced/may be 60".
- Frame budget: 8.3 ms at 120 Hz; hitch rate (ms of stall per second): <=10 good, <=25 warning, <=50 critical, >50 urgent. https://developer.apple.com/documentation/xcode/understanding-hitches-in-your-app
- Commit hitch (main thread late) vs render hitch (GPU late): same doc.

SwiftUI rules from Apple
- View bodies run on main thread; slow bodies miss deadlines. SwiftUI instrument flags bodies >0.5 ms orange, >1 ms red. Precompute formatted strings, keep formatters in a model, not in `body`. https://developer.apple.com/documentation/xcode/understanding-and-improving-swiftui-performance and https://developer.apple.com/videos/play/wwdc2025/306/
- Fewer unneeded updates: `@Observable` tracks only properties a view reads (ObservableObject re-renders on any `@Published`). Make one small view per row, read only what it shows: https://developer.apple.com/documentation/swiftui/migrating-from-the-observable-object-protocol-to-the-observable-macro and the perf doc above.
- Lazy stacks prefetch/estimate sizes: do setup eagerly (not `onAppear`), avoid changing subview counts inside `ForEach`, avoid `onAppear`/`onGeometryChange` driven layout, keep long-lived state outside rows. https://developer.apple.com/videos/play/wwdc2026/321/
- Apple's own advice: wrap in ScrollView, switch to lazy stacks as issues arise: https://developer.apple.com/documentation/swiftui/creating-performant-scrollable-stacks
- List vs LazyVStack vs UICollectionView: Apple gives no benchmark [UNVERIFIED]. `List` gives swipe actions, selection, accessibility for free; since iOS 27 swipe actions and reordering also work on any scroll view / LazyVStack (https://developer.apple.com/documentation/updates/swiftui). `UIHostingConfiguration` (iOS 16+) hosts SwiftUI cells inside UICollectionView if a screen needs it: https://developer.apple.com/documentation/swiftui/uihostingconfiguration
- Graphics: `drawingGroup` flattens a view into one offscreen Metal image (good for many cheap overlapping shapes, bad for text/changing content): https://developer.apple.com/documentation/swiftui/view/drawinggroup(opaque:colormode:) . Blur + shaders run per pixel on GPU: https://developer.apple.com/videos/play/wwdc2026/322/
- Animated backgrounds: `TimelineView(.animation)` fires every frame; keep per-frame work tiny: same session + https://developer.apple.com/documentation/swiftui/timelineview . Cost numbers for MeshGradient/blur: none published [UNVERIFIED]; measure on device.
- Images: decode off main with `preparingForDisplay()` / `preparingThumbnail(of:)` (iOS 15+): https://developer.apple.com/documentation/uikit/uiimage/preparingfordisplay() . `AsyncImage` now caches via HTTP by default in iOS 27 (https://developer.apple.com/documentation/ios-ipados-release-notes/ios-ipados-27-release-notes), but for per-topic icons own an explicit cache/downsample.
- Tools: Instruments SwiftUI template (Update Groups, Long View Body, Long Representable), Hangs/Hitches, Animation Hitches, Time Profiler, plus new Swift Concurrency instrument and run comparisons in Xcode 27: https://developer.apple.com/wwdc26/guides/xcode ; https://developer.apple.com/videos/play/wwdc2026/268/ ; Instruments 26 SwiftUI: https://developer.apple.com/videos/play/wwdc2025/306/
- Always profile on a real ProMotion iPhone, release build; hitch tech talk: https://developer.apple.com/videos/play/tech-talks/10855/

## 4. App icon
- Two formats: single PNG (system auto-splits into 2 layers) or layered Icon Composer file. 1024x1024 for iOS. Appearances: default, dark, clear light/dark, tinted light/dark; missing ones are generated. Layers must be square/unmasked; system adds highlights/blur. Colour: sRGB, Gray Gamma 2.2, Display P3. HIG App icons (updated 2026-10-28): https://developer.apple.com/design/human-interface-guidelines/app-icons
- Icon Composer `.icon`: layers SVG/PNG, max 4 groups, previews default/dark/mono; v27 compares 26 vs 27 rendering; one `.icon` covers all platforms; refraction/specular visible only on OS 27+: https://developer.apple.com/documentation/xcode/creating-your-app-icon-using-icon-composer
- App Icon build setting = the `.icon` filename without extension (same doc).
- Asset-catalog route: one 1024 PNG yields all sizes on iOS; dark variant needs transparent background; tinted variant must be grayscale: https://developer.apple.com/documentation/xcode/configuring-your-app-icon
- Hand/script authoring on Linux: `.icon` is a folder with `icon.json` + `Assets/*.svg|png` [3P, format not documented by Apple, [UNVERIFIED]]: https://github.com/yahyakhalid/flutter-icon-composer/blob/main/doc/research.md . Can be written by script, but compiling to the final asset needs `actool` (macOS) [3P]. An asset catalog `AppIcon.appiconset` with one PNG is plain JSON + PNG (hand-writable) and compiles with Xcode.
- Linux/xtool path: one PNG via `iconPath` (see Q0). Gives a flat icon without the layered glass depth.
- Design grid / safe zone: HIG page above; use a 1024 canvas, no pre-rounded corners, keep detail simple [HIG page]. Exact grid numbers not extracted [UNVERIFIED].
- Alternate icons: each alternate = its own `.icon`/icon set; add names to `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES`; Xcode writes `CFBundleAlternateIcons`; call `UIApplication.shared.setAlternateIconName(_:)` (async throws; nil = primary); the system shows a confirmation alert. Alternates need dark/clear/tinted variants too. https://developer.apple.com/documentation/Xcode/configuring-your-app-to-use-alternate-app-icons ; https://developer.apple.com/documentation/uikit/uiapplication/setalternateiconname(_:completionhandler:)
- Per-theme icon switching (40 themes) is possible but each alternate adds an asset; consider a handful.

## 5. System integration (and what a FREE sideload account allows)
Capability table (Apple). Columns: paid ADP, Enterprise, free "Apple Developer". https://developer.apple.com/help/account/reference/supported-capabilities-ios
- FREE has: App Groups, Background Modes, Keychain Sharing, Data Protection, Maps.
- FREE lacks: Push Notifications, Siri, Time Sensitive Notifications, Communication Notifications, App Attest, iCloud/CloudKit, Associated Domains, Personal VPN, Network Extensions, Hotspot, Wallet.
- Free-account sideload practicalities [3P]: 10 App IDs, each expires after 7 days; every app extension uses an App ID: https://faq.altstore.io/altstore-classic/app-ids . xtool notes some entitlements fail on free accounts: Control.md link in Q0.

Per feature
- Widgets (WidgetKit): widget extension (separate process), timelines, `containerBackground` so tinted/clear Home Screens swap in glass. https://developer.apple.com/videos/play/wwdc2026/277/ . Sharing data app<->widget needs App Groups: FREE ok. Works on dev-signed apps [INFERENCE from table]. Push-refreshed widgets (`WidgetPushHandler`, iOS 26+) need push: https://developer.apple.com/documentation/widgetkit/widgetpushhandler => not on free.
- Control Center / Lock Screen / Action button controls: `ControlWidget` buttons/toggles via App Intents, inside the widget extension: https://developer.apple.com/documentation/widgetkit/creating-controls-to-perform-actions-across-the-system . No special capability listed; expect OK on free [INFERENCE]. iOS 18+ [UNVERIFIED on page, known].
- Live Activities: Info.plist `NSSupportsLiveActivities`=YES + widget extension; max 8 hours active, Lock Screen leftover up to 4 hours: https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities . Local start/update from the running app: no push capability needed [INFERENCE].
- Live Activity push (remote start/update/end, push-to-start token `pushToStartTokenUpdates`, iOS 17.2+/18 payload options, `apns-priority` 5 or 10): needs the Push Notifications capability => PAID only. https://developer.apple.com/documentation/activitykit/starting-and-updating-live-activities-with-activitykit-push-notifications
- Broadcast push (channels): needs Push capability and broadcast enabled on developer.apple.com (not via Xcode); built for same activity to many people, so wrong shape for a personal ntfy client. Same doc + WWDC26 223 https://developer.apple.com/videos/play/wwdc2026/223/
- App Intents / App Shortcuts (`AppShortcutsProvider`, iOS 16+): no capability; works on free [INFERENCE]. https://developer.apple.com/documentation/appintents/appshortcutsprovider
- Focus filters (`SetFocusFilterIntent`, iOS 16+): an App Intent, no entitlement listed: https://developer.apple.com/documentation/appintents/setfocusfilterintent . Free OK [INFERENCE]. Note: it filters what the APP shows; it does not filter system notifications. Mapping notification filtering needs `com.apple.developer.usernotifications.filtering` (Apple-approved, per xtool Control.md).
- Spotlight: `CSSearchableIndex` (iOS 9+) on-device index, no capability: https://developer.apple.com/documentation/corespotlight/cssearchableindex ; iOS 27 adds entity/intent schemas feeding the Spotlight semantic index: https://developer.apple.com/ios/whats-new/
- Remote push of ordinary notifications also needs `aps-environment` (Push capability): paid only. Dev-signed (paid) builds use the sandbox APNs, not production; see ApplePushResearch peer for the transport design. Quirk seen in iOS 27 notes: a Now Playing push API always provisions production tokens even with `aps-environment=development` (https://developer.apple.com/documentation/ios-ipados-release-notes/ios-ipados-27-release-notes).
- Without push on a free account: the app can only refresh when running/background-fetch allows. Real-time delivery of ntfy messages then needs a persistent connection the system will not keep. Flag for Main: the free-account route cannot deliver reliable alerts [INFERENCE].

## 6. iOS 27 vs 26 (notifications, glass, theming)
- Liquid Glass gets a user slider in Settings: ultraclear to fully tinted; icons sharper. https://images.apple.com/newsroom/2026/09/major-updates-for-apples-software-platforms-are-now-available => themes must survive ultraclear AND heavily tinted glass.
- `UIDesignRequiresCompatibility` (the iOS 26 design opt-out) is ignored when building for iOS 27+: https://developer.apple.com/documentation/bundleresources/information-property-list/uidesignrequirescompatibility
- Apps auto-adopt the refreshed glass on 27: https://developer.apple.com/videos/play/wwdc2026/269/
- Notifications UI: critical alerts no longer auto-enabled at the permission prompt: https://developer.apple.com/documentation/ios-ipados-release-notes/ios-ipados-27-release-notes . No other notification-UI change found in primary sources [UNVERIFIED]. Apple's consumer pages are JS-only and returned nothing.
- New SwiftUI 27: `Tab(role: .prominent)`, toolbar `visibilityPriority`, `ToolbarOverflowMenu`, `topBarPinnedTrailing`, `toolbarMinimizationBehavior` (renamed from `toolbarMinimizeBehavior`), reorderable containers, `swipeActionsContainer`, item-based alerts, sheet `crossFade` transition: https://developer.apple.com/documentation/updates/swiftui (June 2026)
- Build-time: `@State` is a macro (back-deployed to iOS 17), `ContentBuilder` replaces `ViewBuilder`: same page.
- New Sept 2026 (iOS 27.1, iPhone Duo foldable): `ArrangementView`, `ReservedRegion` (camera/hinge), hinge angle, vertical-axis toolbars: same page. Check layouts for a second, wider form factor.

## Surprises / recent changes (read these first)
1. Free account = no Push. The product's core (alerts) likely needs the paid program (US$99/yr) [INFERENCE from capability table]. https://developer.apple.com/help/account/reference/supported-capabilities-ios
2. iOS 27 ignores the opt-out from the new design; no escape hatch.
3. New required items for apps built with the 27 SDK: a launch screen entry in Info.plist and the UIKit scene lifecycle (SwiftUI App lifecycle already qualifies [INFERENCE]): https://developer.apple.com/documentation/ios-ipados-release-notes/ios-ipados-27-release-notes
4. User-controlled glass slider: designs cannot assume the glass look.
5. iPhone apps become resizable (iPhone Mirroring): use size classes, not fixed widths: same release notes.
6. Hitch thresholds are now 10/25/50 ms/s (older notes say 5/10): hitches doc above.
7. `AsyncImage` caches by default; `toolbarMinimizeBehavior` renamed; `TabView` selection must be a visible tab or it can crash: release notes above.
8. App icon HIG changed 2026-10-28 (nonlayered PNG now first-class).
9. Xcode 27 needs macOS Tahoe 26.6+; no Linux build path in Apple tooling (xtool is third-party, no asset catalog yet).
10. SF Symbols 27 adds Variable Draw; `canOpenURL:` deprecated.
Next step for Main: decide paid vs free account (it gates Q5), then glass-vs-material for cards.
