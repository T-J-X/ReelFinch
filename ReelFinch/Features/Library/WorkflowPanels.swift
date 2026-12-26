import SwiftUI
import ReelFinchDomain

@MainActor
struct SourceWorkflowPanel: View {
    @Bindable var model: LibraryModel
    let chooseFolder: () -> Void
    let chooseFiles: () -> Void

    var body: some View {
        @Bindable var settings = model.settings
        VStack(alignment: .leading, spacing: 9) {
            Label("Source", systemImage: "folder")
                .font(.headline)
            Text(model.folderURL == nil ? "Load movies, TV or music" : model.folderName)
                .font(.callout.weight(.medium))
                .lineLimit(2)
                .truncationMode(.middle)
                .help(model.folderURL?.path(percentEncoded: false) ?? "Choose a folder or media files to begin")
                .accessibilityIdentifier("sourceFolderName")
            if let path = model.folderURL?.path(percentEncoded: false) {
                Text(path)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .help(path)
                    .accessibilityIdentifier("sourceFolderPath")
            }
            Button(action: chooseFolder) {
                Label("Load Folder…", systemImage: "folder.badge.plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!model.canStartWorkspaceAction)
            .accessibilityIdentifier("chooseFolder")
            HStack(spacing: 7) {
                Button("Load Files…", action: chooseFiles)
                    .frame(maxWidth: .infinity)
                    .disabled(!model.canStartWorkspaceAction)
                    .accessibilityIdentifier("chooseFiles")
                Button("Rescan", systemImage: "arrow.clockwise", action: model.scan)
                    .labelStyle(.iconOnly)
                    .disabled(model.folderURL == nil || !model.canStartWorkspaceAction)
                    .help("Refresh the source while preserving included files")
                    .accessibilityIdentifier("rescanFolder")
            }
            Toggle("Include Subfolders", isOn: $settings.includeSubfolders)
                .controlSize(.small)
                .disabled(!model.canStartWorkspaceAction)
                .help("Change this option, then rescan the source")
            Text("Or drop one folder, or files from the same folder, here.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sourceWorkflow")
    }
}

@MainActor
struct MetadataNamingWorkflowPanel: View {
    @Bindable var model: LibraryModel
    @Binding var editingRow: LibraryRow?
    @Binding var candidateRow: LibraryRow?
    @Environment(\.openSettings) private var openSettings
    @State private var catalogsPresented = false
    @State private var catalogPresentationID: UUID?
    @State private var pendingCatalogIntent: WorkspaceCatalogIntent?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Label("Metadata & Naming", systemImage: "tag")
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Button("Catalogs…", action: showCatalogs)
                    .font(.caption)
                    .fixedSize()
                    .disabled(!model.canStartWorkspaceAction || catalogPresentationID != nil)
                    .help("Show catalog choices, search scope and setup guidance")
                    .accessibilityIdentifier("workspaceCatalogs")
                Button("Provider Setup…", action: showProviderSettings)
                    .font(.caption)
                    .fixedSize()
                    .disabled(!model.canStartWorkspaceAction)
                    .help("Open Providers in Settings; manual metadata works without catalog setup")
                    .accessibilityIdentifier("workspaceProviderSetup")
            }
            .fixedSize(horizontal: false, vertical: true)
            .layoutPriority(1)
            ScrollView(.vertical) {
                WorkspaceCatalogControls(model: model, presentation: .inline, search: search, review: reviewMatches)
            }
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
            .clipped()
            .accessibilityIdentifier("workspaceCatalogScroll")
            WorkspacePinnedNamingControls(model: model, edit: edit)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
        }
        .controlSize(.small)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("metadataNamingWorkflow")
        .sheet(isPresented: $catalogsPresented, onDismiss: finishCatalogDismissal) {
            WorkspaceCatalogSheet(model: model, pendingIntent: $pendingCatalogIntent)
        }
        .onChange(of: model.canInteractWithCatalogs) { _, canInteract in
            if !canInteract, catalogPresentationID != nil {
                pendingCatalogIntent = nil
                catalogsPresented = false
            }
        }
        .onDisappear {
            pendingCatalogIntent = nil
            catalogsPresented = false
            if let id = catalogPresentationID { model.endCatalogPresentation(id) }
            // Retain this ID until its native dismissal callback. A retained
            // panel cannot begin another presentation while that callback is pending.
        }
    }

    private func showCatalogs() {
        guard catalogPresentationID == nil, editingRow == nil, candidateRow == nil,
              let id = model.beginCatalogPresentation() else { return }
        pendingCatalogIntent = nil
        catalogPresentationID = id
        catalogsPresented = true
    }

