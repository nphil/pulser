import SwiftUI
import Observation

/// The appearance choices: one theme per mode (Match system / Light / Dark) and the channel glow. Saved in UserDefaults, so
/// launch arguments such as `-theme.dark noir` override them (the UI tests rely on that).
@Observable @MainActor
final class ThemeStore {
    private(set) var matchSystem: Bool
    private(set) var light: Theme
    private(set) var dark: Theme
    /// The mode on screen while `matchSystem` is off.
    private(set) var fixedMode: ThemeMode
    private(set) var channelGlow: Bool

    private enum Key {
        static let matchSystem = "theme.matchSystem"
        static let light = "theme.light"
        static let dark = "theme.dark"
        static let fixedMode = "theme.fixedMode"
        static let channelGlow = "theme.channelGlow"
    }

    init() {
        let defaults = UserDefaults.standard
        let catalog = ThemeCatalog.bundled
        matchSystem = defaults.object(forKey: Key.matchSystem) == nil || defaults.bool(forKey: Key.matchSystem)
        light = catalog.theme(id: defaults.string(forKey: Key.light), mode: .light)
        dark = catalog.theme(id: defaults.string(forKey: Key.dark), mode: .dark)
        fixedMode = defaults.string(forKey: Key.fixedMode).flatMap(ThemeMode.init(rawValue:)) ?? .dark
        channelGlow = defaults.object(forKey: Key.channelGlow) == nil || defaults.bool(forKey: Key.channelGlow)
    }

    /// The theme on screen when the iPhone's appearance is `systemScheme`.
    func theme(for systemScheme: ColorScheme) -> Theme {
        selected(for: matchSystem ? ThemeMode(systemScheme) : fixedMode)
    }

    /// The scheme a presentation forces: none while matching the iPhone, the theme's own otherwise. Each
    /// sheet applies it, because the modifier reaches only the nearest presentation.
    func presentationScheme(for theme: Theme) -> ColorScheme? {
        matchSystem ? nil : theme.mode.colorScheme
    }

    func selected(for mode: ThemeMode) -> Theme {
        mode == .dark ? dark : light
    }

    /// Whether the picker marks `theme`: it fills its mode's slot and, with matching off, that mode shows.
    func isSelected(_ theme: Theme) -> Bool {
        selected(for: theme.mode).id == theme.id && (matchSystem || theme.mode == fixedMode)
    }

    /// Fills the theme's mode slot; with matching off that mode also becomes the one on screen. One change, so the screen
    /// never shows a mix of two themes.
    func select(_ theme: Theme) {
        if theme.mode == .dark { dark = theme } else { light = theme }
        if !matchSystem { fixedMode = theme.mode }
        save()
    }

    /// Match system, or one fixed mode. Turning matching off keeps the current appearance unless a mode is named.
    func setAppearance(matchSystem on: Bool, mode: ThemeMode, systemScheme: ColorScheme) {
        matchSystem = on
        fixedMode = on ? ThemeMode(systemScheme) : mode
        save()
    }

    func setChannelGlow(_ on: Bool) {
        channelGlow = on
        save()
    }

    /// Back to the first-launch choice.
    func reset() {
        let catalog = ThemeCatalog.bundled
        matchSystem = true
        light = catalog.theme(id: nil, mode: .light)
        dark = catalog.theme(id: nil, mode: .dark)
        fixedMode = .dark
        channelGlow = true
        save()
    }

    private func save() {
        let defaults = UserDefaults.standard
        defaults.set(matchSystem, forKey: Key.matchSystem)
        defaults.set(light.id, forKey: Key.light)
        defaults.set(dark.id, forKey: Key.dark)
        defaults.set(fixedMode.rawValue, forKey: Key.fixedMode)
        defaults.set(channelGlow, forKey: Key.channelGlow)
    }
}
