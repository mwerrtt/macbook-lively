import Foundation

public struct YouTubeLink: Equatable, Sendable {
    public let videoID: String
    public var url: URL { URL(string: "https://www.youtube.com/watch?v=\(videoID)")! }

    /// Accepts watch, youtu.be, shorts, live and embed links. Anything else is nil,
    /// so arbitrary text never reaches the downloader.
    public init?(_ text: String) {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") { text = "https://" + text }
        guard let parts = URLComponents(string: text),
              ["http", "https"].contains(parts.scheme?.lowercased() ?? ""),
              var host = parts.host?.lowercased() else { return nil }
        for prefix in ["www.", "m.", "music."] where host.hasPrefix(prefix) {
            host.removeFirst(prefix.count)
            break
        }
        let path = parts.path.split(separator: "/").map(String.init)
        let candidate: String?
        switch host {
        case "youtu.be":
            candidate = path.first
        case "youtube.com", "youtube-nocookie.com":
            if path.first == "watch" {
                candidate = parts.queryItems?.first { $0.name == "v" }?.value
            } else if path.count >= 2, ["shorts", "live", "embed", "v"].contains(path[0]) {
                candidate = path[1]
            } else {
                candidate = nil
            }
        default:
            candidate = nil
        }
        guard let id = candidate, id.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil else { return nil }
        videoID = id
    }
}

/// One resolution a video is offered in, named as in YouTube's own quality menu.
public struct YouTubeOption: Equatable, Sendable, Identifiable {
    /// 2160 for "2160p". The short side, except for very wide videos, which YouTube names after their width.
    public var resolution: Int
    public var width: Int
    public var height: Int
    public var frameRate: Double
    public var approximateBytes: Int64?
    public var formatID: String
    /// Where the picture is, for fetching only a part of it. Valid for a few hours; nil when only the whole video can be fetched.
    public var stream: URL?
    public var userAgent: String?
    /// YouTube refuses `stream` until this moment, a few seconds after the lookup.
    public var availableAt: Date?

    public var id: Int { resolution }
    public var name: String {
        Self.name(resolution, frameRate: frameRate)
    }
    public static func name(_ resolution: Int, frameRate: Double = 0) -> String {
        let rate = frameRate > 31 ? "\(Int(frameRate.rounded()))" : ""
        let badge = resolution >= 4320 ? " 8K" : resolution >= 2160 ? " 4K" : resolution >= 720 ? " HD" : ""
        return "\(resolution)p\(rate)\(badge)"
    }

    /// Only MP4 pictures that AVFoundation can play. No sound means no ffmpeg merge step.
    init?(_ format: [String: Any], allowAV1: Bool) {
        func number(_ key: String) -> Double? { (format[key] as? NSNumber)?.doubleValue }
        guard format["ext"] as? String == "mp4", let id = format["format_id"] as? String,
              let codec = format["vcodec"] as? String, codec.hasPrefix("avc1") || allowAV1 && codec.hasPrefix("av01"),
              ["SDR", nil].contains(format["dynamic_range"] as? String),
              let width = number("width"), let height = number("height"), width > 0, height > 0 else { return nil }
        formatID = id
        self.width = Int(width)
        self.height = Int(height)
        frameRate = number("fps") ?? 0
        let note = (format["format_note"] as? String ?? "").prefix { $0.isNumber }
        resolution = Int(note) ?? min(self.width, self.height)
        approximateBytes = (number("filesize") ?? number("filesize_approx")).map { Int64($0) }
        if format["container"] as? String == "mp4_dash", format["protocol"] as? String == "https",
           let address = format["url"] as? String, let url = URL(string: address), url.scheme == "https" {
            stream = url
            availableAt = number("available_at").map { Date(timeIntervalSince1970: $0) }
            userAgent = (format["http_headers"] as? [String: String])?["User-Agent"]
        }
    }

    public func approximateBytes(of seconds: Double, in duration: Double) -> Int64? {
        guard let approximateBytes, duration > 0 else { return nil }
        return Int64(Double(approximateBytes) * min(seconds / duration, 1))
    }
}

public struct YouTubeInfo: Equatable, Sendable {
    public var title: String
    public var channel: String
    public var duration: Double
    public var isLive: Bool
    /// The best version of every resolution, largest first.
    public var options: [YouTubeOption]

    public init?(json data: Data, allowAV1: Bool) {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let title = object["title"] as? String else { return nil }
        self.title = title
        channel = object["channel"] as? String ?? object["uploader"] as? String ?? ""
        duration = (object["duration"] as? NSNumber)?.doubleValue ?? 0
        isLive = object["is_live"] as? Bool ?? false

        // Rank: can be fetched in parts, then smoother, then AV1, which is smaller at the same quality.
        func rank(_ option: YouTubeOption, _ format: [String: Any]) -> [Double] {
            [option.stream == nil ? 0 : 1, format["protocol"] as? String == "https" ? 1 : 0, option.frameRate, (format["vcodec"] as? String)?.hasPrefix("av01") == true ? 1 : 0]
        }
        var best: [Int: (option: YouTubeOption, rank: [Double])] = [:]
        for format in object["formats"] as? [[String: Any]] ?? [] {
            guard let option = YouTubeOption(format, allowAV1: allowAV1) else { continue }
            let rank = rank(option, format)
            if let known = best[option.resolution], !known.rank.lexicographicallyPrecedes(rank) { continue }
            best[option.resolution] = (option, rank)
        }
        options = best.values.map(\.option).sorted { $0.resolution > $1.resolution }
    }

    /// The wanted resolution, or the closest smaller one, or the smallest there is.
    public func option(closestTo resolution: Int) -> YouTubeOption? {
        options.first { $0.resolution <= resolution } ?? options.last
    }
}

public enum YouTubeCommand {
    public static let progressMarker = "LIVELY"

    static func common(deno: String?) -> [String] {
        ["--ignore-config", "--no-playlist", "--no-warnings", "--no-cache-dir"] + (deno.map { ["--js-runtimes", "deno:\($0)"] } ?? [])
    }

    public static func info(_ link: YouTubeLink, deno: String?) -> [String] {
        common(deno: deno) + ["-J", "--", link.url.absoluteString]
    }

    public static func download(_ link: YouTubeLink, _ option: YouTubeOption, to file: String, deno: String?) -> [String] {
        common(deno: deno) + [
            "-f", option.formatID,
            "--newline", "--no-part", "--fixup", "never",
            "--progress-template",
            "download:\(progressMarker)|%(progress.downloaded_bytes)s|%(progress.total_bytes)s|%(progress.total_bytes_estimate)s",
            "-o", file.replacingOccurrences(of: "%", with: "%%"),
            "--", link.url.absoluteString,
        ]
    }

    /// Fraction 0...1 from one line of downloader output.
    public static func progress(from line: String) -> Double? {
        let parts = line.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "|")
        guard parts.count == 4, parts[0] == progressMarker, let done = Double(parts[1]) else { return nil }
        guard let total = Double(parts[2]) ?? Double(parts[3]), total > 0 else { return nil }
        return min(max(done / total, 0), 1)
    }
}
