import AppKit
import ReelFinchDomain
import SwiftUI
import UniformTypeIdentifiers

/// A reused list row may still own a previous request's state. Only render
/// the image when it belongs to the current source and rendition.
@MainActor
struct PosterTile: View {
    let store: WorkspaceArtwork
    let source: ArtworkSource
    let width: CGFloat
    var size: CatalogPoster.Size = .thumbnail
    @State private var loaded: Loaded?
    @State private var failed: Request?
    @State private var attempt = 0

    private struct Request: Hashable {
        let source: ArtworkSource
        let size: CatalogPoster.Size
        let attempt: Int
    }

    private struct Loaded {
        let request: Request
        let image: CGImage
    }

    var body: some View {
        let request = Request(source: source, size: size, attempt: attempt)
        let shape = RoundedRectangle(cornerRadius: min(9, width / 10), style: .continuous)
        ZStack {
            shape.fill(.quaternary.opacity(0.6))
            if let loaded, loaded.request == request {
                Image(loaded.image, scale: 1, label: Text("Poster image"))
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .accessibilityIdentifier(size == .preview ? "renderedPosterPreview" : "renderedPosterThumbnail")
            } else if failed == request {
                if size == .preview {
                    VStack(spacing: 10) {
                        Label("Poster unavailable", systemImage: "photo")
                            .foregroundStyle(.secondary)
                        Button("Try Again") { attempt += 1 }
                    }
                } else {
                    Image(systemName: "photo").foregroundStyle(.secondary)
                }
            } else if width >= 36 {
                ProgressView().controlSize(.small)
            }
        }
        .frame(width: width, height: width * 1.5)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.secondary.opacity(0.2), lineWidth: 0.5))
        .task(id: request) {
            loaded = nil
            failed = nil
            do {
                let image = try await store.image(for: source, size: size)
                try Task.checkCancellation()
                loaded = Loaded(request: request, image: image)
            } catch {
                if !Task.isCancelled { failed = request }
            }
        }
    }
}

@MainActor
struct PosterPreviewButton: View {
    let store: WorkspaceArtwork
    let source: ArtworkSource
    let title: String
    let width: CGFloat
    @State private var presented = false

    var body: some View {
        Button { presented = true } label: {
            PosterTile(store: store, source: source, width: width)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.caption2.bold())
                        .foregroundStyle(.primary)
                        .padding(5)
                        .background(.regularMaterial, in: Circle())
                        .padding(5)
                }
        }
        .buttonStyle(.plain)
        .help("Open a larger poster preview")
        .accessibilityLabel("Preview poster for \(title)")
        .accessibilityValue(source.credit)
        .accessibilityIdentifier("previewPoster")
        .popover(isPresented: $presented) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    Text(title).font(.headline).lineLimit(2).help(title)
                    Spacer(minLength: 12)
                    Button { presented = false } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close poster preview")
                    .accessibilityIdentifier("closePosterPreview")
                }
                PosterTile(store: store, source: source, width: 268, size: .preview)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Poster preview for \(title)")
                    .accessibilityIdentifier("largePoster")
                HStack(spacing: 6) {
                    Text("Artwork").foregroundStyle(.secondary)
                    switch source {
                    case .online(let poster, _):
                        if let url = URL(string: poster.provider == .tmdb ? "https://www.themoviedb.org/" : "https://thetvdb.com/") {
                            Link(source.credit, destination: url)
                        }
                    case .local:
                        Text(source.credit)
                    }
                }
                .font(.caption)
            }
            .frame(width: 268)
            .padding(16)
        }
        .onChange(of: source) { presented = false }
    }
}

@MainActor
struct InspectorArtwork: View {
    let model: LibraryModel
    let row: LibraryRow

    var body: some View {
        if let source = model.artwork.source(for: row, activeCatalog: model.settings.providerID) {
            VStack(spacing: 5) {
                PosterPreviewButton(store: model.artwork, source: source, title: row.title, width: 78)
                Text(source.credit).font(.caption2).foregroundStyle(.secondary)
            }
            .accessibilityIdentifier("inspectorPoster")
        }
    }
}

