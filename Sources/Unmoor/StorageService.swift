import DiskArbitration
import Foundation
import IOKit
import UnmoorCore

struct StorageSnapshot: Sendable {
    var volumes: [Volume] = []
    var members: [MountedMember] = []
    var unresolvedExternalAPFS = false
}

private func diskID(_ disk: DADisk) -> String? {
    guard let bsd = DADiskGetBSDName(disk) else { return nil }
    let media = DADiskCopyIOMedia(disk)
    guard media != IO_OBJECT_NULL else { return nil }
    defer { IOObjectRelease(media) }
    var registry: UInt64 = 0
    guard IORegistryEntryGetRegistryEntryID(media, &registry) == KERN_SUCCESS else { return nil }
    return "\(String(cString: bsd))@\(registry)"
}

private func description(_ disk: DADisk) -> [String: Any] {
    DADiskCopyDescription(disk) as? [String: Any] ?? [:]
}
private func key(_ value: CFString) -> String { value as String }

private struct APFSVolume {
    let stores: [String]
    let roles: [String]
}

private func apfsVolumes() -> [String: APFSVolume] {
    let process = Process()
    let output = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
    process.arguments = ["apfs", "list", "-plist"]
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    do { try process.run() } catch { return [:] }
    let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 8, execute: timeout)
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    timeout.cancel()
    guard process.terminationStatus == 0,
          let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
          let containers = plist["Containers"] as? [[String: Any]] else { return [:] }
    var result: [String: APFSVolume] = [:]
    for container in containers {
        let stores = (container["PhysicalStores"] as? [[String: Any]] ?? []).compactMap { $0["DeviceIdentifier"] as? String }
        for volume in container["Volumes"] as? [[String: Any]] ?? [] {
            guard let bsd = volume["DeviceIdentifier"] as? String else { continue }
            result[bsd] = APFSVolume(stores: stores, roles: volume["Roles"] as? [String] ?? ["Unknown"])
        }
    }
    return result
}

