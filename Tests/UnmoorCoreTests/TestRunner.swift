import Foundation

struct TestFailure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

func check(_ condition: @autoclosure () throws -> Bool, _ message: String = "Assertion failed",
           file: StaticString = #fileID, line: UInt = #line) throws {
    guard try condition() else { throw TestFailure("\(file):\(line): \(message)") }
}

func expectFailure(_ body: () throws -> Void, file: StaticString = #fileID, line: UInt = #line) throws {
    do { try body() } catch { return }
    throw TestFailure("\(file):\(line): Expected the operation to fail")
}

@main enum TestRunner {
    @MainActor static func main() async {
        let cleaning: [(String, (CleaningTests) async throws -> Void)] = [
            ("ROM and Android file preservation", { try $0.testRetroFilesWithUnicodeSpacesAndArbitraryExtensions() }),
            ("Cleaning profiles and metadata locations", { try $0.testProfilesAndRootLocations() }),
            ("Symbolic links and path substitution", { try $0.testSymlinksSpecialFilesAndSubstitution() }),
            ("Mounted volume boundaries and permissions", { try $0.testMountBoundaryAndPermissionFailures() }),
            ("Read-only volumes", { try $0.testReadOnlyVolumesStillScan() }),
            ("Disconnect during scanning and cleaning", { try $0.testDisconnectedDuringScanAndCleaning() }),
            ("Mount replacement", { try $0.testDetectsMountReplacementEvenWithSamePath() }),
            ("Substituted parent cannot escape the volume", { try $0.testSubstitutedParentKeepsOutsideMetadataUntouched() }),
            ("Bounded verification", { try $0.testVerificationRemovesRecreatedMetadata() }),
            ("Empty and large libraries", { try $0.testEmptyAndLargeLibraries() }),
            ("Scan cancellation", { try await $0.testScanCancellation() })
        ]
        let ejection: [(String, (EjectionTests) async throws -> Void)] = [
            ("Approved partitions unmount before ejection", { try await $0.testApprovedPartitionsUnmountBeforeEjection() }),
            ("Unapproved partitions block ejection", { try await $0.testUnapprovedPartitionBlocksPhysicalEjection() }),
            ("Busy unmount stops ejection", { try await $0.testBusyUnmountNeverForcesOrEjects() }),
            ("Ejection failure and retry", { try await $0.testEjectFailureCanRetryAfterUnmount() }),
            ("Duplicate operation prevention", { try $0.testPreventsDuplicateOperationsAcrossPartitions() })
        ]
        var failures = 0
        for (name, test) in cleaning {
            do { try await test(CleaningTests()); print("PASS \(name)") }
            catch { failures += 1; print("FAIL \(name): \(error.localizedDescription)") }
        }
        for (name, test) in ejection {
            do { try await test(EjectionTests()); print("PASS \(name)") }
            catch { failures += 1; print("FAIL \(name): \(error.localizedDescription)") }
        }
        print("\(cleaning.count + ejection.count) tests, \(failures) failures")
        exit(failures == 0 ? 0 : 1)
    }
}
