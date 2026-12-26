import SwiftUI
import ReelFinchDomain

@MainActor
struct CandidateSheet: View {
    let model: LibraryModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openSettings) private var openSettings
    @State private var reviewRows: [LibraryRow]
    @State private var reviewIndex: Int
    @State private var draft: CandidateSearchDraft
    @State private var savedDrafts: [UUID: CandidateSearchDraft] = [:]
    @State private var selectedID: String?
    @State private var searchCancellationRequested = false
    @State private var resolutionRowID: UUID?
    @State private var resolvedRowID: UUID?
    @State private var sessionIsActive = true

    init(row: LibraryRow, model: LibraryModel, reviewRows: [LibraryRow] = []) {
        self.model = model
        let index = reviewRows.firstIndex(where: { $0.id == row.id })
        _reviewRows = State(initialValue: index == nil ? [row] : reviewRows)
        _reviewIndex = State(initialValue: index ?? 0)
        _draft = State(initialValue: CandidateSearchDraft(row: row))
    }

    var body: some View {
        let results = model.candidateRows(for: sourceRow.id, kind: providerID == .jikan ? draft.animeSearchKind : nil)
        let selected = results.first(where: { $0.id == selectedID })
        let searchError = model.candidateSearchError(for: sourceRow.id)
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
                                      isBusy: model.isBusy, setupMessage: setupMessage,
                                      serviceNotice: model.settings.providerServiceNotice(for: providerID),
                                      isAnimeProvider: providerID == .jikan,
                                      sourceEpisodesAreValid: parsedAnimeEpisodes != nil, canSearch: canSearch,
                                      search: search, providerSettings: showProviderSettings)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id(sourceRow.id)
            }
            .frame(height: 220)
            Divider()
            List(results, selection: $selectedID) { candidate in
                CandidateResultRow(candidate: candidate)
                    .tag(candidate.id)
            }
            .frame(minHeight: 100)
            .layoutPriority(1)
            .disabled(model.isBusy)
            .overlay {
                if results.isEmpty {
                    CandidateSearchPlaceholder(isBusy: model.isBusy, searchCompleted: model.candidateSearchCompleted(for: sourceRow.id),
                                               error: searchError, provider: providerID.displayName,
                                               cancellationRequested: searchCancellationRequested,
                                               isMusic: currentRow.isMusic, canSearch: canSearch, retry: search)
                }
            }
            .accessibilityIdentifier("candidateList")
            Divider()
            CandidateSelectionHost(candidate: selected, searchError: results.isEmpty ? nil : searchError)
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .frame(height: 150)
            Divider()
            CandidateReviewFooter(isQueue: reviewRows.count > 1, isBusy: model.isBusy,
                                  isResolving: resolutionRowID != nil, cancellationRequested: searchCancellationRequested,
                                  resultsCount: results.count, needsAnimeMapping: needsAnimeSourceEpisodes,
                                  canChoose: selected != nil && rowIsAvailable && !model.isBusy && resolutionRowID == nil &&
                                      (!needsAnimeSourceEpisodes || parsedAnimeEpisodes != nil),
                                  close: cancelAndClose, stop: stopSearch, choose: choose)
        }
        .frame(minWidth: 640, idealWidth: 700, minHeight: 600, idealHeight: 680)
        .onChange(of: providerID) {
            selectedID = nil
            searchCancellationRequested = false
        }
        .onChange(of: draft) {
            selectedID = nil
            searchCancellationRequested = false
        }
        .onChange(of: CandidateSearchKind(rowID: sourceRow.id, kind: draft.animeSearchKind)) { previous, current in
            guard previous.rowID == current.rowID else { return }
            model.clearCandidateSearch(for: current.rowID)
        }
        .onChange(of: model.isBusy) { _, isBusy in
            if !isBusy { finishResolutionIfReady() }
        }
        .onDisappear { sessionIsActive = false }
    }

    private var sourceRow: LibraryRow { reviewRows[reviewIndex] }

    private var currentRow: LibraryRow {
        model.rows.first(where: { $0.id == sourceRow.id }) ?? sourceRow
    }

    private var rowIsAvailable: Bool {
        model.rows.contains { $0.id == sourceRow.id && $0.snapshot == sourceRow.snapshot && $0.statusKind != .skipped }
    }

    private var providerID: ProviderID {
        currentRow.isMusic ? model.settings.musicProviderID : model.settings.providerID
    }

    private var needsAnimeSourceEpisodes: Bool {
        providerID == .jikan && draft.animeSearchKind == .series
    }

    private var canSearch: Bool {
        rowIsAvailable && !model.isBusy && resolutionRowID == nil && !model.settings.isSavingCredentials &&
            model.settings.providerSetupMessage(for: providerID) == nil &&
            !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            (!currentRow.isMusic || draft.yearIsValid)
    }

    private var parsedAnimeEpisodes: [Int]? {
        let fields = draft.animeSourceEpisodes.split(separator: ",", omittingEmptySubsequences: false)
        let numbers = fields.compactMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        guard !fields.isEmpty, fields.count <= 100, numbers.count == fields.count,
              numbers.allSatisfy({ $0 > 0 && $0 < 100_000 }), Set(numbers).count == numbers.count else { return nil }
        return numbers
    }

    private func search() {
        guard canSearch else { return }
        searchCancellationRequested = false
        selectedID = nil
        model.searchCandidates(for: sourceRow.id, query: draft.title,
                               kindOverride: providerID == .jikan ? draft.animeSearchKind : nil,
                               artist: currentRow.isMusic ? draft.artist : nil,
                               album: currentRow.isMusic ? draft.album : nil,
                               year: currentRow.isMusic ? draft.year : nil)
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
        guard let selectedID, rowIsAvailable, !model.isBusy, resolutionRowID == nil,
              model.candidateRows(for: sourceRow.id, kind: providerID == .jikan ? draft.animeSearchKind : nil)
                .contains(where: { $0.id == selectedID }) else { return }
        let rowID = sourceRow.id
        resolutionRowID = rowID
        resolvedRowID = nil
        searchCancellationRequested = false
        if needsAnimeSourceEpisodes {
            guard let sourceNumbers = parsedAnimeEpisodes else { resolutionRowID = nil; return }
            model.chooseCandidate(selectedID, for: rowID, sourceEpisodeNumbers: sourceNumbers,
                                  onResolved: { matchResolved(for: rowID) })
        } else {
            model.chooseCandidate(selectedID, for: rowID, onResolved: { matchResolved(for: rowID) })
        }
        finishResolutionIfReady()
    }

    private func matchResolved(for rowID: UUID) {
        guard sessionIsActive, resolutionRowID == rowID, sourceRow.id == rowID else { return }
        resolvedRowID = rowID
        finishResolutionIfReady()
    }

    private func finishResolutionIfReady() {
        guard !model.isBusy else { return }
        let succeeded = sessionIsActive && resolvedRowID == sourceRow.id && resolutionRowID == sourceRow.id
        resolutionRowID = nil
        resolvedRowID = nil
        guard succeeded else { return }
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
        draft = savedDrafts[sourceRow.id] ?? CandidateSearchDraft(row: currentRow)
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

    init(row: LibraryRow) {
        title = row.title
        artist = row.artist
        album = row.album
        year = row.year.map(String.init) ?? ""
        animeSearchKind = row.metadata?.confirmed == true && row.metadata?.kind == .movie ? .movie : .series
        animeSourceEpisodes = (row.metadata?.anime?.sourceEpisodeNumbers ?? row.parsed.episodes)
            .map(String.init).joined(separator: ", ")
    }

    var yearIsValid: Bool {
        let value = year.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty || Int(value).map { (1...9999).contains($0) } == true
    }
}

