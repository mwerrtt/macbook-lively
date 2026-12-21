import AVFoundation
import LivelyCore
import SwiftUI
import UniformTypeIdentifiers

enum Page: String, CaseIterable, Identifiable {
    case library, displays, lockScreen, settings
    var id: String { rawValue }
    var title: String {
        switch self {
        case .library: L("Library", "Kütüphane")
        case .displays: L("Displays", "Ekranlar")
        case .lockScreen: L("Lock Screen", "Kilit Ekranı")
        case .settings: L("Power & Settings", "Pil ve Ayarlar")
        }
    }
    var symbol: String {
        switch self {
        case .library: "square.grid.2x2"
        case .displays: "display.2"
        case .lockScreen: "lock"
        case .settings: "leaf"
        }
    }
}

struct MainView: View {
    @EnvironmentObject private var model: AppModel
    @State private var page: Page = Page(rawValue: ProcessInfo.processInfo.environment["LIVELY_PAGE"] ?? "") ?? .library
    @State private var addsYouTube = false
    @State private var dropTargeted = false

    var body: some View {
        NavigationSplitView {
            Sidebar(page: $page)
                .navigationSplitViewColumnWidth(min: 232, ideal: 236, max: 290)
        } detail: {
            Group {
                switch page {
                case .library: LibraryPage(addsYouTube: $addsYouTube)
                case .displays: DisplaysPage()
                case .lockScreen: LockScreenPage()
                case .settings: SettingsPage()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        // Rebuilds every label at once; the open page is kept, because it lives outside.
        .id(model.language)
        .environment(\.locale, model.language.locale)
        .sheet(isPresented: $addsYouTube) { YouTubeSheet() }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url { Task { @MainActor in model.importFile(url) } }
                }
            }
            return true
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 16).strokeBorder(.tint, style: .init(lineWidth: 3, dash: [10, 7])).padding(10).allowsHitTesting(false)
            }
        }
        .alert("MacBook Lively", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button(L("OK", "Tamam")) {}
        } message: { Text(model.message ?? "") }
    }
}

// MARK: Sidebar

