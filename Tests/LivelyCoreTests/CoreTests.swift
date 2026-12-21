import XCTest
@testable import LivelyCore

final class YouTubeTests: XCTestCase {
    func testAcceptsCommonLinks() {
        for text in [
            "https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=PL123&t=4s", "youtu.be/dQw4w9WgXcQ?si=abc",
            "https://youtube.com/shorts/dQw4w9WgXcQ", " https://m.youtube.com/watch?v=dQw4w9WgXcQ\n",
            "https://www.youtube.com/live/dQw4w9WgXcQ", "https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ",
        ] { XCTAssertEqual(YouTubeLink(text)?.videoID, "dQw4w9WgXcQ", text) }
    }

    func testRejectsEverythingElse() {
        for text in ["", "hello", "--exec=rm", "https://example.com/watch?v=dQw4w9WgXcQ", "https://youtube.com.evil.io/watch?v=dQw4w9WgXcQ",
                     "https://youtube.com/watch?v=short", "https://youtube.com/@channel", "file:///etc/passwd"] {
            XCTAssertNil(YouTubeLink(text), text)
        }
    }

    func testProgress() {
        XCTAssertEqual(YouTubeCommand.progress(from: "LIVELY|50|200|NA"), 0.25)
        XCTAssertEqual(YouTubeCommand.progress(from: "LIVELY|50|NA|100.0\n"), 0.5)
        XCTAssertNil(YouTubeCommand.progress(from: "LIVELY|50|NA|NA"))
        XCTAssertNil(YouTubeCommand.progress(from: "[download] 5%"))
    }
}

final class PausePolicyTests: XCTestCase {
    func testPlaysByDefault() {
        XCTAssertNil(PausePolicy.reason(settings: .init(), state: .init(), displayCovered: false))
    }

    func testRules() {
        var state = SystemState()
        XCTAssertEqual(PausePolicy.reason(settings: .init(), state: state, displayCovered: true), .covered)
        XCTAssertNil(PausePolicy.reason(settings: .init(coverRule: .never), state: state, displayCovered: true))
        state.otherAppInFront = true
        XCTAssertNil(PausePolicy.reason(settings: .init(), state: state, displayCovered: false))
        XCTAssertEqual(PausePolicy.reason(settings: .init(coverRule: .anyApp), state: state, displayCovered: false), .appInFront)
        state.onBattery = true
        XCTAssertNil(PausePolicy.reason(settings: .init(), state: state, displayCovered: false))
        XCTAssertEqual(PausePolicy.reason(settings: .init(onBattery: true), state: state, displayCovered: false), .battery)
        state.locked = true
        XCTAssertEqual(PausePolicy.reason(settings: .init(coverRule: .never), state: state, displayCovered: false), .locked)
    }

    func testCoverage() {
        let area = CGRect(x: 0, y: 30, width: 1000, height: 800)
        XCTAssertTrue(PausePolicy.isCovered(area: area, by: [CGRect(x: 0, y: 30, width: 1000, height: 780)]))
        XCTAssertFalse(PausePolicy.isCovered(area: area, by: [CGRect(x: 0, y: 30, width: 500, height: 800)]))
        XCTAssertFalse(PausePolicy.isCovered(area: area, by: [CGRect(x: 2000, y: 0, width: 1000, height: 900)]))
    }
}

final class LibraryTests: XCTestCase {
    func testRoundTripAndDamagedFile() throws {
        let file = LibraryFile(root: try temporaryFolder())
        try file.prepare()
        let wallpaper = Wallpaper(title: "A", source: .youtube(url: "x"), fileName: "a.mp4", width: 3840, height: 2160, duration: 3, frameRate: 30, byteCount: 5, addedAt: Date(timeIntervalSince1970: 100))
        let contents = LibraryFile.Contents(wallpapers: [wallpaper], assignments: .init(everywhere: wallpaper.id, perDisplay: ["d": wallpaper.id]))
        try file.save(contents)
        XCTAssertEqual(file.load(), contents)

        try Data("{oops".utf8).write(to: file.index)
        XCTAssertEqual(file.load(), .init())
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: file.root.path).contains { $0.hasPrefix("library.damaged") })
    }

    func testAssignments() {
        let a = UUID(), b = UUID()
        var assignments = Assignments(everywhere: a, perDisplay: ["2": b])
        XCTAssertEqual(assignments.wallpaper(for: "1"), a)
        XCTAssertEqual(assignments.wallpaper(for: "2"), b)
        assignments.remove(b)
        XCTAssertEqual(assignments.wallpaper(for: "2"), a)
        assignments.setEverywhere(nil)
        XCTAssertNil(assignments.wallpaper(for: "1"))
    }

    func testChecksumListing() {
        let digest = String(repeating: "a", count: 64)
        XCTAssertEqual(Checksum.expected(for: "yt-dlp_macos", in: "\(String(repeating: "b", count: 64))  yt-dlp\n\(digest)  yt-dlp_macos"), digest)
        XCTAssertNil(Checksum.expected(for: "missing", in: "\(digest)  yt-dlp"))
    }
}

