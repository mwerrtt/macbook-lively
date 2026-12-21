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
