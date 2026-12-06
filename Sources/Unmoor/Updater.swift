import AppKit
import Observation
import Sparkle

@MainActor @Observable final class Updater: NSObject, SPUUpdaterDelegate {
    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var pendingInstallation: (() -> Void)?
    private(set) var available = false
    private(set) var canCheck = false
    var automaticallyChecks = false {
        didSet {
            if let updater = controller?.updater, updater.automaticallyChecksForUpdates != automaticallyChecks {
                updater.automaticallyChecksForUpdates = automaticallyChecks
            }
        }
    }
    var automaticallyDownloads = false {
        didSet {
            if let updater = controller?.updater, updater.automaticallyDownloadsUpdates != automaticallyDownloads {
                updater.automaticallyDownloadsUpdates = automaticallyDownloads
            }
        }
    }
    var allowsAutomaticDownloads = false

    func start(model: AppModel) {
        self.model = model
        guard Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
        self.controller = controller
        controller.startUpdater()
        available = true
        sync()
        observations = [
            controller.updater.observe(\.canCheckForUpdates, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.sync() }
            },
            controller.updater.observe(\.automaticallyChecksForUpdates, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.sync() }
            },
            controller.updater.observe(\.automaticallyDownloadsUpdates, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.sync() }
            }
        ]
        model.becameIdle = { [weak self] in self?.resumeInstallation() }
        model.preferences.channelChanged = { [weak self] in self?.controller?.updater.resetUpdateCycle() }
    }

    private func sync() {
        guard let updater = controller?.updater else { return }
        canCheck = updater.canCheckForUpdates
        automaticallyChecks = updater.automaticallyChecksForUpdates
        automaticallyDownloads = updater.automaticallyDownloadsUpdates
        allowsAutomaticDownloads = updater.allowsAutomaticUpdates
    }

    func check() {
        guard canCheck, model?.busy == false else { return }
        NSApp.activate()
        controller?.checkForUpdates(nil)
    }

    func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        model?.preferences.channel == .beta ? ["beta"] : []
    }

    func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
        if model?.busy == true {
            throw NSError(domain: "Unmoor.Update", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Wait for the storage operation to finish."])
        }
    }

    func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
                 untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
        guard model?.busy == true else { model?.updateInstalling = true; return false }
        pendingInstallation = installHandler
        return true
    }

    func updaterWillRelaunchApplication(_ updater: SPUUpdater) { model?.updateInstalling = true }

    private func resumeInstallation() {
        guard let install = pendingInstallation else { return }
        pendingInstallation = nil
        model?.updateInstalling = true
        install()
    }
}
