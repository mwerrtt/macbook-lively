import Foundation
import LivelyCore

/// Fetches yt-dlp and Deno (which yt-dlp needs for YouTube) from their official releases and verifies them.
struct DownloaderTools {
    let folder: URL
    var ytdlp: URL { folder.appendingPathComponent("yt-dlp") }
    var deno: URL { folder.appendingPathComponent("deno") }
    var isInstalled: Bool { [ytdlp, deno].allSatisfy { FileManager.default.isExecutableFile(atPath: $0.path) } }

    private var isStale: Bool {
        guard let date = try? FileManager.default.attributesOfItem(atPath: ytdlp.path)[.modificationDate] as? Date else { return true }
        return Date().timeIntervalSince(date) > 14 * 86400
    }

    /// YouTube changes often, so yt-dlp is refreshed every two weeks. A failed refresh keeps the old copy.
    func prepare() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if !FileManager.default.isExecutableFile(atPath: ytdlp.path) {
            try await updateYTDLP()
        } else if isStale {
            try? await updateYTDLP()
        }
        try Task.checkCancellation()
        if !FileManager.default.isExecutableFile(atPath: deno.path) { try await installDeno() }
    }

    func updateYTDLP() async throws {
        let base = "https://github.com/yt-dlp/yt-dlp/releases/latest/download/"
        let file = try await fetch(base + "yt-dlp_macos", listing: base + "SHA2-256SUMS", name: "yt-dlp_macos")
        try install(file, as: ytdlp)
    }

    private func installDeno() async throws {
        #if arch(arm64)
        let name = "deno-aarch64-apple-darwin.zip"
        #else
        let name = "deno-x86_64-apple-darwin.zip"
        #endif
        let base = "https://github.com/denoland/deno/releases/latest/download/"
        let archive = try await fetch(base + name, listing: base + name + ".sha256sum", name: name)
        let unpacked = folder.appendingPathComponent("unpack-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: archive)
            try? FileManager.default.removeItem(at: unpacked)
        }
        _ = try await CommandRunner().run(URL(fileURLWithPath: "/usr/bin/ditto"), ["-x", "-k", archive.path, unpacked.path])
        try install(unpacked.appendingPathComponent("deno"), as: deno)
    }

    private func fetch(_ address: String, listing: String, name: String) async throws -> URL {
        let (sums, sumsResponse) = try await URLSession.shared.data(from: URL(string: listing)!)
        let (temporary, response) = try await URLSession.shared.download(from: URL(string: address)!)
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard (response as? HTTPURLResponse)?.statusCode == 200, (sumsResponse as? HTTPURLResponse)?.statusCode == 200 else {
            throw UserMessage(L("Couldn't download the YouTube helper. Check your connection and try again.", "YouTube yardımcısı indirilemedi. Bağlantını kontrol edip tekrar dene."))
        }
        guard let expected = Checksum.expected(for: name, in: String(decoding: sums, as: UTF8.self)),
              try Checksum.sha256(of: temporary) == expected else {
            throw UserMessage(L("The downloaded helper didn't match its checksum, so it was discarded.", "İndirilen yardımcı sağlama toplamıyla eşleşmedi, bu yüzden silindi."))
        }
        let kept = folder.appendingPathComponent("download-\(UUID().uuidString)")
        try FileManager.default.moveItem(at: temporary, to: kept)
        return kept
    }

    private func install(_ file: URL, as target: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: 0o755, .modificationDate: Date()], ofItemAtPath: file.path)
        if FileManager.default.fileExists(atPath: target.path) {
            _ = try FileManager.default.replaceItemAt(target, withItemAt: file)
        } else {
            try FileManager.default.moveItem(at: file, to: target)
        }
    }
}

/// Runs a program without a shell, streams its output lines and stops it when the task is cancelled.
final class CommandRunner: @unchecked Sendable {
    private let process = Process()
    private let lock = NSLock()
    private var cancelled = false

