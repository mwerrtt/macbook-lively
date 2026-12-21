import Foundation

public struct Wallpaper: Codable, Identifiable, Hashable, Sendable {
    public enum Source: Codable, Hashable, Sendable {
        case builtIn
        case file
        case youtube(url: String)
    }

    public var id: UUID
    public var title: String
    public var source: Source
    /// File name inside the library's `Videos` folder, or inside the app bundle for built-ins.
    public var fileName: String
    public var width: Int
    public var height: Int
    public var duration: Double
    public var frameRate: Double
    public var byteCount: Int64
    public var addedAt: Date

    public init(
        id: UUID = UUID(), title: String, source: Source, fileName: String,
        width: Int, height: Int, duration: Double, frameRate: Double,
        byteCount: Int64, addedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.source = source
        self.fileName = fileName
        self.width = width
        self.height = height
        self.duration = duration
        self.frameRate = frameRate
        self.byteCount = byteCount
        self.addedAt = addedAt
    }

    public var isBuiltIn: Bool { source == .builtIn }

    public var resolutionLabel: String {
        switch min(width, height) {
        case 2160...: return "4K"
        case 1440..<2160: return "1440p"
        case 1080..<1440: return "1080p"
        default: return "\(min(width, height))p"
        }
    }
}

/// Which wallpaper plays on which display.
public struct Assignments: Codable, Equatable, Sendable {
    public var everywhere: UUID?
    /// Keyed by display UUID; overrides `everywhere`.
    public var perDisplay: [String: UUID]

    public init(everywhere: UUID? = nil, perDisplay: [String: UUID] = [:]) {
        self.everywhere = everywhere
        self.perDisplay = perDisplay
    }

    public func wallpaper(for display: String) -> UUID? { perDisplay[display] ?? everywhere }

    public mutating func setEverywhere(_ id: UUID?) {
        everywhere = id
        perDisplay = [:]
    }

    public mutating func remove(_ id: UUID) {
        if everywhere == id { everywhere = nil }
        perDisplay = perDisplay.filter { $0.value != id }
    }
}
