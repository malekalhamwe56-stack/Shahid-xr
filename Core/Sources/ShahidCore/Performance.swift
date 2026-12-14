import Foundation

/// How hard the phone is allowed to work, chosen by the user.
public enum ProcessingProfile: String, Codable, Sendable, CaseIterable {
    case maximumQuality, balanced, realtime, lowLatency, batterySaver

    public var english: String {
        switch self {
        case .maximumQuality: "Maximum quality"
        case .balanced: "Balanced"
        case .realtime: "Real time"
        case .lowLatency: "Low latency"
        case .batterySaver: "Battery saver"
        }
    }

    public var arabic: String {
        switch self {
        case .maximumQuality: "أقصى جودة"
        case .balanced: "متوازن"
        case .realtime: "وقت حقيقي"
        case .lowLatency: "أقل تأخير"
        case .batterySaver: "توفير البطارية"
        }
    }
}

/// Which stages may run right now.
public struct EffectPlan: Sendable, Equatable {
    public var superResolution: Bool
    public var interpolation: Bool
    public var temporalDenoise: Bool
    public var spatialCleanup: Bool
    public var localContrast: Bool
    public var sharpen: Bool
    /// Depth estimates per second for 2D-to-3D.
    public var depthRate: Double
    /// Scene analyses per second.
    public var analysisRate: Double
    public var maximumFrameRate: Int
}

/// Lowers GPU and Neural Engine work when the phone is hot, saving power or short of memory.
public enum PerformanceGovernor {
    public enum Thermal: Int, Sendable, CaseIterable {
        case nominal, fair, serious, critical
    }

    public enum State: Int, Sendable, Comparable, CaseIterable {
        case performance, balanced, efficiency, thermalProtection, emergency

        public static func < (lhs: State, rhs: State) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public static func state(thermal: Thermal, lowPower: Bool, memoryPressure: Bool,
                             lateFrameShare: Double = 0) -> State {
        if thermal == .critical { return .emergency }
        if thermal == .serious { return .thermalProtection }
        if lowPower || memoryPressure { return .efficiency }
        if thermal == .fair || lateFrameShare > 0.15 { return .balanced }
        return .performance
    }

    public static func plan(profile: ProcessingProfile, state: State) -> EffectPlan {
        var plan = EffectPlan(superResolution: true, interpolation: true, temporalDenoise: true,
                              spatialCleanup: true, localContrast: true, sharpen: true,
                              depthRate: 15, analysisRate: 2, maximumFrameRate: 120)
        switch profile {
        case .maximumQuality: plan.depthRate = 24
        case .balanced: break
        case .realtime: plan.superResolution = false
        case .lowLatency:
            plan.superResolution = false
            plan.interpolation = false
            plan.temporalDenoise = false
            plan.depthRate = 10
        case .batterySaver:
            plan.superResolution = false
            plan.interpolation = false
            plan.temporalDenoise = false
            plan.depthRate = 6
            plan.analysisRate = 0.5
            plan.maximumFrameRate = 60
        }
        if state >= .balanced && profile != .maximumQuality { plan.depthRate = min(plan.depthRate, 12) }
        if state >= .efficiency {
            plan.superResolution = false
            plan.interpolation = false
            plan.spatialCleanup = false
            plan.depthRate = min(plan.depthRate, 8)
            plan.analysisRate = min(plan.analysisRate, 1)
            plan.maximumFrameRate = 60
        }
        if state >= .thermalProtection {
            plan.temporalDenoise = false
            plan.localContrast = false
            plan.depthRate = min(plan.depthRate, 4)
            plan.analysisRate = min(plan.analysisRate, 0.5)
        }
        if state >= .emergency {
            plan.sharpen = false
            plan.depthRate = 0
            plan.analysisRate = 0
            plan.maximumFrameRate = 30
        }
        return plan
    }

    public static func limit(_ settings: ColorSettings, to plan: EffectPlan) -> ColorSettings {
        var result = settings
        if !plan.spatialCleanup {
            result.denoise = 0
            result.chromaDenoise = 0
            result.deband = 0
            result.scratchRemoval = 0
        }
        if !plan.localContrast {
            result.localContrast = 0
            result.localShadows = 0
        }
        if !plan.sharpen {
            result.sharpen = 0
            result.texture = 0
            result.faceDetail = 0
        }
        return result
    }
}
