import Darwin
import Foundation

struct FileFailure: LocalizedError {
    let code: Int32
    static var current: Self { Self(code: errno) }
    var errorDescription: String? { String(cString: strerror(code)) }
}

func withRootDescriptor<T>(at url: URL, _ body: (Int32) throws -> T) throws -> T {
    guard url.isFileURL, url.path.hasPrefix("/") else { throw StorageFailure.changed }
    var fd = open("/", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
    guard fd >= 0 else { throw FileFailure.current }
    defer { close(fd) }
    for part in url.pathComponents.dropFirst() {
        guard part != "..", part != ".", !part.contains("/") else { throw StorageFailure.changed }
        let next = openat(fd, part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard next >= 0 else { throw FileFailure.current }
        close(fd)
        fd = next
    }
    return try body(fd)
}

struct VolumeAccess {
    let root: Int32
    let url: URL
    let stamp: VolumeStamp

    func confirmRoot(writing: Bool = false) throws {
        let current = try VolumeStamp.read(at: url)
        guard current == stamp else { throw StorageFailure.changed }
        if writing && current.readOnly { throw StorageFailure.readOnly }
    }

    func confirmBoundary(_ fd: Int32) throws {
        let node = try VolumeStamp(descriptor: fd)
        guard node.filesystem == stamp.filesystem, node.root.device == stamp.root.device else {
            throw StorageFailure.changed
        }
    }

    func withDirectory<T>(_ components: ArraySlice<String>, ancestors: [FileIdentity], _ body: (Int32) throws -> T) throws -> T {
        var parent = root
        defer { if parent != root { close(parent) } }
        for (part, identity) in zip(components, ancestors) {
            try Task.checkCancellation()
            let next = openat(parent, part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard next >= 0 else { throw FileFailure.current }
            if parent != root { close(parent) }
            parent = next
            try confirmBoundary(parent)
            guard try VolumeStamp(descriptor: parent).root == identity else { throw StorageFailure.changed }
        }
        return try body(parent)
    }

    func attributes(_ fd: Int32, _ name: String) throws -> stat {
        var result = stat()
        guard fstatat(fd, name, &result, AT_SYMLINK_NOFOLLOW) == 0 else { throw FileFailure.current }
        guard result.st_dev == stamp.root.device else { throw StorageFailure.changed }
        return result
    }

    func directory(_ fd: Int32, _ name: String, _ identity: FileIdentity) throws -> Int32 {
        let child = openat(fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard child >= 0 else { throw FileFailure.current }
        do {
            try confirmBoundary(child)
            guard try VolumeStamp(descriptor: child).root == identity else { throw StorageFailure.changed }
            return child
        } catch {
            close(child)
            throw error
        }
    }

    func isAppleDouble(_ fd: Int32, _ name: String, _ identity: FileIdentity) throws -> Bool {
        let file = openat(fd, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { throw FileFailure.current }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        defer { try? handle.close() }
        var node = stat()
        guard fstat(file, &node) == 0 else { throw FileFailure.current }
        guard FileIdentity(node) == identity, node.st_mode & S_IFMT == S_IFREG else { throw StorageFailure.changed }
        try confirmBoundary(file)
        guard node.st_size >= 26 else { return false }
        let header = try handle.read(upToCount: 8) ?? Data()
        return header.count == 8 && header.prefix(4).elementsEqual([0, 5, 22, 7])
            && header[4] == 0 && (header[5] == 1 || header[5] == 2) && header.suffix(2).elementsEqual([0, 0])
    }

    // A separate directory description keeps read offsets local to each pass.
    func eachEntry(in fd: Int32, _ body: (String) throws -> Void) throws {
        let streamFD = openat(fd, ".", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard streamFD >= 0 else { throw FileFailure.current }
        guard let stream = fdopendir(streamFD) else {
            let error = FileFailure.current
            close(streamFD)
            throw error
        }
        defer { closedir(stream) }
        while true {
            try Task.checkCancellation()
            errno = 0
            guard let entry = readdir(stream) else {
                if errno != 0 { throw FileFailure.current }
                return
            }
            let length = Int(entry.pointee.d_namlen)
            let name = withUnsafeBytes(of: &entry.pointee.d_name) {
                String(bytes: $0.prefix(length), encoding: .utf8)
            }
            guard let name else { throw FileFailure(code: EILSEQ) }
            if name != "." && name != ".." { try body(name) }
        }
    }
}
