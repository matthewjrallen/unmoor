import Foundation
import UnmoorCore

final class CleaningTests {
    private let root: URL
    private let fm = FileManager.default
    private let appleDouble = Data([0, 5, 22, 7, 0, 2, 0, 0] + Array(repeating: 0, count: 18))

    init() throws {
        root = URL(fileURLWithPath: "/private/tmp", isDirectory: true).appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
    }

    deinit { try? fm.removeItem(at: root) }

    @discardableResult
    private func write(_ name: String, _ bytes: Data = Data("untouched".utf8)) throws -> URL {
        let url = root.appendingPathComponent(name)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: url)
        return url
    }

    private func volume(writable: Bool = true, mount: URL? = nil, stamp: VolumeStamp? = nil) throws -> Volume {
        let url = mount ?? root
        return Volume(id: "test", persistentID: "uuid", physicalID: "physical", name: "Test", mount: url,
                      stamp: try stamp ?? VolumeStamp.read(at: url), format: "exFAT", connection: "USB",
                      symbol: "externaldrive", capacity: 10000, available: 4000, writable: writable)
    }

    func testRetroFilesWithUnicodeSpacesAndArbitraryExtensions() throws {
        let originals = try [
            write("roms/snes/Super Mario World.sfc"),
            write("roms/gb/Voyage あ é.gb"),
            write("roms/other/Future ROM.arbitrary"),
            write("roms/other/Archive.zip", Data([80, 75, 3, 4, 42])),
            write("roms/other/Archive.7z"),
            write("roms/other/._legitimate.bin"),
            write("roms/other/._wrongVersion", Data([0, 5, 22, 7, 0, 9, 0, 0])),
            write("roms/other/._short", Data([0, 5, 22, 7])),
            write("roms/.nomedia"), write("Android/data/app/.nomedia"),
            write("saves/Mario.srm"), write("states/Mario.state"),
            write("ES-DE/.settings.xml"), write("ES-DE/gamelist.xml"),
            write("ES-DE/downloaded_media/screenshot.png"),
            write("ES-DE/downloaded_media/video.mp4"),
            write("ES-DE/themes/handheld/theme.xml"),
            write("bios/.cfg"), write(".configuration/roms.ini"),
            write("roms/snes/.Spotlight-V100/index"),
            write("roms/snes/.Trashes/real-file"),
            write("roms/snes/.VolumeIcon.icns")
        ]
        var candidates = try ["roms/snes/._Super Mario World.sfc", "roms/gb/._Voyage あ é.gb",
                              "roms/other/._Future ROM.arbitrary", "roms/other/._Archive.zip",
                              "roms/other/._Archive.7z"].map { try write($0, appleDouble) }
        var olderHeader = appleDouble
        olderHeader[5] = 1
        let olderCandidate = try write("roms/other/._Legacy ROM.bin", olderHeader)
        candidates.append(olderCandidate)
        let finder = try write("roms/snes/.DS_Store")
        let originalsBefore = try originals.map { try (Data(contentsOf: $0), $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) }
        let engine = CleaningEngine()
        let target = try volume()
        let scan = try engine.scan(target, categories: CleaningProfile.retroCategories)
        try check(scan.count(in: .appleDouble) == candidates.count)
        try check(scan.count(in: .finder) == 1)
        try check(scan.fileCount == candidates.count + 1)
        try check(scan.logicalBytes == Int64(candidates.count * appleDouble.count + Data("untouched".utf8).count))
        try check(fm.fileExists(atPath: finder.path), "Scan must not write.")
        let report = try engine.clean(target, categories: CleaningProfile.retroCategories)
        try check(report.isComplete)
        try check(report.removedFiles == candidates.count + 1)
        for candidate in candidates + [finder] { try check(!fm.fileExists(atPath: candidate.path)) }
        for (url, before) in zip(originals, originalsBefore) {
            try check(try Data(contentsOf: url) == before.0)
            try check(try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate == before.1)
        }
    }

    func testProfilesAndRootLocations() throws {
        let finder = try write(".DS_Store")
        let sidecar = try write("._game.chd", appleDouble)
        let spotlight = try write(".Spotlight-V100/db/index")
        let events = try write(".fseventsd/log")
        let temporary = try write(".TemporaryItems/work")
        let revisions = try write(".DocumentRevisions-V100/history")
        let sharing = try write(".apdisk")
        let trash = try write(".Trashes/501/save")
        let icon = try write(".VolumeIcon.icns")
        let fake = try write("game/.fseventsd/user-data")
        let engine = CleaningEngine()
        let target = try volume()
        let standard = CleaningProfile.standard.categories(custom: Set(Metadata.allCases))
        try check(try engine.clean(target, categories: standard).isComplete)
        try check(!fm.fileExists(atPath: finder.path))
        for file in [sidecar, spotlight, events, temporary, revisions, sharing, trash, icon, fake] {
            try check(fm.fileExists(atPath: file.path))
        }
        let report = try engine.clean(target, categories: CleaningProfile.retroCategories)
        try check(report.removedFiles == 4)
        try check(report.removedDirectories == 4)
        for file in [sidecar, spotlight, events, temporary] { try check(!fm.fileExists(atPath: file.path)) }
        for file in [revisions, sharing, trash, icon, fake] { try check(fm.fileExists(atPath: file.path)) }
        _ = try engine.clean(target, categories: [.appleShare, .revisions, .trash, .volumeIcon])
        try check(fm.fileExists(atPath: trash.path))
        for file in [sharing, revisions, icon] { try check(!fm.fileExists(atPath: file.path)) }
        try check(try engine.clean(target, categories: [.trash], allowTrash: true).removedFiles == 1)
        try check(!fm.fileExists(atPath: trash.path))
        try check(fm.fileExists(atPath: fake.path))
    }

    func testSymlinksSpecialFilesAndSubstitution() throws {
        let real = try write("real/.DS_Store")
        let link = root.appendingPathComponent("link")
        try fm.createSymbolicLink(at: link, withDestinationURL: real.deletingLastPathComponent())
        let fake = root.appendingPathComponent("._archive.zip")
        try fm.createSymbolicLink(at: fake, withDestinationURL: real)
        let namedDirectory = root.appendingPathComponent(".DS_Store")
        try fm.createDirectory(at: namedDirectory, withIntermediateDirectories: false)
        let nested = try write(".fseventsd/inside")
        try fm.createSymbolicLink(at: nested.deletingLastPathComponent().appendingPathComponent("escape"),
                                  withDestinationURL: real)
        let target = try volume()
        let result = try CleaningEngine().clean(target, categories: CleaningProfile.retroCategories)
        try check(!result.isComplete)
        try check(result.removedFiles == 2)
        try check(fm.fileExists(atPath: namedDirectory.path))
        try check(try fm.destinationOfSymbolicLink(atPath: fake.path) == real.path)
        try expectFailure { _ = try CleaningEngine().scan(volume(mount: link, stamp: target.stamp), categories: [.finder]) }
        let traversal = URL(fileURLWithPath: root.path + "/real/..", isDirectory: true)
        try expectFailure { _ = try CleaningEngine().scan(volume(mount: traversal, stamp: target.stamp), categories: [.finder]) }
    }

    func testMountBoundaryAndPermissionFailures() throws {
        let mounted = try write("mounted/.DS_Store")
        let locked = try write("locked/.DS_Store")
        let restricted = locked.deletingLastPathComponent()
        try check(chmod(restricted.path, 0) == 0)
        defer { chmod(restricted.path, 0o700) }
        let engine = CleaningEngine(additionalBoundary: { $0 == ["mounted"] })
        let report = try engine.clean(volume(), categories: [.finder])
        try check(!report.isComplete)
        try check(report.issues.contains { $0.path == "mounted" })
        if getuid() != 0 { try check(report.issues.contains { $0.path == "locked" }) }
        try check(fm.fileExists(atPath: mounted.path))
    }

    func testReadOnlyVolumesStillScan() throws {
        let file = try write(".DS_Store")
        let target = try volume(writable: false)
        try check(try CleaningEngine().scan(target, categories: [.finder]).fileCount == 1)
        try expectFailure { _ = try CleaningEngine().clean(target, categories: [.finder]) }
        try check(fm.fileExists(atPath: file.path))
    }

    func testDisconnectedDuringScanAndCleaning() throws {
        let marked = try write(".DS_Store")
        let target = try volume()
        let scanCounter = ValidationCounter(failAt: 2)
        try expectFailure { _ = try CleaningEngine(validate: { try scanCounter.check() }).scan(target, categories: [.finder]) }
        let cleanCounter = ValidationCounter(failAt: 4)
        try expectFailure { _ = try CleaningEngine(validate: { try cleanCounter.check() }).clean(target, categories: [.finder]) }
        try check(fm.fileExists(atPath: marked.path))
    }

    func testDetectsMountReplacementEvenWithSamePath() throws {
        let original = try volume()
        let parked = root.appendingPathExtension("old")
        try fm.moveItem(at: root, to: parked)
        defer { try? fm.removeItem(at: parked) }
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        let newMetadata = try write(".DS_Store")
        try expectFailure { _ = try CleaningEngine().clean(original, categories: [.finder]) }
        try check(fm.fileExists(atPath: newMetadata.path))
    }

    func testSubstitutedParentKeepsOutsideMetadataUntouched() throws {
        let file = try write("candidate/.DS_Store")
        let directory = file.deletingLastPathComponent()
        let parked = root.appendingPathComponent("parked")
        let outside = URL(fileURLWithPath: "/private/tmp", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: outside, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: outside) }
        let outsideFile = outside.appendingPathComponent(".DS_Store")
        try Data("outside".utf8).write(to: outsideFile)
        let engine = CleaningEngine()
        let result = try engine.clean(volume(), categories: [.finder], cleaning: {
            try? FileManager.default.moveItem(at: directory, to: parked)
            try? FileManager.default.createSymbolicLink(at: directory, withDestinationURL: outside)
        })
        try check(!result.isComplete)
        try check(try Data(contentsOf: outsideFile) == Data("outside".utf8))
        try check(fm.fileExists(atPath: parked.path))
    }

    func testVerificationRemovesRecreatedMetadata() throws {
        let file = try write(".DS_Store")
        let result = try CleaningEngine().clean(volume(), categories: [.finder], verification: {
            try? Data("new".utf8).write(to: file)
        })
        try check(result.isComplete)
        try check(result.removedFiles == 2)
        try check(!fm.fileExists(atPath: file.path))
    }

    func testEmptyAndLargeLibraries() throws {
        let target = try volume()
        try check(try CleaningEngine().scan(target, categories: CleaningProfile.retroCategories).fileCount == 0)
        for i in 0..<2500 { try write("roms/\(i / 100)/Game \(i).chd") }
        for i in 0..<25 { try write("roms/\(i)/.DS_Store") }
        let result = try CleaningEngine().clean(target, categories: CleaningProfile.retroCategories)
        try check(result.isComplete)
        try check(result.removedFiles == 25)
        try check(fm.fileExists(atPath: root.appendingPathComponent("roms/24/Game 2499.chd").path))
    }

    func testScanCancellation() async throws {
        let target = try volume()
        try write(".DS_Store")
        let task = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return try CleaningEngine().scan(target, categories: [.finder])
        }
        do { _ = try await task.value; throw TestFailure("Scan should cancel.") }
        catch is CancellationError {}
    }
}

private final class ValidationCounter: @unchecked Sendable {
    let failAt: Int
    private var count = 0
    private let lock = NSLock()
    init(failAt: Int) { self.failAt = failAt }
    func check() throws {
        lock.lock()
        defer { lock.unlock() }
        count += 1
        if count >= failAt { throw StorageFailure.disconnected }
    }
}
