import AVFoundation
import LivelyCore
import XCTest
@testable import MacBookLively

final class VideoToolsTests: XCTestCase {
    private let sample = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Resources/Wallpapers/dunes.mov").standardizedFileURL
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lively-video-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    func testSaverQualityAndClip() async throws {
        let target = folder.appendingPathComponent("a.mp4")
        try await VideoTools.convert(sample, to: target, quality: .init(maxShortSide: 1080, maxFrameRate: 30), clip: 2...4)
        let facts = try await VideoTools.facts(target)
        XCTAssertEqual([facts.width, facts.height], [1920, 1080])
        XCTAssertEqual(facts.duration, 2, accuracy: 0.2)
        XCTAssertEqual(facts.frameRate, 30, accuracy: 1)
    }

    func testRotatedVideoStaysUpright() async throws {
        let asset = AVURLAsset(url: sample)
        let track = try await asset.loadTracks(withMediaType: .video)[0]
        let composition = AVMutableComposition()
        let copy = try XCTUnwrap(composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid))
        try copy.insertTimeRange(CMTimeRange(start: .zero, duration: CMTime(seconds: 1, preferredTimescale: 600)), of: track, at: .zero)
        copy.preferredTransform = CGAffineTransform(rotationAngle: .pi / 2)
        let rotated = folder.appendingPathComponent("rotated.mov")
        let export = try XCTUnwrap(AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough))
        try await export.export(to: rotated, as: .mov)

        let target = folder.appendingPathComponent("b.mp4"), picture = folder.appendingPathComponent("b.png")
        try await VideoTools.convert(rotated, to: target, quality: .init(maxShortSide: 1080, maxFrameRate: 30))
        let facts = try await VideoTools.facts(target)
        XCTAssertEqual([facts.width, facts.height], [1080, 1920])
        try await VideoTools.writeThumbnail(of: target, to: picture, size: 200)
        // The dunes are bright; a wrongly placed frame would be black.
        let image = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: picture)))
        let middle = try XCTUnwrap(image.colorAt(x: image.pixelsWide / 2, y: image.pixelsHigh / 2)?.usingColorSpace(.sRGB))
        XCTAssertGreaterThan(middle.redComponent, 0.2)
    }

    /// The fixture is built like a YouTube download: fragmented, with a header that claims double the length.
    func testDoubledLengthIsDetectedAndFixed() async throws {
        let doubled = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/doubled.mp4")
        let claimed = try await VideoTools.facts(doubled).duration
        XCTAssertEqual(claimed, 4, accuracy: 0.1)
        let fix = try await VideoTools.excessLengthFix(doubled, claimed: claimed)
        XCTAssertEqual(try XCTUnwrap(fix).upperBound, 2.067, accuracy: 0.02)

        let fixed = folder.appendingPathComponent("fixed.mp4")
        try await VideoTools.convert(doubled, to: fixed, quality: .original, clip: fix)
        let length = try await VideoTools.facts(fixed).duration
        XCTAssertEqual(length, 2.067, accuracy: 0.02)
        let again = try await VideoTools.excessLengthFix(fixed, claimed: length)
        XCTAssertNil(again, "a healthy file must be left alone")
    }

    /// The fixture is indexed like YouTube's H.264: two-second fragments, and an edit that hides the reordering delay.
    func testPartOfAnIndexedVideoStandsAlone() async throws {
        let whole = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/indexed.mp4")
        let data = try Data(contentsOf: whole)
        let video = try XCTUnwrap(FragmentedMP4(start: data))
        XCTAssertEqual(video.fragments.count, 6)
        for piece in video.fragments {
            let start = Int(piece.bytes.lowerBound)
            XCTAssertEqual(String(decoding: data[start + 4..<start + 8], as: UTF8.self), "moof")
        }
        XCTAssertNil(video.covering(50...60))
        let pieces = try XCTUnwrap(video.covering(5...7.5))
        XCTAssertEqual(try XCTUnwrap(pieces.first).seconds.lowerBound, 4, accuracy: 0.1)
        XCTAssertEqual(pieces.count, 2)

        let part = folder.appendingPathComponent("part.mp4")
        try (video.header + data[Int(pieces.first!.bytes.lowerBound)..<Int(pieces.last!.bytes.upperBound)]).write(to: part)
        try FragmentedMP4.rebase(part)
        let end = try await VideoTools.contentEnd(part)
        XCTAssertEqual(try XCTUnwrap(end), 4, accuracy: 0.1)

        let clip = folder.appendingPathComponent("clip.mp4")
        try await VideoTools.convert(part, to: clip, quality: .original, clip: 1...3.5)
        let length = try await VideoTools.facts(clip).duration
        XCTAssertEqual(length, 2.5, accuracy: 0.05)
        // The picture at the start of the clip is the one at 5 s of the whole video, not a neighbour.
        let got = try await pixels(clip, at: 0.02), wanted = try await pixels(whole, at: 5.02), other = try await pixels(whole, at: 5.35)
        XCTAssertLessThan(difference(got, wanted), 2)
        XCTAssertGreaterThan(difference(got, other), difference(got, wanted) * 3)
    }

    func testOrdinaryVideoHasNoIndex() throws {
        XCTAssertNil(FragmentedMP4(start: try Data(contentsOf: sample)))
        XCTAssertNil(FragmentedMP4(start: Data()))
        XCTAssertNil(FragmentedMP4(start: Data(repeating: 0xFF, count: 400)))
    }

    private func pixels(_ url: URL, at seconds: Double) async throws -> [UInt8] {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let image = try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
        var bytes = [UInt8](repeating: 0, count: 160 * 90)
        let context = CGContext(data: &bytes, width: 160, height: 90, bitsPerComponent: 8, bytesPerRow: 160, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)
        context?.draw(image, in: CGRect(x: 0, y: 0, width: 160, height: 90))
        return bytes
    }
    private func difference(_ a: [UInt8], _ b: [UInt8]) -> Double { Double(zip(a, b).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }) / Double(a.count) }

    func testResolutionAloneKeepsTheFrameRateAndNeverEnlarges() async throws {
        let target = folder.appendingPathComponent("small.mp4")
        try await VideoTools.convert(sample, to: target, quality: .init(maxShortSide: 240), clip: 0...1)
        let facts = try await VideoTools.facts(target)
        XCTAssertEqual(facts.height, 240)
        XCTAssertEqual(facts.frameRate, 30, accuracy: 1)
        XCTAssertFalse(VideoTools.needsWork(facts, quality: .init(maxShortSide: 1080), clip: nil))
    }

    func testOldQualityChoiceIsCarriedOver() throws {
        let name = "lively-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("balanced", forKey: "importQuality")
        VideoQuality.migrate(defaults)
        XCTAssertEqual(defaults.integer(forKey: "fileResolution"), 1440)
        XCTAssertTrue(defaults.bool(forKey: "fileLimits30"))
        defaults.set(720, forKey: "fileResolution")
        VideoQuality.migrate(defaults)
        XCTAssertEqual(defaults.integer(forKey: "fileResolution"), 720, "a later choice must survive the next launch")
    }

    func testRejectsNonVideo() async throws {
        let fake = folder.appendingPathComponent("fake.mp4")
        try Data("not a video".utf8).write(to: fake)
        do { _ = try await VideoTools.facts(fake); XCTFail("accepted a text file") } catch {}
    }

    func testClipPastTheEndFails() async throws {
        do {
            try await VideoTools.convert(sample, to: folder.appendingPathComponent("c.mp4"), quality: .original, clip: 100...110)
            XCTFail("accepted an empty clip")
        } catch {}
    }

    func testCommandRunnerReportsFailureAndCancels() async throws {
        let shell = URL(fileURLWithPath: "/bin/sh")
        let output = try await CommandRunner().run(shell, ["-c", "echo hi"])
        XCTAssertEqual(String(decoding: output, as: UTF8.self), "hi\n")
        do { _ = try await CommandRunner().run(shell, ["-c", "echo 'ERROR: Video unavailable' >&2; exit 1"]); XCTFail() } catch { XCTAssertTrue(error is CommandFailure) }
        let task = Task { try await CommandRunner().run(URL(fileURLWithPath: "/bin/sleep"), ["20"]) }
        try await Task.sleep(for: .milliseconds(300))
        let start = Date()
        task.cancel()
        _ = try? await task.value
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
    }

    func testManyShortCommandsNeverHang() async throws {
        for _ in 0..<300 {
            let output = try await CommandRunner().run(URL(fileURLWithPath: "/bin/echo"), ["x"])
            XCTAssertEqual(output.count, 2)
        }
    }
}
