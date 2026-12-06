import SwiftUI
import UnmoorCore

let unmoorTeal = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor(srgbRed: 0.36, green: 0.76, blue: 0.71, alpha: 1)
        : NSColor(srgbRed: 0.10, green: 0.42, blue: 0.39, alpha: 1)
})
let unmoorNavy = Color(red: 0.055, green: 0.13, blue: 0.19)

func diskBytes(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
}

struct BrandMark: View {
    var size: CGFloat
    var body: some View {
        if let url = Bundle.main.url(forResource: "Unmoor", withExtension: "icns"), let icon = NSImage(contentsOf: url) {
            Image(nsImage: icon).resizable().scaledToFit().frame(width: size, height: size).accessibilityHidden(true)
        } else {
            Image(systemName: "eject.fill").font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(.white).frame(width: size, height: size)
                .background(unmoorNavy, in: RoundedRectangle(cornerRadius: size * 0.24)).accessibilityHidden(true)
        }
    }
}

struct MenuView: View {
    let model: AppModel
    let updater: Updater
    let settings: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                BrandMark(size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Unmoor").font(.title3.weight(.semibold))
                    Text("Clean. Eject. Disconnect.").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: settings) {
                    Image(systemName: "gearshape").font(.system(size: 15)).frame(width: 25, height: 25)
                }
                .buttonStyle(.borderless)
                .keyboardShortcut(",", modifiers: .command)
                .help("Settings").accessibilityLabel("Settings")
            }
            .padding(13)
            Divider()
            if !model.outcomes.isEmpty {
                outcomeBanner
            }
            if model.volumes.isEmpty && model.retryVolumes.isEmpty {
                empty
            } else {
                let height = model.volumes.count * 124 + model.retryVolumes.count * 62 + 18
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(model.volumes) { DriveCard(volume: $0, model: model, close: close) }
                        ForEach(model.retryVolumes) { retry in
                            HStack {
                                Image(systemName: retry.symbol).foregroundStyle(unmoorTeal)
                                VStack(alignment: .leading) {
                                    Text(retry.name).fontWeight(.semibold).lineLimit(1)
                                    Text(model.states[retry.id] ?? "Ejection failed").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Retry Eject") { model.start(.retry, on: retry) }
                                    .disabled(model.blocked(retry))
                            }
                            .padding(11).background(.background.opacity(0.72), in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    .padding(12)
                }
                .frame(height: min(CGFloat(height), 418))
                .accessibilityLabel("External storage devices")
            }
            if model.batchCandidates.count > 1 {
                VStack(alignment: .leading, spacing: 5) {
                    if !model.preferences.confirmAll {
                        Text("Includes " + model.batchCandidates.map(\.name).formatted(.list(type: .and)))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button { model.startBatch() } label: {
                        Label("Clean & Eject All", systemImage: "eject").frame(maxWidth: .infinity)
                    }
                    .controlSize(.large).buttonStyle(.borderedProminent).tint(unmoorTeal)
                }
                .padding([.horizontal, .bottom], 12)
            }
            Divider()
            HStack {
                Button("Check for Updates…") { close(); updater.check() }
                    .disabled(model.busy || !updater.canCheck)
                Spacer()
                Button("Quit Unmoor") { NSApp.terminate(nil) }
                    .disabled(model.busy)
                    .keyboardShortcut("q", modifiers: .command)
            }
            .font(.caption).buttonStyle(.borderless).padding(12)
        }
        .frame(width: 365)
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Image(systemName: "externaldrive.badge.plus")
                .font(.system(size: 29, weight: .regular))
                .foregroundStyle(unmoorTeal)
                .frame(width: 59, height: 59)
                .background(unmoorTeal.opacity(0.11), in: RoundedRectangle(cornerRadius: 17))
                .accessibilityHidden(true)
            Text("No external storage").font(.headline)
            Text("Connect a drive or memory card.\nUnmoor will detect it automatically.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 24)
    }

    private var outcomeBanner: some View {
        let items = model.outcomes
        let issue = items.contains { !$0.success }
        let first = items[0]
        return HStack(alignment: .top, spacing: 9) {
            Image(systemName: issue ? "exclamationmark.triangle" : "checkmark.circle.fill")
                .foregroundStyle(issue ? .orange : unmoorTeal)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(items.count == 1 ? first.title : "Clean & Eject All complete").font(.callout.weight(.semibold))
                Text(items.count == 1 ? first.name + (first.detail.isEmpty ? "" : " · " + first.detail)
                     : "\(items.filter(\.success).count) of \(items.count) devices completed successfully.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if issue || items.count > 1 {
                    Button("View Details…") { close(); model.openOutcomes?(items) }.buttonStyle(.link).font(.caption)
                }
            }
            Spacer(minLength: 0)
            Button { model.dismissOutcome() } label: { Image(systemName: "xmark").imageScale(.small) }
                .buttonStyle(.borderless).help("Dismiss result").accessibilityLabel("Dismiss result")
        }
        .padding(11).background((issue ? Color.orange : unmoorTeal).opacity(0.09))
    }
}