    func run(_ program: URL, _ arguments: [String], onLine: @escaping @Sendable (String) -> Void = { _ in }) async throws -> Data {
        let output = Pipe(), errors = Pipe()
        process.executableURL = program
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = errors
        // waitUntilExit() can miss the end of a very short process and wait forever.
        let (exited, exit) = AsyncStream<Void>.makeStream()
        process.terminationHandler = { _ in exit.finish() }

        let (data, errorText): (Data, String) = try await withTaskCancellationHandler {
            try lock.withLock {
                if cancelled { throw CancellationError() }
                try process.run()
            }
            async let collected: Data = Self.drain(output.fileHandleForReading, onLine: onLine)
            async let errorData: Data = Self.drain(errors.fileHandleForReading, onLine: { _ in })
            return (await collected, String(decoding: await errorData, as: UTF8.self))
        } onCancel: {
            lock.withLock {
                cancelled = true
                if process.isRunning { process.terminate() }
            }
        }
        for await _ in exited {}
        try Task.checkCancellation()
        guard process.terminationStatus == 0 else {
            let line = errorText.split(whereSeparator: \.isNewline).last { $0.hasPrefix("ERROR:") } ?? errorText.split(whereSeparator: \.isNewline).last
            throw CommandFailure(text: line.map(String.init) ?? "exit \(process.terminationStatus)")
        }
        return data
    }

    private static func drain(_ handle: FileHandle, onLine: @escaping @Sendable (String) -> Void) async -> Data {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                var all = Data(), pending = Data()
                while true {
                    let chunk = handle.availableData
                    if chunk.isEmpty { break }
                    all.append(chunk)
                    pending.append(chunk)
                    while let end = pending.firstIndex(of: 10) {
                        onLine(String(decoding: pending[pending.startIndex..<end], as: UTF8.self))
                        pending = Data(pending[pending.index(after: end)...])
                    }
                }
                continuation.resume(returning: all)
            }
        }
    }
}

struct CommandFailure: LocalizedError {
    let text: String
    var errorDescription: String? {
        let lower = text.lowercased()
        if lower.contains("private") { return L("This video is private.", "Bu video gizli.") }
        if lower.contains("not a bot") || lower.contains("sign in") {
            return L("YouTube asks for a sign-in for this video, so it can't be added.", "YouTube bu video için oturum açılmasını istiyor, bu yüzden eklenemiyor.")
        }
        if lower.contains("requested format") {
            return L("This video has no format macOS can play.", "Bu videonun macOS'in oynatabileceği bir biçimi yok.")
        }
        if lower.contains("unavailable") || lower.contains("removed") { return L("This video isn't available.", "Bu video kullanılamıyor.") }
        if lower.contains("resolve") || lower.contains("timed out") || lower.contains("urlopen") {
            return L("Couldn't reach YouTube. Check your connection.", "YouTube'a ulaşılamadı. Bağlantını kontrol et.")
        }
        return text.replacingOccurrences(of: "ERROR: ", with: "")
    }
}

struct YouTubeDownloader {
    let tools: DownloaderTools

    func info(_ link: YouTubeLink, maxHeight: Int) async throws -> YouTubeInfo {
        try await tools.prepare()
        let data = try await CommandRunner().run(tools.ytdlp, YouTubeCommand.info(link, maxHeight: maxHeight, allowAV1: VideoTools.canPlayAV1, deno: tools.deno.path))
        guard let info = YouTubeInfo(json: data) else { throw UserMessage(L("YouTube sent an unexpected answer.", "YouTube beklenmeyen bir yanıt verdi.")) }
        if info.isLive { throw UserMessage(L("Live streams can't be used as wallpapers.", "Canlı yayınlar duvar kağıdı olarak kullanılamaz.")) }
        return info
    }

    func download(_ link: YouTubeLink, to file: URL, maxHeight: Int, progress: @escaping @MainActor (Double) -> Void) async throws {
        try await tools.prepare()
        _ = try await CommandRunner().run(tools.ytdlp, YouTubeCommand.download(link, to: file.path, maxHeight: maxHeight, allowAV1: VideoTools.canPlayAV1, deno: tools.deno.path)) { line in
            if let value = YouTubeCommand.progress(from: line) { Task { @MainActor in progress(value) } }
        }
    }
}
