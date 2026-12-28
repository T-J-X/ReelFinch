import Foundation
import Observation
import ReelFinchDomain

enum NamePreviewFormat: String, CaseIterable, Identifiable, Hashable, Sendable {
    case current, standard, plex, jellyfin, tvNumbersOnly
    var id: String { rawValue }
    var title: String {
        switch self {
        case .current: String(localized: "Current Naming Settings")
        case .standard: String(localized: "Standard")
        case .plex: String(localized: "Plex")
        case .jellyfin: String(localized: "Jellyfin")
        case .tvNumbersOnly: String(localized: "TV Numbers Only")
        }
    }

    func policy(current: NamingPolicy) -> NamingPolicy {
        switch self {
        case .current: current
        case .standard: NamingPreset.standard.policy
        case .plex: NamingPreset.plex.policy
        case .jellyfin: NamingPreset.jellyfin.policy
        case .tvNumbersOnly:
            NamingPolicy(version: current.version, movieTemplate: current.movieTemplate,
                episodeTemplate: NamingTemplate(source: "{series} - S{season:02}E{episode:02}"),
                maximumNameBytes: current.maximumNameBytes, musicTemplate: current.musicTemplate, preset: current.preset)
        }
    }
}

/// Display-only snapshot. This model cannot confirm metadata, save settings or execute a rename.
@MainActor @Observable
final class NamePreviewModel {
    let folderName: String
    let currentProfileName: String
    let sourceFileCount: Int
    var format: NamePreviewFormat = .current { didSet { if format != oldValue { regenerate() } } }
    private(set) var rows: [ReadOnlyNamePreviewRow] = []
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    @ObservationIgnored private let files: [FileSnapshot]
    @ObservationIgnored private let selections: [UUID: MetadataSelection]
    @ObservationIgnored private let includedIDs: Set<UUID>
    @ObservationIgnored private let currentPolicy: NamingPolicy
    @ObservationIgnored private let rootIdentity: FileIdentity?
    @ObservationIgnored private let destinations: [UUID: RenameDestination]
    @ObservationIgnored private let additionalRoots: [RenameRoot]
    @ObservationIgnored private let destinationOccupants: [DestinationOccupant]
    @ObservationIgnored private let plannedDirectories: [PlannedDirectory]
    @ObservationIgnored private let rootURLs: [UUID: URL]
    @ObservationIgnored private let worker = AppStorageWorker()
    @ObservationIgnored private var renderTask: Task<Void, Never>?
    @ObservationIgnored private var revision = UUID()
    @ObservationIgnored private var isClosed = false

    init(folderName: String, files: [FileSnapshot], selections: [UUID: MetadataSelection],
         includedIDs: Set<UUID>, currentPolicy: NamingPolicy, currentProfileName: String,
         rootIdentity: FileIdentity? = nil, destinations: [UUID: RenameDestination] = [:],
         additionalRoots: [RenameRoot] = [], destinationOccupants: [DestinationOccupant] = [],
         plannedDirectories: [PlannedDirectory] = [],
         rootURLs: [UUID: URL] = [:]) {
        self.folderName = folderName
        self.files = files
        self.selections = selections
        self.includedIDs = includedIDs
        self.currentPolicy = currentPolicy
        self.currentProfileName = currentProfileName
        self.rootIdentity = rootIdentity
        self.destinations = destinations
        self.additionalRoots = additionalRoots
        self.destinationOccupants = destinationOccupants
        self.plannedDirectories = plannedDirectories
        self.rootURLs = rootURLs
        sourceFileCount = includedIDs.count
        regenerate()
    }

    var plannedDirectoryPaths: [String] {
        plannedDirectories.map { path(rootID: $0.rootID, relativePath: $0.components.joined(separator: "/")) }.sorted()
    }

    var hasDestination: Bool { !destinations.isEmpty }
    var usesScanOnlyEvidence: Bool { rootIdentity?.volumeUUID.isEmpty != false }

    func currentPath(for row: ReadOnlyNamePreviewRow) -> String {
        path(rootID: row.file.rootID, relativePath: row.file.relativeComponents.joined(separator: "/"))
    }

    func proposedPath(for row: ReadOnlyNamePreviewRow) -> String? {
        guard let rootID = row.destinationRootID, let relativePath = row.destinationRelativePath else { return nil }
        return path(rootID: rootID, relativePath: relativePath)
    }

    private func path(rootID: UUID, relativePath: String) -> String {
        if let root = rootURLs[rootID] {
            return root.appendingPathComponent(relativePath).path
        }
        let label = rootID == files.first?.rootID ? folderName : "Folder \(rootID.uuidString)"
        return label + "/" + relativePath
    }

    func cancel() {
        isClosed = true
        revision = UUID()
        renderTask?.cancel()
        renderTask = nil
        isLoading = false
    }

    private func regenerate() {
        guard !isClosed else { return }
        renderTask?.cancel()
        let requestRevision = UUID()
        revision = requestRevision
        rows = []
        errorMessage = nil
        isLoading = true
        let files = files, selections = selections, included = includedIDs
        let policy = format.policy(current: currentPolicy)
        let worker = worker
        let rootIdentity = rootIdentity, destinations = destinations, additionalRoots = additionalRoots
        let destinationOccupants = destinationOccupants
        let plannedDirectories = plannedDirectories
        let rootDirectoryNames = rootURLs.mapValues(\.lastPathComponent)
        renderTask = Task { [weak self] in
            do {
                try Task.checkCancellation()
                let result = try await worker.runCancellable { flag in
                    try ReadOnlyNamePreview.make(files: files, selections: selections, selectedIDs: included, policy: policy,
                        rootIdentity: rootIdentity, destinations: destinations, additionalRoots: additionalRoots,
                        destinationOccupants: destinationOccupants, plannedDirectories: plannedDirectories,
                        rootDirectoryNames: rootDirectoryNames) {
                            if flag.isCancelled { throw CancellationError() }
                        }
                }
                try Task.checkCancellation()
                guard let self, !self.isClosed, self.revision == requestRevision else { return }
                self.rows = result
                self.isLoading = false
                self.renderTask = nil
            } catch {
                guard let self, !self.isClosed, self.revision == requestRevision else { return }
                self.isLoading = false
                self.renderTask = nil
                if !(error is CancellationError) { self.errorMessage = error.localizedDescription }
            }
        }
    }
}
