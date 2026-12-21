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

public struct YouTubeInfo: Equatable, Sendable {
    public var title: String
    public var channel: String
    public var duration: Double
    public var width: Int
    public var height: Int
    public var approximateBytes: Int64?
    public var isLive: Bool
    /// Where the picture is, for fetching only a part of it. Valid for a few hours.
    public var stream: URL?
    public var userAgent: String?

    /// How much a part of the video weighs, or nil when only the whole video can be fetched.
    public func approximateBytes(of seconds: Double) -> Int64? {
        guard stream != nil, let approximateBytes, duration > 0 else { return nil }
        return Int64(Double(approximateBytes) * min(seconds / duration, 1))
    }

    public init?(json data: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let title = object["title"] as? String else { return nil }
        func number(_ key: String) -> Double? { (object[key] as? NSNumber)?.doubleValue }
        self.title = title
        channel = object["channel"] as? String ?? object["uploader"] as? String ?? ""
        duration = number("duration") ?? 0
        width = Int(number("width") ?? 0)
        height = Int(number("height") ?? 0)
        approximateBytes = (number("filesize") ?? number("filesize_approx")).map { Int64($0) }
        isLive = object["is_live"] as? Bool ?? false
        if object["container"] as? String == "mp4_dash", object["protocol"] as? String == "https",
           let address = object["url"] as? String, let url = URL(string: address), url.scheme == "https" {
            stream = url
            userAgent = (object["http_headers"] as? [String: String])?["User-Agent"]
        }
    }
}

public enum YouTubeCommand {
    public static let progressMarker = "LIVELY"

    /// Video-only MP4 streams that AVFoundation can play. No audio means no ffmpeg merge step.
    static func common(maxHeight: Int, allowAV1: Bool, deno: String?) -> [String] {
        let codecs = allowAV1 ? "^(av01|avc1)" : "^avc1"
        var arguments = [
            "--ignore-config", "--no-playlist", "--no-warnings", "--no-cache-dir",
            "-f", "bv[ext=mp4][vcodec~='\(codecs)'][dynamic_range=?SDR]/b[ext=mp4][vcodec~='^avc1']",
            "-S", "res:\(maxHeight),fps:60",
        ]
        if let deno { arguments += ["--js-runtimes", "deno:\(deno)"] }
        return arguments
    }

    public static func info(_ link: YouTubeLink, maxHeight: Int, allowAV1: Bool, deno: String?) -> [String] {
        common(maxHeight: maxHeight, allowAV1: allowAV1, deno: deno) + ["-J", "--", link.url.absoluteString]
    }

    public static func download(_ link: YouTubeLink, to file: String, maxHeight: Int, allowAV1: Bool, deno: String?) -> [String] {
        common(maxHeight: maxHeight, allowAV1: allowAV1, deno: deno) + [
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