    private func finishCatalogDismissal() {
        let intent = pendingCatalogIntent
        pendingCatalogIntent = nil
        let id = catalogPresentationID
        catalogPresentationID = nil
        guard let id, model.endCatalogPresentation(id) else { return }
        switch intent {
        case .search: search()
        case .review: reviewMatches()
        case .providerSetup: showProviderSettings()
        case nil: break
        }
    }

    private func edit() {
        guard model.canEditSelectedMetadata, let row = model.selectedRow else { return }
        editingRow = row
    }

    private func search() {
        guard model.canMatch else { return }
        let reviewRows = model.candidateReviewRows
        model.matchSelection()
        if reviewRows.count == 1, let row = reviewRows.first { candidateRow = row }
    }

    private func reviewMatches() {
        guard model.canStartWorkspaceAction else { return }
        let reviewRows = model.candidateReviewRows
        guard reviewRows.count > 1, let row = reviewRows.first,
              reviewRows.contains(where: { !model.candidateRows(for: $0.id).isEmpty }) else { return }
        candidateRow = row
    }

    private func showProviderSettings() {
        guard model.canStartWorkspaceAction else { return }
        model.settings.selectSettings(.providers)
        openSettings()
    }
}

private enum WorkspaceCatalogIntent {
    case search, review, providerSetup
}

private enum WorkspaceCatalogPresentation {
    case inline, sheet

    enum Control: String {
        case videoProvider = "VideoProvider"
        case musicProvider = "MusicProvider"
        case search = "Search"
        case review = "Review"
        case guidance = "Guidance"
    }

    func identifier(for control: Control) -> String {
        switch self {
        case .inline:
            switch control {
            case .videoProvider: "workspaceVideoProvider"
            case .musicProvider: "workspaceMusicProvider"
            case .search: "matchFiles"
            case .review: "reviewCatalogMatches"
            case .guidance: "workspaceCatalogGuidance"
            }
        case .sheet:
            "catalogSheet" + control.rawValue
        }
    }

    @MainActor
    func canInteract(with model: LibraryModel) -> Bool {
        switch self {
        case .inline: model.canStartWorkspaceAction
        case .sheet: model.canInteractWithCatalogs
        }
    }

    @MainActor
    func canSearch(with model: LibraryModel) -> Bool {
        switch self {
        case .inline: model.canMatch
        case .sheet: model.canSearchCatalogs
        }
    }
}

@MainActor
private struct WorkspaceCatalogSheet: View {
    let model: LibraryModel
    @Binding var pendingIntent: WorkspaceCatalogIntent?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WorkspaceCatalogSheetHeader(canSearch: model.canSearchCatalogs)
                .padding(20)
            Divider()
            ScrollView(.vertical) {
                WorkspaceCatalogControls(model: model, presentation: .sheet,
                                         search: requestSearch, review: requestReview)
                    .padding(20)
            }
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
            .accessibilityIdentifier("catalogSheetScroll")
            Divider()
            WorkspaceCatalogSheetFooter(canOpenSettings: model.canInteractWithCatalogs,
                                        pendingIntent: $pendingIntent)
                .padding(20)
        }
        .controlSize(.small)
        .frame(width: 520, height: 440)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("catalogSheet")
        .onExitCommand {
            pendingIntent = nil
            dismiss()
        }
    }

    private func requestSearch() {
        guard model.canSearchCatalogs else { return }
        pendingIntent = .search
        dismiss()
    }

    private func requestReview() {
        guard model.canInteractWithCatalogs else { return }
        let reviewRows = model.candidateReviewRows
        guard reviewRows.count > 1,
              reviewRows.contains(where: { !model.candidateRows(for: $0.id).isEmpty }) else { return }
        pendingIntent = .review
        dismiss()
    }
}

@MainActor
private struct WorkspaceCatalogSheetHeader: View {
    let canSearch: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Catalogs & Search").font(.title2.bold())
            Text(canSearch ? LocalizedStringResource("Ready to Search") : LocalizedStringResource("Search Not Ready"))
                .font(.callout)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("catalogSheetReadiness")
        }
    }
}

@MainActor
private struct WorkspaceCatalogSheetFooter: View {
    let canOpenSettings: Bool
    @Binding var pendingIntent: WorkspaceCatalogIntent?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HStack {
            Button("Provider Setup…", action: showProviderSettings)
                .disabled(!canOpenSettings)
                .help("Open Providers in Settings; manual metadata works without catalog setup")
                .accessibilityIdentifier("catalogSheetProviderSetup")
            Spacer()
            Button("Done", action: close)
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("catalogSheetDone")
        }
    }

    private func showProviderSettings() {
        guard canOpenSettings else { return }
        pendingIntent = .providerSetup
        dismiss()
    }

    private func close() {
        pendingIntent = nil
        dismiss()
    }
}

