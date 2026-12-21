import CoreGraphics
import Foundation

public enum CoverRule: String, CaseIterable, Codable, Sendable {
    /// Keep playing behind windows.
    case never
    /// Pause a display once a window (nearly) fills it.
    case covered
    /// Pause whenever an app other than Finder is in front.
    case anyApp
}

public enum PauseReason: String, Sendable {
    case user, locked, displayAsleep, covered, appInFront, battery, lowPower, heat
}

public struct PauseSettings: Equatable, Sendable {
    public var coverRule: CoverRule
    public var onBattery: Bool
    public var inLowPowerMode: Bool
    public var whenHot: Bool

    public init(coverRule: CoverRule = .covered, onBattery: Bool = false, inLowPowerMode: Bool = true, whenHot: Bool = true) {
        self.coverRule = coverRule
        self.onBattery = onBattery
        self.inLowPowerMode = inLowPowerMode
        self.whenHot = whenHot
    }
}

public struct SystemState: Equatable, Sendable {
    public var userPaused = false
    public var locked = false
    public var displaysAsleep = false
    public var onBattery = false
    public var lowPowerMode = false
    public var hot = false
    public var otherAppInFront = false

    public init() {}
}

public enum PausePolicy {
    /// Why a display should be paused, or nil when it should play.
    public static func reason(settings: PauseSettings, state: SystemState, displayCovered: Bool) -> PauseReason? {
        if state.userPaused { return .user }
        if state.locked { return .locked }
        if state.displaysAsleep { return .displayAsleep }
        if settings.whenHot && state.hot { return .heat }
        if settings.inLowPowerMode && state.lowPowerMode { return .lowPower }
        if settings.onBattery && state.onBattery { return .battery }
        switch settings.coverRule {
        case .never: return nil
        case .covered: return displayCovered ? .covered : nil
        case .anyApp:
            if displayCovered { return .covered }
            return state.otherAppInFront ? .appInFront : nil
        }
    }

    /// True when a single window hides at least 95% of the usable area.
    public static func isCovered(area: CGRect, by windows: [CGRect]) -> Bool {
        guard area.width > 0, area.height > 0 else { return false }
        return windows.contains { window in
            let overlap = window.intersection(area)
            guard !overlap.isNull else { return false }
            return overlap.width * overlap.height >= area.width * area.height * 0.95
        }
    }
}
