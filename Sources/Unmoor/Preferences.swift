import AppKit
import Foundation
import Observation
import ServiceManagement
import UnmoorCore
import UserNotifications

enum UpdateChannel: String, CaseIterable, Identifiable {
    case stable, beta
    var id: Self { self }
    var title: String { self == .stable ? "Stable" : "Pre-release" }
}

struct SavedDevice: Identifiable, Codable, Equatable {
    let id: String
    var name: String
    var profile: CleaningProfile?
    var excluded = false
    var explainedRetro = false
}

@MainActor @Observable final class Preferences {
    @ObservationIgnored private let defaults: UserDefaults
    var notify: Bool { didSet { defaults.set(notify, forKey: "notify"); if notify { askForNotifications() } } }
    var sound: Bool { didSet { defaults.set(sound, forKey: "sound") } }
    var confirm: Bool { didSet { defaults.set(confirm, forKey: "confirm") } }
    var confirmAll: Bool { didSet { defaults.set(confirmAll, forKey: "confirmAll") } }
    var remember: Bool { didSet { defaults.set(remember, forKey: "remember") } }
    var profile: CleaningProfile { didSet { defaults.set(profile.rawValue, forKey: "profile") } }
    var custom: Set<Metadata> { didSet { defaults.set(custom.map(\.rawValue).sorted(), forKey: "custom") } }
    var channel: UpdateChannel { didSet { defaults.set(channel.rawValue, forKey: "channel"); channelChanged?() } }
    var loginStatus = SMAppService.mainApp.status
    var loginError: String?
    var saved: [String: SavedDevice] {
        didSet { if let data = try? JSONEncoder().encode(saved) { defaults.set(data, forKey: "devices") } }
    }
    @ObservationIgnored var channelChanged: (() -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: ["notify": false, "sound": false, "confirm": false,
                                     "confirmAll": true, "remember": true])
        notify = defaults.bool(forKey: "notify")
        sound = defaults.bool(forKey: "sound")
        confirm = defaults.bool(forKey: "confirm")
        confirmAll = defaults.bool(forKey: "confirmAll")
        remember = defaults.bool(forKey: "remember")
        profile = defaults.string(forKey: "profile").flatMap(CleaningProfile.init(rawValue:)) ?? .retro
        custom = defaults.stringArray(forKey: "custom").map { Set($0.compactMap(Metadata.init(rawValue:))) }
            ?? CleaningProfile.retroCategories
        let packagedBeta = Bundle.main.object(forInfoDictionaryKey: "UnmoorPreRelease") as? Bool == true
        channel = defaults.string(forKey: "channel").flatMap(UpdateChannel.init(rawValue:)) ?? (packagedBeta ? .beta : .stable)
        saved = defaults.data(forKey: "devices").flatMap { try? JSONDecoder().decode([String: SavedDevice].self, from: $0) } ?? [:]
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch { loginError = error.localizedDescription }
        loginStatus = SMAppService.mainApp.status
    }

    func askForNotifications() {
        if Bundle.main.bundleURL.pathExtension == "app" {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
        }
    }

    func restoreCleaning() {
        profile = .retro
        custom = CleaningProfile.retroCategories
    }
}
