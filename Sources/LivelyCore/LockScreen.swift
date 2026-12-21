import Foundation

/// Adds a video to the per-user copy of the macOS moving-wallpaper catalog and selects it.
///
/// The lock screen shows the system wallpaper, and only wallpapers from this catalog can move there.
/// Everything lives in the user's own Library folder, so no administrator rights are needed.
public struct LockScreen: Sendable {
    public enum Failure: Error, Equatable {
        /// This macOS version does not have the per-user catalog, or it was never created.
        case catalogMissing
        case catalogUnreadable
        case nothingToRestore
    }

    static let categoryID = "6D61634C-6976-656C-7900-000000000001"
    static let subcategoryID = "6D61634C-6976-656C-7900-000000000002"
    static let provider = "com.apple.wallpaper.choice.aerials"

    public let system: URL
    public let backups: URL

    var manifest: URL { system.appendingPathComponent("aerials/manifest/entries.json") }
    var videos: URL { system.appendingPathComponent("aerials/videos") }
    var thumbnails: URL { system.appendingPathComponent("aerials/thumbnails") }
    var store: URL { system.appendingPathComponent("Store/Index.plist") }
    var storeBackup: URL { backups.appendingPathComponent("Index.plist") }

    var installedList: URL { backups.appendingPathComponent("installed.txt") }

    public init(system: URL, backups: URL) {
        self.system = system
        self.backups = backups
    }

    public static func standard(library: LibraryFile) -> LockScreen {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return LockScreen(
            system: support.appendingPathComponent("com.apple.wallpaper", isDirectory: true),
            backups: library.root.appendingPathComponent("LockScreenBackup", isDirectory: true)
        )
    }

    public var isSupported: Bool {
        FileManager.default.fileExists(atPath: manifest.path) && FileManager.default.fileExists(atPath: store.path)
    }

    public var canRestore: Bool { FileManager.default.fileExists(atPath: storeBackup.path) }

    // MARK: Catalog

    /// Copies the video in and lists it. Any earlier MacBook Lively entry is replaced.
    public func install(id: UUID, title: String, video: URL, thumbnail: URL) throws {
        guard isSupported else { throw Failure.catalogMissing }
        var catalog = try readCatalog()
        let stale = ownAssetIDs(in: catalog).filter { $0 != id.uuidString }

        try FileManager.default.createDirectory(at: videos, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: thumbnails, withIntermediateDirectories: true)
        let target = videos.appendingPathComponent("\(id.uuidString).mov")
        let targetThumbnail = thumbnails.appendingPathComponent("\(id.uuidString).png")
        try replace(target, with: video)
        try replace(targetThumbnail, with: thumbnail)

        removeOwnEntries(from: &catalog)
        var assets = catalog["assets"] as? [[String: Any]] ?? []
        var categories = catalog["categories"] as? [[String: Any]] ?? []
        assets.append([
            "id": id.uuidString,
            "accessibilityLabel": title,
            "localizedNameKey": title,
            "shotID": "LIVELY_\(id.uuidString.prefix(8))",
            "categories": [Self.categoryID],
            "subcategories": [Self.subcategoryID],
            "includeInShuffle": false,
            "showInTopLevel": true,
            "preferredOrder": 0,
            "pointsOfInterest": [String: String](),
            "previewImage": targetThumbnail.absoluteString,
            "url-4K-SDR-240FPS": target.absoluteString,
        ])
        let shared: [String: Any] = [
            "localizedNameKey": "MacBook Lively",
            "localizedDescriptionKey": "MacBook Lively",
            "previewImage": targetThumbnail.absoluteString,
            "representativeAssetID": id.uuidString,
        ]
        categories.append(shared.merging([
            "id": Self.categoryID,
            "preferredOrder": categories.count,
            "subcategories": [shared.merging(["id": Self.subcategoryID, "preferredOrder": 0]) { $1 }],
        ] as [String: Any]) { $1 })
        catalog["assets"] = assets
        catalog["categories"] = categories
        try rememberInstalled(id)
        try writeCatalog(catalog)
        stale.forEach(removeFiles)
    }

    /// The system refreshes its catalog now and then, which drops our entry.
    public func isListed(_ id: UUID) -> Bool {
        guard let catalog = try? readCatalog() else { return false }
        return ownAssetIDs(in: catalog).contains(id.uuidString)
            && FileManager.default.fileExists(atPath: videos.appendingPathComponent("\(id.uuidString).mov").path)
    }

    // MARK: Selection

    /// Points every desktop at the installed video. The previous selection is backed up first.
    public func select(_ id: UUID) throws {
        guard isSupported else { throw Failure.catalogMissing }
        let data = try Data(contentsOf: store)
        guard let index = try? PropertyListSerialization.propertyList(from: data, format: nil) else { throw Failure.catalogUnreadable }
        // Keep the user's own choice as the backup, never one of ours.
        if !canRestore || !usesOwnVideo(index) {
            try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
            try data.write(to: storeBackup, options: .atomic)
        }
        let configuration = try PropertyListSerialization.data(fromPropertyList: ["assetID": id.uuidString], format: .binary, options: 0)
        let choice: [String: Any] = ["Provider": Self.provider, "Files": [Any](), "Configuration": configuration]
        let updated = Self.replaceDesktopChoices(in: index, with: choice)
        try PropertyListSerialization.data(fromPropertyList: updated, format: .binary, options: 0).write(to: store, options: .atomic)
    }

