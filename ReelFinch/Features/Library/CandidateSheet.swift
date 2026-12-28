import SwiftUI
import ReelFinchDomain
import ReelFinchProviders

@MainActor
struct CandidateSheet: View {
    let model: LibraryModel
    let onManualEdit: @MainActor (LibraryRow) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openSettings) private var openSettings
    @State private var reviewRows: [LibraryRow]
    @State private var reviewIndex: Int
    @State private var draft: CandidateSearchDraft
    @State private var savedDrafts: [UUID: CandidateSearchDraft] = [:]
    @State private var selectedID: String?
    @State private var searchCancellationRequested = false
    @State private var resolutionRowID: UUID?
    @State private var resolutionError: String?
    @State private var sessionIsActive = true

    init(row: LibraryRow, model: LibraryModel, reviewRows: [LibraryRow] = [],
         onManualEdit: @escaping @MainActor (LibraryRow) -> Void) {
        self.model = model
        self.onManualEdit = onManualEdit
        let index = reviewRows.firstIndex(where: { $0.id == row.id })
        _reviewRows = State(initialValue: index == nil ? [row] : reviewRows)
        _reviewIndex = State(initialValue: index ?? 0)
        _draft = State(initialValue: CandidateSearchDraft(row: row, restoring: model.lastCandidateRequest(for: row.id)))
    }

    var body: some View {
        @Bindable var settings = model.settings
        // A freshly filled ID is an edit. Do not resurface cached candidates
        // or trigger optional thumbnail requests before an explicit search.
        let pending = draft.pendingFilenameID != nil && draft.pendingFilenameID == request
        let isRetired = providerID == .jikan
        let results = pending || isRetired ? [] : model.candidateRows(for: sourceRow.id, matching: request)
        let selected = results.first(where: { $0.id == selectedID })
        let existing = results.isEmpty ? model.currentRow(for: sourceRow.snapshot) : nil
        let searchError = pending || isRetired ? nil : model.candidateSearchError(for: sourceRow.id, matching: request)
        let setupMessage = model.settings.providerSetupMessage(for: providerID)

        VStack(alignment: .leading, spacing: 0) {
            if reviewRows.count > 1 {
                CandidateReviewNavigation(position: reviewIndex + 1, count: reviewRows.count,
                                          metadataConfirmed: currentRow.metadata?.confirmed == true,
                                          canGoPrevious: reviewIndex > 0 && !model.isBusy && resolutionRowID == nil,
                                          canGoNext: reviewIndex + 1 < reviewRows.count && !model.isBusy && resolutionRowID == nil,
                                          previous: { navigate(to: reviewIndex - 1) },
                                          next: { navigate(to: reviewIndex + 1) })
                Divider()
            }
            ScrollView {
                CandidateSearchHeader(row: currentRow, currentPath: model.currentPath(for: currentRow),
                                      provider: providerID, draft: $draft,
                                      filenameHint: filenameHint,
                                      isBusy: model.isBusy,
                                      isAnimeProvider: providerID == .jikan, airedOrder: settings.episodeOrder == .aired,
                                      showCatalogPosters: $settings.showCatalogPosters, requestIsValid: request != nil,
                                      canSearch: canSearch,
                                      search: search)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(sourceRow.id)
            .frame(height: 220)
            Divider()
            List(results, selection: $selectedID) { candidate in
                CandidateResultRow(candidate: candidate, store: model.artwork,
                                   source: model.artwork.source(for: candidate.poster, row: sourceRow.id))
                    .tag(candidate.id)
            }
            .id(sourceRow.id)
            .frame(minHeight: 100)
            .layoutPriority(1)
            .disabled(model.isBusy)
            .overlay {
                if results.isEmpty {
                    CandidateSearchPlaceholder(isBusy: model.isBusy, searchCompleted: !pending && !isRetired && model.candidateSearchCompleted(for: sourceRow.id, matching: request),
                                               error: searchError, provider: providerID.displayName,
                                               cancellationRequested: searchCancellationRequested,
                                               isMusic: currentRow.isMusic, canSearch: canSearch, retry: search,
                                               setupMessage: setupMessage, providerSettings: showProviderSettings)
                }
            }
            .accessibilityIdentifier("candidateList")
            Divider()
            CandidateSelectionHost(candidate: selected, resolutionError: selected == nil ? nil : resolutionError,
                                   existing: existing, isRetired: isRetired, store: model.artwork,
                                   source: previewSource(selected: selected, existing: pending ? nil : existing))
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .frame(height: 150)
            Divider()
            CandidateReviewFooter(isQueue: reviewRows.count > 1, isBusy: model.isBusy,
                                  isResolving: resolutionRowID != nil, cancellationRequested: searchCancellationRequested,
                                  resultsCount: results.count, isRetired: isRetired,
                                  canChoose: selected != nil && canChoose,
                                  canEditManually: model.canUseCandidateSheet && resolutionRowID == nil &&
                                      model.editingRow(for: sourceRow.snapshot) != nil,
                                  editManually: { editManually(existing) },
                                  close: cancelAndClose, stop: stopSearch, choose: choose)
        }
        .frame(minWidth: 640, idealWidth: 700, minHeight: 600, idealHeight: 680)
        .onChange(of: model.settings.providerID) { catalogChanged(isMusic: false) }
        .onChange(of: model.settings.musicProviderID) { catalogChanged(isMusic: true) }
        .onChange(of: selectedID) { resolutionError = nil }
        .onChange(of: draft) { resolutionError = nil }
        .onChange(of: request) {
            selectedID = nil
            searchCancellationRequested = false
        }
        .onDisappear { sessionIsActive = false }
    }

    private var sourceRow: LibraryRow { reviewRows[reviewIndex] }

    private var currentRow: LibraryRow {
        model.currentRow(for: sourceRow.snapshot) ?? sourceRow
    }

    private var rowIsAvailable: Bool {
        guard let row = model.currentRow(for: sourceRow.snapshot) else { return false }
        return row.statusKind != .skipped
    }

    private var providerID: ProviderID {
        currentRow.isMusic ? model.settings.musicProviderID : model.settings.providerID
    }

    private func previewSource(selected: CandidateRow?, existing: LibraryRow?) -> ArtworkSource? {
        if let selected { return model.artwork.source(for: selected.poster, row: sourceRow.id) }
        guard let existing, !existing.isMusic else { return nil }
        return model.artwork.source(for: existing, activeCatalog: providerID)
    }

    private func editManually(_ presented: LibraryRow?) {
        guard sessionIsActive, model.canUseCandidateSheet, resolutionRowID == nil,
              let presented, presented.id == sourceRow.id,
              let row = model.editingRow(for: presented.snapshot), row.metadata == presented.metadata else { return }
        sessionIsActive = false
        onManualEdit(row)
    }

    private var request: CatalogSearchRequest? {
        draft.request(provider: providerID, isMusic: currentRow.isMusic, language: model.settings.language)
    }

    private var filenameHint: CatalogSearchRequest? {
        guard draft.field == .title, draft.videoKind == .movie, rowIsAvailable,
              sourceRow.snapshot.kind == .video, sourceRow.parsed.kind == .movie,
              currentRow.metadata == nil || currentRow.metadata?.kind == .movie else { return nil }
        return CatalogSearchRequest.movieIDHint(forLeafName: sourceRow.currentName, provider: providerID,
                                                language: model.settings.language)
    }

    private var needsAnimeSourceEpisodes: Bool {
        providerID == .jikan && draft.animeSearchKind == .series
    }

    private var canSearch: Bool {
        model.canUseCandidateSheet && model.editingRow(for: sourceRow.snapshot) != nil &&
            resolutionRowID == nil &&
            model.settings.providerSetupMessage(for: providerID) == nil &&
            request != nil
    }

    private var canChoose: Bool {
        guard canSearch, let request, draft.pendingFilenameID != request else { return false }
        guard request.kind == .series else { return true }
        if needsAnimeSourceEpisodes { return parsedAnimeEpisodes != nil }
        return model.settings.episodeOrder == .aired && draft.airedEpisodes != nil
    }

    private func catalogChanged(isMusic: Bool) {
        for row in reviewRows where row.isMusic == isMusic {
            savedDrafts[row.id]?.forgetCatalogID()
        }
        guard currentRow.isMusic == isMusic else { return }
        draft.forgetCatalogID()
        selectedID = nil
        searchCancellationRequested = false
    }

    private var parsedAnimeEpisodes: [Int]? {
        let fields = draft.animeSourceEpisodes.split(separator: ",", omittingEmptySubsequences: false)
        let numbers = fields.compactMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        guard !fields.isEmpty, fields.count <= 100, numbers.count == fields.count,
              numbers.allSatisfy({ $0 > 0 && $0 < 100_000 }), Set(numbers).count == numbers.count else { return nil }
        return numbers
    }

    private func search() {
        guard canSearch, let request, model.searchCandidates(for: sourceRow.snapshot, request: request) else { return }
        draft.pendingFilenameID = nil
        searchCancellationRequested = false
        selectedID = nil
    }

    private func stopSearch() {
        guard model.isBusy else { return }
        searchCancellationRequested = true
        model.cancelWork()
    }

    private func cancelAndClose() {
        sessionIsActive = false
        if model.isBusy { stopSearch() }
        dismiss()
    }

    private func showProviderSettings() {
        model.settings.selectSettings(.providers)
        openSettings()
    }

    private func choose() {
        guard canChoose, let request, let selectedID,
              model.candidateRows(for: sourceRow.id, matching: request).contains(where: { $0.id == selectedID })
        else { return }
        let rowID = sourceRow.id
        resolutionRowID = rowID
        resolutionError = nil
        searchCancellationRequested = false
        let aired = request.kind == .series && !needsAnimeSourceEpisodes ? draft.airedEpisodes : nil
        let numbers = needsAnimeSourceEpisodes ? parsedAnimeEpisodes : aired?.numbers
        model.chooseCandidate(selectedID, for: rowID, request: request, season: aired?.season,
                              episodeNumbers: numbers ?? []) { outcome in
            finishResolution(for: rowID, outcome: outcome)
        }
    }

    private func finishResolution(for rowID: UUID, outcome: LibraryModel.CandidateResolution) {
        guard sessionIsActive, resolutionRowID == rowID, sourceRow.id == rowID else { return }
        resolutionRowID = nil
        switch outcome {
        case .interrupted: return
        case .failed(let message):
            resolutionError = message
            return
        case .confirmed: break
        }
        if model.animeMapping != nil || reviewIndex + 1 == reviewRows.count {
            dismiss()
        } else {
            navigate(to: reviewIndex + 1)
        }
    }

    private func navigate(to index: Int) {
        guard sessionIsActive, !model.isBusy, resolutionRowID == nil, reviewRows.indices.contains(index) else { return }
        savedDrafts[sourceRow.id] = draft
        reviewIndex = index
        draft = savedDrafts[sourceRow.id] ?? CandidateSearchDraft(row: currentRow, restoring: model.lastCandidateRequest(for: sourceRow.id))
        selectedID = nil
        searchCancellationRequested = false
    }
}

