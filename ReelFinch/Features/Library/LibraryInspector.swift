import SwiftUI

@MainActor
struct LibraryInspector: View {
    let model: LibraryModel
    @Binding var editingRow: LibraryRow?
    @Binding var candidateRow: LibraryRow?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if model.selection.count > 1 {
                    Label("\(model.selection.count) Files Selected", systemImage: "doc.on.doc")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Text("Selection lets you inspect files. Inclusion determines which files enter the review.")
                        .foregroundStyle(.secondary)
                    Text("Include and Exclude affect every selected file, including files hidden by search or filters.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    InspectorActionRow {
                        Button("Include Selected") { model.includeSelection(true) }
                            .disabled(!model.canStartWorkspaceAction)
                        Button("Exclude Selected") { model.includeSelection(false) }
                            .disabled(!model.canStartWorkspaceAction)
                    }
                    if model.canBatchEdit {
                        Button(action: model.prepareBatchMetadata) {
                            Label("Batch Edit Selected…", systemImage: "pencil.and.list.clipboard")
                        }
                        .buttonStyle(.bordered)
                        .disabled(model.isBusy)
                        .help("Edit shared metadata for all selected files together")
                        .accessibilityIdentifier("inspectorBatchEdit")
                    }
                } else if let row = model.selectedRow {
                    InspectorFileHeader(model: model, row: row)
                    LocalPosterControls(model: model, row: row)
                        .id(row.id)
                    InspectorFileDetails(row: row, currentPath: model.currentPath(for: row))
                    if model.visibleRow(for: row.id) == nil {
                        Label("This selected file is hidden by the current search or filters. Its inclusion is unchanged.", systemImage: "line.3.horizontal.decrease.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("selectedFileHiddenByFilters")
                    }
                    Toggle("Include in Rename Review", isOn: Binding(
                        get: { model.isIncluded(row.id) },
                        set: { model.setIncluded($0, for: [row], requiringSelection: true) }
                    ))
                        .disabled(!model.canStartWorkspaceAction || row.statusKind == .skipped)
                        .help("Included files enter the review even when hidden by a filter.")
                    Divider()
                    InspectorMatchDetails(row: row)
                        .labeledContentStyle(InspectorFactStyle())
                    InspectorMetadataSource(row: row)
                        .labeledContentStyle(InspectorFactStyle())
                    Divider()
                    InspectorMetadataActions(model: model, row: row, editingRow: $editingRow, candidateRow: $candidateRow)
                    if row.metadata?.anime != nil {
                        Button("Review Anime Mapping…") { model.prepareAnimeMapping(row) }
                            .disabled(!model.canStartWorkspaceAction)
                            .help("Starts from the original MyAnimeList catalog evidence and requires a new review of target title, year, season and episodes.")
                            .accessibilityIdentifier("reviewAnimeMapping")
                    } else if row.canResetToProvider {
                        Button("Reset to Provider Metadata") { model.resetToProvider(row) }
                            .disabled(!model.canStartWorkspaceAction)
                            .accessibilityIdentifier("resetToProvider")
                    }
                    if !row.sidecarNames.isEmpty {
                        Divider()
                        InspectorSidecars(names: row.sidecarNames, isIncluded: model.isIncluded(row.id))
                    }
                    Divider()
                    InspectorNamingDetails(settings: model.settings, isMusic: row.isMusic)
                } else {
                    Label("File Details", systemImage: "info.circle")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Text("Select a movie, TV episode, or music file to compare names and review its metadata. Check files to include them in the rename review.")
                        .foregroundStyle(.secondary)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("fileInspector")
    }
}

private struct InspectorActionRow<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { content() }
            VStack(alignment: .leading, spacing: 8) { content() }
        }
    }
}

