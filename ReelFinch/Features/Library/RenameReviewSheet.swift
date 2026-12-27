import SwiftUI
import ReelFinchDomain

@MainActor
struct RenameReviewSheet: View {
    let model: LibraryModel
    var onInspectFile: () -> Void = {}
    @State private var selectedID: UUID?
    @State private var metadataEvidencePresented = false

    var body: some View {
        let selectedRow = model.previewRow(for: selectedID)
        let changes = model.previewChanges
        VStack(alignment: .leading, spacing: 0) {
            RenameReviewHeader(title: model.previewTitle, fileCount: model.previewRows.count,
                changes: changes, isUndo: model.previewIsUndo, isRecovery: model.previewIsRecovery,
                isReconciliationOnly: model.previewIsRecovery && changes?.changed == 0 &&
                    model.previewPlannedDirectoryPaths.isEmpty && model.previewIssues.isEmpty)
            Divider()
            if !model.previewPlannedDirectoryPaths.isEmpty {
                PlannedDirectoryReview(paths: model.previewPlannedDirectoryPaths)
                Divider()
            }
            Table(model.previewRows, selection: $selectedID) {
                TableColumn("Current Name") { row in
                    Label(row.originalName, systemImage: row.isSidecar ? "captions.bubble" : (row.isMusic ? "music.note" : "film"))
                        .font(.system(.callout, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(row.currentPath)
                        .textSelection(.enabled)
                        .accessibilityLabel(row.originalName)
                }
                .width(min: 170, ideal: 270)
                TableColumn("New Name") { row in
                    Text(row.proposedName)
                        .font(.system(.callout, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(row.newPath)
                        .textSelection(.enabled)
                        .accessibilityLabel(row.proposedName)
                }
                .width(min: 170, ideal: 270)
                TableColumn("Change") { row in
                    ReviewChangeIndicator(changesName: row.changesName, changesDirectory: row.changesDirectory)
                }
                .width(115)
                TableColumn("Current Path") { row in
                    Text(row.currentPath)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .help(row.currentPath)
                        .accessibilityLabel(row.currentPath)
                }
                .width(min: 100, ideal: 190)
                TableColumn("New Path") { row in
                    Text(row.newPath)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .help(row.newPath)
                        .accessibilityLabel(row.newPath)
                }
                .width(min: 100, ideal: 190)
            }
            .accessibilityIdentifier("reviewTable")
            Divider()
            RenameLocationComparisonPanel(row: selectedRow, metadataEvidencePresented: $metadataEvidencePresented)
                .accessibilityIdentifier("reviewComparison")
            if !model.previewIssues.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        if model.previewIsUndo {
                            Text("Undo is blocked. Resolve these issues before restoring files.")
                                .fontWeight(.medium)
                        } else if model.previewIsRecovery {
                            Text("Recovery is blocked. Resolve these issues before continuing.")
                                .fontWeight(.medium)
                        } else {
                            Text("Resolve these issues before applying changes.")
                                .fontWeight(.medium)
                        }
                        Text("Back returns to the workspace without applying this plan. Review metadata, destination or access as directed, then open a new review.")
                            .foregroundStyle(.secondary)
                        ForEach(model.previewIssueDetails) { issue in
                            ReviewIssueCard(issue: issue, canInspect: model.canInspectReviewIssue(issue)) {
                                model.inspectReviewIssue(issue)
                                onInspectFile()
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.callout)
                .padding()
                .frame(maxHeight: 160)
            }
            Divider()
            HStack(spacing: 14) {
                if model.isApplying {
                    ProgressView().controlSize(.small)
                    Text(model.statusMessage)
                    Spacer()
                    Button("Stop After Current Group", action: model.cancelWork)
                        .help("Finish the current group safely, then stop. Completed changes and created folders remain recorded in History.")
                } else {
                    Button("Back", action: dismissReview)
                        .keyboardShortcut(metadataEvidencePresented ? nil : .cancelAction)
                        .disabled(metadataEvidencePresented)
                        .accessibilityIdentifier("reviewBack")
                    Spacer()
                    Text("\(model.previewRows.count) files")
                        .foregroundStyle(.secondary)
                    Button(actionTitle(changes: changes), action: model.applyPreview)
                        .buttonStyle(.borderedProminent)
                        .disabled(!model.canApplyPreview)
                        .accessibilityIdentifier("renameFiles")
                }
            }
            .padding(20)
        }
        .frame(minWidth: 800, idealWidth: 920, minHeight: 650, idealHeight: 750)
        .interactiveDismissDisabled(model.isApplying || metadataEvidencePresented)
        .onAppear { selectedID = model.previewRows.first?.id }
    }

    private func dismissReview() {
        guard !metadataEvidencePresented else { return }
        model.dismissPreview()
    }

    private func actionTitle(changes: ReviewedFileChanges?) -> String {
        guard let changes, changes.changed > 0 else { return model.previewActionTitle }
        return String(localized: changes.actionTitle(isUndo: model.previewIsUndo))
    }
}

private struct ReviewIssueCard: View {
    let issue: ReviewIssueRow
    let canInspect: Bool
    let inspect: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top) {
                Label(issue.fileName ?? String(localized: "Whole Plan"), systemImage: "exclamationmark.triangle")
                    .fontWeight(.medium)
                    .foregroundStyle(.orange)
                    .textSelection(.enabled)
                Spacer()
                if canInspect {
                    Button("Show in Workspace", action: inspect)
                        .controlSize(.small)
                        .help("Return to this file without applying the plan. Correct the metadata or destination, then review again.")
                }
            }
            Text(issue.message).textSelection(.enabled)
            if let path = issue.currentPath {
                Text(path)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("reviewIssueSourcePath")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .contain)
    }
}

private struct RenameReviewHeader: View {
    let title: String
    let fileCount: Int
    let changes: ReviewedFileChanges?
    let isUndo: Bool
    let isRecovery: Bool
    let isReconciliationOnly: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(.title2.bold())
            Text("Review all \(fileCount) files, including the listed companions. Select a row to compare complete current and new filenames and paths, then use Metadata Source… to inspect its retained metadata. Workspace filters do not limit this list.")
                .foregroundStyle(.secondary)
            if let changes {
                Text("\(changes.renameOnly) rename only · \(changes.moveOnly) move only · \(changes.renameAndMove) rename and move · \(changes.unchanged) unchanged")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("reviewChangeSummary")
            }
            if isUndo {
                Text("Undo is a new validated operation. Changed files, occupied original paths or expired folder access can block it. Created folders remain in place.")
                    .font(.callout).foregroundStyle(.secondary)
            } else if isReconciliationOnly {
                Text("No further filename or location changes are proposed. Confirm Reconciliation records the checked recovery result. Any previously created folders remain in place.")
                    .font(.callout).foregroundStyle(.secondary)
            } else if isRecovery {
                Text("Recovery prepared these next steps from checked file identities. Review the paths carefully; completed changes and created folders can remain after an interruption.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Label("Existing files will never be replaced.", systemImage: "lock.shield")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(24)
    }
}

private struct PlannedDirectoryReview: View {
    let paths: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("\(paths.count) New Folders in This Review")
                .font(.callout.bold())
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(paths, id: \.self) { path in
                        Label(path, systemImage: "folder.badge.plus")
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 76)
            Text("Applying this plan creates only these reviewed folders. If a planned folder appears before creation, the operation stops for review. Undo leaves created folders in place.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 10)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reviewPlannedDirectories")
    }
}

struct ReviewChangeIndicator: View {
    let changesName: Bool
    let changesDirectory: Bool
    var hasProposal = true

    var body: some View {
        Label(title, systemImage: !hasProposal ? "questionmark.circle" : (changesDirectory ? "folder" : (changesName ? "arrow.right.circle" : "equal.circle")))
            .font(.caption)
            .foregroundStyle(indicatorColor)
            .accessibilityLabel(Text(title))
    }

    private var indicatorColor: Color {
        guard hasProposal else { return .secondary }
        if changesDirectory { return .accentColor }
        return changesName ? .accentColor : .secondary
    }

    private var title: LocalizedStringKey {
        guard hasProposal else { return "No Proposal" }
        if changesDirectory { return changesName ? "Rename & Move" : "Move" }
        return changesName ? "Rename" : "Unchanged"
    }
}

struct RenameLocationComparisonPanel: View {
    let row: ReviewRow?
    var isHistory = false
    var metadataEvidencePresented: Binding<Bool>? = nil

    var body: some View {
        FileLocationComparisonPanel(currentName: row?.originalName, newName: row?.proposedName,
            currentPath: row?.currentPath, newPath: row?.newPath, isSidecar: row?.isSidecar ?? false,
            changesDirectory: row?.changesDirectory, isHistory: isHistory, lastRecordedPath: row?.lastRecordedPath,
            showsMetadataEvidence: true, retainedMetadata: row?.metadata, metadataOverrides: row?.metadataOverrides ?? [],
            metadataEvidencePresented: metadataEvidencePresented)
    }
}

private struct FrozenMetadataEvidenceButton: View {
    let metadata: MetadataSelection?
    let overrides: [ReviewedMetadataOverride]
    let fileName: String?
    let isSidecar: Bool
    let isHistory: Bool
    var metadataEvidencePresented: Binding<Bool>? = nil
    @State private var localIsPresented = false

    var body: some View {
        Button("Metadata Source…", systemImage: "info.circle") { presentation.wrappedValue = true }
            .controlSize(.small)
            .disabled(fileName == nil)
            .help("Read the selected entry's retained metadata, exact catalog identity and reviewed edits without changing the plan.")
            .accessibilityIdentifier("frozenMetadataSource")
            .popover(isPresented: presentation) {
                FrozenMetadataEvidenceView(metadata: metadata, overrides: overrides,
                    fileName: fileName ?? "", isSidecar: isSidecar, isHistory: isHistory,
                    onClose: { presentation.wrappedValue = false })
            }
    }

    private var presentation: Binding<Bool> {
        metadataEvidencePresented ?? $localIsPresented
    }
}

private struct FrozenMetadataEvidenceView: View {
    let metadata: MetadataSelection?
    let overrides: [ReviewedMetadataOverride]
    let fileName: String
    let isSidecar: Bool
    let isHistory: Bool
    let onClose: () -> Void
    @FocusState private var isCloseFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title)
                    .font(.headline)
                Spacer()
                Button("Close", systemImage: "xmark", action: onClose)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                    .focused($isCloseFocused)
                    .accessibilityLabel("Close Metadata Details")
                    .accessibilityIdentifier("closeFrozenMetadataEvidence")
                    .help("Close these details and keep the frozen review or History open.")
            }
            .padding(20)
            Divider()
            ScrollView(.vertical) {
                FrozenMetadataEvidenceContent(metadata: metadata, overrides: overrides,
                    fileName: fileName, isSidecar: isSidecar)
            }
        }
        .frame(width: 440, height: 460)
        .defaultFocus($isCloseFocused, true, priority: .userInitiated)
        .onAppear { isCloseFocused = true }
        .onKeyPress(.escape, phases: .down) { _ in
            onClose()
            return .handled
        }
        .onExitCommand(perform: onClose)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("frozenMetadataEvidence")
    }

    private var title: LocalizedStringResource {
        isHistory ? "Recorded Metadata Source" : "Reviewed Metadata Source"
    }
}