private struct CandidateSearchDraft: Equatable {
    var title: String
    var artist: String
    var album: String
    var year: String
    var animeSearchKind: MediaKind
    var animeSourceEpisodes: String
    var videoKind: MediaKind
    var field: CatalogSearchRequest.Field
    var identifier: String
    var pendingFilenameID: CatalogSearchRequest?
    var season: String
    var episodeNumbers: String

    init(row: LibraryRow, restoring previous: CatalogSearchRequest?) {
        title = row.title
        artist = row.artist
        album = row.album
        year = row.year.map(String.init) ?? ""
        let inferred = row.metadata?.kind ?? row.parsed.kind
        videoKind = inferred == .episode || inferred == .series ? .series : .movie
        animeSearchKind = row.metadata?.confirmed == true && row.metadata?.kind == .movie ? .movie : .series
        animeSourceEpisodes = (row.metadata?.anime?.sourceEpisodeNumbers ?? row.parsed.episodes)
            .map(String.init).joined(separator: ", ")
        season = row.season.map(String.init) ?? ""
        episodeNumbers = row.episodeNumbers
        field = .title
        identifier = ""
        guard let previous, (previous.kind == .music) == row.isMusic else { return }
        if previous.provider == .jikan { animeSearchKind = previous.kind }
        else if !row.isMusic { videoKind = previous.kind }
        field = previous.field
        if previous.field == .title {
            title = previous.value
            year = previous.year.map(String.init) ?? ""
            artist = previous.artist ?? ""
            album = previous.album ?? ""
        } else {
            identifier = previous.value
        }
    }