private struct InspectorFactStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                configuration.label.foregroundStyle(.secondary)
                Spacer(minLength: 0)
                configuration.content
            }
            VStack(alignment: .leading, spacing: 3) {
                configuration.label.foregroundStyle(.secondary)
                configuration.content
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

@MainActor
private struct InspectorFileHeader: View {
    let model: LibraryModel
    let row: LibraryRow

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            InspectorArtwork(model: model, row: row)
            VStack(alignment: .leading, spacing: 5) {
                Label(row.kindLabel, systemImage: row.mediaSymbol)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                if let metadata = row.metadata, metadata.kind == .movie || metadata.kind == .episode {
                    // The full, selectable title is in the metadata fields below the comparison.
                    Text(metadata.title)
                        .font(.body.weight(.medium))
                        .lineLimit(3)
                        .help(metadata.title)
                    if case .catalog = metadata.provenance {
                        Text(row.matchLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if row.statusKind == .needsReview || row.proposedName != nil {
                    Label(row.status, systemImage: row.statusKind.symbol)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct InspectorFileDetails: View {
    let row: LibraryRow
    let currentPath: String

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            FilenameChangeView(currentName: row.currentName, proposedName: row.proposedName, unavailableReason: row.statusKind == .needsReview ? nil : row.status)
            if !row.relativeFolder.isEmpty {
                Label(row.relativeFolder, systemImage: "folder")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Source Path")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(action: {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(currentPath, forType: .string)
                    }) {
                        Label("Copy", systemImage: "doc.on.doc")
                            .labelStyle(.iconOnly)
                            .font(.caption2)
                    }
                    .buttonStyle(.plain)
                    .help("Copy source path to clipboard")
                    .accessibilityLabel("Copy source path")
                    .accessibilityIdentifier("copySourcePath")
                }
                Text(currentPath)
                    .font(.system(.caption, design: .monospaced))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("inspectorSourcePath")
            }
        }
    }
}

private struct InspectorMatchDetails: View {
    let row: LibraryRow

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Metadata")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if (row.metadata?.kind ?? row.parsed.kind) == .episode {
                InspectorMetadataField(title: "Series", value: row.title)
            } else {
                InspectorMetadataField(title: "Title", value: row.title)
            }
            LabeledContent((row.metadata?.kind ?? row.parsed.kind) == .episode ? "Series Year" : "Year", value: row.year.map(String.init) ?? "Unknown")
            if row.isMusic {
                InspectorMetadataField(title: "Artist", value: row.artist)
                InspectorMetadataField(title: "Album / Release", value: row.album)
                if !row.albumArtist.isEmpty { InspectorMetadataField(title: "Album Artist", value: row.albumArtist) }
                LabeledContent("Track", value: row.track.isEmpty ? "Unknown" : row.track)
                LabeledContent("Disc", value: row.disc.isEmpty ? "Unknown" : row.disc)
                LabeledContent("Total Discs", value: row.discCount.isEmpty ? "Unknown" : row.discCount)
            }
            if (row.metadata?.kind ?? row.parsed.kind) == .episode {
                LabeledContent(row.metadata?.anime == nil ? "Season" : "Target Season", value: row.season.map(String.init) ?? "Unknown")
                LabeledContent(row.metadata?.anime == nil ? "Episodes" : "Target Episodes", value: row.episodeNumbers.isEmpty ? "Unknown" : row.episodeNumbers)
                if let episodes = row.metadata?.episodes, episodes.count > 1 {
                    // An untitled episode must keep its place beside the other reviewed numbers.
                    ForEach(episodes, id: \.number) { episode in
                        InspectorMetadataField(title: "Episode \(episode.number) Title", value: episode.title ?? "")
                    }
                } else {
                    InspectorMetadataField(title: "Episode Titles", value: row.episodeTitle)
                }
                if let metadata = row.metadata {
                    LabeledContent("Episode Order") {
                        if case .catalog(let identity, _) = metadata.provenance,
                           identity.provider == .jikan, identity.orderRawValue == "myanimelist-entry" {
                            Text("MyAnimeList entry numbering")
                        } else {
                            switch metadata.order {
                            case .aired: Text("Aired")
                            case .dvd: Text("DVD")
                            case .absolute: Text("Absolute")
                            }
                        }
                    }
                    if let anime = metadata.anime {
                        LabeledContent("MyAnimeList Episodes", value: anime.sourceEpisodeNumbers.map(String.init).joined(separator: ", "))
                        LabeledContent("Target Season Mapping") {
                            if metadata.hasConfirmedAnimeSeasonMapping {
                                Label("Reviewed", systemImage: "checkmark.circle")
                            } else {
                                Label("Review Required", systemImage: "exclamationmark.circle")
                            }
                        }
                        Text("Review the target title and numbers against your library's episode ordering. The original MyAnimeList entry and episode IDs remain the catalog source; this mapping does not establish TMDb or TheTVDB aired/DVD order.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } else if !row.isMusic {
                if !row.edition.isEmpty { InspectorMetadataField(title: "Edition", value: row.edition) }
                if !row.part.isEmpty { LabeledContent("Part", value: row.part) }
            }
        }
        .font(.callout)
        .textSelection(.enabled)
    }
}

private struct InspectorMetadataSource: View {
    let row: LibraryRow

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Metadata Source")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if let metadata = row.metadata {
                switch metadata.provenance {
                case .manual:
                    Text("Manual Metadata")
                case .catalog(let identity, let retrievedAt):
                    CatalogRecordDetails(identity: identity, music: metadata.music, showsMusicPositions: false)
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("inspectorCatalogRecord")
                    LabeledContent("Retrieved") {
                        Text(retrievedAt, format: .dateTime.year().month().day().hour().minute())
                    }
                    .font(.caption)
                    if let url = row.providerURL {
                        Link("Open on Provider", destination: url)
                    }
                }
                if !metadata.overrides.isEmpty {
                    InspectorMetadataOverrides(edits: metadata.overrides)
                }
            } else {
                Text("Filename inference only")
            }
            if !row.evidence.isEmpty {
                Text(row.evidence)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("inspectorMetadataEvidence")
            }
        }
        .font(.callout)
    }
}

