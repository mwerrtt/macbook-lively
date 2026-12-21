import AppKit
import IOKit.ps
import LivelyCore

/// Watches everything the pause rules depend on.
@MainActor final class SystemMonitor {
    private(set) var state = SystemState()
    private(set) var coveredDisplays: Set<String> = []
    var watchesWindows = true
    var onChange: () -> Void = {}
    private var timer: Timer?
    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []

    func start() {
        let workspace = NSWorkspace.shared.notificationCenter, distributed = DistributedNotificationCenter.default()
        observe(distributed, "com.apple.screenIsLocked") { $0.state.locked = true }
        observe(distributed, "com.apple.screenIsUnlocked") { $0.state.locked = false }
        observe(workspace, NSWorkspace.screensDidSleepNotification.rawValue) { $0.state.displaysAsleep = true }
        observe(workspace, NSWorkspace.screensDidWakeNotification.rawValue) { $0.state.displaysAsleep = false }
        observe(workspace, NSWorkspace.didActivateApplicationNotification.rawValue) { _ in }
        observe(workspace, NSWorkspace.activeSpaceDidChangeNotification.rawValue) { _ in }
        observe(.default, NSApplication.didChangeScreenParametersNotification.rawValue) { _ in }
        observe(.default, Notification.Name.NSProcessInfoPowerStateDidChange.rawValue) { _ in }
        observe(.default, ProcessInfo.thermalStateDidChangeNotification.rawValue) { _ in }
        // Window moves send no notification, so look every second and a half.
        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refresh(force: true)
    }

    private func observe(_ center: NotificationCenter, _ name: String, _ change: @escaping @MainActor (SystemMonitor) -> Void) {
        let token = center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                change(self)
                self.refresh(force: true)
            }
        }
        tokens.append((center, token))
    }

    func refresh(force: Bool = false) {
        if !force && (state.locked || state.displaysAsleep) { return }
        let before = (state, coveredDisplays)
        state.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        state.hot = [.serious, .critical].contains(ProcessInfo.processInfo.thermalState)
        let source = IOPSCopyPowerSourcesInfo()?.takeRetainedValue()
        state.onBattery = IOPSGetProvidingPowerSourceType(source)?.takeUnretainedValue() as String? == kIOPMBatteryPowerKey
        let front = NSWorkspace.shared.frontmostApplication
        state.otherAppInFront = front != nil && front?.bundleIdentifier != "com.apple.finder" && front?.processIdentifier != getpid()
        coveredDisplays = watchesWindows ? findCoveredDisplays() : []
        if force || before != (state, coveredDisplays) { onChange() }
    }

    /// Needs only window positions, which macOS gives out without the Screen Recording permission.
    private func findCoveredDisplays() -> Set<String> {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let frames: [CGRect] = list.compactMap { window in
            guard window[kCGWindowLayer as String] as? Int == 0, (window[kCGWindowAlpha as String] as? Double ?? 1) > 0.95,
                  let bounds = window[kCGWindowBounds as String] else { return nil }
            return CGRect(dictionaryRepresentation: bounds as! CFDictionary)
        }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        var covered: Set<String> = []
        for (display, screen) in Display.all() {
            // AppKit counts from the bottom, the window list from the top.
            let visible = screen.visibleFrame
            let area = CGRect(x: visible.minX, y: top - visible.maxY, width: visible.width, height: visible.height)
            if PausePolicy.isCovered(area: area, by: frames) { covered.insert(display.id) }
        }
        return covered
    }
}