    func request(provider: ProviderID, isMusic: Bool, language: String) -> CatalogSearchRequest? {
        let kind: MediaKind = isMusic ? .music : (provider == .jikan ? animeSearchKind : videoKind)
        return try? CatalogSearchRequest(provider: provider, kind: kind, field: field,
            value: field == .title ? title : identifier, language: language, year: year, artist: artist, album: album)
    }

    mutating func forgetCatalogID() {
        field = .title
        identifier = ""
        pendingFilenameID = nil
    }

    mutating func selectField(_ newField: CatalogSearchRequest.Field) {
        guard newField != field else { return }
        field = newField
        identifier = ""
    }

    mutating func selectVideoKind(_ kind: MediaKind, provider: ProviderID) {
        guard kind != videoKind else { return }
        videoKind = kind
        if !CatalogSearchRequest.fields(for: provider, kind: kind).contains(field) { field = .title }
        identifier = ""
    }

    mutating func fillMovieID(_ hint: CatalogSearchRequest) {
        guard videoKind == .movie, hint.kind == .movie, hint.field != .title else { return }
        field = hint.field
        identifier = hint.value
        pendingFilenameID = hint
    }

    var airedEpisodes: AiredEpisodeSelection? {
        AiredEpisodeSelection(season: season, episodes: episodeNumbers)
    }