final class StorageService: @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.unmoor.storage", qos: .utility)
    private let session: DASession?
    private var refreshTask: DispatchWorkItem?
    private var onChange: (@Sendable (StorageSnapshot) -> Void)?

    init() { session = DASessionCreate(kCFAllocatorDefault) }

    func start(_ onChange: @escaping @Sendable (StorageSnapshot) -> Void) {
        queue.async { [self] in
            self.onChange = onChange
            guard let session else { onChange(StorageSnapshot()); return }
            let context = Unmanaged.passUnretained(self).toOpaque()
            DARegisterDiskAppearedCallback(session, nil, { _, context in
                if let context { Unmanaged<StorageService>.fromOpaque(context).takeUnretainedValue().requestRefresh() }
            }, context)
            DARegisterDiskDisappearedCallback(session, nil, { _, context in
                if let context { Unmanaged<StorageService>.fromOpaque(context).takeUnretainedValue().requestRefresh() }
            }, context)
            DARegisterDiskDescriptionChangedCallback(session, nil, [kDADiskDescriptionVolumePathKey] as CFArray, { _, _, context in
                if let context { Unmanaged<StorageService>.fromOpaque(context).takeUnretainedValue().requestRefresh() }
            }, context)
            DASessionSetDispatchQueue(session, queue)
            requestRefresh()
        }
    }

    deinit { if let session { DASessionSetDispatchQueue(session, nil) } }

    private func requestRefresh() {
        refreshTask?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            onChange?(makeSnapshot())
        }
        refreshTask = work
        queue.asyncAfter(deadline: .now() + .milliseconds(180), execute: work)
    }

    func snapshot() async -> StorageSnapshot {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: self.makeSnapshot()) }
        }
    }

    private func bsdDisk(_ name: String, in session: DASession) -> DADisk? {
        DADiskCreateFromBSDName(kCFAllocatorDefault, session, "/dev/" + name)
    }

    private func makeSnapshot() -> StorageSnapshot {
        guard let session else { return StorageSnapshot() }
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey,
                                      .volumeLocalizedFormatDescriptionKey, .volumeIsReadOnlyKey, .volumeIsLocalKey,
                                      .volumeIsRootFileSystemKey, .volumeUUIDStringKey]
        let mounts = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: []) ?? []
        let apfs = apfsVolumes()
        var result = StorageSnapshot()
        var startupDisks = Set<String>()
        for mount in mounts {
            guard let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, mount as CFURL),
                  let bsdPointer = DADiskGetBSDName(disk) else { continue }
            let bsd = String(cString: bsdPointer)
            let info = description(disk)
            let kind = (info[key(kDADiskDescriptionVolumeKindKey)] as? String ?? "").lowercased()
            let values = try? mount.resourceValues(forKeys: Set(keys))
            guard values?.volumeIsLocal != false,
                  info[key(kDADiskDescriptionVolumeNetworkKey)] as? Bool != true else { continue }
            let parentBSD = bsd.range(of: "s[0-9]+$", options: .regularExpression).map { String(bsd[..<$0.lowerBound]) }
            let mapping = apfs[bsd] ?? (kind == "apfs" ? parentBSD.flatMap { apfs[$0] } : nil)
            let physicals = mapping.map { map in
                map.stores.compactMap { bsdDisk($0, in: session) }.compactMap(DADiskCopyWholeDisk)
            } ?? [DADiskCopyWholeDisk(disk)].compactMap { $0 }
            if values?.volumeIsRootFileSystem == true || mount.path == "/" || mount.path.hasPrefix("/System/Volumes/") {
                startupDisks.formUnion(physicals.compactMap(diskID))
                continue
            }
            if kind == "apfs" && (mapping == nil || physicals.count != 1) {
                if physicals.contains(where: isExternal) || info[key(kDADiskDescriptionDeviceInternalKey)] as? Bool == false {
                    result.unresolvedExternalAPFS = true
                }
                for physical in physicals where isExternal(physical) {
                    if let id = diskID(physical) {
                        result.members.append(MountedMember(id: diskID(disk) ?? bsd, diskName: bsd,
                                                            name: mount.lastPathComponent, mount: mount,
                                                            stamp: nil, physicalID: id))
                    }
                }
                continue
            }
            guard let physical = physicals.first, isExternal(physical),
                  let physicalID = diskID(physical), let id = diskID(disk) else { continue }
            let name = values?.volumeName ?? info[key(kDADiskDescriptionVolumeNameKey)] as? String ?? mount.lastPathComponent
            let stamp = try? VolumeStamp.read(at: mount)
            result.members.append(MountedMember(id: id, diskName: bsd, name: name, mount: mount,
                                                stamp: stamp, physicalID: physicalID))
            guard let stamp, stamp.mountedFrom == "/dev/" + bsd,
                  let daPath = info[key(kDADiskDescriptionVolumePathKey)] as? URL, daPath.path == mount.path,
                  ["msdos", "exfat", "apfs", "hfs", "ntfs", "ufsd_ntfs", "tuxera_ntfs"].contains(kind),
                  mapping?.roles.allSatisfy({ $0.lowercased() == "data" }) != false,
                  !isTimeMachine(mount) else { continue }
            let hardware = description(physical)
            let connection = hardware[key(kDADiskDescriptionDeviceProtocolKey)] as? String ?? "External"
            let model = hardware[key(kDADiskDescriptionDeviceModelKey)] as? String ?? ""
            let sdCard = (connection + " " + model).localizedCaseInsensitiveContains("SD Card")
                || connection.localizedCaseInsensitiveContains("Secure Digital")
            let format = ["msdos": "FAT", "exfat": "exFAT", "apfs": "APFS", "hfs": "Mac OS Extended",
                          "ntfs": "NTFS", "ufsd_ntfs": "NTFS", "tuxera_ntfs": "NTFS"][kind] ?? kind
            let persistent = values?.volumeUUIDString.flatMap { UUID(uuidString: $0) }
                .flatMap { $0.uuidString == "00000000-0000-0000-0000-000000000000" ? nil : $0 }
                .map { kind + ":" + $0.uuidString.lowercased() }
            result.volumes.append(Volume(id: id, persistentID: persistent, physicalID: physicalID,
                                         name: name, mount: mount, stamp: stamp,
                                         format: values?.volumeLocalizedFormatDescription ?? format,
                                         connection: connection, symbol: sdCard ? "sdcard" : "externaldrive",
                                         capacity: Int64(values?.volumeTotalCapacity ?? 0),
                                         available: Int64(values?.volumeAvailableCapacity ?? 0),
                                         writable: values?.volumeIsReadOnly == false
                                         && info[key(kDADiskDescriptionMediaWritableKey)] as? Bool != false))
        }
        result.volumes.removeAll { startupDisks.contains($0.physicalID) }
        result.volumes.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return result
    }

    private func isExternal(_ disk: DADisk) -> Bool {
        let info = description(disk)
        guard let bus = info[key(kDADiskDescriptionDeviceProtocolKey)] as? String else { return false }
        let transport = bus.lowercased()
        let cardReader = transport.contains("secure digital") || transport == "sd"
        let externalBus = ["usb", "thunderbolt", "firewire", "sas", "sata", "nvme", "pci express"].contains {
            transport.contains($0)
        }
        return (externalBus && info[key(kDADiskDescriptionDeviceInternalKey)] as? Bool == false)
            || (cardReader && info[key(kDADiskDescriptionMediaRemovableKey)] as? Bool == true)
    }

    private func isTimeMachine(_ mount: URL) -> Bool {
        ["Backups.backupdb", ".com.apple.timemachine.donotpresent",
         "com.apple.TimeMachine.localsnapshots"].contains {
            FileManager.default.fileExists(atPath: mount.appendingPathComponent($0).path)
        }
    }

    func hasPhysicalDisk(_ id: String) async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: (try? self.currentPhysical(id)) != nil) }
        }
    }

    func ejectionEngine() -> EjectionEngine<String> {
        EjectionEngine(mounted: { [self] in
            let snapshot = await snapshot()
            guard !snapshot.unresolvedExternalAPFS else { throw StorageFailure.unverifiedPartitions }
            return snapshot.members
        }, physicalDisk: { [self] id in
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    do {
                        _ = try self.currentPhysical(id)
                        continuation.resume(returning: id)
                    } catch { continuation.resume(throwing: error) }
                }
            }
        }, unmount: { [self] member in try await perform(.unmount(member)) },
        eject: { [self] id in try await perform(.eject(id)) })
    }

    private func currentPhysical(_ id: String) throws -> DADisk {
        guard let session, let name = id.split(separator: "@").first,
              let disk = bsdDisk(String(name), in: session), diskID(disk) == id,
              isExternal(disk) else { throw StorageFailure.disconnected }
        return disk
    }

    private enum DiskRequest { case unmount(MountedMember), eject(String) }

    private func perform(_ request: DiskRequest) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    let disk: DADisk
                    let eject: Bool
                    switch request {
                    case .unmount(let member):
                        guard let session = self.session, let candidate = self.bsdDisk(member.diskName, in: session),
                              diskID(candidate) == member.id,
                              let stamp = member.stamp, try VolumeStamp.read(at: member.mount) == stamp else {
                            throw StorageFailure.disconnected
                        }
                        _ = try self.currentPhysical(member.physicalID)
                        disk = candidate
                        eject = false
                    case .eject(let id):
                        let snapshot = self.makeSnapshot()
                        guard !snapshot.unresolvedExternalAPFS,
                              !snapshot.members.contains(where: { $0.physicalID == id }) else {
                            throw StorageFailure.unverifiedPartitions
                        }
                        disk = try self.currentPhysical(id)
                        let props = description(disk)
                        if props[key(kDADiskDescriptionMediaEjectableKey)] as? Bool == false,
                           props[key(kDADiskDescriptionMediaRemovableKey)] as? Bool == false {
                            // Fixed media is safely disconnected after macOS unmounts every member.
                            continuation.resume()
                            return
                        }
                        eject = true
                    }
                    let context = Unmanaged.passRetained(DiskCompletion(continuation)).toOpaque()
                    if eject { DADiskEject(disk, DADiskEjectOptions(kDADiskEjectOptionDefault), diskCallback, context) }
                    else { DADiskUnmount(disk, DADiskUnmountOptions(kDADiskUnmountOptionDefault), diskCallback, context) }
                } catch { continuation.resume(throwing: error) }
            }
        }
    }
}

private final class DiskCompletion {
    let continuation: CheckedContinuation<Void, Error>
    init(_ continuation: CheckedContinuation<Void, Error>) { self.continuation = continuation }
}

private let diskCallback: DADiskUnmountCallback = { _, dissenter, context in
    guard let context else { return }
    let completion = Unmanaged<DiskCompletion>.fromOpaque(context).takeRetainedValue()
    if let dissenter {
        let code = DADissenterGetStatus(dissenter)
        let detail = DADissenterGetStatusString(dissenter).map { $0 as String }
        let reason = code == kDAReturnBusy
            ? "This device is in use. Close apps and Finder windows using it, then try again."
            : (detail ?? "macOS declined the request (\(code)). Close apps using the device, then try again.")
        completion.continuation.resume(throwing: StorageFailure.eject(reason))
    } else {
        completion.continuation.resume()
    }
}