@MainActor
private struct WorkspaceCatalogControls: View {
    let model: LibraryModel
    let presentation: WorkspaceCatalogPresentation
    let search: () -> Void
    let review: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    WorkspaceVideoProvider(settings: model.settings, presentation: presentation)
                    WorkspaceMusicProvider(settings: model.settings, presentation: presentation)
                    WorkspaceSearchButton(model: model, presentation: presentation, search: search, review: review)
                }
                VStack(alignment: .leading, spacing: 7) {
                    WorkspaceVideoProvider(settings: model.settings, presentation: presentation)
                    HStack(spacing: 10) {
                        WorkspaceMusicProvider(settings: model.settings, presentation: presentation)
                        Spacer(minLength: 8)
                    }
                    WorkspaceSearchButton(model: model, presentation: presentation, search: search, review: review)
                }
            }
            .disabled(!presentation.canInteract(with: model))
            WorkspaceCatalogGuidance(model: model, presentation: presentation)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@MainActor
private struct WorkspacePinnedNamingControls: View {
    let model: LibraryModel
    let edit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    WorkspaceNamingProfile(settings: model.settings)
                    Spacer(minLength: 8)
                    WorkspaceEpisodeOrder(settings: model.settings)
                }
                VStack(alignment: .leading, spacing: 4) {
                    WorkspaceNamingProfile(settings: model.settings)
                    WorkspaceEpisodeOrder(settings: model.settings)
                }
            }
            .disabled(!model.canStartWorkspaceAction)
            WorkspaceMetadataActions(model: model, edit: edit)
            if let guidance = model.batchEditGuidance {
                Text(guidance)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("workspaceBatchGuidance")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@MainActor
private struct WorkspaceVideoProvider: View {
    @Bindable var settings: SettingsModel
    let presentation: WorkspaceCatalogPresentation

    var body: some View {
        Picker("Video Catalog", selection: $settings.providerID) {
            Text("TMDb").tag(ProviderID.tmdb)
            Text("TheTVDB").tag(ProviderID.tvdb)
            Text("Jikan (MyAnimeList)").tag(ProviderID.jikan)
        }
        .pickerStyle(.menu)
        .fixedSize()
        .help(settings.providerID == .jikan
            ? "Anime catalog via Jikan. No account needed. Review each title's episode mapping before naming."
            : settings.providerSetupMessage(for: settings.providerID) ?? "Catalog used for new movie and TV searches")
        .accessibilityIdentifier(presentation.identifier(for: .videoProvider))
    }
}

@MainActor
private struct WorkspaceMusicProvider: View {
    @Bindable var settings: SettingsModel
    let presentation: WorkspaceCatalogPresentation

    var body: some View {
        Picker("Music Catalog", selection: $settings.musicProviderID) {
            Text("iTunes").tag(ProviderID.iTunes)
            Text("MusicBrainz").tag(ProviderID.musicBrainz)
        }
        .pickerStyle(.menu)
        .fixedSize()
        .help(settings.musicProviderID == .iTunes
            ? "iTunes Search needs no account or API key. Catalog used for new music searches."
            : settings.providerSetupMessage(for: settings.musicProviderID) ?? "Catalog used for new music searches")
        .accessibilityIdentifier(presentation.identifier(for: .musicProvider))
    }
}

@MainActor
private struct WorkspaceSearchButton: View {
    let model: LibraryModel
    let presentation: WorkspaceCatalogPresentation
    let search: () -> Void
    let review: () -> Void

    var body: some View {
        let reviewRows = model.candidateReviewRows
        HStack(spacing: 7) {
            Button("Search Catalogs", systemImage: "magnifyingglass", action: search)
                .disabled(!presentation.canSearch(with: model))
                .help(model.catalogSearchGuidance)
                .accessibilityIdentifier(presentation.identifier(for: .search))
            if reviewRows.count > 1 {
                Button("Review Matches…", action: review)
                    .disabled(!presentation.canInteract(with: model) ||
                              !reviewRows.contains(where: { !model.candidateRows(for: $0.id).isEmpty }))
                    .help("Review each selected file’s exact catalog match, or included files when nothing is selected. Files hidden by filters are included; navigating does not confirm metadata.")
                    .accessibilityIdentifier(presentation.identifier(for: .review))
            }
        }
    }
}

@MainActor
private struct WorkspaceCatalogGuidance: View {
    let model: LibraryModel
    let presentation: WorkspaceCatalogPresentation

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(model.catalogSearchGuidance)
            ForEach(model.catalogSetupMessages, id: \.self) { message in
                Text(message)
            }
            if let notice = model.settings.providerServiceNotice(for: model.settings.providerID) {
                Text(notice)
            }
            if model.settings.providerID == .jikan || model.settings.musicProviderID == .iTunes {
                if model.settings.providerID == .jikan && model.settings.musicProviderID == .iTunes {
                    Text("Jikan and iTunes need no account setup.")
                } else if model.settings.providerID == .jikan {
                    Text("Jikan needs no account setup.")
                } else {
                    Text("iTunes needs no account setup.")
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(presentation.identifier(for: .guidance))
    }
}

@MainActor
private struct WorkspaceNamingProfile: View {
    @Bindable var settings: SettingsModel

    var body: some View {
        NamingProfilePicker(model: settings, title: "Naming")
            .fixedSize()
            .help("Filename formatting is independent of the metadata catalog")
            .accessibilityIdentifier("namingPresetMenu")
    }
}

@MainActor
private struct WorkspaceEpisodeOrder: View {
    @Bindable var settings: SettingsModel

    var body: some View {
        HStack(spacing: 6) {
            Label {
                if settings.providerID == .jikan {
                    Text("Anime: Title Numbering")
                } else {
                    switch settings.episodeOrder {
                    case .aired: Text("TV order: Aired")
                    case .dvd: Text("TV order: DVD")
                    case .absolute: Text("TV order: Absolute")
                    }
                }
            } icon: {
                Image(systemName: "list.number")
            }
            .foregroundStyle(.secondary)
            if settings.episodeOrder != .aired && settings.providerID != .jikan {
                Button("Use Aired") { settings.episodeOrder = .aired }
            }
        }
        .font(.caption)
        .fixedSize()
        .help(settings.providerID == .jikan
            ? "MyAnimeList uses numbering within each anime title. Review its mapping to your library's series, season, and episode numbers."
            : "Catalog matching supports aired order. Episode numbers are kept with each file; other numbering can be entered manually.")
        .accessibilityIdentifier("workspaceEpisodeOrder")
    }
}

@MainActor
private struct WorkspaceMetadataActions: View {
    let model: LibraryModel
    let edit: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 7) {
                WorkspacePrimaryMetadataActions(model: model, edit: edit)
                WorkspaceAdditionalMetadataActions(model: model)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    WorkspacePrimaryMetadataActions(model: model, edit: edit)
                }
                HStack(spacing: 7) {
                    WorkspaceAdditionalMetadataActions(model: model)
                }
            }
        }
    }
}

