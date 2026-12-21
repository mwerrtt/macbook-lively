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

final class YouTubeOptionTests: XCTestCase {
    private func info(_ formats: [[String: Any]], allowAV1: Bool = true) throws -> YouTubeInfo {
        try XCTUnwrap(YouTubeInfo(json: JSONSerialization.data(withJSONObject: ["title": "T", "duration": 100, "formats": formats]), allowAV1: allowAV1))
    }
    private func format(_ id: String, _ width: Int, _ height: Int, _ codec: String, fps: Int = 30, _ extra: [String: Any] = [:]) -> [String: Any] {
        ["format_id": id, "ext": "mp4", "protocol": "https", "container": "mp4_dash", "url": "https://example.com/\(id)", "width": width, "height": height,
         "fps": fps, "vcodec": codec, "dynamic_range": "SDR", "filesize": 1000, "available_at": 1000, "http_headers": ["User-Agent": "UA"]].merging(extra) { $1 }
    }

    func testListsEachResolutionOnceWithTheBestVersion() throws {
        let formats = [
            format("160", 256, 144, "avc1.4D400C"),
            format("137", 1920, 1080, "avc1.640028"), format("399", 1920, 1080, "av01.0.08M.08"),
            format("614", 1920, 1080, "avc1.640028", fps: 60, ["protocol": "m3u8_native", "container": NSNull()]),
            format("401", 3840, 2160, "av01.0.12M.08", fps: 60), format("313", 3840, 2160, "vp9", ["ext": "webm"]),
            format("701", 3840, 2160, "av01.0.12M.10", fps: 60, ["dynamic_range": "HDR10"]),
            format("audio", 0, 0, "none"),
        ]
        let all = try info(formats)
        XCTAssertEqual(all.options.map(\.name), ["2160p60 4K", "1080p HD", "144p"])
        XCTAssertEqual(all.options.map(\.formatID), ["401", "399", "160"])
        XCTAssertEqual(all.options[0].userAgent, "UA")
        XCTAssertEqual(all.options[0].availableAt, Date(timeIntervalSince1970: 1000))
        XCTAssertEqual(try info(formats, allowAV1: false).options.map(\.formatID), ["137", "160"])
        XCTAssertEqual(all.option(closestTo: 1440)?.resolution, 1080)
        XCTAssertEqual(all.option(closestTo: 100)?.resolution, 144)
        XCTAssertNil(try info([]).option(closestTo: 1080))
    }

    func testNamesUprightAndWideVideosLikeYouTube() throws {
        XCTAssertEqual(try info([format("1", 1080, 1920, "avc1")]).options[0].name, "1080p HD")
        XCTAssertEqual(try info([format("1", 3840, 1608, "av01", ["format_note": "2160p"])]).options[0].name, "2160p 4K")
    }

    func testSizes() throws {
        let option = try info([format("1", 1920, 1080, "avc1")]).options[0]
        XCTAssertEqual(option.approximateBytes(of: 10, in: 100), 100)
        XCTAssertEqual(option.approximateBytes(of: 500, in: 100), 1000)
        XCTAssertNil(option.approximateBytes(of: 10, in: 0))
        XCTAssertNil(try info([format("18", 640, 360, "avc1", ["container": NSNull()])]).options[0].stream)
    }
}

final class WallpaperPartTests: XCTestCase {
    private func wallpaper(_ duration: Double, _ start: Double?) -> Wallpaper {
        Wallpaper(title: "T", source: .youtube(url: "u"), fileName: "f.mp4", width: 1, height: 1, duration: duration, frameRate: 30, byteCount: 1, clipStart: start)
    }
    func testKnowsWhichPartToFetchAgain() {
        XCTAssertEqual(wallpaper(11.27, nil).part(ofVideoLasting: 12), .whole)
        XCTAssertEqual(wallpaper(11.27, 0).part(ofVideoLasting: 12), .whole)
        XCTAssertEqual(wallpaper(15, 0).part(ofVideoLasting: 10800), .from(0))
        XCTAssertEqual(wallpaper(15, 90).part(ofVideoLasting: 10800), .from(90))
        XCTAssertEqual(wallpaper(15, nil).part(ofVideoLasting: 10800), .unknown)
    }
    func testOlderLibrariesStillLoad() throws {
        let old = #"{"id":"6C697665-6C79-4000-8000-000000000009","title":"T","source":{"file":{}},"fileName":"f","width":1,"height":1,"duration":1,"frameRate":30,"byteCount":1,"addedAt":0}"#
        XCTAssertNil(try JSONDecoder().decode(Wallpaper.self, from: Data(old.utf8)).clipStart)
    }
}

func temporaryFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("lively-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}