private struct Sidebar: View {
    @Binding var page: Page

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                header(L("Wallpapers", "Duvar kağıtları"))
                ForEach([Page.library, .displays, .lockScreen]) { SidebarRow(page: $0, selection: $page) }
                header(L("App", "Uygulama")).padding(.top, 18)
                SidebarRow(page: .settings, selection: $page)
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
        }
        .focusable()
        .focusEffectDisabled()
        .onMoveCommand { direction in
            let step = direction == .down ? 1 : direction == .up ? -1 : 0
            let index = (Page.allCases.firstIndex(of: page) ?? 0) + step
            if Page.allCases.indices.contains(index) { page = Page.allCases[index] }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                JobList()
                NowPlaying()
            }
            .padding(12)
        }
    }

    private func header(_ title: String) -> some View {
        Text(title).font(.subheadline).foregroundStyle(.secondary)
            .padding(.horizontal, 10).padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct SidebarRow: View {
    let page: Page
    @Binding var selection: Page
    @State private var hovering = false

    private static let coral = Color(red: 0.94, green: 0.60, blue: 0.48)

    var body: some View {
        let selected = selection == page
        Button { selection = page } label: {
            HStack(spacing: 10) {
                // A fixed width lines the titles up, however wide the symbol is.
                Image(systemName: page.symbol).font(.system(size: 15)).foregroundStyle(Self.coral).frame(width: 24)
                Text(page.title).font(.system(size: 14, weight: selected ? .medium : .regular)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(selected ? Self.coral.opacity(0.2) : .white.opacity(hovering ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// What is on the desktop now, with a pause button that is reachable from every page.
private struct NowPlaying: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if let current = model.current {
            let status = model.pauseReason?.label ?? L("Playing", "Oynuyor")
            let action = model.userPaused ? L("Resume", "Devam et") : L("Pause", "Duraklat")
            HStack(spacing: 8) {
                Color.clear.frame(width: 46, height: 30)
                    .overlay { Thumbnail(url: model.thumbnailURL(current)) }
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(current.title).font(.callout.weight(.medium)).lineLimit(1)
                    // Short here; the tooltip gives the reason.
                    Text(model.pauseReason == nil ? status : L("Paused", "Duraklatıldı")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .help("\(current.title)\n\(status)")
                Button { model.userPaused.toggle() } label: {
                    Image(systemName: model.userPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 14)).frame(width: 24, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(action)
                .accessibilityLabel(action)
            }
            .padding(10)
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
        }
    }
}

private struct JobList: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        VStack(spacing: 8) {
            ForEach(model.jobs) { job in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(job.title).lineLimit(1).font(.callout.weight(.medium))
                        Spacer(minLength: 4)
                        Button { job.task?.cancel() } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(.secondary).help(L("Cancel", "İptal"))
                    }
                    ProgressView(value: job.fraction)
                    Text(job.fraction.map { "\(job.stage) %\(Int($0 * 100))" } ?? job.stage)
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                .padding(10)
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }
}

// MARK: Library

private struct LibraryPage: View {
    @EnvironmentObject private var model: AppModel
    @Binding var addsYouTube: Bool
    @State private var search = ""

    private var shown: [Wallpaper] {
        let all = model.wallpapers.sorted { $0.addedAt > $1.addedAt }
        return search.isEmpty ? all : all.filter { $0.title.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Hero()
                HStack(spacing: 10) {
                    Text(L("Your library", "Kütüphanen")).font(.title2.weight(.semibold))
                    Spacer()
                    TextField(L("Search", "Ara"), text: $search).textFieldStyle(.roundedBorder).frame(width: 160)
                    Button { model.chooseFiles() } label: { Label(L("Add video", "Video ekle"), systemImage: "plus") }
                    Button { addsYouTube = true } label: { Label(L("From YouTube", "YouTube'dan"), systemImage: "link") }.buttonStyle(.borderedProminent)
                }
                .controlSize(.large)
                .padding(.horizontal, 24)
                if shown.isEmpty {
                    ContentUnavailableView.search(text: search).frame(maxWidth: .infinity)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 230, maximum: 340), spacing: 18)], spacing: 20) {
                        ForEach(shown) { WallpaperCard(wallpaper: $0) }
                    }
                    .padding(.horizontal, 24)
                }
            }
            .padding(.bottom, 28)
        }
        .ignoresSafeArea(edges: .top)
    }
}

private struct Hero: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let current = model.current {
                VideoPreview(url: model.videoURL(current), playing: !model.userPaused).id(current.id)
            } else {
                Rectangle().fill(.quaternary)
            }
            LinearGradient(colors: [.clear, .black.opacity(0.72)], startPoint: .center, endPoint: .bottom)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(model.current?.title ?? L("No live wallpaper", "Canlı duvar kağıdı yok"))
                        .font(.system(size: 32, weight: .bold)).lineLimit(2)
                    Label(status, systemImage: model.current == nil ? "moon.zzz" : model.pauseReason == nil ? "play.fill" : "pause.fill")
                        .font(.callout).foregroundStyle(.white.opacity(0.8))
                }
                Spacer()
                if model.current != nil {
                    Button(model.userPaused ? L("Resume", "Devam et") : L("Pause", "Duraklat")) { model.userPaused.toggle() }
                    Button(L("Turn off", "Kapat")) { model.apply(nil) }
                }
            }
            .controlSize(.large)
            .padding(24)
        }
        .foregroundStyle(.white)
        .frame(height: 310)
        .clipped()
    }

    private var status: String {
        guard model.current != nil else { return L("Pick one below to bring your desktop to life", "Masaüstünü canlandırmak için aşağıdan birini seç") }
        return model.pauseReason?.label ?? L("Playing on your desktop", "Masaüstünde oynuyor")
    }
}

extension PauseReason {
    var label: String {
        switch self {
        case .user: L("Paused", "Duraklatıldı")
        case .locked: L("Paused while locked", "Ekran kilitliyken duraklatıldı")
        case .displayAsleep: L("Paused while the display sleeps", "Ekran uykudayken duraklatıldı")
        case .covered: L("Paused because a window covers the desktop", "Bir pencere masaüstünü kapladığı için duraklatıldı")
        case .appInFront: L("Paused while you use another app", "Başka bir uygulama kullanırken duraklatıldı")
        case .battery: L("Paused on battery", "Pildeyken duraklatıldı")
        case .lowPower: L("Paused in Low Power Mode", "Düşük Güç Modu'nda duraklatıldı")
        case .heat: L("Paused to let your Mac cool down", "Mac'in soğuması için duraklatıldı")
        }
    }
}

private struct WallpaperCard: View {
    @EnvironmentObject private var model: AppModel
    let wallpaper: Wallpaper
    @State private var hovering = false
    @State private var renaming = false
    @State private var changingQuality = false
    @State private var newTitle = ""