@MainActor
private struct WorkspacePrimaryMetadataActions: View {
    let model: LibraryModel
    let edit: () -> Void

    var body: some View {
        Group {
            Button("Edit Metadata…", action: edit)
                .disabled(!model.canEditSelectedMetadata)
                .help("Select one file to enter or correct metadata manually, including offline")
                .accessibilityIdentifier("workspaceEditMetadata")
            Button("Batch Edit…", action: model.prepareBatchMetadata)
                .disabled(!model.canBatchEdit)
                .help(model.batchEditGuidance ?? "Edit shared fields for selected files of one media type, or included files when nothing is selected")
                .accessibilityIdentifier("workspaceBatchMetadata")
        }
    }
}

@MainActor
private struct WorkspaceAdditionalMetadataActions: View {
    let model: LibraryModel
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Group {
            if let row = model.selectedRow, row.metadata?.anime != nil {
                Button("Anime Mapping…") { model.prepareAnimeMapping(row.id) }
                    .disabled(!model.canStartWorkspaceAction)
                    .help("Review how MyAnimeList title and episode numbers map to your library")
                    .accessibilityIdentifier("workspaceAnimeMapping")
            }
            Button("Templates…", action: showNamingSettings)
                .disabled(!model.canStartWorkspaceAction)
                .help("Configure custom templates and read Plex or Jellyfin naming guidance")
                .accessibilityIdentifier("workspaceNamingSettings")
        }
    }

    private func showNamingSettings() {
        model.settings.selectSettings(.naming)
        openSettings()
    }
}

@MainActor
struct DestinationWorkflowPanel: View {
    let model: LibraryModel

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: model.destinationIsInPlace ? "folder" : "folder.badge.gearshape")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("Destination")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(model.destinationLayoutLabel)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Text(model.destinationFolderURL?.path(percentEncoded: false) ?? model.destinationDetail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .help(model.destinationSummary + "\n" + model.destinationDetail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Choose Folder…", action: model.prepareDestination)
                .disabled(!model.canChooseDestination)
                .help("Choose a destination folder and how to organize the renamed files")
                .accessibilityIdentifier("chooseDestination")
            Menu {
                Button("Rename in Place", action: model.useOriginalFolders)
                    .disabled(!model.canStartWorkspaceAction || model.destinationIsInPlace)
                Button("Configure Organization…", action: model.prepareDestination)
                    .disabled(!model.canChooseDestination)
            } label: {
                Label("Destination Options", systemImage: "ellipsis.circle")
                    .labelStyle(.iconOnly)
            }
            .disabled(!model.canStartWorkspaceAction)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityIdentifier("destinationOptions")
        }
        .controlSize(.small)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("destinationWorkflow")
    }
}