private struct FrozenMetadataEvidenceContent: View {
    let metadata: MetadataSelection?
    let overrides: [ReviewedMetadataOverride]
    let fileName: String
    let isSidecar: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(fileName)
                .font(.callout.monospaced())
                .fixedSize(horizontal: false, vertical: true)
            Text("This evidence belongs to the selected frozen entry. Current workspace metadata and provider preferences do not replace it.")
                .foregroundStyle(.secondary)
            if let metadata {
                if isSidecar {
                    Text("This companion retains the primary video's naming metadata; it is not a separate catalog match for the subtitle file.")
                        .foregroundStyle(.secondary)
                }
                FrozenMetadataSource(provenance: metadata.provenance, music: metadata.music,
                    confirmed: metadata.confirmed, language: metadata.language,
                    actualTitleLanguage: metadata.actualTitleLanguage, catalogURL: metadata.catalogURL)
                Divider()
                FrozenMetadataValues(metadata: metadata)
                Divider()
                FrozenMetadataOverrides(overrides: overrides)
                Divider()
                Text("Catalog identity and episode order are separate from Standard, Plex, Jellyfin or Custom filename styles. A filename alone does not prove server identification; music also depends on existing embedded tags. ReelFinch does not change tags or server settings.")
                    .foregroundStyle(.secondary)
            } else {
                Text("No metadata evidence was retained for this entry. Older records and some recovery entries can omit it. The recorded filenames and paths do not establish a catalog match or reviewed episode order.")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("frozenMetadataUnavailable")
            }
        }
        .font(.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
        .padding(20)
    }
}

