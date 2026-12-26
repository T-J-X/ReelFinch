import SwiftUI

struct HistorySidebarRow: View {
    let item: HistoryItem

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).lineLimit(1)
                Text(item.createdAt, format: .dateTime.month(.abbreviated).day().hour().minute())
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(item.recordedProgress.title)
                    .font(.caption)
                    .foregroundStyle(item.requiresAttention ? Color.orange : Color.secondary)
            }
        } icon: {
            Image(systemName: item.requiresAttention ? "exclamationmark.triangle" : "clock.arrow.circlepath")
                .foregroundStyle(item.requiresAttention ? Color.orange : Color.secondary)
        }
        .padding(.vertical, 3)
        .accessibilityLabel("\(item.title), \(String(localized: item.recordedProgress.title))")
        .accessibilityIdentifier("history-\(item.id.uuidString)")
    }
}

@MainActor
struct HistoryDetailView: View {
    let item: HistoryItem
    let model: LibraryModel
    @State private var selectedID: UUID?

    var body: some View {
        let selectedRow = item.rows.first { $0.id == selectedID }
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Label(item.title, systemImage: item.requiresAttention ? "exclamationmark.triangle" : "clock.arrow.circlepath")
                    .font(.title2.bold())
                Text(item.createdAt, format: .dateTime.year().month().day().hour().minute())
                    .foregroundStyle(.secondary)
                Text(item.recordedProgress.title).font(.headline)
                    .accessibilityIdentifier("historyOperationStatus")
                HistoryProgressSummary(progress: item.recordedProgress, canUndo: item.canUndo,
                                       needsRecovery: item.needsRecovery)
                Text(item.detail)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                Text("Names, paths and outcomes below are recorded evidence. Select a row and use Metadata Source… for its retained metadata; older entries can lack this evidence. Review Recovery or Review Undo checks the files' current identities and locations again. A Root ID means the full folder path is unavailable; grant access to the original folder to verify it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(24)
            Divider()
            Table(item.rows, selection: $selectedID) {
                TableColumn("Original Name") { row in
                    Text(row.originalName)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .help(row.currentPath)
                        .accessibilityLabel(row.originalName)
                }
                .width(min: 130, ideal: 190)
                TableColumn("Planned Name") { row in
                    Text(row.proposedName)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .help(row.newPath)
                        .accessibilityLabel(row.proposedName)
                }
                .width(min: 130, ideal: 190)
                TableColumn("Source Folder") { row in
                    Text(row.currentFolder)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .help(row.currentPath)
                        .accessibilityLabel(row.currentFolder)
                }
                .width(min: 90, ideal: 130)
                TableColumn("Target Folder") { row in
                    Text(row.newFolder)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .help(row.newPath)
                        .accessibilityLabel(row.newFolder)
                }
                .width(min: 90, ideal: 130)
                TableColumn("Last Recorded Path") { row in
                    Text(row.lastRecordedPath)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .help(row.lastRecordedPath)
                        .accessibilityLabel(row.lastRecordedPath)
                }
                .width(min: 130, ideal: 180)
                TableColumn("Outcome") { row in
                    HistoryOutcomeCell(label: row.outcomeLabel, detail: row.outcomeDetail)
                }
                .width(min: 140, ideal: 190)
            }
            .font(.system(.callout, design: .monospaced))
            .accessibilityIdentifier("historyTable")
            Divider()
            RenameLocationComparisonPanel(row: selectedRow, isHistory: true)
                .accessibilityIdentifier("historyComparison")
            Divider()
            HStack {
                Button("Refresh", systemImage: "arrow.clockwise", action: model.refreshHistory)
                    .disabled(model.isBusy)
                Button("Grant Access…") { model.grantAccess(for: item) }
                    .disabled(model.isBusy || item.requiredRootIDs.isEmpty)
                    .help("Choose the original source and destination folders required by this record. Review Recovery or Review Undo checks current folder and file identities before changes; history is retained.")
                    .accessibilityIdentifier("grantHistoryAccess")
                Spacer()
                if item.needsRecovery {
                    Menu("Review Recovery…") {
                        Button("Continue Reviewed Changes…") { model.prepareRecovery(item) }
                        Button("Restore Original Names and Locations…") { model.prepareRecovery(item, restoreOriginalNames: true) }
                    }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.isBusy)
                        .accessibilityIdentifier("reviewRecovery")
                } else if item.canUndo {
                    Button("Review Undo…") { model.prepareUndo(item) }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.isBusy)
                        .help("Prepare a new inverse plan. Changed files, occupied paths or unavailable folders can block Undo. Created folders remain in place.")
                        .accessibilityIdentifier("reviewUndo")
                }
            }
            .padding(20)
        }
        .onChange(of: item.id, initial: true) { _, _ in
            selectedID = item.rows.first?.id
        }
        .onChange(of: item.rows.map(\.id)) { _, ids in
            if selectedID.map({ !ids.contains($0) }) ?? true { selectedID = ids.first }
        }
    }
}

private struct HistoryProgressSummary: View {
    let progress: HistoryRecordedProgress
    let canUndo: Bool
    let needsRecovery: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if progress.hasEntries {
                Text("Recorded outcomes: \(progress.completed) completed · \(progress.notStarted) no rename recorded · \(progress.needsVerification) need verification · \(progress.unchanged) unchanged")
                    .font(.callout)
                    .accessibilityIdentifier("historyRecordedOutcomes")
            }
            if progress.isResolved {
                Text("A later operation resolved this record. Review that later History record for its paths and outcomes; these rows retain the earlier observations.")
            } else if needsRecovery {
                Text("Review Recovery before making further changes to these folders. Completed changes and created folders can remain after a stop or interruption.")
                DisclosureGroup("Recovery and Recorded Outcomes") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Recovery checks current identities and prepares a fresh plan to continue or restore original names and locations. Each action can be blocked by changed files, occupied paths or unavailable access.")
                        Text("No rename recorded means no file step was recorded for that row. Folders may already have been created, and current file locations still need checking. Restoring files leaves created folders in place.")
                    }
                    .font(.caption)
                }
            } else if canUndo {
                Text("Review Undo prepares a new validated operation. Changed or missing files, occupied original paths, replaced folders or expired access can block it. Undo retains created folders.")
            } else if !progress.hasEntries {
                Text("No readable file outcomes are available. The recorded error needs inspection; do not infer that files or folders were unchanged.")
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct HistoryOutcomeCell: View {
    let label: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.isEmpty ? "Not recorded" : label)
                .font(.callout)
            if !detail.isEmpty {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(detail.isEmpty ? (label.isEmpty ? "Not recorded" : label) : "\(label). \(detail)")
        .help(detail.isEmpty ? (label.isEmpty ? "Not recorded" : label) : "\(label). \(detail)")
    }
}
