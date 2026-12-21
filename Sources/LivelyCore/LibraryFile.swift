import Foundation

/// Folder layout and persistence of the user's library.
public struct LibraryFile: Sendable {
    public struct Contents: Codable, Equatable, Sendable {
        public var wallpapers: [Wallpaper]
        public var assignments: Assignments

        public init(wallpapers: [Wallpaper] = [], assignments: Assignments = Assignments()) {
            self.wallpapers = wallpapers
            self.assignments = assignments
        }
    }

    public let root: URL
    public var videos: URL { root.appendingPathComponent("Videos", isDirectory: true) }
    public var thumbnails: URL { root.appendingPathComponent("Thumbnails", isDirectory: true) }
    public var tools: URL { root.appendingPathComponent("Tools", isDirectory: true) }
    public var index: URL { root.appendingPathComponent("library.json") }

    public init(root: URL) { self.root = root }

    /// `LIVELY_HOME` lets developers run against a throwaway library.
    public static func standard() -> LibraryFile {
        if let override = ProcessInfo.processInfo.environment["LIVELY_HOME"], !override.isEmpty {
            return LibraryFile(root: URL(fileURLWithPath: override, isDirectory: true))
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return LibraryFile(root: support.appendingPathComponent("MacBookLively", isDirectory: true))
    }

    public func prepare() throws {
        for folder in [root, videos, thumbnails, tools] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }

    /// An unreadable index is moved aside, never overwritten, so nothing is lost silently.
    public func load() -> Contents {
        guard let data = try? Data(contentsOf: index) else { return Contents() }
        if let contents = try? JSONDecoder().decode(Contents.self, from: data) { return contents }
        let aside = root.appendingPathComponent("library.damaged-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: index, to: aside)
        return Contents()
    }

    public func save(_ contents: Contents) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(contents).write(to: index, options: .atomic)
    }
}
