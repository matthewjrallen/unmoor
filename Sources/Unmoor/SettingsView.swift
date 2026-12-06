import ServiceManagement
import SwiftUI
import UnmoorCore

struct SettingsView: View {
    let model: AppModel
    @Bindable var preferences: Preferences
    @Bindable var updater: Updater

    var body: some View {
        TabView {
            form {
                Section("Startup") {
                    Toggle("Launch at login", isOn: Binding(get: {
                        preferences.loginStatus == .enabled || preferences.loginStatus == .requiresApproval
                    }, set: preferences.setLaunchAtLogin))
                    if preferences.loginStatus == .requiresApproval {
                        Button("Open Login Items Settings…") { SMAppService.openSystemSettingsLoginItems() }
                    }
                    if let error = preferences.loginError { Text(error).foregroundStyle(.red) }
                }
                Section("Operations") {
                    Toggle("Show completion notifications", isOn: $preferences.notify)
                    Toggle("Play a sound after successful ejection", isOn: $preferences.sound)
                    Toggle("Confirm before cleaning", isOn: $preferences.confirm)
                    Toggle("Confirm before cleaning all devices", isOn: $preferences.confirmAll)
                    Text("Clean & Eject All always lists the volumes before starting.")
                        .font(.caption).foregroundStyle(.secondary)
                    Toggle("Remember individual drive preferences", isOn: $preferences.remember)
                }
            }
            .tabItem { Label("General", systemImage: "gearshape") }

            form {
                Section("Profiles") {
                    Picker("Default cleaning profile", selection: $preferences.profile) {
                        ForEach(CleaningProfile.allCases) { Text($0.title).tag($0) }
                    }
                    Text("Retro Gaming removes validated AppleDouble sidecars, Finder preferences and selected root metadata. AppleDouble can contain Mac-specific extended attributes or resource forks. Standard removes only Finder preferences.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Section("Custom profile") {
                    ForEach(Metadata.allCases) { category in
                        VStack(alignment: .leading, spacing: 5) {
                            Toggle(category.title, isOn: Binding(get: { preferences.custom.contains(category) }, set: { enabled in
                                if enabled { preferences.custom.insert(category) }
                                else { preferences.custom.remove(category) }
                            }))
                            Text(category.filename + " · " + category.detail).font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Button("Restore Cleaning Defaults", action: preferences.restoreCleaning)
                }
            }
            .tabItem { Label("Cleaning", systemImage: "sparkles") }

            form {
                Section("Remembered devices") {
                    if preferences.saved.isEmpty { Text("No saved drive preferences.").foregroundStyle(.secondary) }
                    ForEach(preferences.saved.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { device in
                        VStack(alignment: .leading, spacing: 7) {
                            HStack {
                                Text(device.name).fontWeight(.medium)
                                Spacer()
                                Button("Forget") { preferences.saved.removeValue(forKey: device.id) }
                            }
                            Picker("Cleaning profile", selection: Binding(get: { preferences.saved[device.id]?.profile }, set: {
                                preferences.saved[device.id]?.profile = $0
                            })) {
                                Text("Use Default").tag(CleaningProfile?.none)
                                ForEach(CleaningProfile.allCases) { Text($0.title).tag(Optional($0)) }
                            }
                            Toggle("Exclude this drive", isOn: Binding(get: { preferences.saved[device.id]?.excluded ?? false }, set: {
                                preferences.saved[device.id]?.excluded = $0
                            }))
                        }
                    }
                }
                if !model.temporaryDevices.isEmpty {
                    Section("This connection") {
                        ForEach(model.temporaryDevices) { volume in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(volume.name).fontWeight(.medium)
                                Picker("Cleaning profile", selection: Binding(get: { model.setting(for: volume).profile }, set: { profile in
                                    model.change(volume) { $0.profile = profile }
                                })) {
                                    Text("Use Default").tag(CleaningProfile?.none)
                                    ForEach(CleaningProfile.allCases) { Text($0.title).tag(Optional($0)) }
                                }
                                Toggle("Exclude this drive", isOn: Binding(get: { model.setting(for: volume).excluded }, set: { excluded in
                                    model.change(volume) { $0.excluded = excluded }
                                }))
                            }
                        }
                    }
                }
            }
            .tabItem { Label("Devices", systemImage: "externaldrive") }

            form {
                Section("Software updates") {
                    LabeledContent("Installed version", value: version)
                    Toggle("Automatically check for updates", isOn: $updater.automaticallyChecks).disabled(!updater.available)
                    Toggle("Automatically download updates", isOn: $updater.automaticallyDownloads)
                        .disabled(!updater.allowsAutomaticDownloads || !updater.automaticallyChecks)
                    Picker("Update channel", selection: $preferences.channel) {
                        ForEach(UpdateChannel.allCases) { Text($0.title).tag($0) }
                    }
                    Text("Pre-release includes both experimental and stable updates.").font(.caption).foregroundStyle(.secondary)
                    Button("Check for Updates…", action: updater.check).disabled(!updater.canCheck || model.busy)
                }
            }
            .tabItem { Label("Updates", systemImage: "arrow.clockwise") }

            VStack(alignment: .center, spacing: 12) {
                BrandMark(size: 106)
                Text("Unmoor").font(.largeTitle.weight(.semibold))
                Text("Version \(version) (\(build))").font(.callout).foregroundStyle(.secondary)
                Text("Remove macOS metadata from external storage and eject it safely. Built for retro gaming libraries and everyday transfers.")
                    .multilineTextAlignment(.center).frame(maxWidth: 360)
                HStack(spacing: 15) {
                    projectLink("GitHub Repository", "")
                    projectLink("Report an Issue", "/issues/new")
                    projectLink("Release Notes", "/releases")
                }.padding(.top, 4)
                Divider().frame(maxWidth: 315).padding(.top, 9)
                Text("Software updates powered by Sparkle 2.").font(.callout).foregroundStyle(.secondary)
                Link("Sparkle acknowledgements", destination: URL(string: "https://sparkle-project.org")!)
                    .font(.callout)
                Spacer(minLength: 0)
            }.padding(.top, 28).frame(maxWidth: .infinity)
            .tabItem { Label("About", systemImage: "info.circle") }
        }
        .padding(12)
        .frame(minWidth: 540, minHeight: 490)
    }

    private func form<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        Form(content: content).formStyle(.grouped).scrollIndicators(.automatic)
    }

    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0" }
    private var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1" }

    private func projectLink(_ label: String, _ path: String) -> some View {
        Link(label, destination: URL(string: "https://github.com/matthewjrallen/unmoor" + path)!)
    }
}