private struct InspectorMetadataOverrides: View {
    let edits: [String: String]

    private var fields: [ReviewedMetadataOverride] {
        edits.sorted { $0.key < $1.key }
            .map { ReviewedMetadataOverride(field: $0.key, value: $0.value) }
    }

    var body: some View {
        DisclosureGroup("Retained Manual Edits") {
            VStack(alignment: .leading, spacing: 7) {
                ForEach(fields) { field in
                    InspectorMetadataField(title: field.label, value: field.value, emptyValue: "Cleared by You")
                }
            }
            .padding(.vertical, 4)
        }
        .accessibilityIdentifier("inspectorMetadataOverrides")
    }
}

private struct InspectorMetadataField: View {
    let title: LocalizedStringResource
    let value: String
    var emptyValue: LocalizedStringResource = "Unknown"

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            if value.isEmpty {
                Text(emptyValue)
                    .foregroundStyle(.secondary)
            } else {
                Text(value)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
        .accessibilityElement(children: .combine)
    }
}

@MainActor
private struct InspectorMetadataActions: View {
    let model: LibraryModel
    let row: LibraryRow
    @Binding var editingRow: LibraryRow?
    @Binding var candidateRow: LibraryRow?
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let provider = row.isMusic ? model.settings.musicProviderID : model.settings.providerID
        VStack(alignment: .leading, spacing: 9) {
            Text("Search catalog: \(provider.displayName)")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let setup = model.settings.providerSetupMessage(for: provider) {
                Text(setup)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Provider Settings…", action: showProviderSettings)
                    .accessibilityIdentifier("inspectorProviderSettings")
            } else if provider == .iTunes {
                Text("No account or API key needed for this catalog.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            InspectorActionRow {
                Button("Choose Match…") {
                    if model.selectedRow?.id == row.id, let current = model.editorSource(for: row) { candidateRow = current }
                }
                    .accessibilityIdentifier("chooseMatch")
                Button("Edit Metadata…") {
                    if model.selectedRow?.id == row.id, let current = model.editorSource(for: row) { editingRow = current }
                }
                    .help("Enter metadata manually without a catalog or internet connection")
                    .accessibilityLabel("Edit Metadata")
                    .accessibilityIdentifier("editMetadata")
            }
            Text("Manual metadata works offline for every media type.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .disabled(!model.canStartWorkspaceAction || row.statusKind == .skipped)
    }

    private func showProviderSettings() {
        model.settings.selectSettings(.providers)
        openSettings()
    }
}

@MainActor
private struct InspectorNamingDetails: View {
    let settings: SettingsModel
    let isMusic: Bool
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Filename Style")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text(settings.namingProfile.displayName)
            Text("The naming style formats reviewed metadata independently of the catalog.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if isMusic {
                Text("Plex and Jellyfin also use artist/album folders and embedded tags. Review Changes… lists any file moves and new folders. Embedded tags, artwork and lyrics stay unchanged.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Plex and Jellyfin also need the correct movie or series folders and episode order. Review Changes… lists any file moves and new folders; a filename alone does not prove identification.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button("Naming Guidance & Templates…", action: showNamingSettings)
        }
        .font(.callout)
    }

    private func showNamingSettings() {
        settings.selectSettings(.naming)
        openSettings()
    }
}

private struct InspectorSidecars: View {
    let names: [String]
    let isIncluded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Associated Files")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text(isIncluded ? "Included with this video in the review. Language and subtitle flags are preserved." : "Check this video to include these associated files in the review. Language and subtitle flags are preserved.")
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(names, id: \.self) { name in
                Label(name, systemImage: "captions.bubble")
                    .font(.system(.caption, design: .monospaced))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
    }
}