final class LockScreenTests: XCTestCase {
    private var system: URL!
    private var lock: LockScreen!
    private var video: URL!

    override func setUpWithError() throws {
        let root = try temporaryFolder()
        system = root.appendingPathComponent("system")
        for path in ["aerials/manifest", "aerials/videos", "Store"] {
            try FileManager.default.createDirectory(at: system.appendingPathComponent(path), withIntermediateDirectories: true)
        }
        lock = LockScreen(system: system, backups: root.appendingPathComponent("backup"))
        let catalog: [String: Any] = ["version": 1, "assets": [["id": "APPLE", "categories": ["X"]]], "categories": [["id": "X"]]]
        try JSONSerialization.data(withJSONObject: catalog).write(to: lock.manifest)
        try writeStore(provider: "com.apple.wallpaper.choice.image", configuration: Data("original".utf8))
        video = root.appendingPathComponent("v.mov")
        try Data("video".utf8).write(to: video)
    }

    private func writeStore(provider: String, configuration: Data) throws {
        func slot(_ provider: String) -> [String: Any] {
            ["Content": ["Choices": [["Provider": provider, "Files": [Any](), "Configuration": configuration]], "Shuffle": "$null"], "LastSet": Date()]
        }
        let store: [String: Any] = [
            "AllSpacesAndDisplays": "$null",
            "SystemDefault": ["Type": "linked", "Linked": slot(provider)],
            "Spaces": ["S": ["Default": ["Type": "individual", "Desktop": slot(provider), "Idle": slot("saver")]]],
        ]
        try PropertyListSerialization.data(fromPropertyList: store, format: .binary, options: 0).write(to: lock.store)
    }

    private func catalog() throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: lock.manifest)) as? [String: Any])
    }

    func testInstallSelectReplaceRestore() throws {
        let original = try Data(contentsOf: lock.store)
        let first = UUID(), second = UUID()
        try lock.install(id: first, title: "One", video: video, thumbnail: video)
        try lock.select(first)
        XCTAssertTrue(lock.isListed(first))
        XCTAssertTrue(lock.isSelected(first))

        try lock.install(id: second, title: "Two", video: video, thumbnail: video)
        try lock.select(second)
        XCTAssertFalse(lock.isListed(first))
        XCTAssertTrue(lock.isSelected(second))
        XCTAssertFalse(lock.isSelected(first))
        XCTAssertEqual((try catalog()["assets"] as? [Any])?.count, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: lock.videos.appendingPathComponent("\(first).mov").path))

        let store = try PropertyListSerialization.propertyList(from: Data(contentsOf: lock.store), format: nil) as! [String: Any]
        let idle = ((store["Spaces"] as! [String: Any])["S"] as! [String: Any])["Default"] as! [String: Any]
        let choice = (((idle["Idle"] as! [String: Any])["Content"] as! [String: Any])["Choices"] as! [[String: Any]])[0]
        XCTAssertEqual(choice["Provider"] as? String, "saver", "a separate screen saver must not change")

        try lock.restore()
        XCTAssertEqual(try Data(contentsOf: lock.store), original)
        XCTAssertEqual((try catalog()["assets"] as? [Any])?.count, 1)
        XCTAssertEqual((try catalog()["categories"] as? [Any])?.count, 1)
        XCTAssertFalse(lock.canRestore)
    }

    func testRestoreKeepsNewerUserChoice() throws {
        let id = UUID()
        try lock.install(id: id, title: "One", video: video, thumbnail: video)
        try lock.select(id)
        try writeStore(provider: "user", configuration: Data("newer".utf8))
        let newer = try Data(contentsOf: lock.store)
        try lock.restore()
        XCTAssertEqual(try Data(contentsOf: lock.store), newer)
    }

    func testDamagedCatalogIsNotTouched() throws {
        try Data("nope".utf8).write(to: lock.manifest)
        XCTAssertThrowsError(try lock.install(id: UUID(), title: "x", video: video, thumbnail: video))
        XCTAssertEqual(try Data(contentsOf: lock.manifest), Data("nope".utf8))
    }
}

final class YouTubePartTests: XCTestCase {
    func testPartSizeNeedsASeekableStream() throws {
        let dash = #"{"title":"T","duration":100,"filesize":1000,"container":"mp4_dash","protocol":"https","url":"https://example.com/v","http_headers":{"User-Agent":"UA"}}"#
        let info = try XCTUnwrap(YouTubeInfo(json: Data(dash.utf8)))
        XCTAssertEqual(info.approximateBytes(of: 10), 100)
        XCTAssertEqual(info.approximateBytes(of: 500), 1000)
        XCTAssertEqual(info.userAgent, "UA")
        let plain = try XCTUnwrap(YouTubeInfo(json: Data(#"{"title":"T","duration":100,"filesize":1000,"protocol":"https","url":"https://example.com/v"}"#.utf8)))
        XCTAssertNil(plain.approximateBytes(of: 10))
    }
}

func temporaryFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("lively-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}
