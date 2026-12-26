import SwiftUI
import ReelFinchDomain

@MainActor
struct ManualMetadataSheet: View {
    let row: LibraryRow
    let model: LibraryModel
    let reviewRows: [LibraryRow]
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ManualMetadataDraft(kind: .movie)
    @State private var loadedDraft = ManualMetadataDraft(kind: .movie)
    @State private var validationMessage: String?
    @State private var savedMessage: String?
    @State private var editingSource: LibraryRow?
    @State private var queueIDs: [UUID] = []
    @State private var hasLoaded = false

    init(row: LibraryRow, model: LibraryModel, reviewRows: [LibraryRow] = []) {
        self.row = row
        self.model = model
        self.reviewRows = reviewRows
    }

    var body: some View {
        let source = editingSource ?? row
        VStack(alignment: .leading, spacing: 0) {
            ManualMetadataHeader(currentName: source.currentName, currentPath: model.currentPath(for: source),
                position: queuePosition, count: queueIDs.count)
            Divider()
            ManualMetadataForm(draft: $draft, isMusic: source.isMusic)
                .id(source.id)
                .disabled(model.isBusy)
            Divider()
            ManualMetadataFooter(validationMessage: validationMessage, savedMessage: savedMessage,
                showsNavigation: queueIDs.count > 1, canSave: canSave,
                hasPrevious: neighborID(offset: -1) != nil, hasNext: neighborID(offset: 1) != nil,
                cancel: { dismiss() }, save: save,
                previous: { saveAndNavigate(offset: -1) }, next: { saveAndNavigate(offset: 1) })
        }
        .frame(width: 620, height: 750)
        .onAppear(perform: load)
        .onChange(of: draft) { _, _ in
            validationMessage = nil
            if draft != loadedDraft { savedMessage = nil }
        }
    }

