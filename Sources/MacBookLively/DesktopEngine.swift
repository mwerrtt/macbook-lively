import AppKit
import AVFoundation

struct Display: Identifiable, Hashable {
    let id: String
    let name: String
    let number: CGDirectDisplayID

    @MainActor static func all() -> [(display: Display, screen: NSScreen)] {
        NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
                  let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else { return nil }
            return (Display(id: CFUUIDCreateString(nil, uuid) as String, name: screen.localizedName, number: number), screen)
        }
    }
}

/// One muted, seamlessly looping video. Displays showing the same wallpaper share it, so it is decoded once.
@MainActor final class LoopPlayer {
    let player = AVQueuePlayer()
    private let looper: AVPlayerLooper
    private(set) var isPlaying = false
    private var speed: Float = 1

    init(url: URL) {
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.allowsExternalPlayback = false
        player.actionAtItemEnd = .advance
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
    }

    func set(playing: Bool, speed: Float) {
        guard playing != isPlaying || speed != self.speed || (playing && player.rate == 0) else { return }
        isPlaying = playing
        self.speed = speed
        player.defaultRate = speed
        player.rate = playing ? speed : 0
    }

    func stop() {
        looper.disableLooping()
        player.pause()
        player.removeAllItems()
    }
}

/// Sits between the system wallpaper and the desktop icons, and lets every click through.
private final class DesktopWindow: NSWindow {
    let playerLayer = AVPlayerLayer()

    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) - 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
        hasShadow = false
        backgroundColor = .black
        animationBehavior = .none
        let view = NSView()
        playerLayer.backgroundColor = .black
        view.layer = playerLayer
        view.wantsLayer = true
        contentView = view
        setFrame(screen.frame, display: true)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

@MainActor final class DesktopEngine {
    struct Item: Equatable { var url: URL, playing: Bool }

    private var windows: [String: DesktopWindow] = [:]
    private var players: [URL: LoopPlayer] = [:]

    func update(_ items: [String: Item], fill: Bool, speed: Float) {
        let screens = Dictionary(Display.all().map { ($0.display.id, $0.screen) }, uniquingKeysWith: { first, _ in first })
        for (id, window) in windows where screens[id] == nil || items[id] == nil {
            window.playerLayer.player = nil
            window.close()
            windows[id] = nil
        }
        for (id, item) in items {
            guard let screen = screens[id] else { continue }
            let loop = players[item.url] ?? LoopPlayer(url: item.url)
            players[item.url] = loop
            let window = windows[id] ?? DesktopWindow(screen: screen)
            if window.frame != screen.frame { window.setFrame(screen.frame, display: true) }
            window.playerLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
            if window.playerLayer.player !== loop.player { window.playerLayer.player = loop.player }
            if windows[id] == nil {
                windows[id] = window
                window.orderFrontRegardless()
            }
        }
        for (url, loop) in players {
            let users = items.values.filter { $0.url == url }
            if users.isEmpty {
                loop.stop()
                players[url] = nil
            } else {
                loop.set(playing: users.contains(where: \.playing), speed: speed)
            }
        }
    }
}
