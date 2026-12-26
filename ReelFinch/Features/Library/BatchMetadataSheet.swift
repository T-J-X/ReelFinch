import SwiftUI
import ReelFinchDomain

@MainActor
struct BatchMetadataSheet: View {
    @Bindable var model: BatchMetadataModel
    let library: LibraryModel
    @Environment(\.dismiss) private var dismiss
    @State private var selectedID: UUID?
    @State private var confirmationError: String?
    @State private var editorMode = BatchMetadataEditorMode.shared

    var body: some View {
        let selectedRow = model.rows.first { $0.id == selectedID }
        let currentPath = selectedRow.flatMap { previewRow in
            model.originalRows.first(where: { $0.id == previewRow.id }).map { library.currentPath(for: $0) }
        }
        VStack(alignment: .leading, spacing: 0) {
            BatchMetadataHeader(fileCount: model.originalRows.count, kind: model.kind,
                individualCount: model.individualChangeCount)
            Divider()
            HStack(spacing: 0) {
                BatchMetadataEditors(model: model, row: selectedRow, currentPath: currentPath, mode: $editorMode)
                    .frame(width: 320)
                    .disabled(library.isBusy)
                Divider()
                VStack(spacing: 0) {
                    BatchMetadataTable(rows: model.rows, isLoading: model.isLoading, selection: $selectedID)
                        .frame(minHeight: 130)
                    Divider()
                    BatchMetadataSelectionActions(row: selectedRow, isLoading: model.isLoading,
                        isBusy: library.isBusy, correct: { editorMode = .individual })
                    BatchMetadataComparison(row: selectedRow, currentPath: currentPath, isLoading: model.isLoading)
                    Divider()
                    BatchMetadataIssues(row: selectedRow, issues: model.issues, errorMessage: confirmationError ?? model.errorMessage, isLoading: model.isLoading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                Toggle("I reviewed the proposed metadata for every file in this batch.", isOn: $model.userReviewed)
                    .disabled(model.isLoading || library.isBusy)
                    .accessibilityIdentifier("batchMetadataReviewed")
                HStack(spacing: 14) {
                    Button("Cancel", role: .cancel, action: cancel)
                        .keyboardShortcut(.cancelAction)
                    Text("Confirm saves the batch’s workspace metadata only. Files and embedded tags stay unchanged. Review Changes shows filenames and folders before Apply.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Button("Confirm Batch Metadata", action: confirm)
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(!model.canConfirm || library.isBusy)
                        .accessibilityIdentifier("confirmBatchMetadata")
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
        .frame(minWidth: 900, idealWidth: 1050, minHeight: 760, idealHeight: 820)
        .onChange(of: model.isLoading, initial: true) { _, isLoading in
            if isLoading {
                confirmationError = nil
            } else if !model.rows.contains(where: { $0.id == selectedID }) {
                selectedID = model.rows.first?.id
            }
        }
    }

    private func cancel() {
        library.dismissBatchMetadata()
        dismiss()
    }

    private func confirm() {
        confirmationError = library.confirmBatchMetadata()
        if confirmationError == nil { dismiss() }
    }
}

private struct BatchMetadataHeader: View {
    let fileCount: Int
    let kind: MediaKind
    let individualCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Edit Metadata for \(fileCount) Files")
                    .font(.title2.bold())
                Spacer()
                Label {
                    Text(kindBadgeTitle)
                } icon: {
                    Image(systemName: kind == .music ? "music.note" : (kind == .episode ? "tv" : "film"))
                }
                .font(.caption.weight(.medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.secondary.opacity(0.12), in: Capsule())
            }
            Text("Shared changes apply to every file listed here. Select a row to review or correct that file, then review the complete batch.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Label {
                Text(kindTitle)
            } icon: {
                Image(systemName: kind == .music ? "music.note" : (kind == .episode ? "tv" : "film"))
            }
                .font(.caption)
                .foregroundStyle(.secondary)
            if individualCount > 0 {
                Text("Files with individual corrections: \(individualCount). Confirm the complete batch to save.")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.tint)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    private var kindBadgeTitle: LocalizedStringResource {
        switch kind {
        case .music: "Music"
        case .episode: "TV Episodes"
        default: "Movies"
        }
    }

    private var kindTitle: LocalizedStringResource {
        switch kind {
        case .music: "Music · track numbers stay attached to their files"
        case .episode: "TV episodes · episode numbers and titles stay attached to their files"
        default: "Movies · split-part numbers stay attached to their files"
        }
    }
}

private enum BatchMetadataEditorMode {
    case shared, individual
}

@MainActor
private struct BatchMetadataEditors: View {
    @Bindable var model: BatchMetadataModel
    let row: BatchMetadataPreviewRow?
    let currentPath: String?
    @Binding var mode: BatchMetadataEditorMode

    var body: some View {
        VStack(spacing: 0) {
            Picker("Edit Metadata", selection: $mode) {
                Text("Shared").tag(BatchMetadataEditorMode.shared)
                Text("Per File").tag(BatchMetadataEditorMode.individual)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .accessibilityIdentifier("batchEditorMode")
            if mode == .shared {
                BatchMetadataFields(model: model)
            } else if let row {
                BatchMetadataFileFields(draft: $model[draftFor: row.id], currentName: row.currentName,
                    currentPath: currentPath, hasChanges: row.hasIndividualChanges,
                    sharedTitle: model[actionFor: .title], sharedDisc: model[actionFor: .disc],
                    sharedDiscCount: model[actionFor: .discCount],
                    reset: { model.resetIndividualChanges(for: row.id) })
                    .id(row.id)
            } else {
                ContentUnavailableView("Select a File", systemImage: "text.magnifyingglass",
                    description: Text("Choose a row in the review to correct its own numbering and titles."))
            }
        }
    }
}

@MainActor
private struct BatchMetadataFields: View {
    @Bindable var model: BatchMetadataModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text("Keep preserves each file’s value. Set applies one value to every file in this batch. Clear removes the value.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                ForEach(model.fields, id: \.self) { field in
                    BatchMetadataFieldEditor(field: field, kind: model.kind,
                        action: $model[actionFor: field], value: $model[valueFor: field])
                }
                Text("Choose Per File to correct episode numbers and titles, music tracks, discs and titles, or movie parts. Shared Set/Clear runs after those corrections. Resolve every issue before confirming.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
        }
        .accessibilityIdentifier("batchMetadataFields")
    }
}

private struct BatchMetadataFileFields: View {
    @Binding var draft: ManualMetadataDraft
    let currentName: String
    let currentPath: String?
    let hasChanges: Bool
    let sharedTitle: BatchFieldAction
    let sharedDisc: BatchFieldAction
    let sharedDiscCount: BatchFieldAction
    let reset: () -> Void

    var body: some View {
        Form {
            Section {
                Text(currentName)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if let currentPath {
                    Text("Source Path")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(currentPath)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .help(currentPath)
                        .accessibilityIdentifier("batchIndividualSourcePath")
                }
                Text("Only this file changes here. Shared Set/Clear is applied afterward; choose Keep for a field you want to correct individually.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Selected File")
            }
            Section {
                switch draft.kind {
                case .episode:
                    BatchEpisodeCorrections(episodes: $draft.episodes, titles: $draft.episodeTitles,
                        numbers: (try? draft.episodeNumbers()) ?? [])
                case .music:
                    BatchMusicCorrections(title: $draft.title, track: $draft.track, disc: $draft.disc,
                        discCount: $draft.discCount, sharedTitle: sharedTitle,
                        sharedDisc: sharedDisc, sharedDiscCount: sharedDiscCount)
                default:
                    TextField("Part Number", text: $draft.part, prompt: Text("Empty for a whole movie"))
                        .help("An explicit part of this movie, never an automatically assigned sequence.")
                        .accessibilityIdentifier("batchIndividualPart")
                    Text("A part is a segment of one movie. Leave it empty to remove an incorrect split-part hint.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Individual Corrections")
            }
            Section {
                Button("Reset This File’s Corrections", action: reset)
                    .disabled(!hasChanges)
                    .help("Restore this file’s original values. Shared changes still apply.")
                    .accessibilityIdentifier("batchResetIndividual")
                Text("Numbering is never assigned automatically. All changes remain drafts until you confirm the complete batch.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .accessibilityIdentifier("batchIndividualFields")
    }
}

private struct BatchEpisodeCorrections: View {
    @Binding var episodes: String
    @Binding var titles: [Int: String]
    let numbers: [Int]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Episodes", text: $episodes, prompt: Text("e.g. 2 or 2, 3"))
                .help("Enter this file’s actual episode numbers. Titles remain attached to their numbers.")
                .accessibilityIdentifier("batchIndividualEpisodes")
            ForEach(numbers, id: \.self) { number in
                TextField("Episode \(number) Title", text: Binding(get: { titles[number] ?? "" }, set: { titles[number] = $0 }))
                    .accessibilityIdentifier("batchIndividualEpisodeTitle-\(number)")
            }
            Text("Changing a number does not move its title to the new number. Enter the new episode’s title explicitly. Anime numbering changes require renewed mapping review.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct BatchMusicCorrections: View {
    @Binding var title: String
    @Binding var track: String
    @Binding var disc: String
    @Binding var discCount: String
    let sharedTitle: BatchFieldAction
    let sharedDisc: BatchFieldAction
    let sharedDiscCount: BatchFieldAction

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Track Title", text: $title)
                .disabled(sharedTitle != .keep)
                .help("Choose Keep for the shared Track Title to edit this file’s own title.")
                .accessibilityIdentifier("batchIndividualTitle")
            TextField("Track Number", text: $track, prompt: Text("Unknown if empty"))
                .help("This file’s position on its disc. No sequence is assigned.")
                .accessibilityIdentifier("batchIndividualTrack")
            TextField("Disc Number", text: $disc, prompt: Text("Unknown if empty"))
                .disabled(sharedDisc != .keep)
                .help("Choose Keep for the shared Disc Number to edit this file’s own disc.")
                .accessibilityIdentifier("batchIndividualDisc")
            TextField("Total Discs", text: $discCount, prompt: Text("Unknown if empty"))
                .disabled(sharedDiscCount != .keep)
                .help("Choose Keep for shared Total Discs to edit this file’s own value.")
                .accessibilityIdentifier("batchIndividualDiscCount")
            if sharedTitle != .keep || sharedDisc != .keep || sharedDiscCount != .keep {
                Label("Some fields use shared Set/Clear. Their final values appear in Proposed Metadata.", systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("Leave unknown positions empty. Saved metadata guides naming; embedded music tags stay unchanged.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct BatchMetadataSelectionActions: View {
    let row: BatchMetadataPreviewRow?
    let isLoading: Bool
    let isBusy: Bool
    let correct: () -> Void

    var body: some View {
        HStack {
            Text("Review Selected File")
                .font(.caption.weight(.medium))
            Spacer()
            Button("Correct This File", systemImage: "pencil", action: correct)
                .disabled(row == nil || isLoading || isBusy)
                .help("Edit this file’s individual numbering or title without changing other files.")
                .accessibilityIdentifier("batchCorrectFile")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

private struct BatchMetadataFieldEditor: View {
    let field: BatchMetadataField
    let kind: MediaKind
    @Binding var action: BatchFieldAction
    @Binding var value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.weight(.medium))
            Picker(selection: $action) {
                ForEach(BatchFieldAction.allCases) { option in
                    Text(option.title).tag(option)
                }
            } label: {
                Text(title)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityIdentifier("batchMode-\(field.rawValue)")
            TextField("Value", text: $value, prompt: Text("Shared value for this batch"))
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .disabled(action != .set)
                .accessibilityLabel(Text(title))
                .accessibilityHint("Choose Set before entering a shared value.")
                .accessibilityIdentifier("batchValue-\(field.rawValue)")
        }
    }

    private var title: LocalizedStringResource {
        switch field {
        case .title:
            switch kind {
            case .episode: "Series Title"
            case .music: "Track Title"
            default: "Movie Title"
            }
        case .year: kind == .episode ? "Series Premiere Year" : "Release Year"
        case .season: "Season"
        case .edition: "Edition"
        case .artist: "Artist"
        case .album: "Album"
        case .albumArtist: "Album Artist"
        case .disc: "Disc Number"
        case .discCount: "Total Discs"
        }
    }
}

private struct BatchMetadataTable: View {
    let rows: [BatchMetadataPreviewRow]
    let isLoading: Bool
    @Binding var selection: UUID?

    var body: some View {
        Table(rows, selection: $selection) {
            TableColumn("File") { row in
                Text(row.currentName)
                    .font(.system(.caption, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(row.currentName)
            }
            .width(min: 120, ideal: 175)
            TableColumn("Current Metadata") { row in
                Text(row.currentMetadata)
                    .lineLimit(1)
                    .help(row.currentMetadata)
            }
            .width(min: 125, ideal: 185)
            TableColumn("Proposed Metadata") { row in
                Text(row.proposedMetadata)
                    .lineLimit(1)
                    .help(row.proposedMetadata)
            }
            .width(min: 125, ideal: 185)
            TableColumn("Status") { row in
                Label(row.issues.isEmpty ? (row.hasIndividualChanges ? "Edited" : "Review") : "Needs Attention",
                    systemImage: row.issues.isEmpty ? (row.hasIndividualChanges ? "pencil" : "text.magnifyingglass") : "exclamationmark.triangle")
                    .foregroundStyle(row.issues.isEmpty ? (row.hasIndividualChanges ? Color.accentColor : Color.secondary) : Color.orange)
                    .lineLimit(1)
                    .help(row.issues.isEmpty ? "Review this file’s proposed metadata" : row.issues.joined(separator: "\n"))
            }
            .width(min: 95, ideal: 125)
        }
        .font(.caption)
        .disabled(isLoading)
        .overlay {
            if isLoading {
                ProgressView("Updating metadata review…")
                    .padding(16)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .accessibilityIdentifier("batchMetadataTable")
    }
}

private struct BatchMetadataComparison: View {
    let row: BatchMetadataPreviewRow?
    let currentPath: String?
    let isLoading: Bool

    var body: some View {
        GeometryReader { geometry in
            let paneWidth = max(0, (geometry.size.width - 36) / 2)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(row?.currentName ?? "Select a file to review its metadata")
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    if let currentPath {
                        Text("Source Path")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(currentPath)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .help(currentPath)
                            .accessibilityIdentifier("batchComparisonSourcePath")
                    }
                    if let row {
                        Text("Original Source: \(row.provenance)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(alignment: .top, spacing: 12) {
                        BatchMetadataPane(title: "Current Metadata", value: row?.currentMetadata ?? "Current values appear here")
                            .frame(width: paneWidth, alignment: .topLeading)
                        BatchMetadataPane(title: "Proposed Metadata", value: isLoading ? "Updating metadata review…" : (row?.proposedMetadata ?? "Proposed values appear here"))
                            .frame(width: paneWidth, alignment: .topLeading)
                    }
                }
                .padding(12)
                .frame(width: geometry.size.width, alignment: .leading)
            }
        }
        // Keep the comparison host stable while selection and wrapped metadata change.
        .frame(height: 190)
        .background(.bar)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("batchMetadataComparison")
    }
}

private struct BatchMetadataPane: View {
    let title: LocalizedStringResource
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(10)
        .background(.background, in: RoundedRectangle(cornerRadius: 6))
    }
}

private struct BatchMetadataIssues: View {
    let row: BatchMetadataPreviewRow?
    let issues: [String]
    let errorMessage: String?
    let isLoading: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
                if !isLoading {
                    ForEach(issues, id: \.self) { issue in
                        Label(issue, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                    if let row {
                        if row.usesFilenameHints {
                            Text("This file starts from filename hints. Confirm its title and numbering as part of this review.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(row.issues, id: \.self) { issue in
                            Label(issue, systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }
            .font(.caption)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
        }
        .frame(height: 76)
        .accessibilityIdentifier("batchMetadataIssues")
    }
}
