import AppKit
import Observation
import UnmoorCore
import UserNotifications

struct ScanResult: Identifiable {
    let id = UUID()
    let volume: Volume
    let profile: CleaningProfile
    let report: ScanReport
}

struct Outcome: Identifiable {
    let id = UUID()
    let name: String
    let title: String
    let detail: String
    let issues: [FileIssue]
    let success: Bool
}

struct RetryRequest {
    let volume: Volume
    let plan: EjectionPlan
    let report: CleanReport?
}

enum DriveAction { case scan, clean, cleanEject, eject, retry }

@MainActor @Observable final class AppModel {
    let preferences: Preferences
    let storage = StorageService()
    private let gate = OperationGate()
    private var snapshot = StorageSnapshot()
    private var sessionPreferences: [String: SavedDevice] = [:]
    private var tasks: [String: Task<Void, Never>] = [:]
    private var scanJobs: Set<String> = []
    private(set) var states: [String: String] = [:]
    private(set) var retries: [String: RetryRequest] = [:]
    private(set) var outcomes: [Outcome] = []
    private(set) var operationCount = 0
    var updateInstalling = false
    var openScan: ((ScanResult) -> Void)?
    var openOutcomes: (([Outcome]) -> Void)?
    var becameIdle: (() -> Void)?
    private var confirming = false
    var busy: Bool { operationCount > 0 }
    var volumes: [Volume] { snapshot.volumes.filter { !setting(for: $0).excluded } }
    var retryVolumes: [Volume] {
        retries.values.map(\.volume).filter { retry in !volumes.contains { $0.id == retry.id } }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    init(preferences: Preferences) {
        self.preferences = preferences
        storage.start { [weak self] snapshot in
            Task { @MainActor in self?.refresh(snapshot) }
        }
    }

    private func refresh(_ next: StorageSnapshot) {
        let disconnected = Set(snapshot.volumes.map(\.id)).subtracting(next.volumes.map(\.id))
        snapshot = next
        for id in disconnected where states[id] == nil && retries[id] == nil { sessionPreferences.removeValue(forKey: id) }
        let mountedPhysicals = Set(next.members.map(\.physicalID))
        let missing = retries.values.filter { !mountedPhysicals.contains($0.volume.physicalID) }
        if !missing.isEmpty {
            Task {
                for request in missing where !(await storage.hasPhysicalDisk(request.volume.physicalID)) {
                    retries.removeValue(forKey: request.volume.id)
                    sessionPreferences.removeValue(forKey: request.volume.id)
                }
            }
        }
    }

    private func persistentKey(_ volume: Volume) -> String? {
        guard preferences.remember, let id = volume.persistentID,
              snapshot.volumes.filter({ $0.persistentID == id }).count <= 1 else { return nil }
        return id
    }

    func setting(for volume: Volume) -> SavedDevice {
        if let session = sessionPreferences[volume.id] { return session }
        return persistentKey(volume).flatMap { preferences.saved[$0] }
            ?? SavedDevice(id: persistentKey(volume) ?? volume.id, name: volume.name)
    }

    func change(_ volume: Volume, _ body: (inout SavedDevice) -> Void) {
        var setting = setting(for: volume)
        body(&setting)
        setting.name = volume.name
        if let key = persistentKey(volume) {
            sessionPreferences.removeValue(forKey: volume.id)
            preferences.saved[key] = setting
        } else { sessionPreferences[volume.id] = setting }
    }

    var temporaryDevices: [Volume] { snapshot.volumes.filter { persistentKey($0) == nil } }

    func profile(for volume: Volume) -> CleaningProfile { setting(for: volume).profile ?? preferences.profile }
    func blocked(_ volume: Volume) -> Bool {
        _ = operationCount // Observe gate changes alongside the operation count.
        return updateInstalling || gate.active.contains(volume.physicalID)
    }
    func canCancel(_ volume: Volume) -> Bool { scanJobs.contains(volume.id) }
    func cancel(_ volume: Volume) { if canCancel(volume) { tasks[volume.id]?.cancel() } }
    func dismissOutcome() { outcomes = [] }

    var batchCandidates: [Volume] {
        let excludedPhysicals = Set(snapshot.volumes.filter { setting(for: $0).excluded }.map(\.physicalID))
        return volumes.filter { $0.writable && !excludedPhysicals.contains($0.physicalID) && !blocked($0) }
    }

    func start(_ action: DriveAction, on volume: Volume) {
        guard !blocked(volume), !confirming else { return }
        let ids: Set<String> = [volume.physicalID]
        guard reserve(ids) else { return }
        let task = Task {
            defer {
                tasks[volume.id] = nil
                scanJobs.remove(volume.id)
                states[volume.id] = nil
                finish(ids)
            }
            if action == .scan { scanJobs.insert(volume.id) }
            let fresh = await storage.snapshot()
            refresh(fresh)
            if action == .retry {
                if let retry = retries[volume.id] { await retryEjection(retry) }
                return
            }
            guard let current = fresh.volumes.first(where: { $0.matches(volume) }),
                  !setting(for: current).excluded else {
                present([failure(volume, title: "Volume unavailable", error: StorageFailure.disconnected)])
                return
            }
            let requiresCleaning = action == .clean || action == .cleanEject
            let profile = profile(for: current)
            let categories = profile.categories(custom: preferences.custom)
            let approved = fresh.members.filter { $0.physicalID == current.physicalID }
            let ejecting = action == .eject || action == .cleanEject
            if ejecting && !canEject(approved, selected: [current], snapshot: fresh) { return }
            if !approve([current], scanning: action == .scan, cleaning: requiresCleaning, ejecting: ejecting,
                        members: approved, batch: false) { return }
            if action == .scan {
                states[current.id] = "Scanning"
                do {
                    let report = try await runWorker { try CleaningEngine().scan(current, categories: categories) }
                    try Task.checkCancellation()
                    openScan?(ScanResult(volume: current, profile: profile, report: report))
                } catch is CancellationError {
                    present([Outcome(name: current.name, title: "Scan cancelled", detail: "", issues: [], success: true)])
                } catch { present([failure(current, title: "Scan failed", error: error)]) }
                return
            }
            let points = EjectionPlan(physicalID: current.physicalID, approved: approved)
            let result = await operate(cleaning: requiresCleaning ? [(current, categories)] : [], on: current,
                                       plan: ejecting ? points : nil)
            present([result])
        }
        tasks[volume.id] = task
    }

    func startBatch() {
        guard batchCandidates.count > 1, !confirming else { return }
        let selected = batchCandidates
        let ids = Set(selected.map(\.physicalID))
        guard reserve(ids) else { return }
        Task {
            defer { finish(ids) }
            let fresh = await storage.snapshot()
            refresh(fresh)
            let excludedPhysicals = Set(fresh.volumes.filter { setting(for: $0).excluded }.map(\.physicalID))
            let current = selected.compactMap { old in
                fresh.volumes.first { $0.matches(old) && $0.writable && !excludedPhysicals.contains($0.physicalID) }
            }
            let selectedPhysicals = Set(current.map(\.physicalID))
            let members = fresh.members.filter { selectedPhysicals.contains($0.physicalID) }
            var results = selected.filter { old in !current.contains(where: { $0.matches(old) }) }
                .map { failure($0, title: "Volume unavailable", error: StorageFailure.changed) }
            guard let first = current.first else { present(results); return }
            if fresh.unresolvedExternalAPFS {
                results.append(failure(first, title: "Ejection unavailable", error: StorageFailure.unverifiedPartitions))
                present(results)
                return
            }
            guard approve(current, scanning: false, cleaning: true, ejecting: true, members: members, batch: true) else { return }
            let jobs = current.map { ($0, profile(for: $0).categories(custom: preferences.custom)) }
            var processed = Set<String>()
            for volume in current where processed.insert(volume.physicalID).inserted {
                let group = jobs.filter { $0.0.physicalID == volume.physicalID }
                let approved = members.filter { $0.physicalID == volume.physicalID }
                if canEject(approved, selected: group.map(\.0), snapshot: fresh) {
                    let plan = EjectionPlan(physicalID: volume.physicalID, approved: approved)
                    results.append(await operate(cleaning: group, on: volume, plan: plan))
                } else {
                    results.append(failure(volume, title: "Ejection unavailable", error: StorageFailure.unverifiedPartitions))
                }
                for (member, _) in group { states[member.id] = nil }
            }
            present(results)
            openOutcomes?(results)
        }
    }

    private func reserve(_ ids: Set<String>) -> Bool {
        guard !updateInstalling, (try? gate.begin(ids)) != nil else { return false }
        operationCount += 1
        return true
    }

    private func finish(_ ids: Set<String>) {
        gate.end(ids)
        operationCount -= 1
        if !busy { becameIdle?() }
    }

    private func canEject(_ members: [MountedMember], selected: [Volume], snapshot: StorageSnapshot) -> Bool {
        guard !snapshot.unresolvedExternalAPFS, members.allSatisfy({ $0.stamp != nil }),
              selected.allSatisfy({ volume in members.contains { $0.id == volume.id && $0.stamp == volume.stamp } }) else {
            present([failure(selected[0], title: "Ejection unavailable", error: StorageFailure.unverifiedPartitions)])
            return false
        }
        return true
    }

    private func approve(_ selected: [Volume], scanning: Bool, cleaning: Bool, ejecting: Bool,
                         members: [MountedMember], batch: Bool) -> Bool {
        let retro = selected.filter { profile(for: $0) == .retro && !setting(for: $0).explainedRetro }
        let trash = cleaning && selected.contains { profile(for: $0).categories(custom: preferences.custom).contains(.trash) }
        let extra = members.filter { member in !selected.contains { $0.id == member.id } }
        let risks = !retro.isEmpty && (scanning || cleaning)
        if !(batch && preferences.confirmAll) && !trash && !(ejecting && !extra.isEmpty) && !risks
            && !(cleaning && preferences.confirm) {
            return true
        }
        var lines = selected.map { volume in
            cleaning || scanning ? "\(volume.name) · \(profile(for: volume).title)" : volume.name
        }
        if risks {
            lines.append("Retro Gaming removes validated AppleDouble sidecars from "
                         + retro.map(\.name).joined(separator: ", ")
                         + ". They can contain Mac-specific resource forks or extended attributes.")
        }
        if ejecting && !extra.isEmpty {
            lines.append("These other volumes will also unmount: " + extra.map(\.name).joined(separator: ", ") + ".")
        }
        if trash { lines.append("This will permanently delete the recoverable files in the selected volumes’ Trash.") }
        let title = scanning ? "Scan for macOS metadata?" : (cleaning
            ? (ejecting ? "Clean and eject these volumes?" : "Clean this volume?")
            : "Eject this device?")
        let button = scanning ? "Scan" : cleaning ? (ejecting ? "Clean & Eject" : "Clean Only") : "Eject"
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = lines.joined(separator: "\n\n")
        alert.alertStyle = trash ? .warning : .informational
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        if trash {
            alert.buttons[0].hasDestructiveAction = true
            alert.buttons[0].keyEquivalent = ""
            alert.buttons[1].keyEquivalent = "\r"
        }
        confirming = true
        NSApp.activate()
        let accepted = alert.runModal() == .alertFirstButtonReturn
        confirming = false
        if accepted && risks { for volume in retro { change(volume) { $0.explainedRetro = true } } }
        return accepted
    }

    private func operate(cleaning: [(Volume, Set<Metadata>)], on volume: Volume, plan: EjectionPlan?) async -> Outcome {
        var report = CleanReport()
        var issues: [FileIssue] = []
        var removed = 0
        for (candidate, categories) in cleaning {
            states[candidate.id] = "Scanning"
            do {
                let fresh = await storage.snapshot()
                guard fresh.volumes.contains(where: { $0.matches(candidate) && $0.writable }) else { throw StorageFailure.changed }
                report = try await runWorker { [weak self] in
                    try CleaningEngine().clean(candidate, categories: categories, allowTrash: categories.contains(.trash),
                                               cleaning: { [weak self] in
                        Task { @MainActor in if self?.states[candidate.id] == "Scanning" { self?.states[candidate.id] = "Cleaning" } }
                    }, verification: { [weak self] in
                        Task { @MainActor in if self?.states[candidate.id] == "Cleaning" || self?.states[candidate.id] == "Scanning" { self?.states[candidate.id] = "Verifying" } }
                    })
                }
                removed += report.removedFiles
                issues += report.issues.map { FileIssue(path: candidate.name + "/" + $0.path, reason: $0.reason) }
                states[candidate.id] = report.isComplete ? "Cleaned" : "Cleaning incomplete"
            } catch {
                issues.append(FileIssue(path: candidate.name, reason: error.localizedDescription))
                states[candidate.id] = "Cleaning incomplete"
            }
        }
        let summary = CleanReport.summary(removed: removed, issues: issues)
        if let plan {
            for (candidate, _) in cleaning { states[candidate.id] = "Ejecting" }
            states[volume.id] = "Ejecting"
            return await eject(RetryRequest(volume: volume, plan: plan, report: cleaning.isEmpty ? nil : summary))
        }
        return Outcome(name: volume.name, title: issues.isEmpty ? "Cleaning complete" : "Cleaning incomplete",
                       detail: removedDescription(summary), issues: issues, success: issues.isEmpty)
    }

    private func retryEjection(_ request: RetryRequest) async {
        states[request.volume.id] = "Ejecting"
        present([await eject(request)])
    }

    private func eject(_ request: RetryRequest) async -> Outcome {
        let volume = request.volume
        let label = request.plan.approved.count > 1
            ? request.plan.approved.map(\.name).joined(separator: ", ") : volume.name
        do {
            try await storage.ejectionEngine().run(request.plan)
            retries[volume.id] = nil
            if preferences.sound { NSSound(named: "Glass")?.play() }
            var detail = request.report.map(removedDescription) ?? ""
            detail += detail.isEmpty ? "You can now disconnect your storage device." : " You can now disconnect your storage device."
            return Outcome(name: label, title: request.report?.isComplete == false ? "Ejected · Cleaning incomplete" : "Safe to disconnect",
                           detail: detail, issues: request.report?.issues ?? [], success: request.report?.isComplete ?? true)
        } catch {
            if (error as? StorageFailure).map({ if case .disconnected = $0 { return false }; return true }) ?? true {
                retries[volume.id] = request
            } else { retries[volume.id] = nil }
            return Outcome(name: label, title: "Ejection failed", detail: error.localizedDescription,
                           issues: request.report?.issues ?? [], success: false)
        }
    }

    private func removedDescription(_ report: CleanReport) -> String {
        let files = report.removedFiles == 1 ? "file" : "files"
        return "Removed \(report.removedFiles.formatted()) macOS metadata \(files)."
    }

    private func failure(_ volume: Volume, title: String, error: Error) -> Outcome {
        Outcome(name: volume.name, title: title, detail: error.localizedDescription, issues: [], success: false)
    }

    private func present(_ result: [Outcome]) {
        outcomes = result
        guard preferences.notify, Bundle.main.bundleURL.pathExtension == "app" else { return }
        let content = UNMutableNotificationContent()
        if result.count == 1, let item = result.first {
            content.title = item.title == "Safe to disconnect" ? "\(item.name) safely ejected" : "\(item.name) · \(item.title)"
            content.body = item.detail
        } else {
            let succeeded = result.filter(\.success).count
            content.title = "Clean & Eject All complete"
            content.body = "\(succeeded) of \(result.count) devices completed successfully."
        }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
}

private func runWorker<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
    let task = Task.detached(priority: .userInitiated, operation: work)
    return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
}