private struct FrozenMetadataSource: View {
    let provenance: MetadataProvenance
    let music: MusicMetadata?
    let confirmed: Bool
    let language: String
    let actualTitleLanguage: String?
    let catalogURL: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Metadata Provenance").fontWeight(.semibold)
            switch provenance {
            case .manual(let selectionID, let revision):
                LabeledContent("Source") { Text("Manual Metadata") }
                FrozenMetadataField(label: "Manual Selection ID", value: selectionID.uuidString)
                LabeledContent("Manual Revision") { Text(revision, format: .number) }
                Text("Manually supplied metadata has no catalog identity.")
                    .foregroundStyle(.secondary)
            case .catalog(let identity, let retrievedAt):
                CatalogRecordDetails(identity: identity, music: music, showsMusicPositions: false)
                LabeledContent("Retrieved") {
                    Text(retrievedAt, format: .dateTime.year().month().day().hour().minute().second())
                }
                if let catalogURL {
                    Link("View Retained Catalog Record", destination: catalogURL)
                }
            }
            LabeledContent("Metadata Confirmation") {
                if confirmed { Text("Reviewed") }
                else { Text("Not Confirmed") }
            }
            FrozenMetadataField(label: "Requested Language", value: language)
            FrozenMetadataField(label: "Title Language", value: actualTitleLanguage)
        }
    }
}

