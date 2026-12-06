import Foundation

public enum Metadata: String, CaseIterable, Codable, Sendable, Identifiable {
    case finder, appleDouble, spotlight, events, temporary, appleShare, revisions, trash, volumeIcon
    public var id: Self { self }
    public var filename: String {
        switch self {
        case .finder: ".DS_Store"
        case .appleDouble: "._"
        case .spotlight: ".Spotlight-V100"
        case .events: ".fseventsd"
        case .temporary: ".TemporaryItems"
        case .appleShare: ".apdisk"
        case .revisions: ".DocumentRevisions-V100"
        case .trash: ".Trashes"
        case .volumeIcon: ".VolumeIcon.icns"
        }
    }
    public var title: String {
        switch self {
        case .finder: "Finder preferences"
        case .appleDouble: "AppleDouble sidecars"
        case .spotlight: "Spotlight index"
        case .events: "File system events"
        case .temporary: "Temporary items"
        case .appleShare: "Apple file-sharing metadata"
        case .revisions: "Document versions"
        case .trash: "Volume Trash"
        case .volumeIcon: "Custom volume icon"
        }
    }
    public var detail: String {
        switch self {
        case .finder: "Folder view preferences. Finder can recreate them."
        case .appleDouble: "Validated ._ files. Removing them discards any Mac-specific extended attributes or resource forks stored in them."
        case .spotlight: "Search index at the volume root. Spotlight can rebuild it."
        case .events: "File system event history at the volume root. macOS can recreate it."
        case .temporary: "Temporary macOS work files at the volume root. Close apps using the drive first."
        case .appleShare: "Apple file-sharing metadata at the volume root."
        case .revisions: "Saved document version history at the volume root. Removing it discards previous versions."
        case .trash: "Recoverable items in the volume’s Trash. Cleaning permanently deletes them after confirmation."
        case .volumeIcon: "The icon Finder displays for this volume. Cleaning restores the system icon."
        }
    }
    var isDirectory: Bool {
        [.spotlight, .events, .temporary, .revisions, .trash].contains(self)
    }
}

public enum CleaningProfile: String, CaseIterable, Codable, Sendable, Identifiable {
    case retro, standard, custom
    public var id: Self { self }
    public var title: String {
        switch self {
        case .retro: "Retro Gaming"
        case .standard: "Standard"
        case .custom: "Custom"
        }
    }
    public static let retroCategories: Set<Metadata> = [.finder, .appleDouble, .spotlight, .events, .temporary]
    public func categories(custom: Set<Metadata>) -> Set<Metadata> {
        switch self {
        case .retro: Self.retroCategories
        case .standard: [.finder]
        case .custom: custom
        }
    }
}

public struct FileIdentity: Equatable, Sendable {
    public let device: Int32
    public let inode: UInt64
    public static func read(at url: URL) throws -> Self { try VolumeStamp.read(at: url).root }
    init(_ data: stat) { device = data.st_dev; inode = data.st_ino }
}

public struct VolumeStamp: Equatable, Sendable {
    public let root: FileIdentity
    public let mountedFrom: String
    let filesystem: Data
    let readOnly: Bool

    init(descriptor: Int32) throws {
        var node = stat()
        var mount = statfs()
        guard fstat(descriptor, &node) == 0, fstatfs(descriptor, &mount) == 0 else { throw FileFailure.current }
        root = FileIdentity(node)
        filesystem = withUnsafeBytes(of: mount.f_fsid) { Data($0) }
        readOnly = mount.f_flags & UInt32(MNT_RDONLY) != 0
        mountedFrom = withUnsafeBytes(of: mount.f_mntfromname) {
            String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    public static func read(at url: URL) throws -> Self {
        try withRootDescriptor(at: url) { try Self(descriptor: $0) }
    }
}

public struct Volume: Equatable, Identifiable, Sendable {
    public let id: String
    public let persistentID: String?
    public let physicalID: String
    public let name: String
    public let mount: URL
    public let stamp: VolumeStamp
    public let format: String
    public let connection: String
    public let symbol: String
    public let capacity: Int64
    public let available: Int64
    public let writable: Bool

    public init(id: String, persistentID: String?, physicalID: String, name: String, mount: URL,
                stamp: VolumeStamp, format: String, connection: String, symbol: String,
                capacity: Int64, available: Int64, writable: Bool) {
        self.id = id; self.persistentID = persistentID; self.physicalID = physicalID
        self.name = name; self.mount = mount; self.stamp = stamp; self.format = format
        self.connection = connection; self.symbol = symbol; self.capacity = capacity
        self.available = available; self.writable = writable
    }

    public func matches(_ other: Self) -> Bool {
        id == other.id && persistentID == other.persistentID && physicalID == other.physicalID
            && mount == other.mount && stamp == other.stamp
    }
}

public struct FileIssue: Equatable, Sendable, Identifiable {
    public let path: String
    public let reason: String
    public var id: String { path + "\u{0}" + reason }
    public init(path: String, reason: String) { self.path = path; self.reason = reason }
}

public struct ScanEntry: Identifiable, Sendable {
    public var id: String { path }
    public let path: String
    public let category: Metadata
    public let bytes: Int64
    public let isDirectory: Bool
    let components: [String]
    let ancestors: [FileIdentity]
    let identity: FileIdentity
}

public struct ScanReport: Sendable {
    public internal(set) var entries: [ScanEntry] = []
    public internal(set) var issues: [FileIssue] = []
    public var logicalBytes: Int64 { entries.reduce(0) { $0 + $1.bytes } }
    public var fileCount: Int { entries.lazy.filter { !$0.isDirectory }.count }
    public func count(in category: Metadata) -> Int {
        entries.lazy.filter { $0.category == category && !$0.isDirectory }.count
    }
    public init() {}
}

public struct CleanReport: Sendable {
    public internal(set) var removedFiles = 0
    public internal(set) var removedDirectories = 0
    public internal(set) var issues: [FileIssue] = []
    public var isComplete: Bool { issues.isEmpty }
    public init() {}
}

public enum StorageFailure: LocalizedError, Sendable {
    case disconnected, readOnly, changed, busy, unverifiedPartitions, eject(String)
    public var errorDescription: String? {
        switch self {
        case .disconnected: "The volume disconnected or is no longer mounted."
        case .readOnly: "The volume is read-only."
        case .changed: "The volume or file changed during the operation."
        case .busy: "This device already has an operation in progress."
        case .unverifiedPartitions: "Unmoor could not verify all partitions on this device."
        case .eject(let reason): reason
        }
    }
}

extension CleanReport {
    public static func summary(removed: Int, issues: [FileIssue]) -> Self {
        var report = Self()
        report.removedFiles = removed
        report.issues = issues
        return report
    }
}