private struct DriveCard: View {
    let volume: Volume
    let model: AppModel
    let close: () -> Void

    private var usage: Double {
        guard volume.capacity > 0 else { return 0 }
        return min(1, max(0, 1 - Double(volume.available) / Double(volume.capacity)))
    }
    private var active: Bool { model.blocked(volume) }
    private var retry: Bool { model.retries[volume.id] != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Image(systemName: volume.symbol).font(.system(size: 15, weight: .medium))
                    .foregroundStyle(unmoorTeal).frame(width: 30, height: 30)
                    .background(unmoorTeal.opacity(0.11), in: RoundedRectangle(cornerRadius: 7))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(volume.name).font(.callout.weight(.semibold)).lineLimit(1).help(volume.name)
                    Text(volume.format + " · " + volume.connection).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                Menu {
                    Button("Scan for Unwanted Files…") { model.start(.scan, on: volume) }
                    Button("Clean Only") { model.start(.clean, on: volume) }.disabled(!volume.writable)
                    Button("Eject Only") { model.start(.eject, on: volume) }
                    if retry { Button("Retry Eject") { model.start(.retry, on: volume) } }
                    Divider()
                    Menu("Cleaning Profile") {
                        Button("Use Default (\(model.preferences.profile.title))") {
                            model.change(volume) { $0.profile = nil }
                        }
                        ForEach(CleaningProfile.allCases) { profile in
                            Button { model.change(volume) { $0.profile = profile } } label: {
                                if model.setting(for: volume).profile == profile { Label(profile.title, systemImage: "checkmark") }
                                else { Text(profile.title) }
                            }
                        }
                    }
                    Button("Open in Finder") { NSWorkspace.shared.activateFileViewerSelecting([volume.mount]) }
                    Button("Exclude This Drive") { model.change(volume) { $0.excluded = true } }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.system(size: 15)).frame(minWidth: 22)
                        .accessibilityLabel("Actions for \(volume.name)")
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().disabled(active)
                .help("More actions")
            }
            if volume.capacity > 0 {
                ProgressView(value: usage).progressViewStyle(.linear).tint(unmoorTeal)
                    .accessibilityLabel("Used storage").accessibilityValue(usage.formatted(.percent.precision(.fractionLength(0))))
            }
            HStack {
                Text(volume.capacity > 0 ? "\(diskBytes(volume.available)) available of \(diskBytes(volume.capacity))" : "Capacity unavailable")
                Spacer()
                Text(model.profile(for: volume).title).foregroundStyle(unmoorTeal)
            }
            .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            HStack(spacing: 5) {
                if let state = model.states[volume.id] {
                    ProgressView().controlSize(.small).scaleEffect(0.7).frame(width: 15, height: 15)
                        .accessibilityHidden(true)
                    Text(state).font(.caption)
                } else if retry {
                    Label("Ejection failed", systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.orange)
                } else if !volume.writable {
                    Label("Read-only", systemImage: "lock").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if model.canCancel(volume) {
                    Button("Cancel Scan") { model.cancel(volume) }
                } else {
                    Button(retry ? "Retry Eject" : "Clean & Eject") {
                        model.start(retry ? .retry : .cleanEject, on: volume)
                    }
                    .buttonStyle(.borderedProminent).tint(unmoorTeal)
                    .disabled(active || (!retry && !volume.writable))
                }
            }
            .controlSize(.small).frame(minHeight: 24)
        }
        .padding(10)
        .background(.background.opacity(0.82), in: RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.07)) }
    }
}
