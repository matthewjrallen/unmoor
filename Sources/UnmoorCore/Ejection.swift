import Foundation

public struct MountedMember: Equatable, Identifiable, Sendable {
    public let id: String
    public let diskName: String
    public let name: String
    public let mount: URL
    public let stamp: VolumeStamp?
    public let physicalID: String

    public init(id: String, diskName: String, name: String, mount: URL, stamp: VolumeStamp?, physicalID: String) {
        self.id = id; self.diskName = diskName; self.name = name; self.mount = mount
        self.stamp = stamp; self.physicalID = physicalID
    }
}

public struct EjectionPlan: Sendable {
    public let physicalID: String
    public let approved: [MountedMember]

    public init(physicalID: String, approved: [MountedMember]) {
        self.physicalID = physicalID
        self.approved = approved
    }

    public func validate(current: [MountedMember]) throws {
        let mounted = current.filter { $0.physicalID == physicalID }
        guard mounted.allSatisfy({ $0.stamp != nil && approved.contains($0) }) else {
            throw StorageFailure.unverifiedPartitions
        }
    }
}

public struct EjectionEngine<Disk: Sendable>: Sendable {
    public let mounted: @Sendable () async throws -> [MountedMember]
    public let physicalDisk: @Sendable (String) async throws -> Disk
    public let unmount: @Sendable (MountedMember) async throws -> Void
    public let eject: @Sendable (Disk) async throws -> Void

    public init(mounted: @escaping @Sendable () async throws -> [MountedMember],
                physicalDisk: @escaping @Sendable (String) async throws -> Disk,
                unmount: @escaping @Sendable (MountedMember) async throws -> Void,
                eject: @escaping @Sendable (Disk) async throws -> Void) {
        self.mounted = mounted; self.physicalDisk = physicalDisk
        self.unmount = unmount; self.eject = eject
    }

    public func run(_ plan: EjectionPlan) async throws {
        let disk = try await physicalDisk(plan.physicalID)
        for member in plan.approved {
            let current = try await mounted()
            try plan.validate(current: current)
            if current.contains(member) { try await unmount(member) }
        }
        let current = try await mounted()
        try plan.validate(current: current)
        guard !current.contains(where: { $0.physicalID == plan.physicalID }) else {
            throw StorageFailure.unverifiedPartitions
        }
        try await eject(disk)
    }
}

@MainActor public final class OperationGate {
    public private(set) var active = Set<String>()
    public init() {}
    public func begin(_ ids: Set<String>) throws {
        guard active.isDisjoint(with: ids) else { throw StorageFailure.busy }
        active.formUnion(ids)
    }
    public func end(_ ids: Set<String>) { active.subtract(ids) }
}
