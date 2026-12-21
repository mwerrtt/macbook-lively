import LivelyCore
import XCTest
@testable import MacBookLively

@MainActor final class ImportTests: XCTestCase {
    func testAddRenameAndRejectFiles() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("lively-home-\(UUID().uuidString)")
        setenv("LIVELY_HOME", home.path, 1)
        defer { unsetenv("LIVELY_HOME"); try? FileManager.default.removeItem(at: home) }
        let model = AppModel()
        XCTAssertEqual(model.files.root.path, home.path)
        try model.files.prepare()

        let sample = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Resources/Wallpapers/dunes.mov").standardizedFileURL
        let video = home.appendingPathComponent("My video.mp4")
        try await VideoTools.convert(sample, to: video, quality: .original, clip: 0...2)
        model.importFile(video)
        try await waitForJobs(model)
        XCTAssertNil(model.message)
        let added = try XCTUnwrap(model.wallpapers.first)
        XCTAssertEqual(added.title, "My video")
        XCTAssertTrue(FileManager.default.fileExists(atPath: model.videoURL(added).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: model.thumbnailURL(added).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: video.path), "the original must stay")
        model.rename(added, to: "  New name ")
        XCTAssertEqual(model.files.load().wallpapers.map(\.title), ["New name"])

        let fake = home.appendingPathComponent("fake.mp4")
        try Data("no".utf8).write(to: fake)
        model.importFile(fake)
        try await waitForJobs(model)
        XCTAssertNotNil(model.message)
        XCTAssertEqual(model.wallpapers.count, 1)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: model.files.videos.path).count, 1, "no leftovers")
    }

    func testChangingQualityReplacesTheVideoInPlace() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("lively-home-\(UUID().uuidString)")
        setenv("LIVELY_HOME", home.path, 1)
        defer { unsetenv("LIVELY_HOME"); try? FileManager.default.removeItem(at: home) }
        let model = AppModel()
        try model.files.prepare()
        var discarded: [URL] = []
        model.discard = { discarded.append($0); try FileManager.default.removeItem(at: $0) }

        let sample = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Resources/Wallpapers/dunes.mov").standardizedFileURL
        let video = home.appendingPathComponent("Clip.mp4")
        try await VideoTools.convert(sample, to: video, quality: .init(maxShortSide: 720), clip: 0...1)
        model.importFile(video)
        try await waitForJobs(model)
        let before = try XCTUnwrap(model.wallpapers.first)

        model.changeQuality(of: before, to: 240)
        XCTAssertEqual(model.changing, [before.id])
        model.changeQuality(of: before, to: 144)
        XCTAssertEqual(model.jobs.count, 1, "one change at a time")
        try await waitForJobs(model)
        XCTAssertNil(model.message)
        let after = try XCTUnwrap(model.wallpapers.first)
        XCTAssertEqual([after.id.uuidString, after.title], [before.id.uuidString, before.title])
        XCTAssertEqual(after.height, 240)
        XCTAssertNotEqual(after.fileName, before.fileName)
        XCTAssertEqual(discarded, [model.videoURL(before)])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: model.files.videos.path), [after.fileName])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: model.files.thumbnails.path), ["\(after.id.uuidString).png"])
        XCTAssertEqual(model.files.load().wallpapers.map(\.fileName), [after.fileName])

        // A failed change must leave the working video alone.
        try Data("no".utf8).write(to: model.videoURL(after))
        model.changeQuality(of: after, to: 144)
        try await waitForJobs(model)
        XCTAssertNotNil(model.message)
        XCTAssertEqual(model.wallpapers, [after])
        XCTAssertEqual(discarded.count, 1)
        XCTAssertTrue(model.changing.isEmpty)
    }

    func testLanguageSwitchesImmediately() {
        let before = AppLanguage.current
        defer { AppLanguage.select(before) }
        AppLanguage.select(.english)
        XCTAssertEqual(L("Library", "Kütüphane"), "Library")
        AppLanguage.select(.turkish)
        XCTAssertEqual(L("Library", "Kütüphane"), "Kütüphane")
        XCTAssertEqual(Page.library.title, "Kütüphane")
    }

    private func waitForJobs(_ model: AppModel) async throws {
        for _ in 0..<200 where !model.jobs.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(model.jobs.isEmpty)
    }
}
