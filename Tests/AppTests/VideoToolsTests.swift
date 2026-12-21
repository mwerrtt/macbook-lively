import AVFoundation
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
        try await VideoTools.convert(sample, to: target, quality: .saver, clip: 2...4)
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
        try await VideoTools.convert(rotated, to: target, quality: .saver)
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