    public func isSelected(_ id: UUID) -> Bool {
        guard let index = readStore() else { return false }
        return Self.selectedAssetIDs(in: index).contains(id.uuidString)
    }

    /// Puts the previous wallpaper selection back and removes our catalog entry and files.
    public func restore() throws {
        guard canRestore else { throw Failure.nothingToRestore }
        // If the user has picked something else since, their newer choice wins.
        if let index = readStore(), !usesOwnVideo(index) {
            try FileManager.default.removeItem(at: storeBackup)
        } else {
            try Data(contentsOf: storeBackup).write(to: store, options: .atomic)
            try FileManager.default.removeItem(at: storeBackup)
        }
        if var catalog = try? readCatalog() {
            let own = ownAssetIDs(in: catalog)
            removeOwnEntries(from: &catalog)
            try writeCatalog(catalog)
            own.forEach(removeFiles)
        }
    }

    /// Makes macOS read the files again. launchd restarts the agent on its own.
    public static func reloadSystemWallpaper() {
        for name in ["WallpaperAgent", "WallpaperAerialsExtension"] {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
            // KILL, because a clean exit would write the old selection back over ours.
            process.arguments = ["-KILL", "-u", NSUserName(), name]
            process.standardError = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            // waitUntilExit() can miss the end of a very short process and wait forever.
            let done = DispatchSemaphore(value: 0)
            process.terminationHandler = { _ in done.signal() }
            guard (try? process.run()) != nil else { continue }
            _ = done.wait(timeout: .now() + 5)
        }
    }

    // MARK: Helpers

    /// "Linked" drives desktop and screen saver together; "Desktop" is used when they differ.
    /// A separate screen saver choice ("Idle") is left alone.
    static func replaceDesktopChoices(in value: Any, with choice: [String: Any]) -> Any {
        if let list = value as? [Any] { return list.map { replaceDesktopChoices(in: $0, with: choice) } }
        guard let dictionary = value as? [String: Any] else { return value }
        var result = dictionary
        for (key, child) in dictionary {
            if key == "Linked" || key == "Desktop", var slot = child as? [String: Any], var content = slot["Content"] as? [String: Any] {
                content["Choices"] = [choice]
                content["Shuffle"] = "$null"
                slot["Content"] = content
                slot["LastSet"] = Date()
                result[key] = slot
            } else {
                result[key] = replaceDesktopChoices(in: child, with: choice)
            }
        }
        return result
    }

    static func selectedAssetIDs(in value: Any) -> Set<String> {
        if let list = value as? [Any] { return list.reduce(into: []) { $0.formUnion(selectedAssetIDs(in: $1)) } }
        guard let dictionary = value as? [String: Any] else { return [] }
        if dictionary["Provider"] as? String == provider, let data = dictionary["Configuration"] as? Data,
           let configuration = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
           let id = configuration["assetID"] as? String {
            return [id]
        }
        return dictionary.values.reduce(into: []) { $0.formUnion(selectedAssetIDs(in: $1)) }
    }

    private func usesOwnVideo(_ index: Any) -> Bool {
        // Remembered separately, because the system may have dropped our catalog entry.
        var own = Set((try? String(contentsOf: installedList, encoding: .utf8))?.split(whereSeparator: \.isNewline).map(String.init) ?? [])
        if let catalog = try? readCatalog() { own.formUnion(ownAssetIDs(in: catalog)) }
        return !Self.selectedAssetIDs(in: index).isDisjoint(with: own)
    }

    private func rememberInstalled(_ id: UUID) throws {
        try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
        let known = (try? String(contentsOf: installedList, encoding: .utf8)) ?? ""
        guard !known.contains(id.uuidString) else { return }
        try (known + id.uuidString + "\n").write(to: installedList, atomically: true, encoding: .utf8)
    }

    private func readStore() -> Any? {
        guard let data = try? Data(contentsOf: store) else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, format: nil)
    }

    private func readCatalog() throws -> [String: Any] {
        guard let data = try? Data(contentsOf: manifest),
              let catalog = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              catalog["assets"] is [[String: Any]], catalog["categories"] is [[String: Any]] else { throw Failure.catalogUnreadable }
        return catalog
    }

    private func writeCatalog(_ catalog: [String: Any]) throws {
        try JSONSerialization.data(withJSONObject: catalog, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            .write(to: manifest, options: .atomic)
    }

    private func ownAssetIDs(in catalog: [String: Any]) -> [String] {
        (catalog["assets"] as? [[String: Any]] ?? [])
            .filter { ($0["categories"] as? [String])?.contains(Self.categoryID) == true }
            .compactMap { $0["id"] as? String }
    }

    private func removeOwnEntries(from catalog: inout [String: Any]) {
        catalog["assets"] = (catalog["assets"] as? [[String: Any]] ?? [])
            .filter { ($0["categories"] as? [String])?.contains(Self.categoryID) != true }
        catalog["categories"] = (catalog["categories"] as? [[String: Any]] ?? [])
            .filter { $0["id"] as? String != Self.categoryID }
    }

    private func removeFiles(_ id: String) {
        guard UUID(uuidString: id) != nil else { return }
        try? FileManager.default.removeItem(at: videos.appendingPathComponent("\(id).mov"))
        try? FileManager.default.removeItem(at: thumbnails.appendingPathComponent("\(id).png"))
    }

    private func replace(_ target: URL, with source: URL) throws {
        let staging = target.deletingLastPathComponent().appendingPathComponent(".lively-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: source, to: staging)
        if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
        try FileManager.default.moveItem(at: staging, to: target)
    }
}