/// Local artwork is explicitly selected, never discovered by probing a media
/// folder. The preview is distinct from choosing a match or approving a rename.
@MainActor
struct LocalPosterControls: View {
    let model: LibraryModel
    let row: LibraryRow
    @State private var reading = false
    @State private var presentationID: UUID?
    @State private var openPanel: NSOpenPanel?
    @State private var preview: LocalPosterChoice?
    @State private var error: String?

    private var hasLocal: Bool {
        if case .local = model.artwork.source(for: row, activeCatalog: model.settings.providerID) { return true }
        return false
    }

    var body: some View {
        if row.snapshot.kind == .video && row.statusKind != .skipped {
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    Task { await choose() }
                } label: {
                    Label(hasLocal ? String(localized: "Change Local Poster…") : String(localized: "Choose Local Poster…"),
                          systemImage: "photo")
                }
                .accessibilityIdentifier("chooseLocalPoster")
                .disabled(!hasLocal && model.artwork.atLocalLimit)
                if hasLocal {
                    Button("Remove Local Poster") { model.artwork.removeLocal(for: row.id) }
                        .accessibilityIdentifier("removeLocalPoster")
                } else if model.artwork.atLocalLimit {
                    Text("You can keep up to 16 local posters in this workspace. Remove a local poster before adding another.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    let choices = model.unlistedPosters
                    if !choices.isEmpty {
                        Menu("Remove Unlisted Poster") {
                            ForEach(choices) { choice in
                                Button {
                                    model.removeUnlistedPoster(choice)
                                } label: {
                                    Text(verbatim: choice.path)
                                }
                            }
                        }
                        .accessibilityIdentifier("removeUnlistedPoster")
                        .help("Release one local poster for a video outside this scan. The image and video files stay unchanged.")
                    }
                }
                if reading {
                    ProgressView().controlSize(.small)
                } else if let error {
                    Text(error).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .disabled(!model.canStartWorkspaceAction || reading)
            .help("Choose an existing image for this file in the current workspace. No files are copied or renamed.")
            .onDisappear {
                openPanel?.cancel(nil)
                finishPresentation()
            }
            .sheet(item: $preview, onDismiss: finishPresentation) { choice in
                VStack(alignment: .leading, spacing: 12) {
                    Text("Review Local Poster").font(.title2.bold())
                    Text(row.currentName).font(.body.monospaced()).textSelection(.enabled)
                        .lineLimit(3).truncationMode(.middle).help(row.currentName)
                    Image(choice.image, scale: 1, label: Text("Selected artwork"))
                        .resizable().scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 360)
                        .accessibilityLabel("Selected artwork")
                    Text("This image stays in memory for this workspace. It won’t change your metadata or be written to your media folder.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("Cancel") { preview = nil }.keyboardShortcut(.cancelAction)
                        Spacer()
                        Button("Use Poster") {
                            guard model.canReviewPoster(presentationID, for: choice.file) else { preview = nil; return }
                            do { try model.artwork.save(choice, for: row.snapshot) }
                            catch { self.error = error.localizedDescription }
                            preview = nil
                        }
                        .disabled(!model.canReviewPoster(presentationID, for: choice.file))
                        .keyboardShortcut(.defaultAction)
                        .accessibilityIdentifier("useLocalPoster")
                    }
                }
                .frame(width: 380)
                .padding(22)
            }
        }
    }

    private func finishPresentation() {
        guard let id = presentationID else { return }
        model.endPosterPresentation(id)
        presentationID = nil
    }

    private func choose() async {
        guard !reading, let token = model.beginPosterPresentation(for: row.snapshot) else { return }
        presentationID = token
        reading = true
        error = nil
        defer {
            reading = false
            openPanel = nil
            if preview == nil && presentationID == token { finishPresentation() }
        }
        let panel = NSOpenPanel()
        openPanel = panel
        panel.title = String(localized: "Choose Local Poster")
        panel.prompt = String(localized: "Preview")
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.resolvesAliases = false
        panel.allowedContentTypes = [.jpeg, .png, .webP]
        guard await panel.begin() == .OK, let url = panel.url, model.canReviewPoster(token, for: row.snapshot) else { return }
        do {
            let loaded = try await model.artwork.readSelection(url, for: row.snapshot)
            guard model.canReviewPoster(token, for: loaded.file) else { return }
            preview = loaded
        } catch is CancellationError {
            return
        } catch {
            if model.selectedRow?.snapshot == row.snapshot { self.error = error.localizedDescription }
        }
    }
}
