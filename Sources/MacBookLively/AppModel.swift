import AppKit
import AVFoundation
import LivelyCore
import ServiceManagement
import SwiftUI

@MainActor final class AppModel: ObservableObject {
    static let shared = AppModel()

    struct Job: Identifiable {
        let id = UUID()
        var title: String
        var stage: String
        var fraction: Double?
        var task: Task<Void, Never>?
    }

    enum LockStatus { case unsupported, off, on(UUID) }

    @Published private(set) var wallpapers: [Wallpaper] = []
    @Published private(set) var assignments = Assignments()
    @Published private(set) var displays: [Display] = []
    @Published private(set) var pauseReasons: [String: PauseReason] = [:]
    @Published private(set) var jobs: [Job] = []
    @Published private(set) var lockStatus: LockStatus = .off
    @Published private(set) var isUpdatingLockScreen = false
    @Published private(set) var thumbnailRevision = 0
    /// Wallpapers whose video is being replaced.
    @Published private(set) var changing: Set<UUID> = []
    var discard: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    @Published var message: String?
    @Published var userPaused = false { didSet { settingsChanged() } }

    @AppStorage("coverRule") var coverRule: CoverRule = .covered { didSet { settingsChanged() } }
    @AppStorage("pauseOnBattery") var pauseOnBattery = false { didSet { settingsChanged() } }
    @AppStorage("pauseInLowPower") var pauseInLowPower = true { didSet { settingsChanged() } }
    @AppStorage("pauseWhenHot") var pauseWhenHot = true { didSet { settingsChanged() } }
    @AppStorage("fillScreen") var fillScreen = true { didSet { settingsChanged() } }
    @AppStorage("speed") var speed = 1.0 { didSet { settingsChanged() } }
    @AppStorage("fileResolution") var fileResolution = 0
    @AppStorage("fileLimits30") var fileLimits30 = false
    private var fileQuality: VideoQuality { .init(maxShortSide: fileResolution > 0 ? CGFloat(fileResolution) : nil, maxFrameRate: fileLimits30 ? 30 : nil) }

    let files = LibraryFile.standard()
    private let engine = DesktopEngine()
    private let monitor = SystemMonitor()
    private lazy var lockScreen = LockScreen.standard(library: files)
    private var tools: DownloaderTools { DownloaderTools(folder: files.tools) }
    var youtube: YouTubeDownloader { YouTubeDownloader(tools: tools) }
    private var started = false

    // MARK: Start

    func start() {
        guard !started else { return }
        started = true
        do { try files.prepare() } catch { message = error.localizedDescription }
        removeLeftovers()
        VideoQuality.migrate()
        let saved = files.load()
        wallpapers = Self.builtIns + saved.wallpapers.filter { !$0.isBuiltIn && FileManager.default.fileExists(atPath: files.videos.appendingPathComponent($0.fileName).path) }
        assignments = saved.assignments
        let known = Set(wallpapers.map(\.id))
        for id in Set([assignments.everywhere].compactMap { $0 } + assignments.perDisplay.values) where !known.contains(id) { assignments.remove(id) }
        // First launch: show something straight away.
        if !FileManager.default.fileExists(atPath: files.index.path) { assignments.everywhere = Self.builtIns.first?.id }
        save()
        monitor.onChange = { [weak self] in self?.refresh() }
        monitor.watchesWindows = coverRule != .never
        monitor.start()
        Task {
            await makeMissingThumbnails()
            await repairLengths()
        }
        repairLockScreen()
    }

