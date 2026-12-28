import SwiftUI
import ReelFinchDomain

@MainActor
struct NamePreviewSheet: View {
    @Bindable var model: NamePreviewModel
    @Environment(\.dismiss) private var dismiss
    @State private var selectedID: UUID?

    var body: some View {
        let selectedRow = model.rows.first { $0.id == selectedID }
        VStack(alignment: .leading, spacing: 0) {
            NamePreviewHeader(model: model)
            Divider()
            NamePreviewTable(model: model, selection: $selectedID)
                .frame(minHeight: 120)
            Divider()
            FileLocationComparisonPanel(
                currentName: selectedRow?.file.leafName,
                newName: model.isLoading ? nil : selectedRow?.proposedName,
                currentPath: selectedRow.map { model.currentPath(for: $0) },
                newPath: model.isLoading ? nil : selectedRow.flatMap { model.proposedPath(for: $0) },
                isSidecar: selectedRow?.file.kind == .sidecar,
                unavailableReason: model.isLoading ? "Updating preview…" : selectedRow?.issues.first
            )
            .accessibilityIdentifier("namePreviewComparison")
            NamePreviewDetails(row: selectedRow, isLoading: model.isLoading, errorMessage: model.errorMessage)
            Divider()
            HStack(spacing: 16) {
                if model.usesScanOnlyEvidence {
                    Label("This volume could not be verified. Preview uses the scan only and may miss conflicts.",
                          systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(.orange)
                } else {
                    Text("Confirm metadata, then choose Review Changes… to review and recheck files before applying changes.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("closeNamePreview")
            }
            .padding(20)
        }
        .frame(minWidth: 820, idealWidth: 1000, minHeight: 620, idealHeight: 720)
        .onExitCommand { dismiss() }
        .onChange(of: model.isLoading, initial: true) { _, isLoading in
            guard !isLoading else { return }
            if !model.rows.contains(where: { $0.id == selectedID }) {
                selectedID = model.rows.first?.id
            }
        }
    }
}

@MainActor
private struct NamePreviewHeader: View {
    @Bindable var model: NamePreviewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Preview Names").font(.title2.bold())
            Text(model.folderName)
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(model.folderName)
            Text("Try filename styles using a snapshot of included files and their companions, across every workspace filter. Filename hints are provisional.")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack(spacing: 18) {
                Picker("Preview Format", selection: $model.format) {
                    ForEach(NamePreviewFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }
                .pickerStyle(.menu)
                .fixedSize()
                .accessibilityIdentifier("namePreviewFormat")
                Text("Saved style: \(model.currentProfileName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(model.sourceFileCount) included files")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Text(model.format == .tvNumbersOnly
                 ? "TV episodes use series and episode numbers only. Movie and music formats keep the saved style."
                 : "Changing the preview format leaves files and saved naming settings unchanged.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(height: 28, alignment: .topLeading)
            if model.hasDestination {
                Text("This preview keeps the selected destination layout. Changing the preview format only changes filenames.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !model.plannedDirectoryPaths.isEmpty {
                DisclosureGroup("\(model.plannedDirectoryPaths.count) new folders — preview creates nothing") {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(model.plannedDirectoryPaths, id: \.self) { path in
                                Text(path).textSelection(.enabled)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(.caption.monospaced())
                    .frame(maxHeight: 76)
                }
                .accessibilityIdentifier("namePreviewPlannedDirectories")
            }
        }
        .padding(20)
    }
}

@MainActor
private struct NamePreviewTable: View {
    let model: NamePreviewModel
    @Binding var selection: UUID?

    private var rows: [ReadOnlyNamePreviewRow] { model.rows }
    private var isLoading: Bool { model.isLoading }
    private var errorMessage: String? { model.errorMessage }

    var body: some View {
        Table(rows, selection: $selection) {
            TableColumn("Current Name") { row in
                Label(row.file.leafName, systemImage: row.file.kind == .sidecar ? "captions.bubble" : (row.file.kind == .audio ? "music.note" : "film"))
                    .font(.system(.callout, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(model.currentPath(for: row))
                    .accessibilityLabel(row.file.leafName)
            }
            .width(min: 180, ideal: 280)
            TableColumn("New Name") { row in
                Text(row.proposedName ?? "No Proposal")
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(row.proposedName == nil ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(model.proposedPath(for: row) ?? row.issues.first ?? "No proposed filename")
                    .accessibilityLabel(row.proposedName ?? "No proposed filename")
            }
            .width(min: 180, ideal: 280)
            TableColumn("Status") { row in
                NamePreviewRowStatus(usesFilenameHints: row.usesFilenameHints, hasIssues: !row.issues.isEmpty,
                    isUnchanged: row.isUnchanged == true)
                    .help(row.issues.joined(separator: "\n"))
            }
            .width(min: 145, ideal: 165)
            TableColumn("Destination") { row in
                let folder = model.proposedPath(for: row).map { ($0 as NSString).deletingLastPathComponent }
                Text(folder ?? "No Proposal")
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(folder ?? "No proposed destination")
            }
            .width(min: 95, ideal: 145)
        }
        .disabled(isLoading)
        .overlay {
            if isLoading {
                ProgressView("Updating preview…")
                    .padding(20)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            } else if rows.isEmpty {
                ContentUnavailableView {
                    Label(errorMessage == nil ? "No Included Files" : "Preview Unavailable", systemImage: errorMessage == nil ? "doc.on.doc" : "exclamationmark.triangle")
                } description: {
                    Text(errorMessage ?? "Check files in the workspace, then open Preview Names again.")
                }
            }
        }
        .accessibilityIdentifier("namePreviewTable")
    }
}

private struct NamePreviewRowStatus: View {
    let usesFilenameHints: Bool
    let hasIssues: Bool
    let isUnchanged: Bool

    var body: some View {
        Label(hasIssues ? "Needs Attention" : (isUnchanged ? "Unchanged" : (usesFilenameHints ? "Filename Hints" : "Selected Metadata")),
              systemImage: hasIssues ? "exclamationmark.triangle" : (usesFilenameHints ? "questionmark.circle" : "text.alignleft"))
            .font(.caption)
            .foregroundStyle(hasIssues ? Color.orange : Color.secondary)
            .lineLimit(1)
    }
}

private struct NamePreviewDetails: View {
    let row: ReadOnlyNamePreviewRow?
    let isLoading: Bool
    let errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                } else if isLoading {
                    Text("Recalculating names for the selected preview format…")
                        .foregroundStyle(.secondary)
                } else if let row {
                    if row.usesFilenameHints {
                        Label("Based on filename hints. Confirm the title and numbering before renaming.", systemImage: "questionmark.circle")
                            .foregroundStyle(.secondary)
                    } else {
                        Label("Uses selected metadata. The final review still checks whether each file can be renamed.", systemImage: "info.circle")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(row.issues, id: \.self) { issue in
                        Label(issue, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                } else {
                    Text("Select a file to read both complete names and any missing metadata.")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.callout)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .frame(height: 88)
        .accessibilityIdentifier("namePreviewDetails")
    }
}
