import Darwin
import Foundation

public struct CleaningEngine: Sendable {
    // Allows deterministic disconnect and mount-boundary tests without real devices.
    let validate: @Sendable () throws -> Void
    let additionalBoundary: @Sendable ([String]) -> Bool

    public init(validate: @escaping @Sendable () throws -> Void = {},
                additionalBoundary: @escaping @Sendable ([String]) -> Bool = { _ in false }) {
        self.validate = validate
        self.additionalBoundary = additionalBoundary
    }

    public func scan(_ volume: Volume, categories: Set<Metadata>) throws -> ScanReport {
        try withAccess(volume) { access in
            var report = ScanReport()
            if !categories.isEmpty {
                try walk(access, fd: access.root, path: [], ancestors: [], inherited: nil, categories: categories, report: &report)
            }
            try validate()
            try access.confirmRoot()
            return report
        }
    }

    public func clean(_ volume: Volume, categories: Set<Metadata>, allowTrash: Bool = false,
                      cleaning: @Sendable () -> Void = {}, verification: @Sendable () -> Void = {}) throws -> CleanReport {
        guard volume.writable else { throw StorageFailure.readOnly }
        var enabled = categories
        if !allowTrash { enabled.remove(.trash) }
        return try withAccess(volume) { access in
            try access.confirmRoot(writing: true)
            var report = CleanReport()
            let initial = try scan(volume, categories: enabled)
            cleaning()
            report.issues.append(contentsOf: initial.issues)
            try remove(initial, access: access, report: &report)
            verification()
            // One retry and one observation bound the work if Finder or Spotlight recreates files.
            let retry = try scan(volume, categories: enabled)
            report.issues.append(contentsOf: retry.issues)
            if !retry.entries.isEmpty {
                try remove(retry, access: access, report: &report)
                let final = try scan(volume, categories: enabled)
                report.issues.append(contentsOf: final.issues)
                report.issues.append(contentsOf: final.entries.map {
                    FileIssue(path: $0.path, reason: "Metadata remained or was recreated during verification.")
                })
            }
            var seen = Set<String>()
            report.issues = report.issues.filter { seen.insert($0.id).inserted }
            return report
        }
    }

    private func withAccess<T>(_ volume: Volume, _ body: (VolumeAccess) throws -> T) throws -> T {
        try Task.checkCancellation()
        try validate()
        return try withRootDescriptor(at: volume.mount) { root in
            guard try VolumeStamp(descriptor: root) == volume.stamp else { throw StorageFailure.changed }
            return try body(VolumeAccess(root: root, url: volume.mount, stamp: volume.stamp))
        }
    }

    private func walk(_ access: VolumeAccess, fd: Int32, path: [String], ancestors: [FileIdentity], inherited: Metadata?,
                      categories: Set<Metadata>, report: inout ScanReport) throws {
        do {
            try access.eachEntry(in: fd) { name in
                let parts = path + [name]
                let relative = parts.joined(separator: "/")
                do {
                    guard !additionalBoundary(parts) else { throw StorageFailure.changed }
                    let attrs = try access.attributes(fd, name)
                    let type = attrs.st_mode & S_IFMT
                    if type == S_IFLNK {
                        if inherited != nil {
                            report.issues.append(FileIssue(path: relative, reason: "Skipped symbolic link."))
                        }
                        return
                    }
                    let isDirectory = type == S_IFDIR
                    guard isDirectory || type == S_IFREG else {
                        if inherited != nil {
                            report.issues.append(FileIssue(path: relative, reason: "Skipped special file."))
                        }
                        return
                    }
                    let identity = FileIdentity(attrs)
                    let category = try inherited ?? match(name, parent: path, isDirectory: isDirectory,
                                                          categories: categories, fd: fd, access: access, identity: identity)
                    if isDirectory {
                        // Known root metadata stays opaque when its category is disabled.
                        let disabledRoot = path.isEmpty && Metadata.allCases.contains {
                            $0.isDirectory && $0.filename == name && !categories.contains($0)
                        }
                        if disabledRoot { return }
                        guard category != nil || categories.contains(.finder) || categories.contains(.appleDouble) else { return }
                        let child = try access.directory(fd, name, identity)
                        defer { close(child) }
                        try walk(access, fd: child, path: parts, ancestors: ancestors + [identity], inherited: category,
                                 categories: categories, report: &report)
                    }
                    if let category {
                        report.entries.append(ScanEntry(path: relative, category: category,
                                                        bytes: isDirectory ? 0 : attrs.st_size,
                                                        isDirectory: isDirectory, components: parts, ancestors: ancestors, identity: identity))
                    }
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    report.issues.append(FileIssue(path: relative, reason: error.localizedDescription))
                }
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            report.issues.append(FileIssue(path: path.isEmpty ? "." : path.joined(separator: "/"),
                                           reason: error.localizedDescription))
        }
    }

    private func match(_ name: String, parent: [String], isDirectory: Bool, categories: Set<Metadata>,
                       fd: Int32, access: VolumeAccess, identity: FileIdentity) throws -> Metadata? {
        if !isDirectory && categories.contains(.finder) && name == Metadata.finder.filename { return .finder }
        if !isDirectory && categories.contains(.appleDouble) && name.hasPrefix("._") && name.count > 2 {
            return try access.isAppleDouble(fd, name, identity) ? .appleDouble : nil
        }
        guard parent.isEmpty else { return nil }
        return categories.first { $0 != .appleDouble && $0.filename == name && $0.isDirectory == isDirectory }
    }

    private func remove(_ scan: ScanReport, access: VolumeAccess, report: inout CleanReport) throws {
        for (index, entry) in scan.entries.enumerated() {
            try Task.checkCancellation()
            if index.isMultiple(of: 64) { try validate() }
            try access.confirmRoot(writing: true)
            do {
                try access.withDirectory(entry.components.dropLast(), ancestors: entry.ancestors) { parent in
                    guard let name = entry.components.last,
                          try FileIdentity(access.attributes(parent, name)) == entry.identity else {
                        throw StorageFailure.changed
                    }
                    if entry.category == .appleDouble {
                        guard try access.isAppleDouble(parent, name, entry.identity) else {
                            throw StorageFailure.changed
                        }
                    }
                    let flags: Int32 = entry.isDirectory ? AT_REMOVEDIR : 0
                    guard unlinkat(parent, name, flags) == 0 else { throw FileFailure.current }
                }
                if entry.isDirectory { report.removedDirectories += 1 } else { report.removedFiles += 1 }
            } catch is CancellationError {
                throw CancellationError()
            } catch let failure as FileFailure where failure.code == ENOENT {
                continue
            } catch {
                report.issues.append(FileIssue(path: entry.path, reason: error.localizedDescription))
            }
        }
        try validate()
    }
}