    var yearIsValid: Bool {
        let value = year.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty || (value.utf8.count <= 4 && value.utf8.allSatisfy { (48...57).contains($0) } &&
            Int(value).map { (1...9999).contains($0) } == true)
    }
}

private struct CandidateSearchHeader: View {
    let row: LibraryRow
    let currentPath: String
    let provider: ProviderID
    @Binding var draft: CandidateSearchDraft
    let filenameHint: CatalogSearchRequest?
    let isBusy: Bool
    let isAnimeProvider: Bool
    let airedOrder: Bool
    @Binding var showCatalogPosters: Bool
    let requestIsValid: Bool
    let canSearch: Bool
    let search: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 12) {
                Text("Choose a Match").font(.title2.bold())
                Text(provider.displayName).font(.callout).foregroundStyle(.secondary)
                Spacer(minLength: 6)
                if isAnimeProvider {
                    Label("Jikan search retired", systemImage: "info.circle")
                        .font(.callout)
                        .accessibilityIdentifier("candidateProviderNotice")
                } else if !row.isMusic {
                    Picker("Media Type", selection: Binding(get: { draft.videoKind }, set: {
                        draft.selectVideoKind($0, provider: provider)
                    })) {
                        Text("Movie").tag(MediaKind.movie)
                        Text("TV Series").tag(MediaKind.series)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 180)
                    .disabled(isBusy)
                    .accessibilityIdentifier("candidateVideoType")
                }
            }
            Text(row.relativeFolder.isEmpty ? row.currentName : row.relativeFolder + "/" + row.currentName)
                .font(.system(.callout, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(currentPath)
                .accessibilityIdentifier("candidateRelativePath")
            CandidateLookupFields(draft: $draft, provider: provider, isMusic: row.isMusic,
                                  isBusy: isBusy, canSearch: canSearch, search: search)
                .disabled(isAnimeProvider)
            if !isAnimeProvider, let hint = filenameHint {
                HStack(spacing: 8) {
                    let catalog = hint.field == .imdbID ? "IMDb" : provider.displayName
                    Label("Unverified filename ID", systemImage: "tag")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Fill \(catalog) ID \(hint.value)") { draft.fillMovieID(hint) }
                        .controlSize(.small)
                        .disabled(isBusy)
                        .help("Fill the movie ID without searching. Check the ID before you choose Search.")
                        .accessibilityIdentifier("candidateUseFilenameID")
                }
            }
            if !isAnimeProvider && draft.field == .title && !draft.yearIsValid && !row.isMusic {
                Label("Enter a year from 1 to 9,999, or leave it blank.", systemImage: "info.circle")
                    .font(.caption)
            } else if !isAnimeProvider && !requestIsValid && draft.field != .title {
                Text(draft.field == .imdbID
                    ? "Enter the IMDb title ID starting with tt. Leave out the web address."
                    : "Enter only the numeric catalog ID for the selected media type.")
                    .accessibilityIdentifier("candidateIDGuidance")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if !isAnimeProvider && !requestIsValid && !draft.title.isEmpty && draft.yearIsValid {
                Label("Check the search fields and language. Use a title without a path or web address.", systemImage: "info.circle")
                    .font(.caption)
            }
            if !isAnimeProvider && !row.isMusic {
                HStack(spacing: 8) {
                    Toggle("Show posters", isOn: $showCatalogPosters)
                        .accessibilityIdentifier("candidateShowPosters")
                        .disabled(isBusy)
                    Text("Load artwork from \(provider.displayName) for catalog matches. Posters stay in memory.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if draft.videoKind == .series {
                    CandidateEpisodeFields(draft: $draft, isBusy: isBusy, airedOrder: airedOrder)
                }
            }
            if row.isMusic {
                CandidateMusicSearchFields(draft: $draft, isBusy: isBusy, search: search)
                Text("Leave an optional field blank to remove that search constraint.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if provider == .iTunes {
                Label("No account or API key needed.", systemImage: "checkmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if row.isMusic {
                Text("Choose the correct artist and release. Disc and track positions must belong to that release; missing catalog facts remain unknown.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if isAnimeProvider {
                Text("No search is sent to another catalog.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if draft.field == .title {
                Text("Only this catalog receives the title, optional year and language. Your naming profile still controls the filename.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("This lookup uses the ID and media type. Your filename and inferred title stay on this Mac.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            LabeledContent("Source Path") {
                Text(currentPath)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(currentPath)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}

private struct CandidateLookupFields: View {
    @Binding var draft: CandidateSearchDraft
    let provider: ProviderID
    let isMusic: Bool
    let isBusy: Bool
    let canSearch: Bool
    let search: () -> Void

    private var isVideoCatalog: Bool { provider == .tmdb || provider == .tvdb }

    var body: some View {
        HStack(spacing: 8) {
            if isVideoCatalog {
                Picker("Search By", selection: Binding(get: { draft.field }, set: { draft.selectField($0) })) {
                    ForEach(CatalogSearchRequest.fields(for: provider, kind: draft.videoKind), id: \.self) { field in
                        switch field {
                        case .title: Text("Title").tag(field)
                        case .recordID: Text("\(provider.displayName) ID").tag(field)
                        case .imdbID: Text("IMDb ID").tag(field)
                        case .tvdbID: Text("TheTVDB ID").tag(field)
                        }
                    }
                }
                .labelsHidden()
                .frame(width: 132)
                .accessibilityIdentifier("candidateSearchBy")
            }
            if draft.field == .title {
                TextField(isMusic ? "Search Track Title" : "Search Movie or Series Title", text: $draft.title)
                    .help("Search text does not change your confirmed metadata")
                    .accessibilityIdentifier("candidateSearch")
                if !isMusic {
                    TextField("Any Year", text: $draft.year)
                        .accessibilityLabel("Year Search")
                        .accessibilityIdentifier("candidateYearSearch")
                        .frame(width: 82)
                }
            } else {
                TextField(draft.field == .imdbID ? "IMDb Title ID" : "Numeric Catalog ID", text: $draft.identifier)
                    .accessibilityIdentifier("candidateRecordID")
                    .accessibilityLabel("Catalog ID")
            }
            Button("Search", action: search)
                .disabled(!canSearch)
                .accessibilityIdentifier("runCandidateSearch")
        }
        .textFieldStyle(.roundedBorder)
        .onSubmit(search)
        .disabled(isBusy)
    }
}

private struct CandidateEpisodeFields: View {
    @Binding var draft: CandidateSearchDraft
    let isBusy: Bool
    let airedOrder: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text("Aired Season")
                TextField("Season", text: $draft.season)
                    .frame(width: 70)
                    .accessibilityIdentifier("candidateSeason")
                Text("Episodes")
                TextField("Separate numbers with commas", text: $draft.episodeNumbers)
                    .accessibilityIdentifier("candidateEpisodes")
            }
            .textFieldStyle(.roundedBorder)
            .disabled(isBusy)
            if !airedOrder {
                Label("Choose aired order in Settings before using a series match.", systemImage: "info.circle")
                    .font(.caption)
            } else if draft.airedEpisodes == nil {
                Text("Enter a season from 0 to 9,999 and up to 100 distinct episodes from 1 to 9,999.")
                    .accessibilityIdentifier("candidateEpisodeGuidance")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Check these numbers against the catalog’s aired order. Season 0 is for specials.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct CandidateMusicSearchFields: View {
    @Binding var draft: CandidateSearchDraft
    let isBusy: Bool
    let search: () -> Void

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
            GridRow {
                Text("Artist")
                TextField("Any Artist", text: $draft.artist)
                    .accessibilityLabel("Artist Search")
                    .accessibilityIdentifier("candidateArtistSearch")
            }
            GridRow {
                Text("Album / Release")
                TextField("Any Album or Release", text: $draft.album)
                    .accessibilityLabel("Album Search")
                    .accessibilityIdentifier("candidateAlbumSearch")
            }
            GridRow {
                Text("Year")
                TextField("Any Year", text: $draft.year)
                    .accessibilityLabel("Year Search")
                    .accessibilityIdentifier("candidateYearSearch")
            }
            if !draft.yearIsValid {
                Text("Enter a year from 1 to 9,999, or leave it blank.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .gridCellColumns(2)
            }
        }
        .textFieldStyle(.roundedBorder)
        .onSubmit(search)
        .disabled(isBusy)
    }
}

private struct CandidateReviewNavigation: View {
    let position: Int
    let count: Int
    let metadataConfirmed: Bool
    let canGoPrevious: Bool
    let canGoNext: Bool
    let previous: () -> Void
    let next: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 12) {
                Button("Previous", systemImage: "chevron.left", action: previous)
                    .disabled(!canGoPrevious)
                    .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                    .help("Review the previous file without confirming this match")
                    .accessibilityIdentifier("candidatePreviousFile")
                Spacer(minLength: 8)
                Text("File \(position) of \(count)", comment: "Match review position; first number is current file and second is total files.")
                    .font(.callout.weight(.medium))
                    .accessibilityIdentifier("candidateReviewPosition")
                Spacer(minLength: 8)
                Button("Next", systemImage: "chevron.right", action: next)
                    .disabled(!canGoNext)
                    .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                    .help("Review the next file without confirming this match")
                    .accessibilityIdentifier("candidateNextFile")
            }
            HStack(spacing: 8) {
                if metadataConfirmed { Text("Metadata confirmed.") }
                else { Text("Match not confirmed.") }
                Text("Previous and Next leave metadata unchanged.")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .accessibilityElement(children: .contain)
    }
}

private struct CandidateSelectionHost: View {
    let candidate: CandidateRow?
    let resolutionError: String?
    let existing: LibraryRow?
    let isRetired: Bool
    let store: WorkspaceArtwork
    let source: ArtworkSource?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let resolutionError {
                Label(resolutionError, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
                    .help(resolutionError)
                    .accessibilityIdentifier("candidateResolutionError")
            }
            if let existing {
                HStack(spacing: 14) {
                    if let source {
                        PosterPreviewButton(store: store, source: source, title: existing.title, width: 70)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Current File").font(.caption).foregroundStyle(.secondary)
                        Text(existing.title).font(.headline).lineLimit(2).help(existing.title)
                            .accessibilityIdentifier("candidateCurrentTitle")
                        Text(existing.matchLabel).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                        if isRetired {
                            Label("Edit metadata offline and keep your current video catalog.", systemImage: "pencil")
                                .font(.callout)
                                .accessibilityIdentifier("candidateManualGuidance")
                        }
                    }
                    Spacer(minLength: 0)
                }
                .id(existing.id)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("candidateCurrentFile")
            } else if let candidate {
                HStack(alignment: .top, spacing: 14) {
                    if let source {
                        PosterPreviewButton(store: store, source: source, title: candidate.title,
                                            width: resolutionError == nil ? 76 : 52)
                    }
                    CandidateSelectionDetails(candidate: candidate)
                }
                .id(candidate.id)
            } else {
                Text("Select a catalog result to inspect its exact identity before using the match.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
    }
}

private struct CandidateReviewFooter: View {
    let isQueue: Bool
    let isBusy: Bool
    let isResolving: Bool
    let cancellationRequested: Bool
    let resultsCount: Int
    let isRetired: Bool
    let canChoose: Bool
    let canEditManually: Bool
    let editManually: () -> Void
    let close: () -> Void
    let stop: () -> Void
    let choose: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(role: .cancel, action: close) {
                if isQueue { Text("Done") }
                else { Text("Cancel") }
            }
            .keyboardShortcut(.cancelAction)
            .accessibilityIdentifier("closeCandidateReview")
            .help("Close match review; unresolved files keep their current metadata")
            if isBusy {
                ProgressView().controlSize(.small)
                if cancellationRequested {
                    Text("Stopping the lookup…").font(.caption).foregroundStyle(.secondary)
                } else {
                    Group {
                        if isResolving { Text("Resolving match…") }
                        else { Text("Searching…") }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    Button(action: stop) {
                        if isResolving { Text("Stop Lookup") }
                        else { Text("Stop Search") }
                    }
                    .accessibilityIdentifier("stopCandidateSearch")
                }
            } else if resultsCount > 0 {
                Text("\(resultsCount) catalog results").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if resultsCount == 0 && !isBusy {
                Button("Edit Metadata…", systemImage: "pencil", action: editManually)
                    .disabled(!canEditManually)
                    .help("Edit the current file offline without searching or changing the selected catalog.")
                    .accessibilityIdentifier("candidateEditManually")
            }
            Button("Use This Match", action: choose)
                .buttonStyle(.borderedProminent)
                .disabled(isRetired || !canChoose)
                .help(isRetired
                    ? "Choose another video catalog in Provider Settings or edit metadata offline."
                    : "Confirm this exact catalog match for the current file")
                .accessibilityIdentifier("useCandidate")
        }
        .padding(16)
    }
}

private struct CandidateSearchPlaceholder: View {
    let isBusy: Bool
    let searchCompleted: Bool
    let error: String?
    let provider: String
    let cancellationRequested: Bool
    let isMusic: Bool
    let canSearch: Bool
    let retry: () -> Void
    let setupMessage: String?
    let providerSettings: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if isBusy {
                    ProgressView()
                    if cancellationRequested { Text("Stopping the search…").font(.headline) }
                    else { Text("Searching \(provider)…").font(.headline) }
                    Text("Your reviewed metadata stays available while the catalog responds.")
                        .foregroundStyle(.secondary)
                } else if let setupMessage {
                    VStack(alignment: .leading, spacing: 10) {
                        Label(setupMessage, systemImage: "info.circle")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Provider Settings…", action: providerSettings)
                            .accessibilityIdentifier("candidateProviderSettings")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                } else if let error {
                    ContentUnavailableView("Search Needs Attention", systemImage: "magnifyingglass",
                                           description: Text(error))
                    Text("Check the catalog message before retrying. Only \(provider) will be searched; your reviewed metadata is preserved.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button("Retry Search", action: retry).disabled(!canSearch)
                } else if cancellationRequested {
                    ContentUnavailableView("Search Cancelled", systemImage: "stop.circle",
                                           description: Text("Your reviewed metadata is preserved. Search again or use Edit Metadata… offline."))
                    Button("Search Again", action: retry).disabled(!canSearch)
                } else if searchCompleted {
                    if isMusic {
                        ContentUnavailableView("No Matches", systemImage: "magnifyingglass",
                                               description: Text("Try another track title, artist, album or year. Leave optional fields blank to broaden the search."))
                    } else {
                        ContentUnavailableView("No Matches", systemImage: "magnifyingglass",
                                               description: Text("Try another movie or series title, or use Edit Metadata… to work offline."))
                    }
                } else {
                    ContentUnavailableView("Search the Catalog", systemImage: "magnifyingglass",
                                           description: Text("Search the selected catalog or use Edit Metadata… to name this file offline."))
                }
            }
            .multilineTextAlignment(.center)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct CandidateResultRow: View {
    let candidate: CandidateRow
    let store: WorkspaceArtwork
    let source: ArtworkSource?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let source {
                PosterTile(store: store, source: source, width: 48)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(candidate.title).font(.headline).lineLimit(2).help(candidate.title)
                Text(candidate.subtitle).foregroundStyle(.secondary).lineLimit(2).help(candidate.subtitle)
                if let overview = candidate.overview {
                    Text(overview).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                HStack(spacing: 6) {
                    if let url = candidate.catalogURL {
                        Link(candidate.providerLabel, destination: url)
                    } else {
                        Text(candidate.providerLabel).foregroundStyle(.secondary)
                    }
                    if candidate.identity.kind != .music {
                        Text(candidate.identity.recordID).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                .font(.caption)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct CandidateSelectionDetails: View {
    let candidate: CandidateRow

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(candidate.title).font(.headline).lineLimit(1).help(candidate.title)
                Spacer()
                if let url = candidate.catalogURL {
                    Link(destination: url) { Text("View on \(candidate.providerLabel)") }
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    CatalogRecordDetails(identity: candidate.identity, music: candidate.music)
                    if let overview = candidate.overview {
                        Text(overview).font(.callout)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            }
            .frame(maxHeight: 160)
        }
    }
}

struct CatalogRecordDetails: View {
    let identity: CatalogIdentity
    let music: MusicMetadata?
    var showsMusicPositions = true
    var showsEpisodeIDs = true

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            LabeledContent("Catalog", value: identity.provider.displayName)
            if identity.provider == .jikan {
                CatalogIdentityField(label: "MyAnimeList Entry ID", value: identity.recordID)
            } else if identity.kind == .music {
                if identity.provider == .musicBrainz {
                    CatalogIdentityField(label: "Recording ID", value: identity.recordID)
                } else {
                    CatalogIdentityField(label: "Track ID", value: identity.recordID)
                }
                CatalogIdentityField(label: "Release ID", value: identity.releaseID)
                if identity.provider == .musicBrainz {
                    CatalogIdentityField(label: "Release Track ID", value: identity.trackID)
                } else if let trackID = identity.trackID, trackID != identity.recordID {
                    CatalogIdentityField(label: "Catalog Track ID", value: trackID)
                }
                if showsMusicPositions {
                    LabeledContent("Track Position") {
                        if let number = music?.trackNumber { Text(number, format: .number) }
                        else { Text("Unknown") }
                    }
                    LabeledContent("Disc Position") {
                        if let number = music?.discNumber { Text(number, format: .number) }
                        else { Text("Unknown") }
                    }
                    LabeledContent("Total Discs") {
                        if let count = music?.discCount { Text(count, format: .number) }
                        else { Text("Unknown") }
                    }
                }
                if let storefront = music?.storefront {
                    LabeledContent("Storefront", value: storefront)
                }
            } else if identity.kind == .movie {
                CatalogIdentityField(label: "Movie ID", value: identity.recordID)
            } else {
                CatalogIdentityField(label: "Series ID", value: identity.recordID)
                if let seriesID = identity.seriesID, seriesID != identity.recordID {
                    CatalogIdentityField(label: "Parent Series ID", value: seriesID)
                }
            }
            if showsEpisodeIDs, !identity.episodeIDs.isEmpty {
                CatalogIdentityField(label: "Catalog Episode IDs", value: identity.episodeIDs.joined(separator: ", "))
            }
            if identity.provider == .jikan, identity.orderRawValue == "myanimelist-entry" {
                LabeledContent("Catalog Numbering") { Text("MyAnimeList entry numbering") }
            } else if let order = identity.order {
                LabeledContent("Catalog Episode Order") {
                    switch order {
                    case .aired: Text("Aired")
                    case .dvd: Text("DVD")
                    case .absolute: Text("Absolute")
                    }
                }
            }
        }
        .font(.caption)
        .textSelection(.enabled)
    }
}

private struct CatalogIdentityField: View {
    let label: LocalizedStringResource
    let value: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).foregroundStyle(.secondary)
            if let value {
                Text(value)
                    .font(.caption.monospaced())
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Unknown")
            }
        }
    }
}