    var body: some View {
        let active = model.isActive(wallpaper)
        Button { model.apply(wallpaper) } label: {
            VStack(alignment: .leading, spacing: 9) {
                Color.clear.aspectRatio(16 / 9, contentMode: .fit)
                    .overlay { Thumbnail(url: model.thumbnailURL(wallpaper)) }
                    .overlay { if hovering { VideoPreview(url: model.videoURL(wallpaper), playing: true) } }
                    .overlay(alignment: .topTrailing) {
                        if active { Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.white, .tint).padding(9) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(active ? AnyShapeStyle(.tint) : AnyShapeStyle(.white.opacity(hovering ? 0.35 : 0.1)), lineWidth: active ? 2.5 : 1) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(wallpaper.title).font(.headline).lineLimit(1)
                    Text(details).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(L("Set as desktop wallpaper", "Masaüstü duvar kağıdı yap"))
        .contextMenu { menu }
        .sheet(isPresented: $changingQuality) { QualitySheet(wallpaper: wallpaper) }
        .alert(L("Rename", "Yeniden adlandır"), isPresented: $renaming) {
            TextField(L("Name", "Ad"), text: $newTitle)
            Button(L("Save", "Kaydet")) { model.rename(wallpaper, to: newTitle) }
            Button(L("Cancel", "Vazgeç"), role: .cancel) {}
        }
    }

    private var details: String {
        let origin: String = switch wallpaper.source {
        case .builtIn: L("Included", "Hazır")
        case .file: L("Video file", "Video dosyası")
        case .youtube: "YouTube"
        }
        return [origin, wallpaper.resolutionLabel, "\(Int(wallpaper.frameRate.rounded())) fps", wallpaper.byteCount.formatted(.byteCount(style: .file))].joined(separator: "  ·  ")
    }

    @ViewBuilder private var menu: some View {
        Button(L("Use on all displays", "Tüm ekranlarda kullan")) { model.apply(wallpaper) }
        if model.displays.count > 1 {
            ForEach(model.displays) { display in Button(L("Use on \(display.name)", "\(display.name) ekranında kullan")) { model.apply(wallpaper, to: display) } }
        }
        Button(L("Use on lock screen", "Kilit ekranında kullan")) { model.useOnLockScreen(wallpaper) }
        if !wallpaper.isBuiltIn {
            Divider()
            if case .youtube(let address) = wallpaper.source, let url = URL(string: address) { Link(L("Open on YouTube", "YouTube'da aç"), destination: url) }
            Button(L("Change quality…", "Kaliteyi değiştir…")) { changingQuality = true }.disabled(model.changing.contains(wallpaper.id))
            Button(L("Rename…", "Yeniden adlandır…")) { newTitle = wallpaper.title; renaming = true }
            Button(L("Show in Finder", "Finder'da göster")) { NSWorkspace.shared.activateFileViewerSelecting([model.videoURL(wallpaper)]) }
            Button(L("Move to Trash", "Çöp Sepeti'ne taşı"), role: .destructive) { model.delete(wallpaper) }
        }
    }
}

struct Thumbnail: View {
    @EnvironmentObject private var model: AppModel
    let url: URL
    @State private var image: NSImage?

    private struct Key: Equatable { var url: URL, revision: Int }

    var body: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            if let image { Image(nsImage: image).resizable().scaledToFill() }
        }
        .task(id: Key(url: url, revision: model.thumbnailRevision)) {
            let url = url
            let data = await Task.detached { try? Data(contentsOf: url) }.value
            if !Task.isCancelled { image = data.flatMap(NSImage.init(data:)) }
        }
    }
}

struct VideoPreview: NSViewRepresentable {
    let url: URL
    let playing: Bool

    @MainActor final class Holder: NSView {
        let loop: LoopPlayer
        private let playerLayer: AVPlayerLayer
        private var token: NSObjectProtocol?
        var wantsPlaying = false { didSet { sync() } }

        init(url: URL) {
            loop = LoopPlayer(url: url)
            playerLayer = AVPlayerLayer(player: loop.player)
            super.init(frame: .zero)
            playerLayer.videoGravity = .resizeAspectFill
            layer = playerLayer
            wantsLayer = true
        }
        required init?(coder: NSCoder) { fatalError() }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopWatching()
            if let window {
                token = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.sync() }
                }
            }
            sync()
        }

        /// Previews cost nothing while their window is closed, minimized or hidden behind others.
        private func sync() { loop.set(playing: wantsPlaying && window?.occlusionState.contains(.visible) == true, speed: 1) }

        func stopWatching() {
            if let token { NotificationCenter.default.removeObserver(token) }
            token = nil
        }
    }
    func makeNSView(context: Context) -> Holder { Holder(url: url) }
    func updateNSView(_ view: Holder, context: Context) { view.wantsPlaying = playing }
    static func dismantleNSView(_ view: Holder, coordinator: ()) {
        view.stopWatching()
        view.loop.stop()
    }
}