private struct FrozenMetadataValues: View {
    let metadata: MetadataSelection

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Retained Metadata Values").fontWeight(.semibold)
            FrozenMetadataField(label: metadata.kind == .episode || metadata.kind == .series ? "Target Series" : "Title",
                value: metadata.title)
            FrozenMetadataField(label: "Year", value: metadata.year.map(String.init))
            if metadata.kind == .episode {
                FrozenEpisodeEvidence(metadata: metadata)
            } else if metadata.kind == .music {
                FrozenMetadataField(label: "Artist", value: metadata.music?.artist)
                FrozenMetadataField(label: "Album", value: metadata.music?.album)
                FrozenMetadataField(label: "Album Artist", value: metadata.music?.albumArtist)
                FrozenMetadataField(label: "Track Number", value: metadata.music?.trackNumber.map(String.init))
                FrozenMetadataField(label: "Disc Number", value: metadata.music?.discNumber.map(String.init))
                FrozenMetadataField(label: "Total Discs", value: metadata.music?.discCount.map(String.init))
                FrozenMetadataField(label: "Retained Music Release ID", value: metadata.music?.releaseID)
            } else if metadata.kind == .movie {
                FrozenMetadataField(label: "Edition", value: metadata.edition)
                FrozenMetadataField(label: "Part", value: metadata.part.map(String.init))
            }
        }
    }
}

