import Foundation
import UnmoorCore

struct EjectionTests {
    private func member(_ name: String, physical: String = "physical") throws -> MountedMember {
        let mount = URL(fileURLWithPath: "/private/tmp", isDirectory: true)
        return MountedMember(id: name, diskName: name, name: name, mount: mount,
                             stamp: try VolumeStamp.read(at: mount), physicalID: physical)
    }

    func testApprovedPartitionsUnmountBeforeEjection() async throws {
        let one = try member("first")
        let two = try member("second")
        let unrelated = try member("unrelated", physical: "other")
        let mock = MockDisks([one, two, unrelated])
        let engine = mock.engine()
        try await engine.run(EjectionPlan(physicalID: "physical", approved: [one, two]))
        let calls = await mock.calls
        try check(calls == ["first", "second", "eject physical"])
    }

    func testUnapprovedPartitionBlocksPhysicalEjection() async throws {
        let one = try member("first")
        let two = try member("second")
        let mock = MockDisks([one, two])
        do {
            try await mock.engine().run(EjectionPlan(physicalID: "physical", approved: [one]))
            throw TestFailure("The other partition was never approved.")
        } catch StorageFailure.unverifiedPartitions {}
        let calls = await mock.calls
        try check(calls == [])
    }

    func testBusyUnmountNeverForcesOrEjects() async throws {
        let disk = try member("first")
        let mock = MockDisks([disk], busy: "first")
        do {
            try await mock.engine().run(EjectionPlan(physicalID: "physical", approved: [disk]))
            throw TestFailure("Busy partition should stop the ejection.")
        } catch StorageFailure.eject {}
        let calls = await mock.calls
        try check(calls == ["first"])
    }

    func testEjectFailureCanRetryAfterUnmount() async throws {
        let disk = try member("first")
        let mock = MockDisks([disk], failEject: true)
        let plan = EjectionPlan(physicalID: "physical", approved: [disk])
        do { try await mock.engine().run(plan); throw TestFailure("Eject should fail once.") }
        catch StorageFailure.eject {}
        try await mock.engine().run(plan)
        let calls = await mock.calls
        try check(calls == ["first", "eject physical", "eject physical"])
    }

    @MainActor func testPreventsDuplicateOperationsAcrossPartitions() throws {
        let gate = OperationGate()
        try gate.begin(["physical"])
        try expectFailure { try gate.begin(["other", "physical"]) }
        try check(gate.active == ["physical"])
        try gate.begin(["other"])
        gate.end(["physical"])
        try gate.begin(["physical"])
    }
}

private actor MockDisks {
    private var mounted: [MountedMember]
    private let busy: String?
    private var failEject: Bool
    private(set) var calls: [String] = []

    init(_ mounted: [MountedMember], busy: String? = nil, failEject: Bool = false) {
        self.mounted = mounted; self.busy = busy; self.failEject = failEject
    }

    nonisolated func engine() -> EjectionEngine<String> {
        EjectionEngine(mounted: { await self.mounted }, physicalDisk: { $0 },
                       unmount: { try await self.unmount($0) }, eject: { try await self.eject($0) })
    }

    private func unmount(_ member: MountedMember) throws {
        calls.append(member.id)
        if member.id == busy { throw StorageFailure.eject("Busy") }
        mounted.removeAll { $0 == member }
    }

    private func eject(_ id: String) throws {
        calls.append("eject " + id)
        if failEject {
            failEject = false
            throw StorageFailure.eject("Connection busy")
        }
    }
}