    private var canSave: Bool {
        hasLoaded && !model.isBusy && !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var queuePosition: Int {
        queueIDs.firstIndex(of: (editingSource ?? row).id).map { $0 + 1 } ?? 1
    }

    private func load() {
        guard !hasLoaded else { return }
        var seen: Set<UUID> = []
        queueIDs = reviewRows.map(\.id).filter { seen.insert($0).inserted }
        if !queueIDs.contains(row.id) { queueIDs = [row.id] }
        loadDraft(from: row)
        hasLoaded = true
    }

    private func loadDraft(from source: LibraryRow) {
        editingSource = source
        draft = ManualMetadataDraft(parsed: source.parsed, selection: source.metadata)
        if source.isMusic { draft.kind = .music }
        loadedDraft = draft
        validationMessage = nil
        savedMessage = nil
    }

    private func neighborID(offset: Int) -> UUID? {
        guard let index = queueIDs.firstIndex(of: (editingSource ?? row).id) else { return nil }
        let nextIndex = index + offset
        return queueIDs.indices.contains(nextIndex) ? queueIDs[nextIndex] : nil
    }

    private func save() {
        validationMessage = model.confirmManual(editingSource ?? row, draft: draft)
        if validationMessage == nil { dismiss() }
    }

    private func saveAndNavigate(offset: Int) {
        guard let nextID = neighborID(offset: offset) else { return }
        let source = editingSource ?? row
        validationMessage = model.confirmManual(source, draft: draft)
        guard validationMessage == nil else { return }
        // Revisited rows must use the newly saved model metadata, never the initial queue snapshot.
        guard let next = model.editingRow(for: nextID) else {
            if let current = model.editingRow(for: source.id) { loadDraft(from: current) }
            savedMessage = String(localized: "This file was saved. The next file is no longer available; close and reopen Edit Metadata to refresh the queue.")
            return
        }
        withAnimation(.snappy(duration: 0.25)) {
            loadDraft(from: next)
        }
    }
}

private struct ManualMetadataHeader: View {
    let currentName: String
    let currentPath: String
    let position: Int
    let count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Edit Metadata").font(.title2.bold())
                Spacer()
                if count > 1 {
                    Text("File \(position) of \(count)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.secondary.opacity(0.12), in: Capsule())
                        .accessibilityIdentifier("manualQueuePosition")
                }
            }
            if count > 1 {
                Text("Save & Previous/Next saves only this file, then opens another file in this queue. Editing does not include a file for renaming. The queue can include files hidden by workspace filters.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(currentName)
                .font(.system(.callout, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .lineLimit(2)
                .help(currentName)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Source Path")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(currentPath, forType: .string)
                    } label: {
                        Label("Copy Path", systemImage: "doc.on.doc")
                            .labelStyle(.iconOnly)
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .help("Copy source path to clipboard")
                }
                ScrollView(.vertical) {
                    Text(currentPath)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .help(currentPath)
                        .accessibilityIdentifier("manualSourcePath")
                }
                .frame(height: 44)
            }
            Text("New entries are Manual. Catalog edits retain their source and record your overrides. Changing Movie/TV kind starts a new Manual selection.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
    }
}

private struct ManualMetadataForm: View {
    @Binding var draft: ManualMetadataDraft
    let isMusic: Bool

    var body: some View {
        Form {
            Section {
                Picker("Media Kind", selection: $draft.kind) {
                    if isMusic {
                        Text("Music").tag(MediaKind.music)
                    } else {
                        Text("Movie").tag(MediaKind.movie)
                        Text("TV Episode").tag(MediaKind.episode)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("manualMediaKind")
                TextField(titleLabel, text: $draft.title)
                    .accessibilityIdentifier("manualTitle")
                TextField(draft.kind == .episode ? "Series Premiere Year" : "Release Year",
                          text: $draft.year, prompt: Text("Unknown if empty"))
                    .help("Leave unknown years empty. TV uses the series premiere year.")
                    .accessibilityIdentifier("manualYear")
            }
            if draft.kind == .music {
                MusicMetadataFields(artist: $draft.artist, album: $draft.album, albumArtist: $draft.albumArtist,
                    track: $draft.track, disc: $draft.disc, discCount: $draft.discCount)
            } else if draft.kind == .episode {
                EpisodeMetadataFields(season: $draft.season, episodes: $draft.episodes,
                    titles: $draft.episodeTitles, numbers: (try? draft.episodeNumbers()) ?? [])
            } else {
                MovieMetadataFields(edition: $draft.edition, part: $draft.part)
            }
        }
        .formStyle(.grouped)
    }

    private var titleLabel: LocalizedStringKey {
        switch draft.kind {
        case .music: "Track Title"
        case .episode: "Series Title"
        default: "Movie Title"
        }
    }
}

private struct ManualMetadataFooter: View {
    let validationMessage: String?
    let savedMessage: String?
    let showsNavigation: Bool
    let canSave: Bool
    let hasPrevious: Bool
    let hasNext: Bool
    let cancel: () -> Void
    let save: () -> Void
    let previous: () -> Void
    let next: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let validationMessage {
                Label(validationMessage, systemImage: "exclamationmark.circle")
                    .foregroundStyle(.red)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("manualValidation")
            }
            if let savedMessage {
                Label(savedMessage, systemImage: "checkmark.circle")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if showsNavigation {
                HStack {
                    Button("Save & Previous", systemImage: "chevron.left", action: previous)
                        .disabled(!canSave || !hasPrevious)
                        .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                        .help("Save only this file’s workspace metadata, then edit the previous file. Files and embedded tags stay unchanged.")
                        .accessibilityIdentifier("saveMetadataPrevious")
                    Spacer()
                    Button("Save & Next", systemImage: "chevron.right", action: next)
                        .disabled(!canSave || !hasNext)
                        .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                        .help("Save only this file’s workspace metadata, then edit the next file. Files and embedded tags stay unchanged.")
                        .accessibilityIdentifier("saveMetadataNext")
                }
                Text("Each navigation action saves only the current file. Cancel discards its unsaved edits; earlier saves remain.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("Save updates workspace metadata only. Files and embedded tags stay unchanged. Review Changes shows filenames and folders before Apply.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Cancel", role: .cancel, action: cancel)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save Metadata", action: save)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
                    .help("Save this file’s workspace metadata and close. Files and embedded tags stay unchanged. Use Review Changes before Apply.")
                    .accessibilityIdentifier("saveMetadata")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}

private struct MovieMetadataFields: View {
    @Binding var edition: String
    @Binding var part: String

    var body: some View {
        Section {
            TextField("Edition", text: $edition, prompt: Text("e.g. Director’s Cut"))
                .accessibilityIdentifier("manualEdition")
            TextField("Part Number", text: $part, prompt: Text("Only for a split movie"))
                .accessibilityIdentifier("manualPart")
            Text("Leave edition or part empty to remove it. A part is a segment of one movie, such as part 1 of 2.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct EpisodeMetadataFields: View {
    @Binding var season: String
    @Binding var episodes: String
    @Binding var titles: [Int: String]
    let numbers: [Int]

    var body: some View {
        Section {
            TextField("Season", text: $season, prompt: Text("0 for specials"))
                .accessibilityIdentifier("manualSeason")
            TextField("Episodes", text: $episodes, prompt: Text("e.g. 2 or 2, 3"))
                .accessibilityIdentifier("manualEpisodes")
            ForEach(numbers, id: \.self) { number in
                TextField("Episode \(number) Title", text: Binding(get: { titles[number] ?? "" }, set: { titles[number] = $0 }))
                    .accessibilityIdentifier(numbers.count == 1 ? "manualEpisodeTitle" : "manualEpisodeTitle-\(number)")
            }
            Text("Enter a season and each episode number. Titles stay attached to their episode numbers; + is ordinary title text. A title is required when your naming template uses it.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct MusicMetadataFields: View {
    @Binding var artist: String
    @Binding var album: String
    @Binding var albumArtist: String
    @Binding var track: String
    @Binding var disc: String
    @Binding var discCount: String

    var body: some View {
        Section {
            TextField("Artist", text: $artist, prompt: Text("Unknown if empty"))
                .accessibilityIdentifier("manualArtist")
            TextField("Album", text: $album, prompt: Text("Unknown if empty"))
                .accessibilityIdentifier("manualAlbum")
            TextField("Album Artist", text: $albumArtist, prompt: Text("Unknown if empty"))
                .accessibilityIdentifier("manualAlbumArtist")
            TextField("Track Number", text: $track, prompt: Text("e.g. 3"))
                .accessibilityIdentifier("manualTrack")
            TextField("Disc Number", text: $disc, prompt: Text("Unknown if empty"))
                .accessibilityIdentifier("manualDisc")
            TextField("Total Discs", text: $discCount, prompt: Text("Unknown if empty"))
                .accessibilityIdentifier("manualDiscCount")
            Text("Saved metadata guides naming; embedded tags, artwork and lyrics stay unchanged. Plex and Jellyfin presets require a track number. Leave unknown facts empty.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
