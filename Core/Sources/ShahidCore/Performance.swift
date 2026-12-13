/// Lowers GPU work when the phone is hot, saving power or short of memory.
public enum PerformanceGovernor {
    public enum Thermal: Int, Sendable, CaseIterable {
        case nominal, fair, serious, critical
    }

    public enum Level: Int, Sendable, Comparable {
        case full, reduced, minimal

        public static func < (lhs: Level, rhs: Level) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public static func level(thermal: Thermal, lowPower: Bool, memoryPressure: Bool) -> Level {
        if thermal == .critical { return .minimal }
        if thermal == .serious { return lowPower ? .minimal : .reduced }
        return (lowPower || memoryPressure) ? .reduced : .full
    }

    /// Denoise is the most expensive pass, so it goes first; then sharpening.
    public static func limit(_ settings: ColorSettings, to level: Level) -> ColorSettings {
        var result = settings
        if level >= .reduced { result.denoise = 0 }
        if level >= .minimal { result.sharpen = 0 }
        return result
    }

    public static func maximumFrameRate(display: Int, level: Level) -> Int {
        switch level {
        case .full: display
        case .reduced: min(display, 60)
        case .minimal: min(display, 30)
        }
    }
}