private struct CandidateSearchKind: Equatable {
    let rowID: UUID
    let kind: MediaKind
}

private struct CandidateSearchHeader: View {
    let row: LibraryRow
    let currentPath: String
    let provider: ProviderID
    @Binding var draft: CandidateSearchDraft
    let isBusy: Bool
    let setupMessage: String?
    let serviceNotice: String?
    let isAnimeProvider: Bool
    let sourceEpisodesAreValid: Bool
    let canSearch: Bool
    let search: () -> Void
    let providerSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Choose a Match").font(.title2.bold())
            Text(row.currentName)
                .font(.system(.callout, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            LabeledContent("Source Path") {
                Text(currentPath)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(currentPath)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            HStack {
                TextField(row.isMusic ? "Search Track Title" : "Search Movie or Series Title", text: $draft.title)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(search)
                    .disabled(isBusy)
                    .help("Search text does not change your confirmed metadata")
                    .accessibilityIdentifier("candidateSearch")
                Button("Search", action: search)
                    .disabled(!canSearch)
            }
            if row.isMusic {
                CandidateMusicSearchFields(draft: $draft, isBusy: isBusy, search: search)
                Text("These fields only change the search. Choosing an exact match confirms its catalog metadata, not the text you enter here. Leave an optional field blank to remove that search constraint.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if isAnimeProvider {
                Picker("Anime Search Type", selection: $draft.animeSearchKind) {
                    Text("Series / Episodes").tag(MediaKind.series)
                    Text("Movie").tag(MediaKind.movie)
                }
                .pickerStyle(.segmented)
                .disabled(isBusy)
                .accessibilityIdentifier("animeSearchType")
            }
            LabeledContent("Metadata Provider", value: provider.displayName)
                .font(.callout)
            Text("Only this provider receives your search. Your naming profile controls the filename after you choose a match.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let setupMessage {
                HStack(alignment: .top) {
                    Label(setupMessage, systemImage: "info.circle")
                        .font(.caption)
                    Spacer()
                    Button("Provider Settings…", action: providerSettings)
                        .disabled(isBusy)
                }
            } else if provider == .iTunes || provider == .jikan {
                Label("No account or API key needed.", systemImage: "checkmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let serviceNotice {
                Label(serviceNotice, systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("candidateProviderNotice")
            }
            if row.isMusic {
                Text("Choose the correct artist and release. Disc and track positions must belong to that release; missing catalog facts remain unknown.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if isAnimeProvider, draft.animeSearchKind == .series {
                TextField("MyAnimeList Entry Episodes, e.g. 1, 2", text: $draft.animeSourceEpisodes)
                    .textFieldStyle(.roundedBorder)
                    .disabled(isBusy)
                    .accessibilityIdentifier("animeSourceEpisodes")
                if !sourceEpisodesAreValid {
                    Label("Before choosing a match, enter distinct episode numbers from 1 to 99,999, separated by commas.", systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text("Enter the episode numbers from the exact MyAnimeList entry you choose. Any prefilled filename numbers are unverified. Use positive numbers separated by commas; do not enter a range.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("Seasons, parts and specials may be separate MyAnimeList entries. After this match resolves, review an explicit series, season and episode mapping for your server. Jikan does not supply a Plex or Jellyfin order.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if isAnimeProvider {
                Text("Choose the exact MyAnimeList movie entry and release year. A year in the filename does not establish whether the file is a movie or an episode.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if let season = row.season {
                LabeledContent("Episode Mapping", value: String(localized: "Season \(season) · Episodes \(row.episodeNumbers)"))
                    .font(.callout)
                Text("These season and episode numbers do not establish a catalog or episode order. Check them against \(provider.displayName)'s aired order before choosing a match, especially for files renamed with another catalog.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("Every listed episode must exist in that aired order. DVD and anime absolute numbering are not converted; verify the mapping manually when they differ.")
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
                Text("Use a match for each file. Previous and Next leave metadata unchanged.")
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
    let searchError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let searchError {
                Label(searchError, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
                    .help(searchError)
            }
            if let candidate {
                CandidateSelectionDetails(candidate: candidate)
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
    let needsAnimeMapping: Bool
    let canChoose: Bool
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
            Button(action: choose) {
                if needsAnimeMapping { Text("Review Episode Mapping…") }
                else { Text("Use This Match") }
            }
            .buttonStyle(.borderedProminent)
            .disabled(!canChoose)
            .help(needsAnimeMapping
                ? "Resolve the exact MyAnimeList entry, then review this file’s destination episode mapping"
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

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if isBusy {
                    ProgressView()
                    if cancellationRequested { Text("Stopping the search…").font(.headline) }
                    else { Text("Searching \(provider)…").font(.headline) }
                    Text("Your reviewed metadata stays available while the catalog responds.")
                        .foregroundStyle(.secondary)
                } else if let error {
                    ContentUnavailableView("Search Needs Attention", systemImage: "magnifyingglass",
                                           description: Text(error))
                    Text("Check the catalog message before retrying. Only \(provider) will be searched; your reviewed metadata is preserved.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button("Retry Search", action: retry).disabled(!canSearch)
                    Text("You can also cancel this sheet and use Edit Metadata… to continue offline.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if cancellationRequested {
                    ContentUnavailableView("Search Cancelled", systemImage: "stop.circle",
                                           description: Text("Your reviewed metadata is preserved. Search again when you are ready, or cancel this sheet and use Edit Metadata… offline."))
                    Button("Search Again", action: retry).disabled(!canSearch)
                } else if searchCompleted {
                    if isMusic {
                        ContentUnavailableView("No Matches", systemImage: "magnifyingglass",
                                               description: Text("Try another track title, artist, album or year in the search fields above. Leave optional fields blank to broaden the search. Close this sheet and choose Edit Metadata… to continue offline."))
                    } else {
                        ContentUnavailableView("No Matches", systemImage: "magnifyingglass",
                                               description: Text("Try another movie or series title, or cancel this sheet and use Edit Metadata… to name the file manually without a catalog."))
                    }
                } else {
                    ContentUnavailableView("Search the Catalog", systemImage: "magnifyingglass",
                                           description: Text("Search for a title, or close this sheet and use Edit Metadata to name this file manually."))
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

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(candidate.title).font(.headline)
            Text(candidate.subtitle).foregroundStyle(.secondary)
            if let overview = candidate.overview {
                Text(overview).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            if let url = candidate.catalogURL {
                Link(candidate.providerLabel, destination: url).font(.caption)
            } else {
                Text(candidate.providerLabel).font(.caption).foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

private struct CandidateSelectionDetails: View {
    let candidate: CandidateRow

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Selected Catalog Record").font(.headline)
                Spacer()
                if let url = candidate.catalogURL {
                    Link(destination: url) { Text("View on \(candidate.providerLabel)") }
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if let overview = candidate.overview {
                        Text(overview).font(.callout)
                    }
                    CatalogRecordDetails(identity: candidate.identity, music: candidate.music)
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
