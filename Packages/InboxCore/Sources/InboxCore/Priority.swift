import Foundation

/// ntfy priorities: 1 (min) to 5 (max), default 3.
public enum Priority {
    public static let minimum = 1
    public static let `default` = 3
    public static let maximum = 5

    /// Clamps a priority from the wire into 1...5; a missing one is the default.
    public static func normalised(_ raw: Int?) -> Int {
        guard let raw else { return `default` }
        return min(max(raw, minimum), maximum)
    }
}
