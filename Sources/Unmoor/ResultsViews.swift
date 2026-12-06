import SwiftUI
import UnmoorCore

struct ScanResultsView: View {
    let model: AppModel
    let result: ScanResult
    let close: () -> Void
    private var available: Bool {
        model.volumes.contains { $0.matches(result.volume) && $0.writable } && !model.blocked(result.volume)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                Text(result.volume.name).font(.title2.weight(.semibold))
                let count = result.report.fileCount
                Text("\(count.formatted()) metadata \(count == 1 ? "file" : "files") · \(diskBytes(result.report.logicalBytes)) logical size")
                    .font(.headline)
                Text(result.profile.title + " · Logical size can differ from space reclaimed.")
                    .font(.callout).foregroundStyle(.secondary)
            }.padding(17)
            Divider()
            if result.report.entries.isEmpty && result.report.issues.isEmpty {
                ContentUnavailableView("No matching metadata", systemImage: "checkmark.circle",
                                       description: Text("The selected cleaning profile found no matching files or folders."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 11) {
                        ForEach(Metadata.allCases) { category in
                            let items = result.report.entries.filter { $0.category == category }
                            if !items.isEmpty {
                                DisclosureGroup {
                                    LazyVStack(alignment: .leading, spacing: 7) {
                                        ForEach(items) { item in
                                            Label(item.path, systemImage: item.isDirectory ? "folder" : "doc")
                                                .font(.callout).textSelection(.enabled)
                                        }
                                    }.padding(.vertical, 8)
                                } label: {
                                    Text("\(category.title) (\(result.report.count(in: category)))").fontWeight(.medium)
                                }
                            }
                        }
                        if !result.report.issues.isEmpty {
                            Divider()
                            Text("Could not inspect").font(.headline)
                            ForEach(result.report.issues) { IssueRow(issue: $0) }
                        }
                    }.padding(17)
                }
            }
            Divider()
            HStack {
                Button("Close", action: close).keyboardShortcut(.cancelAction)
                Spacer()
                Button("Clean Only") { close(); model.start(.clean, on: result.volume) }.disabled(!available)
                Button("Clean & Eject") { close(); model.start(.cleanEject, on: result.volume) }
                    .buttonStyle(.borderedProminent).tint(unmoorTeal).disabled(!available)
            }.padding(14)
        }.frame(minWidth: 460, minHeight: 340)
    }
}

struct OutcomeView: View {
    let outcomes: [Outcome]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 15) {
                ForEach(outcomes) { outcome in
                    VStack(alignment: .leading, spacing: 7) {
                        Label(outcome.name, systemImage: outcome.success ? "checkmark.circle" : "exclamationmark.triangle")
                            .font(.headline)
                        Text(outcome.title).font(.callout.weight(.semibold))
                        Text(outcome.detail).font(.callout).foregroundStyle(.secondary)
                        ForEach(outcome.issues) { IssueRow(issue: $0) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14).background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                }
            }.padding(15)
        }.frame(minWidth: 430, minHeight: 270)
    }
}

private struct IssueRow: View {
    let issue: FileIssue
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(issue.path).font(.callout.weight(.medium))
            Text(issue.reason).font(.caption).foregroundStyle(.secondary)
        }.textSelection(.enabled)
    }
}