    /// Half-finished imports stay behind when the app is closed during a download.
    private func removeLeftovers() {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: files.videos.path)) ?? []
        for name in names where name.hasPrefix("import-") { try? FileManager.default.removeItem(at: files.videos.appendingPathComponent(name)) }
    }

    /// Computed, because the titles follow the chosen language.
    private static var builtIns: [Wallpaper] { [
        ("6C697665-6C79-4000-8000-000000000001", L("Northern Lights", "Kuzey Işıkları"), "aurora.mov"),
        ("6C697665-6C79-4000-8000-000000000002", L("Dusk Dunes", "Günbatımı Kumulları"), "dunes.mov"),
        ("6C697665-6C79-4000-8000-000000000003", L("Drifting Deep", "Derin Mavi"), "deep.mov"),
    ].map { id, title, file in
        let size = (try? FileManager.default.attributesOfItem(atPath: builtInFolder.appendingPathComponent(file).path)[.size] as? NSNumber)?.int64Value ?? 0
        return Wallpaper(id: UUID(uuidString: id)!, title: title, source: .builtIn, fileName: file, width: 3840, height: 2160, duration: 12, frameRate: 30, byteCount: size, addedAt: .distantPast)
    } }

    private static var builtInFolder: URL { Bundle.main.resourceURL!.appendingPathComponent("Wallpapers", isDirectory: true) }

    // MARK: Language

    var language: AppLanguage {
        get { AppLanguage.current }
        set {
            objectWillChange.send()
            AppLanguage.select(newValue)
            wallpapers = Self.builtIns + wallpapers.filter { !$0.isBuiltIn }
        }
    }

    // MARK: Lookup

    func wallpaper(_ id: UUID?) -> Wallpaper? { wallpapers.first { $0.id == id } }
    func videoURL(_ wallpaper: Wallpaper) -> URL {
        (wallpaper.isBuiltIn ? Self.builtInFolder : files.videos).appendingPathComponent(wallpaper.fileName)
    }
    func thumbnailURL(_ wallpaper: Wallpaper) -> URL { files.thumbnails.appendingPathComponent("\(wallpaper.id.uuidString).png") }

    var current: Wallpaper? {
        displays.lazy.compactMap { self.wallpaper(self.assignments.wallpaper(for: $0.id)) }.first ?? wallpaper(assignments.everywhere)
    }
    func isActive(_ wallpaper: Wallpaper) -> Bool { displays.contains { assignments.wallpaper(for: $0.id) == wallpaper.id } }

    /// Set when every display is paused.
    var pauseReason: PauseReason? {
        let playing = displays.contains { assignments.wallpaper(for: $0.id) != nil && pauseReasons[$0.id] == nil }
        return playing ? nil : pauseReasons.values.first
    }

    // MARK: Playing

    func apply(_ wallpaper: Wallpaper?, to display: Display? = nil) {
        if let display {
            if let wallpaper { assignments.perDisplay[display.id] = wallpaper.id } else { assignments.perDisplay[display.id] = nil }
        } else {
            assignments.setEverywhere(wallpaper?.id)
        }
        if wallpaper != nil && userPaused { userPaused = false }
        save()
        refresh()
    }

    func next() {
        guard !wallpapers.isEmpty else { return }
        let index = wallpapers.firstIndex { $0.id == current?.id } ?? -1
        apply(wallpapers[(index + 1) % wallpapers.count])
    }

    private func settingsChanged() {
        guard started else { return }
        objectWillChange.send()
        monitor.watchesWindows = coverRule != .never
        monitor.refresh(force: true)
    }

    private func refresh() {
        let found = Display.all().map(\.display)
        if found != displays { displays = found }
        var state = monitor.state
        state.userPaused = userPaused
        let settings = PauseSettings(coverRule: coverRule, onBattery: pauseOnBattery, inLowPowerMode: pauseInLowPower, whenHot: pauseWhenHot)
        var reasons: [String: PauseReason] = [:], items: [String: DesktopEngine.Item] = [:]
        for display in displays {
            let reason = PausePolicy.reason(settings: settings, state: state, displayCovered: monitor.coveredDisplays.contains(display.id))
            reasons[display.id] = reason
            if let wallpaper = wallpaper(assignments.wallpaper(for: display.id)) {
                items[display.id] = .init(url: videoURL(wallpaper), playing: reason == nil)
            }
        }
        if reasons != pauseReasons { pauseReasons = reasons }
        engine.update(items, fill: fillScreen, speed: Float(speed))
    }

    private func save() {
        do { try files.save(.init(wallpapers: wallpapers.filter { !$0.isBuiltIn }, assignments: assignments)) } catch {
            message = L("Couldn't save the library: ", "Kütüphane kaydedilemedi: ") + error.localizedDescription
        }
    }

    // MARK: Library

    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.mpeg4Movie, .quickTimeMovie, .movie]
        panel.allowsMultipleSelection = true
        panel.prompt = L("Add", "Ekle")
        if panel.runModal() == .OK { panel.urls.forEach(importFile) }
    }

    func importFile(_ source: URL) {
        let title = source.deletingPathExtension().lastPathComponent
        startJob(title: title) { [self] job in
            _ = try await VideoTools.facts(source)
            let staged = files.videos.appendingPathComponent("import-\(UUID().uuidString).\(source.pathExtension)")
            defer { try? FileManager.default.removeItem(at: staged) }
            update(job, stage: L("Copying", "Kopyalanıyor"), fraction: nil)
            try await Task.detached { try FileManager.default.copyItem(at: source, to: staged) }.value
            try await finish(job, staged: staged, title: title, source: .file, clip: nil, quality: fileQuality)
        }
    }

    func importYouTube(_ link: YouTubeLink, title: String, _ option: YouTubeOption, clip: ClosedRange<Double>?) {
        startJob(title: title) { [self] job in
            let staged = files.videos.appendingPathComponent("import-\(UUID().uuidString).mp4")
            defer { try? FileManager.default.removeItem(at: staged) }
            let inside = try await fetch(job, link, option, clip: clip, to: staged)
            // The resolution was picked for this video, so it is kept as it is.
            try await finish(job, staged: staged, title: title, source: .youtube(url: link.url.absoluteString), clip: inside, quality: .original, clipStart: clip?.lowerBound ?? 0)
        }
    }

    /// Returns where the wanted clip lies inside the downloaded file.
    private func fetch(_ job: UUID, _ link: YouTubeLink, _ option: YouTubeOption, clip: ClosedRange<Double>?, to staged: URL) async throws -> ClosedRange<Double>? {
        let stage = L("Downloading", "İndiriliyor")
        update(job, stage: stage, fraction: 0)
        let report: @MainActor (Double) -> Void = { self.update(job, stage: stage, fraction: $0) }
        if let clip, let inside = try await youtube.downloadPart(link, option, clip: clip, to: staged, progress: report) { return inside }
        try await youtube.download(link, option, to: staged, progress: report)
        return clip
    }

    private func finish(_ job: UUID, staged: URL, title: String, source: Wallpaper.Source, clip: ClosedRange<Double>?, quality: VideoQuality, clipStart: Double? = nil) async throws {
        let id = UUID()
        let (video, facts) = try await store(job, staged: staged, name: id, clip: clip, quality: quality)
        do {
            let wallpaper = Wallpaper(id: id, title: title, source: source, fileName: video.lastPathComponent, width: facts.width, height: facts.height, duration: facts.duration, frameRate: facts.frameRate, byteCount: facts.byteCount, clipStart: clipStart)
            try await VideoTools.writeThumbnail(of: video, to: thumbnailURL(wallpaper))
            try Task.checkCancellation()
            wallpapers.append(wallpaper)
            save()
        } catch {
            try? FileManager.default.removeItem(at: video)
            try? FileManager.default.removeItem(at: files.thumbnails.appendingPathComponent("\(id.uuidString).png"))
            throw error
        }
    }

    /// Trims and converts a staged video as needed and gives it its place in the library folder.
    private func store(_ job: UUID, staged: URL, name: UUID, clip: ClosedRange<Double>?, quality: VideoQuality) async throws -> (URL, VideoFacts) {
        let facts = try await VideoTools.facts(staged)
        var clip = clip
        if let real = try await VideoTools.excessLengthFix(staged, claimed: facts.duration) {
            if let wanted = clip {
                guard wanted.lowerBound < real.upperBound else { throw UserMessage(L("The start time is past the end of the video.", "Başlangıç zamanı videonun sonundan ileride.")) }
                clip = wanted.lowerBound...min(wanted.upperBound, real.upperBound)
            } else {
                clip = real
            }
        }
        if VideoTools.needsWork(facts, quality: quality, clip: clip) { return try await convert(job, staged, name: name, clip: clip, quality: quality) }
        let target = files.videos.appendingPathComponent("\(name.uuidString).\(staged.pathExtension.lowercased())")
        try FileManager.default.moveItem(at: staged, to: target)
        return (target, facts)
    }

    private func convert(_ job: UUID, _ source: URL, name: UUID, clip: ClosedRange<Double>?, quality: VideoQuality) async throws -> (URL, VideoFacts) {
        let stage = L("Optimizing", "İyileştiriliyor"), target = files.videos.appendingPathComponent("\(name.uuidString).mp4")
        update(job, stage: stage, fraction: 0)
        do {
            try await VideoTools.convert(source, to: target, quality: quality, clip: clip) { self.update(job, stage: stage, fraction: $0) }
            return (target, try await VideoTools.facts(target))
        } catch {
            try? FileManager.default.removeItem(at: target)
            throw error
        }
    }

    // MARK: Changing the quality

    /// Added files only get smaller, because the library holds no larger version.
    func changeQuality(of wallpaper: Wallpaper, to resolution: Int) {
        replaceVideo(of: wallpaper) { [self] job in
            try await convert(job, videoURL(wallpaper), name: UUID(), clip: nil, quality: .init(maxShortSide: CGFloat(resolution)))
        }
    }

    func changeQuality(of wallpaper: Wallpaper, _ link: YouTubeLink, _ option: YouTubeOption, clip: ClosedRange<Double>?) {
        replaceVideo(of: wallpaper, clipStart: clip?.lowerBound ?? 0) { [self] job in
            let staged = files.videos.appendingPathComponent("import-\(UUID().uuidString).mp4")
            defer { try? FileManager.default.removeItem(at: staged) }
            let inside = try await fetch(job, link, option, clip: clip, to: staged)
            return try await store(job, staged: staged, name: UUID(), clip: inside, quality: .original)
        }
    }

    /// The old video stays in place until the new one is ready, then goes to the Trash.
    private func replaceVideo(of wallpaper: Wallpaper, clipStart: Double? = nil, _ make: @escaping @MainActor (UUID) async throws -> (URL, VideoFacts)) {
        guard !wallpaper.isBuiltIn, changing.insert(wallpaper.id).inserted else { return }
        startJob(title: wallpaper.title) { [self] job in
            defer { changing.remove(wallpaper.id) }
            let (video, facts) = try await make(job)
            let picture = files.thumbnails.appendingPathComponent("import-\(wallpaper.id.uuidString).png")
            defer { try? FileManager.default.removeItem(at: picture) }
            do {
                try await VideoTools.writeThumbnail(of: video, to: picture)
                try Task.checkCancellation()
            } catch {
                try? FileManager.default.removeItem(at: video)
                throw error
            }
            // It may have been deleted meanwhile.
            guard let index = wallpapers.firstIndex(where: { $0.id == wallpaper.id }) else { try? FileManager.default.removeItem(at: video); return }
            let old = videoURL(wallpapers[index])
            wallpapers[index].fileName = video.lastPathComponent
            wallpapers[index].width = facts.width
            wallpapers[index].height = facts.height
            wallpapers[index].duration = facts.duration
            wallpapers[index].frameRate = facts.frameRate
            wallpapers[index].byteCount = facts.byteCount
            if let clipStart { wallpapers[index].clipStart = clipStart }
            _ = try? FileManager.default.replaceItemAt(thumbnailURL(wallpaper), withItemAt: picture)
            thumbnailRevision += 1
            save()
            refresh()
            do { try discard(old) } catch { message = error.localizedDescription }
            // The lock screen plays its own copy.
            if case .on(wallpaper.id) = lockStatus { useOnLockScreen(wallpapers[index]) }
        }
    }

    func rename(_ wallpaper: Wallpaper, to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let index = wallpapers.firstIndex(where: { $0.id == wallpaper.id }) else { return }
        wallpapers[index].title = title
        save()
    }

    /// Moves the library's copy to the Trash, so a wrong click can be undone in Finder.
    func delete(_ wallpaper: Wallpaper) {
        guard !wallpaper.isBuiltIn else { return }
        assignments.remove(wallpaper.id)
        wallpapers.removeAll { $0.id == wallpaper.id }
        save()
        refresh()
        do { try discard(videoURL(wallpaper)) } catch { message = error.localizedDescription }
        try? FileManager.default.removeItem(at: thumbnailURL(wallpaper))
    }

    private func makeMissingThumbnails() async {
        for wallpaper in wallpapers where !FileManager.default.fileExists(atPath: thumbnailURL(wallpaper).path) {
            try? await VideoTools.writeThumbnail(of: videoURL(wallpaper), to: thumbnailURL(wallpaper))
            thumbnailRevision += 1
        }
    }

    /// Version 1.0.0 stored some YouTube videos with twice their real length, which froze them at the end.
    func repairLengths() async {
        for wallpaper in wallpapers {
            guard case .youtube = wallpaper.source, let real = try? await VideoTools.excessLengthFix(videoURL(wallpaper), claimed: wallpaper.duration) else { continue }
            let old = videoURL(wallpaper), name = "\(UUID().uuidString).mp4", new = files.videos.appendingPathComponent(name)
            do {
                try await VideoTools.convert(old, to: new, quality: .original, clip: real)
                let facts = try await VideoTools.facts(new)
                guard let index = wallpapers.firstIndex(where: { $0.id == wallpaper.id }) else { try? FileManager.default.removeItem(at: new); continue }
                wallpapers[index].fileName = name
                wallpapers[index].duration = facts.duration
                wallpapers[index].frameRate = facts.frameRate
                wallpapers[index].byteCount = facts.byteCount
                save()
                refresh()
                try? FileManager.default.removeItem(at: old)
            } catch { try? FileManager.default.removeItem(at: new) }
        }
    }

    // MARK: Jobs

    private func startJob(title: String, _ work: @escaping @MainActor (UUID) async throws -> Void) {
        let job = Job(title: title, stage: L("Preparing", "Hazırlanıyor"))
        jobs.append(job)
        let task = Task { @MainActor in
            do { try await work(job.id) } catch is CancellationError {} catch {
                message = "\(title)\n\n\(error.localizedDescription)"
            }
            jobs.removeAll { $0.id == job.id }
        }
        if let index = jobs.firstIndex(where: { $0.id == job.id }) { jobs[index].task = task }
    }

    private func update(_ id: UUID, stage: String, fraction: Double?) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[index].stage = stage
        jobs[index].fraction = fraction
    }

    func updateYouTubeHelper() {
        startJob(title: L("YouTube helper", "YouTube yardımcısı")) { [self] job in
            update(job, stage: L("Updating", "Güncelleniyor"), fraction: nil)
            try await tools.updateYTDLP()
        }
    }

    // MARK: Lock screen

    private var lockID: UUID? {
        get { UserDefaults.standard.string(forKey: "lockScreenWallpaper").flatMap(UUID.init) }
        set { UserDefaults.standard.set(newValue?.uuidString, forKey: "lockScreenWallpaper") }
    }

    /// macOS lists catalog entries by ID; a fresh one per install avoids stale cached video.
    private var lockAssetID: UUID? {
        get { UserDefaults.standard.string(forKey: "lockScreenAsset").flatMap(UUID.init) }
        set { UserDefaults.standard.set(newValue?.uuidString, forKey: "lockScreenAsset") }
    }

    func refreshLockStatus() {
        guard lockScreen.isSupported else { lockStatus = .unsupported; return }
        if let asset = lockAssetID, let id = lockID, lockScreen.isSelected(asset) { lockStatus = .on(id) } else { lockStatus = .off }
    }

    func useOnLockScreen(_ wallpaper: Wallpaper) {
        guard !isUpdatingLockScreen else { return }
        isUpdatingLockScreen = true
        startJob(title: L("Lock screen", "Kilit ekranı")) { [self] job in
            defer { isUpdatingLockScreen = false; refreshLockStatus() }
            do {
                try await installOnLockScreen(wallpaper, job: job)
            } catch let failure as LockScreen.Failure {
                throw UserMessage(failure == .catalogMissing
                    ? L("macOS hasn't set up its moving wallpapers yet. Open System Settings > Wallpaper, pick any moving landscape once, then try again.",
                        "macOS hareketli duvar kağıtlarını henüz hazırlamamış. Sistem Ayarları > Duvar Kağıdı bölümünden bir kez hareketli bir manzara seçip tekrar dene.")
                    : L("The macOS wallpaper catalog couldn't be read, so nothing was changed.", "macOS duvar kağıdı kataloğu okunamadı, bu yüzden hiçbir şey değiştirilmedi."))
            }
        }
    }

    private func installOnLockScreen(_ wallpaper: Wallpaper, job: UUID) async throws {
        guard lockScreen.isSupported else { throw LockScreen.Failure.catalogMissing }
        let stage = L("Preparing video", "Video hazırlanıyor")
        update(job, stage: stage, fraction: nil)
        let source = videoURL(wallpaper)
        let video = files.root.appendingPathComponent("lock-\(UUID().uuidString).mov")
        let thumbnail = files.root.appendingPathComponent("lock-\(UUID().uuidString).png")
        defer { [video, thumbnail].forEach { try? FileManager.default.removeItem(at: $0) } }
        let facts = try await VideoTools.facts(source)
        // macOS expects HEVC in a MOV file here.
        try await VideoTools.convert(source, to: video, quality: .original, forceHEVC: facts.codec != kCMVideoCodecType_HEVC) { self.update(job, stage: stage, fraction: $0) }
        try await VideoTools.writeThumbnail(of: video, to: thumbnail, size: 428)
        try Task.checkCancellation()
        let asset = UUID()
        try lockScreen.install(id: asset, title: wallpaper.title, video: video, thumbnail: thumbnail)
        try lockScreen.select(asset)
        lockAssetID = asset
        lockID = wallpaper.id
        await Task.detached { LockScreen.reloadSystemWallpaper() }.value
    }

    func restoreLockScreen() {
        do {
            try lockScreen.restore()
            lockAssetID = nil
            lockID = nil
            Task.detached { LockScreen.reloadSystemWallpaper() }
        } catch { message = L("The previous wallpaper couldn't be restored. You can pick one in System Settings > Wallpaper.", "Önceki duvar kağıdı geri yüklenemedi. Sistem Ayarları > Duvar Kağıdı bölümünden seçebilirsin.") }
        refreshLockStatus()
    }

    /// macOS sometimes refreshes its catalog and forgets our video.
    private func repairLockScreen() {
        refreshLockStatus()
        guard case .on(let id) = lockStatus, let asset = lockAssetID, !lockScreen.isListed(asset), let wallpaper = wallpaper(id) else { return }
        useOnLockScreen(wallpaper)
    }

    // MARK: Launch at login

    var launchesAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            do { if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {
                message = L("Couldn't change the login item. Move the app to Applications and try again.", "Açılış öğesi değiştirilemedi. Uygulamayı Uygulamalar klasörüne taşıyıp tekrar dene.")
            }
        }
    }
}