private struct FrozenEpisodeEvidence: View {
    let metadata: MetadataSelection

    var body: some View {
        let hasReviewedMapping = metadata.hasConfirmedAnimeSeasonMapping
        VStack(alignment: .leading, spacing: 7) {
            FrozenMetadataField(label: "Target Season", value: metadata.season.map(String.init))
            if let anime = metadata.anime {
                FrozenMetadataField(label: "MyAnimeList Source Episodes",
                    value: anime.sourceEpisodeNumbers.isEmpty ? nil : anime.sourceEpisodeNumbers.map(String.init).joined(separator: ", "))
                LabeledContent("Target Season Mapping") {
                    if hasReviewedMapping { Text("Reviewed Mapping Retained") }
                    else { Text("Complete Reviewed Mapping Not Retained") }
                }
                Text("Source numbers and IDs belong to the selected MyAnimeList entry. The target mapping does not establish TMDb or TheTVDB aired/DVD order, or a franchise-wide absolute sequence.")
                    .foregroundStyle(.secondary)
            } else {
                LabeledContent("Retained Episode Order") {
                    switch metadata.order {
                    case .aired: Text("Aired")
                    case .dvd: Text("DVD")
                    case .absolute: Text("Absolute")
                    }
                }
            }
            if metadata.episodes.isEmpty {
                Text("No episode details were retained.").foregroundStyle(.secondary)
            }
            // This immutable frozen sequence never filters, reorders or edits its
            // rows; positions also keep repeated historical episode numbers visible.
            ForEach(Array(metadata.episodes.enumerated()), id: \.offset) { index, episode in
                VStack(alignment: .leading, spacing: 4) {
                    if hasReviewedMapping, let anime = metadata.anime {
                        Text("MyAnimeList episode \(anime.sourceEpisodeNumbers[index]) → target episode \(episode.number)")
                            .fontWeight(.medium)
                    } else {
                        Text("Target Episode \(episode.number)").fontWeight(.medium)
                    }
                    FrozenMetadataField(label: "Retained Episode Title", value: episode.title)
                    if case .catalog = metadata.provenance {
                        FrozenMetadataField(label: "Retained Episode ID", value: episode.id)
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .accessibilityIdentifier("frozenEpisodeEvidence")
    }
}

private struct FrozenMetadataOverrides: View {
    let overrides: [ReviewedMetadataOverride]

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Retained Manual Edits").fontWeight(.semibold)
            if overrides.isEmpty {
                Text("No separate field overrides were retained.").foregroundStyle(.secondary)
            }
            ForEach(overrides) { override in
                VStack(alignment: .leading, spacing: 3) {
                    Text(override.label).foregroundStyle(.secondary)
                    if override.value.isEmpty {
                        Text("Cleared by You")
                    } else {
                        Text(override.value)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
        }
        .accessibilityIdentifier("frozenMetadataOverrides")
    }
}

private struct FrozenMetadataField: View {
    let label: LocalizedStringResource
    let value: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).foregroundStyle(.secondary)
            if let value, !value.isEmpty {
                Text(value)
            } else {
                Text("Unknown")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

struct FileLocationComparisonPanel: View {
    let currentName: String?
    let newName: String?
    let currentPath: String?
    let newPath: String?
    var isSidecar = false
    var unavailableReason: String? = nil
    var estimatedTarget = false
    var changesDirectory: Bool? = nil
    var isHistory = false
    var lastRecordedPath: String? = nil
    var showsMetadataEvidence = false
    var retainedMetadata: MetadataSelection? = nil
    var metadataOverrides: [ReviewedMetadataOverride] = []
    var metadataEvidencePresented: Binding<Bool>? = nil

    var body: some View {
        GeometryReader { geometry in
            let paneWidth = max(0, (geometry.size.width - 76) / 2)
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label(isSidecar ? "Subtitle Names and Paths" : "Name and Path Comparison",
                              systemImage: isSidecar ? "captions.bubble" : "rectangle.split.2x1")
                            .font(.headline)
                            .lineLimit(showsMetadataEvidence ? 1 : nil)
                            .truncationMode(.tail)
                        Spacer()
                        if showsMetadataEvidence {
                            FrozenMetadataEvidenceButton(metadata: retainedMetadata, overrides: metadataOverrides, fileName: currentName,
                                isSidecar: isSidecar, isHistory: isHistory, metadataEvidencePresented: metadataEvidencePresented)
                                .layoutPriority(1)
                        }
                        ReviewChangeIndicator(changesName: nameChanges, changesDirectory: folderChanges,
                                              hasProposal: newName != nil && newPath != nil)
                            .opacity(currentName == nil ? 0 : 1)
                            .accessibilityHidden(currentName == nil)
                            .accessibilityIdentifier("comparisonChangeIndicator")
                    }
                    HStack(alignment: .top, spacing: 12) {
                        ReviewLocationPane(nameLabel: isHistory ? "Original Name" : "Current Name",
                            name: currentName ?? "Select one file to compare its name and path",
                            pathLabel: "Source Path", path: currentPath ?? "The source path appears here",
                            emphasized: false, nameIdentifier: "currentComparisonName", pathIdentifier: "currentComparisonPath")
                            .frame(width: paneWidth, alignment: .topLeading)
                        Image(systemName: "arrow.right")
                            .foregroundStyle(.secondary)
                            .frame(width: 20)
                            .padding(.top, 28)
                            .accessibilityHidden(true)
                        ReviewLocationPane(nameLabel: isHistory ? "Planned Name" : "New Name",
                            name: newName ?? (currentName == nil ? "The new filename appears here" : (unavailableReason ?? "Choose a match or enter metadata")),
                            pathLabel: estimatedTarget ? "Estimated Target Path" : "Target Path", path: newPath ?? (currentName == nil ? "The target path appears here" : (unavailableReason ?? "A target path needs a valid filename proposal")),
                            emphasized: nameChanges || folderChanges,
                            nameIdentifier: "newComparisonName", pathIdentifier: "newComparisonPath")
                            .frame(width: paneWidth, alignment: .topLeading)
                    }
                    if isHistory {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Last Recorded Path")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(lastRecordedPath ?? "Select one file to read its recorded location")
                                .font(.system(.callout, design: .monospaced))
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("lastRecordedComparisonPath")
                        }
                    }
                }
                .padding(16)
                .frame(width: geometry.size.width, alignment: .leading)
            }
        }
        // Keep the AppKit hosting minimum stable while selection and wrapped paths change.
        .frame(height: 190)
        .background(.bar)
        .accessibilityElement(children: .contain)
    }

    private var nameChanges: Bool {
        guard let currentName, let newName else { return false }
        return !currentName.utf8.elementsEqual(newName.utf8)
    }

    private var folderChanges: Bool {
        if let changesDirectory { return changesDirectory }
        guard let currentPath, let newPath else { return false }
        let from = (currentPath as NSString).deletingLastPathComponent
        let to = (newPath as NSString).deletingLastPathComponent
        return !from.utf8.elementsEqual(to.utf8)
    }
}

private struct ReviewLocationPane: View {
    let nameLabel: LocalizedStringKey
    let name: String
    let pathLabel: LocalizedStringKey
    let path: String
    let emphasized: Bool
    let nameIdentifier: String
    let pathIdentifier: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(nameLabel)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(name)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(nameIdentifier)
            Text(pathLabel)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(path)
                .font(.system(.callout, design: .monospaced))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(pathIdentifier)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(10)
        .adaptiveGlass(in: RoundedRectangle(cornerRadius: 8), tint: emphasized ? Color.accentColor.opacity(0.12) : nil)
    }
}
