import AppKit
import Foundation
import Observation
import ReelFinchDomain
import ReelFinchFileSystem
import ReelFinchProviders

@MainActor @Observable
final class LibraryModel {
    let settings: SettingsModel
    let artwork = WorkspaceArtwork()
    private var workspace = WorkspaceRows() { didSet { invalidateTargets() } }
    private var visible = WorkspaceRows()
    var rows: [LibraryRow] { workspace.values }
    var visibleRows: [LibraryRow] { visible.values }
    var selection: Set<UUID> = [] { didSet { selectedTargets = nil } }
    var filter: LibraryFilter = .all { didSet { updateVisibleRows() } }
    var mediaFilter: LibraryMediaFilter = .all { didSet { updateVisibleRows() } }
    var inclusionFilter: LibraryInclusionFilter = .all { didSet { updateVisibleRows() } }
    var searchText = "" { didSet { updateVisibleRows() } }
    var sortOrder = [KeyPathComparator(\LibraryRow.currentName)] { didSet { updateVisibleRows() } }
    private(set) var folderURL: URL?
    private(set) var statusMessage = "Choose a folder to start."
    private(set) var isBusy = false
    private(set) var isApplying = false
    enum FileEditor { case manual, candidates }
    var fileEditor: FileEditor?
    private var isEditingFileMetadata: Bool { fileEditor != nil }
    private var catalogPresentationID: UUID?
    private var posterPresentationID: UUID?
    var errorMessage: String?
    private(set) var requestedManualEditRowID: UUID?
    private(set) var namePreview: NamePreviewModel?
    private(set) var batchMetadata: BatchMetadataModel?
    private(set) var destinationEditor: DestinationModel?
    private(set) var animeMapping: AnimeMappingModel?
    private var preparedReview: ReviewPresentation?
    var previewPlan: RenamePlan? { preparedReview?.plan }
    var previewRows: [ReviewRow] { preparedReview?.rows ?? [] }
    var previewChanges: ReviewedFileChanges? { preparedReview?.changes }
    var previewPlannedDirectoryPaths: [String] { preparedReview?.plannedPaths ?? [] }
    var previewIssues: [String] { preparedReview?.issues ?? [] }
    var previewIssueDetails: [ReviewIssueRow] { preparedReview?.details ?? [] }
    var previewIsUndo: Bool { preparedReview?.mode == .undo }
    var previewIsRecovery: Bool { preparedReview?.mode == .recovery }
    func previewRow(for id: UUID?) -> ReviewRow? { preparedReview?.row(for: id) }
    var previewTitle: String { previewIsRecovery ? "Review Recovery" : (previewIsUndo ? "Review Undo" : "Review Changes") }
    var previewActionTitle: String {
        guard let count = previewChanges?.changed else { return "Rename Files" }
        if previewIsRecovery && count == 0 { return "Confirm Reconciliation" }
        return previewIsUndo ? "Undo \(count) File Changes" : "Rename \(count) Files"
    }
    private(set) var history: [HistoryItem] = []

    @ObservationIgnored private let access: FolderAccessStore
    @ObservationIgnored private let coordinator: RenameCoordinator
    @ObservationIgnored private let worker = AppStorageWorker()
    @ObservationIgnored private let supportURL: URL
    @ObservationIgnored private let launchArguments: [String]
    @ObservationIgnored private var workTask: Task<Void, Never>?
    @ObservationIgnored private var presentationTask: Task<Void, Never>?
    @ObservationIgnored private var filterTask: Task<Void, Never>?
    @ObservationIgnored private var cancellation = FileOperationCancellation()
    private var generation = UUID()
    @ObservationIgnored private var presentationGeneration = UUID()
    @ObservationIgnored private var isPreparingRows = false
    @ObservationIgnored private var presentationDirty = false
    @ObservationIgnored private var filterGeneration = UUID()
    @ObservationIgnored private var rootID: UUID?
    @ObservationIgnored private var rootIdentity: FileIdentity?
    @ObservationIgnored private var activeScan: UUID?
    @ObservationIgnored private var files: [FileSnapshot] = [] {
        didSet { fileGeneration = UUID() }
    }
    private var fileGeneration = UUID() { didSet { invalidateTargets() } }
    @ObservationIgnored private var indexedFileGeneration: UUID? { didSet { invalidateTargets() } }
    @ObservationIgnored private var indexedFiles: [UUID: FileSnapshot] = [:] { didSet { invalidateTargets() } }
    @ObservationIgnored private var metadata: [UUID: MetadataSelection] = [:] { didSet { invalidateTargets() } }
    @ObservationIgnored private var originalProviderMetadata: [UUID: MetadataSelection] = [:]
    @ObservationIgnored private var metadataRevisions: [UUID: UUID] = [:]
    private var includedIDs: Set<UUID> = [] { didSet { includedTargets = nil } }
    @ObservationIgnored private var selectedTargets: WorkspaceTargets?
    @ObservationIgnored private var includedTargets: WorkspaceTargets?
    private var targetRevision: UInt64 = 0
    private struct CandidateFailure {
        let request: CatalogSearchRequest?
        let message: String
    }
    private var candidates: [UUID: CatalogSearchResults] = [:]
    private var candidateSearchErrors: [UUID: CandidateFailure] = [:]
    @ObservationIgnored private var providerURLs: [UUID: URL] = [:]
    @ObservationIgnored private var rowErrors: [UUID: String] = [:]
    private var counts: [LibraryFilter: Int] = [:]
    private var visibleIncludedCount = 0
    private var scanComplete = false
    private var scannedRecursively = true
    @ObservationIgnored private var started = false
    @ObservationIgnored private var fixtureRootID: UUID?
    @ObservationIgnored private var selectionLimitedToImport = false
    @ObservationIgnored private var pendingImport: SelectedMediaFiles?
    @ObservationIgnored private var membership = ScanMembership()
    @ObservationIgnored private var reviewInvalidatedDuringScan = false
    @ObservationIgnored private var importPanel: NSOpenPanel?
    private var destinationConfiguration: DestinationConfiguration?
    @ObservationIgnored private var batchGeneration: UUID?
    @ObservationIgnored private var batchRevisions: [UUID: UUID] = [:]
    @ObservationIgnored private var animeMappingGeneration: UUID?
    @ObservationIgnored private var animeMappingRevision: UUID?
    @ObservationIgnored private var animeMappingSource: LibraryRow?
    #if DEBUG
    @ObservationIgnored private let fixtureInterruptionGate: FixtureInterruptionGate?
    #endif

    init(settings: SettingsModel? = nil, launchArguments: [String] = ProcessInfo.processInfo.arguments) {
        self.launchArguments = launchArguments
        var support = URL.applicationSupportDirectory.appendingPathComponent("ReelFinch", isDirectory: true)
        var testSession: UUID?
        if launchArguments.contains("--ui-testing") {
            let index = launchArguments.firstIndex(of: "--ui-test-session")
            let session = index.flatMap { launchArguments.indices.contains($0 + 1) ? UUID(uuidString: launchArguments[$0 + 1]) : nil } ?? UUID()
            testSession = session
            support.append(path: "UITests/\(session.uuidString)", directoryHint: .isDirectory)
        }
        if let settings { self.settings = settings }
        else if let testSession {
            let suite = "app.reelfinch.UITests.\(testSession.uuidString)"
            guard let preferences = UserDefaults(suiteName: suite) else {
                preconditionFailure("Cannot create isolated UI-test preferences.")
            }
            self.settings = SettingsModel(preferences: preferences,
                                          credentials: CredentialStore(service: suite))
        } else { self.settings = SettingsModel() }
        supportURL = support
        access = FolderAccessStore(directory: support)
        var hooks: FileSystemHooks?
        #if DEBUG
        if testSession != nil, launchArguments.contains("--ui-fixture"), launchArguments.contains("--ui-interrupt-after-first-rename") {
            let gate = FixtureInterruptionGate()
            fixtureInterruptionGate = gate
            hooks = FileSystemHooks { event, _ in gate.handle(event) }
        } else { fixtureInterruptionGate = nil }
        #endif
        coordinator = RenameCoordinator(journalDirectory: support.appendingPathComponent("Journal", isDirectory: true), hooks: hooks)
        self.settings.onChange = { [weak self] in self?.settingsChanged() }
        self.settings.onPosterReset = { [weak self] in self?.artwork.clearOnline() }
        self.settings.onPosterEnabled = { [weak self] in
            guard let self else { return }
            for (row, result) in self.candidates where result.request.provider == self.settings.providerID {
                self.artwork.register(result, rows: [row], session: self.artwork.generation)
                if let file = self.indexedFiles[row], self.isCurrentSnapshot(file), let selection = self.metadata[row] {
                    self.artwork.restoreReviewedPoster(from: result, file: file, selection: selection)
                }
            }
            if self.indexedFileGeneration == self.fileGeneration {
                self.artwork.activatePendingReviews(files: self.indexedFiles, metadata: self.metadata,
                                                    activeCatalog: self.settings.providerID)
            }
        }
        self.settings.onCredentialsWillChange = { [weak self] in
            guard let self else { return }
            if self.isBusy && !self.isApplying { self.cancelWork() }
            self.artwork.clearOnline()
            self.settingsChanged()
        }
    }

    var folderName: String { folderURL?.lastPathComponent ?? "No Folder Selected" }
    var selectedRow: LibraryRow? {
        guard selection.count == 1, let id = selection.first else { return nil }
        return workspace[id]
    }
    var selectedVisibleIndex: Int? { visible.index(of: selection) }
    func visibleRow(for id: UUID) -> LibraryRow? { visible[id] }

    /// Resolve the neighbor at click time. A filter, sort or keyboard
    /// selection can change while a navigation button is still on screen.
    func selectAdjacentFile(forward: Bool) -> UUID? {
        guard canStartWorkspaceAction, let target = visible.adjacent(to: selection, forward: forward),
              let current = workspace[target.id], isCurrentSnapshot(current.snapshot),
              isCurrentSnapshot(target.snapshot) else { return nil }
        selection = [current.id]
        return current.id
    }
    var includedCount: Int { includedIDs.count }
    var hiddenIncludedCount: Int { max(0, includedCount - visibleIncludedCount) }
    var readyCount: Int { counts[.ready, default: 0] }
    var isBrowsingCatalogs: Bool { catalogPresentationID != nil }

    func beginCatalogPresentation() -> UUID? {
        guard canStartWorkspaceAction else { return nil }
        let id = UUID()
        catalogPresentationID = id
        return id
    }

    @discardableResult
    func endCatalogPresentation(_ id: UUID) -> Bool {
        guard catalogPresentationID == id else { return false }
        catalogPresentationID = nil
        return true
    }

    /// A missing row in a filter or a partial scan is not an unlisted file.
    var unlistedPosters: [UnlistedPoster] {
        guard canStartWorkspaceAction, scanComplete, scannedRecursively == settings.includeSubfolders,
              indexedFileGeneration == fileGeneration else { return [] }
        return artwork.unlistedPosters(files: indexedFiles, scan: fileGeneration)
    }

    func removeUnlistedPoster(_ choice: UnlistedPoster) {
        guard choice.scan == fileGeneration, unlistedPosters.contains(where: {
            $0.id == choice.id && $0.row == choice.row
        }) else { return }
        artwork.removeUnlistedPoster(choice)
    }

    func beginPosterPresentation(for file: FileSnapshot) -> UUID? {
        guard canStartWorkspaceAction, selectedRow?.snapshot == file, file.kind == .video,
              isCurrentSnapshot(file) else { return nil }
        let id = UUID()
        posterPresentationID = id
        return id
    }

    func canReviewPoster(_ token: UUID?, for file: FileSnapshot) -> Bool {
        guard let token, posterPresentationID == token else { return false }
        return !isBusy && selectedRow?.snapshot == file && isCurrentSnapshot(file)
    }

    func endPosterPresentation(_ token: UUID) {
        if posterPresentationID == token { posterPresentationID = nil }
    }

    var canStartWorkspaceAction: Bool {
        !isBrowsingCatalogs && canInteractWithCatalogs
    }
    var canInteractWithCatalogs: Bool { !isEditingFileMetadata && readyForCatalogWork }

    // The native sheet holds the workspace edit lock until dismissal. Its
    // own controls must remain usable while unrelated commands stay locked.
    var canUseCandidateSheet: Bool {
        fileEditor == .candidates && !isBrowsingCatalogs && readyForCatalogWork && !settings.isSavingCredentials
    }

    private var readyForCatalogWork: Bool {
        !isBusy && posterPresentationID == nil && namePreview == nil && batchMetadata == nil &&
            destinationEditor == nil && animeMapping == nil && previewPlan == nil
    }
    var canPreview: Bool { canStartWorkspaceAction && scanComplete && scannedRecursively == settings.includeSubfolders && !includedIDs.isEmpty }
    var canPreviewNames: Bool { canPreview && previewPlan == nil && namePreview == nil }
    var canApplyPreview: Bool {
        guard let review = preparedReview, !isBusy, review.plan.generation == generation else { return false }
        return review.canApply
    }
    private var catalogSearchTargets: [LibraryRow] {
        let rows = rows
        return activeTargets.catalog.map { rows[$0] }
    }

    private func invalidateTargets() {
        // A catalog confirmation can arrive between a scan and publication
        // of its new rows. Coalesce bulk metadata edits until the next read.
        guard selectedTargets != nil || includedTargets != nil else { return }
        selectedTargets = nil
        includedTargets = nil
        targetRevision &+= 1
    }

    private func targets(forSelection selected: Bool) -> WorkspaceTargets {
        // Keep SwiftUI subscribed to both the IDs and the snapshot revision
        // on every read, including hits on the unobserved cache.
        let ids = selected ? selection : includedIDs
        _ = targetRevision
        if let targets = selected ? selectedTargets : includedTargets { return targets }
        let targets = WorkspaceTargets(workspace, ids: ids, kind: Self.batchKind) { row in
            isCurrentSnapshot(row.snapshot) && metadata[row.id] == row.metadata
        }
        if selected { selectedTargets = targets } else { includedTargets = targets }
        return targets
    }

    private var activeTargets: WorkspaceTargets { targets(forSelection: !selection.isEmpty) }
    var candidateReviewCount: Int { activeTargets.catalog.count }
    var candidateReviewRows: [LibraryRow] { catalogSearchTargets }
    var metadataEditorRows: [LibraryRow] {
        // A single selection opens the editor at that file while keeping included files
        // available for individual review. Selection never changes rename inclusion.
        guard selection.count == 1 else { return catalogSearchTargets }
        guard let selected = activeTargets.catalog.first else { return [] }
        let rows = rows
        var indices = targets(forSelection: false).catalog
        if !includedIDs.contains(rows[selected].id) {
            indices.insert(selected, at: indices.firstIndex(where: { $0 > selected }) ?? indices.endIndex)
        }
        return indices.map { rows[$0] }
    }

    func editingRow(for id: UUID) -> LibraryRow? {
        guard !isBusy, let row = workspace[id], row.statusKind != .skipped,
              row.snapshot.kind != .sidecar, isCurrentSnapshot(row.snapshot), metadata[id] == row.metadata else { return nil }
        return row
    }

    func editingRow(for snapshot: FileSnapshot) -> LibraryRow? {
        guard isCurrentSnapshot(snapshot) else { return nil }
        return editingRow(for: snapshot.id)
    }

    /// Matching may be busy while the inspector still shows its source.
    func currentRow(for snapshot: FileSnapshot) -> LibraryRow? {
        guard isCurrentSnapshot(snapshot), let row = workspace[snapshot.id],
              isCurrentSnapshot(row.snapshot) else { return nil }
        return row
    }

    /// A row from a table or rail can outlive the scan that produced it.
    /// Validate the displayed spelling as well as the current source.
    func editorSource(for presented: LibraryRow) -> LibraryRow? {
        guard canStartWorkspaceAction, presented.statusKind != .skipped,
              let current = editingRow(for: presented.snapshot),
              current.metadata == presented.metadata else { return nil }
        return current
    }

    private func isCurrentSnapshot(_ snapshot: FileSnapshot) -> Bool {
        guard indexedFileGeneration == fileGeneration, let current = indexedFiles[snapshot.id],
              current == snapshot else { return false }
        // String equality permits canonical equivalents. A presented source
        // must still refer to the exact spelling in this scan.
        return current.relativeComponents.elementsEqual(snapshot.relativeComponents) { $0.utf8.elementsEqual($1.utf8) }
    }

    var catalogSetupMessages: [String] {
        let targets = activeTargets
        var providers = Set<ProviderID>()
        if targets.includesMusic { providers.insert(settings.effectiveProvider(for: .music)) }
        if targets.includesVideo { providers.insert(settings.effectiveProvider(for: .movie)) }
        return providers.sorted { $0.rawValue < $1.rawValue }.compactMap { settings.providerSetupMessage(for: $0) }
    }
    var canMatch: Bool {
        !isBrowsingCatalogs && canSearchCatalogs
    }
    var canSearchCatalogs: Bool {
        canInteractWithCatalogs && !settings.isSavingCredentials && candidateReviewCount > 0 && catalogSetupMessages.isEmpty
    }
    var catalogSearchGuidance: String {
        let count = candidateReviewCount
        guard count > 0 else {
            if rows.isEmpty { return String(localized: "Load media files to search a catalog, or enter metadata manually.") }
            if !selection.isEmpty { return String(localized: "Select a supported movie, TV or music file. Skipped files cannot be searched.") }
            return String(localized: "Select files to search, or include files to search them together.")
        }
        if selection.isEmpty {
            return String(localized: "Searches \(count) included files, including files hidden by filters. Results still need your review.")
        }
        return String(localized: "Searches \(count) selected files. Selection does not change which files are included for renaming.")
    }
    var canEditSelectedMetadata: Bool {
        guard canStartWorkspaceAction, let row = selectedRow, row.statusKind != .skipped else { return false }
        return isCurrentSnapshot(row.snapshot) && metadata[row.id] == row.metadata
    }
    var batchEditGuidance: String? {
        switch activeTargets.batchIssue {
        case .tooFew: String(localized: "Select two or more files of the same media type to batch edit metadata.")
        case .mixed: String(localized: "Batch editing needs one media type. Select only movies, only TV episodes, or only music files.")
        case .unknown: String(localized: "Enter each file’s media type in Edit Metadata before editing this group together.")
        case .updating: String(localized: "The selected metadata is updating. Wait for the file list, then try batch editing again.")
        case nil: nil
        }
    }
    var canBatchEdit: Bool { canStartWorkspaceAction && activeTargets.batchIssue == nil }
    var canChooseDestination: Bool { canStartWorkspaceAction && scanComplete && folderURL != nil && !includedIDs.isEmpty }
    var destinationSummary: String { destinationConfiguration?.summary ?? String(localized: "Keep Current Folders") }
    var destinationIsInPlace: Bool { destinationConfiguration == nil }
    var destinationUsesHierarchy: Bool { destinationConfiguration?.mode == .organizedLibrary }
    var destinationFolderURL: URL? { destinationConfiguration?.folderURL }
    var destinationLayoutLabel: String {
        guard let configuration = destinationConfiguration else { return String(localized: "Rename in Place") }
        if configuration.mode == .organizedLibrary {
            return String(localized: "Organize \(settings.namingPolicy.preset?.displayName ?? "Library") Folders")
        }
        return String(localized: configuration.mode.title)
    }
    var destinationDetail: String {
        guard let configuration = destinationConfiguration else {
            return String(localized: "Files stay in their current folders.")
        }
        if configuration.mode == .organizedLibrary {
            return String(localized: "Confirmed metadata determines the library folders. Missing folders are listed for review before creation.")
        }
        return String(localized: "Moves use existing folders. The final review shows every source and destination path.")
    }
    func currentPath(for row: LibraryRow) -> String {
        guard let folderURL else { return row.snapshot.relativePath }
        return row.snapshot.relativeComponents.reduce(folderURL) { $0.appendingPathComponent($1) }.path
    }
    func destinationPath(for row: LibraryRow) -> String? {
        guard let name = row.proposedName else { return nil }
        if let configuration = destinationConfiguration {
            if configuration.mode == .organizedLibrary {
                // The row's name and parent are computed together off the main actor.
                guard let parent = row.organizedParent else { return nil }
                return (parent + [name]).reduce(configuration.folderURL) { $0.appendingPathComponent($1) }.path
            }
            guard let kind = DestinationMediaKind.from(Self.batchKind(row)), let route = configuration.routes[kind] else { return nil }
            return (route.parentComponents + [name]).reduce(configuration.folderURL) { $0.appendingPathComponent($1) }.path
        }
        guard let folderURL else { return (row.snapshot.parentComponents + [name]).joined(separator: "/") }
        return (row.snapshot.parentComponents + [name]).reduce(folderURL) { $0.appendingPathComponent($1) }.path
    }
    func count(for filter: LibraryFilter) -> Int { counts[filter, default: 0] }

    func resetWorkspaceFilters() {
        searchText = ""
        filter = .all
        mediaFilter = .all
        inclusionFilter = .all
    }

    func canInspectReviewIssue(_ issue: ReviewIssueRow) -> Bool {
        guard !isBusy, previewPlan != nil, !previewIsUndo, !previewIsRecovery, let id = issue.workspaceID else { return false }
        return workspace[id] != nil
    }

    func inspectReviewIssue(_ issue: ReviewIssueRow) {
        guard canInspectReviewIssue(issue), let id = issue.workspaceID else { return }
        selection = [id]
        resetWorkspaceFilters()
        dismissPreview()
    }


    func start() async {
        guard !started else { return }
        started = true
        do {
            try await access.load()
        } catch {
            errorMessage = error.localizedDescription
            // A broken folder grant must not leave provider settings pending.
            await settings.loadCredentialPresence()
            return
        }
        do {
            await loadHistory()
            await settings.loadCredentialPresence()
            // A Finder drop or explicit import may have started (or finished)
            // while restoring grants, history or Keychain readiness.
            guard !Task.isCancelled, rootID == nil, canStartWorkspaceAction else { return }
            if launchArguments.contains("--ui-testing"), launchArguments.contains("--ui-fixture") {
                try await createFixture()
            } else if let grant = access.grants.last(where: { $0.role != .destination }) {
                rootID = grant.id
                // Restore access for browsing, never an earlier selected-file inclusion boundary.
                selectionLimitedToImport = true
                pendingImport = nil
                scan()
            }
        } catch { errorMessage = error.localizedDescription }
    }

    func chooseFolder() {
        guard canStartWorkspaceAction else { return }
        let panel = folderPanel()
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.selectFolder(url)
        }
    }

    func requestDroppedFolder(_ url: URL) {
        requestDroppedItems([url])
    }

    func chooseFiles() {
        guard canStartWorkspaceAction else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Import Files"
        panel.message = "Choose supported audio or video files from one folder. You may be asked to grant access to their containing folder."
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            self?.requestDroppedItems(panel.urls)
        }
    }

    func requestDroppedItems(_ urls: [URL]) {
        guard canStartWorkspaceAction else { return }
        invalidatePreview()
        let requestGeneration = generation
        runWork {
            let imported = try await self.worker.run { try MediaImportValidator.validate(urls) }
            try Task.checkCancellation()
            guard self.generation == requestGeneration else { return }
            if let rootID = self.rootID, self.folderURL?.standardizedFileURL == imported.folderURL,
               let lease = try? await self.access.acquire(rootID) {
                defer { lease.close() }
                try Task.checkCancellation()
                guard self.generation == requestGeneration else { return }
                self.selectionLimitedToImport = imported.selectedFiles != nil
                self.pendingImport = imported.selectedFiles
                self.membership.resetChoices()
                try await self.performScan(root: lease.url, rootID: rootID, generation: self.generation)
                return
            }
            let selected = await self.confirmImportFolder(imported)
            try Task.checkCancellation()
            guard self.generation == requestGeneration else { return }
            guard let selected else { self.statusMessage = "Import cancelled. Existing files were not changed."; return }
            let selectedFolder = try await self.worker.run { try MediaImportValidator.validate([selected]).folderURL }
            if imported.selectedFiles != nil, selectedFolder != imported.folderURL {
                throw AppModelError.message("Choose the containing folder of the imported media files to grant access.")
            }
            try Task.checkCancellation()
            guard self.generation == requestGeneration else { return }
            try await self.loadFolder(selected, selectedFiles: imported.selectedFiles)
        }
    }

    private func confirmImportFolder(_ imported: MediaImportSelection) async -> URL? {
        let panel = folderPanel()
        importPanel = panel
        defer { importPanel = nil }
        panel.directoryURL = imported.folderURL
        panel.message = imported.selectedFiles == nil
            ? "Confirm this folder to grant access. Scanning is local and read-only."
            : "Grant access to this containing folder. Only the imported media files and their associated sidecars will be included."
        // Finder can remain active after a drop; the user-initiated access panel must become key.
        NSApp.activate()
        return await panel.begin() == .OK ? panel.url : nil
    }

    func grantAccess(for item: HistoryItem) {
        guard canStartWorkspaceAction else { return }
        invalidatePreview()
        runWork {
            let ids = item.requiredRootIDs
            var expectedIdentities: [UUID: FileIdentity] = [:]
            for id in ids {
                expectedIdentities[id] = try Self.requiredHistoryRootIdentity(
                    recorded: item.rootIdentities[id],
                    previous: self.access.grants.first { $0.id == id }?.rootIdentity)
            }
            for (index, id) in ids.enumerated() {
                try Task.checkCancellation()
                let previous = self.access.grants.first { $0.id == id }
                let panel = self.folderPanel()
                panel.message = String(localized: "Grant folder \(index + 1) of \(ids.count): \(previous?.displayName ?? id.uuidString). Choose the original folder; its identity will be verified.")
                self.importPanel = panel
                let result = await panel.begin()
                self.importPanel = nil
                try Task.checkCancellation()
                guard result == .OK, let url = panel.url else {
                    self.statusMessage = String(localized: "Access renewal cancelled. Existing grants and history are preserved.")
                    return
                }
                let lease = FolderLease(url: url)
                defer { lease.close() }
                let inventory = try await self.coordinator.destinationInventory(root: url, rootID: id, cancellation: self.cancellation)
                let verifiedIdentity = try Self.validateHistoryRootIdentity(
                    inventory.rootIdentity, expected: expectedIdentities[id])
                try Task.checkCancellation()
                _ = try await self.access.add(url, replacing: id, role: id == item.rootID ? .source : .destination,
                    verifiedIdentity: verifiedIdentity)
                try await self.access.validateRootIdentity(verifiedIdentity, for: id)
            }
            self.statusMessage = String(localized: "Folder access renewed. Review the history operation to continue.")
        }
    }

    static func requiredHistoryRootIdentity(recorded: FileIdentity?, previous: FileIdentity?) throws -> FileIdentity {
        guard let identity = recorded ?? previous else {
            throw AppModelError.message(String(localized: "Folder access cannot be renewed because the original folder identity is unavailable. History evidence is preserved; automatic recovery remains blocked."))
        }
        return identity
    }

    static func validateHistoryRootIdentity(_ chosen: FileIdentity, expected: FileIdentity?) throws -> FileIdentity {
        let identity = try requiredHistoryRootIdentity(recorded: expected, previous: nil)
        guard identity.matchesObject(chosen, allowDeviceChange: true) else {
            throw AppModelError.message(String(localized: "This is a different folder. Choose the original folder recorded in History."))
        }
        return chosen
    }

    func scan() {
        guard canStartWorkspaceAction, let rootID else { return }
        invalidatePreview()
        let jobGeneration = generation
        scanComplete = false
        statusMessage = "Scanning…"
        runWork {
            let lease = try await self.access.acquire(rootID)
            defer { lease.close() }
            self.folderURL = lease.url
            try await self.performScan(root: lease.url, rootID: rootID, generation: jobGeneration)
        }
    }

    func isIncluded(_ id: UUID) -> Bool { includedIDs.contains(id) }

    func setIncluded(_ included: Bool, for presented: [LibraryRow], requiringSelection: Bool = false) {
        guard canStartWorkspaceAction, !presented.isEmpty else { return }
        if requiringSelection, Set(presented.map(\.id)) != selection { return }
        // A row ID survives an in-place edit or a rename. Refuse the entire
        // action when any primary changed while the controls were on screen.
        var sources: [FileSnapshot] = []
        for row in presented where row.snapshot.kind != .sidecar {
            guard row.statusKind != .skipped, row.snapshot.identity.linkCount == 1,
                  let current = currentRow(for: row.snapshot), current.statusKind != .skipped,
                  row.metadata == current.metadata, metadata[row.id] == current.metadata else { return }
            sources.append(current.snapshot)
        }
        let targets = Set(sources.map(\.id))
        guard !targets.isEmpty else { return }
        let updated = included ? includedIDs.union(targets) : includedIDs.subtracting(targets)
        guard updated != includedIDs else { return }
        pendingImport?.setIncluded(included, for: sources)
        membership.setIncluded(included, for: targets)
        includedIDs = updated
        refreshReviewInputs()
    }

    func includeSelection(_ included: Bool) {
        let selected = selection.compactMap { workspace[$0] }
        setIncluded(included, for: selected, requiringSelection: true)
    }

    private var batchTargets: [LibraryRow]? {
        let targets = activeTargets
        guard targets.batchIssue == nil else { return nil }
        let rows = rows
        return targets.batch.map { rows[$0] }
    }

    private nonisolated static func batchKind(_ row: LibraryRow) -> MediaKind {
        if row.isMusic { return .music }
        let kind = row.metadata?.kind ?? row.parsed.kind
        return kind == .series ? .episode : kind
    }

    func prepareBatchMetadata() {
        guard canBatchEdit, let targets = batchTargets else { return }
        invalidatePreview()
        batchGeneration = generation
        let targetIDs = Set(targets.map(\.id))
        batchRevisions = metadataRevisions.filter { targetIDs.contains($0.key) }
        batchMetadata = BatchMetadataModel(rows: targets, kind: Self.batchKind(targets[0]),
            language: settings.language, order: settings.episodeOrder)
    }

    func dismissBatchMetadata() {
        batchMetadata?.cancel()
        batchMetadata = nil
        batchGeneration = nil
        batchRevisions = [:]
    }

    func confirmBatchMetadata() -> String? {
        guard !isBusy, let editor = batchMetadata, editor.canConfirm, let review = editor.review else {
            return String(localized: "Review every file and resolve the batch issues before saving.")
        }
        let originalIDs = Set(editor.originalRows.map(\.id))
        guard batchGeneration == generation, let targets = batchTargets, Set(targets.map(\.id)) == originalIDs,
              editor.originalRows.allSatisfy({ source in
                  isCurrentSnapshot(source.snapshot) && metadata[source.id] == source.metadata &&
                      metadataRevisions[source.id] == batchRevisions[source.id]
              }) else {
            return String(localized: "The files, selection, metadata or settings changed. Cancel and reopen Batch Edit Metadata.")
        }
        do {
            let confirmed = try review.confirmedSelections(userReviewed: editor.userReviewed)
            guard Set(confirmed.keys) == originalIDs else { throw AppModelError.message("The batch no longer contains every selected file.") }
            for (id, value) in confirmed {
                metadata[id] = value
                if case .manual = value.provenance { providerURLs[id] = nil }
                metadataRevisions[id] = UUID()
                clearResults(for: id)
            }
            refreshReviewInputs()
            statusMessage = String(localized: "Saved metadata for \(confirmed.count) files. Review Changes before renaming.")
            return nil
        } catch { return error.localizedDescription }
    }

    /// Returns an inline validation message without changing the sheet or metadata on failure.
    func confirmManual(_ source: LibraryRow, draft: ManualMetadataDraft) -> String? {
        guard !isBusy else { return "Wait for the current operation to finish, then save your metadata." }
        guard let current = currentRow(for: source.snapshot), current.statusKind != .skipped,
              metadata[source.id] == source.metadata else {
            return "This file or its metadata changed while editing. Cancel and reopen Edit Metadata."
        }
        guard (source.snapshot.kind == .audio && draft.kind == .music) ||
              (source.snapshot.kind == .video && [.movie, .episode].contains(draft.kind)) else {
            return "Choose metadata that matches this file's media type."
        }
        do {
            let selection = try draft.selection(previous: metadata[source.id], language: settings.language,
                                                order: settings.episodeOrder)
            metadata[source.id] = selection
            if case .manual = selection.provenance { providerURLs[source.id] = nil }
            metadataRevisions[source.id] = UUID()
            clearResults(for: source.id)
            refreshReviewInputs()
            return nil
        } catch { return error.localizedDescription }
    }

    /// A rapid Save & Previous can return before the presentation worker
    /// publishes the last save. Only the editor needs this interim source.
    func manualEditingRow(for snapshot: FileSnapshot) -> LibraryRow? {
        guard !isBusy, snapshot.kind != .sidecar, let row = currentRow(for: snapshot),
              row.statusKind != .skipped else { return nil }
        let saved = metadata[row.id]
        guard saved != row.metadata else { return row }
        return LibraryRow(snapshot: snapshot, parsed: row.parsed, metadata: saved, proposedName: nil,
            organizedParent: nil, included: isIncluded(row.id), status: String(localized: "Needs Review"), statusKind: .needsReview,
            sidecarNames: row.sidecarNames, providerURL: providerURLs[row.id])
    }

    /// A completed search may have no matches. Local validation failures
    /// can even have no request. Both still need a way back to the editor.
    var firstReviewableMatch: LibraryRow? {
        let rows = rows
        return firstCatalogOutcome(in: activeTargets.catalog.lazy.map { rows[$0] })
    }

    func firstCatalogOutcome(in targets: some Collection<LibraryRow>) -> LibraryRow? {
        guard targets.count > 1 else { return nil }
        let matches = candidates, errors = candidateSearchErrors
        guard !matches.isEmpty || !errors.isEmpty else { return nil }
        return targets.first { matches[$0.id] != nil || errors[$0.id] != nil }
    }

    func lastCandidateRequest(for id: UUID) -> CatalogSearchRequest? {
        candidates[id]?.request ?? candidateSearchErrors[id]?.request
    }

    func candidateRows(for id: UUID, matching request: CatalogSearchRequest?) -> [CandidateRow] {
        (candidates[id]?.matches(for: request) ?? []).map { CandidateRow($0, id: Self.candidateID($0)) }
    }

    func candidateSearchError(for id: UUID, matching request: CatalogSearchRequest?) -> String? {
        guard let failure = candidateSearchErrors[id], failure.request == request else { return nil }
        return failure.message
    }

    func candidateSearchCompleted(for id: UUID, matching request: CatalogSearchRequest?) -> Bool {
        guard let request else { return false }
        return candidates[id]?.request == request
    }

    private func clearResults(for id: UUID) {
        artwork.clearSearch(for: id)
        candidates[id] = nil
        candidateSearchErrors[id] = nil
    }

    func resetToProvider(_ presented: LibraryRow) {
        guard selectedRow?.id == presented.id, let row = editorSource(for: presented),
              row.canResetToProvider, let original = originalProviderMetadata[row.id],
              original.provenance == row.metadata?.provenance else { return }
        if original.anime != nil { prepareAnimeMapping(row); return }
        metadata[row.id] = original
        metadataRevisions[row.id] = UUID()
        clearResults(for: row.id)
        refreshReviewInputs()
    }

    func matchSelection() {
        guard canMatch else { return }
        let rows = rows
        let targets = Set(activeTargets.catalog.map { rows[$0].id })
        _ = searchRows(targets, request: nil)
    }

    func searchCandidates(for snapshot: FileSnapshot, request: CatalogSearchRequest) -> Bool {
        guard let row = editingRow(for: snapshot),
              requestMatchesSettings(request, row: row) else { return false }
        return searchRows([row.id], request: request)
    }

    private func requestMatchesSettings(_ request: CatalogSearchRequest, row: LibraryRow) -> Bool {
        let catalog = row.isMusic ? settings.musicProviderID : settings.providerID
        return catalog != .jikan && request.provider == catalog && request.language == settings.language &&
            (request.kind == .music) == row.isMusic && !settings.isSavingCredentials
    }

    enum CandidateResolution {
        case confirmed, interrupted
        case failed(String)
    }

    func chooseCandidate(_ candidateID: String, for rowID: UUID, request: CatalogSearchRequest,
                         season: Int?, episodeNumbers: [Int], completion: @escaping @MainActor (CandidateResolution) -> Void) {
        guard canUseCandidateSheet, let row = editingRow(for: rowID), requestMatchesSettings(request, row: row),
              let matches = candidates[rowID],
              let candidate = matches.matches(for: request).first(where: { Self.candidateID($0) == candidateID })
        else { completion(.interrupted); return }
        invalidatePreview()
        candidateSearchErrors[rowID] = nil
        let jobGeneration = generation
        let revision = metadataRevisions[rowID]
        let order = settings.episodeOrder
        let confirmation = UUID()
        // A reset during resolution also revokes any deferred reference.
        let deferredPosterSession = settings.showCatalogPosters ? nil : artwork.generation
        var failure: String?
        runWork(onFinish: {
            guard self.generation == jobGeneration else { completion(.interrupted); return }
            let mapped = self.animeMappingGeneration == jobGeneration && self.animeMappingSource?.id == rowID
            if mapped || self.metadataRevisions[rowID] == confirmation { completion(.confirmed) }
            else if let failure, self.metadataRevisions[rowID] == revision { completion(.failed(failure)) }
            else { completion(.interrupted) }
        }) {
            let resolved: MetadataSelection
            do {
                let provider = try await self.settings.provider(request.provider)
                try Task.checkCancellation()
                guard self.generation == jobGeneration, self.metadataRevisions[rowID] == revision,
                      self.requestMatchesSettings(request, row: row) else { return }
                resolved = try await matches.resolve(candidate, for: request, using: provider, season: season,
                                                     episodeNumbers: episodeNumbers, order: order)
            } catch is CancellationError { throw CancellationError() }
            catch {
                try Task.checkCancellation()
                guard self.generation == jobGeneration, self.metadataRevisions[rowID] == revision else { return }
                // A detail error only describes the selected record and
                // episode inputs. The title or ID search is still usable.
                failure = self.settings.providerErrorMessage(error, for: request.provider)
                self.statusMessage = String(localized: "Could not confirm this match. Check the details and try again.")
                return
            }
            try Task.checkCancellation()
            guard self.generation == jobGeneration, self.metadataRevisions[rowID] == revision,
                  self.requestMatchesSettings(request, row: row), self.isCurrentSnapshot(row.snapshot) else { return }
            let isAnime = candidate.identity.provider == .jikan
            if isAnime, resolved.kind == .episode {
                self.installAnimeMapping(resolved, source: row)
                self.statusMessage = String(localized: "Review the anime source episodes and explicitly map the destination season and episode numbers.")
                return
            }
            let review = CatalogReview(confirmed: resolved, parsed: row.parsed, previous: row.metadata)
            self.metadata[rowID] = review.selection
            self.metadataRevisions[rowID] = confirmation
            self.originalProviderMetadata[rowID] = review.provider
            self.artwork.confirm(candidate, for: row.snapshot, selection: review.selection,
                                 deferredSession: deferredPosterSession)
            self.providerURLs[rowID] = candidate.catalogURL
            self.rowErrors = [:]
            self.rebuildRows()
            self.statusMessage = String(localized: "Metadata selected. Choose Review Changes to inspect filenames and paths before renaming.")
            // Confirmation is the commit point. Row rendering can coalesce
            // asynchronously without reopening a cancellation window.
        }
    }

    func requestManualEdit() {
        guard canEditSelectedMetadata, let row = selectedRow else { return }
        requestedManualEditRowID = row.id
    }

    func clearRequestedManualEdit() {
        requestedManualEditRowID = nil
    }

    func prepareAnimeMapping(_ presented: LibraryRow) {
        guard selectedRow?.id == presented.id, let row = editorSource(for: presented),
              let target = row.metadata, target.anime != nil,
              let original = originalProviderMetadata[row.id] ?? row.metadata, original.anime != nil,
              original.provenance == target.provenance else { return }
        invalidatePreview()
        installAnimeMapping(original, source: row, currentTarget: target)
    }

    private func installAnimeMapping(_ resolved: MetadataSelection, source: LibraryRow, currentTarget: MetadataSelection? = nil) {
        animeMappingGeneration = generation
        animeMappingRevision = metadataRevisions[source.id]
        animeMappingSource = source
        animeMapping = AnimeMappingModel(rowID: source.id, currentName: source.currentName, selection: resolved, currentTarget: currentTarget)
    }

    func dismissAnimeMapping() {
        animeMapping?.cancel()
        animeMapping = nil
        animeMappingGeneration = nil
        animeMappingRevision = nil
        animeMappingSource = nil
    }

    func confirmAnimeMapping() -> String? {
        guard !isBusy, let editor = animeMapping, let source = animeMappingSource else {
            return String(localized: "Wait for the catalog lookup, then review the anime mapping.")
        }
        guard generation == animeMappingGeneration, metadataRevisions[source.id] == animeMappingRevision,
              isCurrentSnapshot(source.snapshot), metadata[source.id] == source.metadata else {
            return String(localized: "The file, metadata or settings changed. Close this window and reopen the saved mapping or edit metadata manually.")
        }
        do {
            let mapped = try editor.validatedSelection()
            let original = editor.originalSelection
            guard mapped.hasConfirmedAnimeSeasonMapping, mapped.provenance == original.provenance,
                  mapped.catalogURL == original.catalogURL, mapped.language == original.language,
                  mapped.anime?.sourceEpisodeNumbers == original.anime?.sourceEpisodeNumbers,
                  mapped.anime?.episodeFacts == original.anime?.episodeFacts else {
                throw AppModelError.message(String(localized: "The anime catalog identity or source episodes changed. Reopen the saved mapping or edit metadata manually."))
            }
            metadata[source.id] = mapped
            originalProviderMetadata[source.id] = original
            metadataRevisions[source.id] = UUID()
            providerURLs[source.id] = original.catalogURL
            clearResults(for: source.id)
            refreshReviewInputs()
            statusMessage = String(localized: "Anime mapping confirmed. Review the exact destination names and folders before applying.")
            return nil
        } catch { return error.localizedDescription }
    }

    func prepareNamePreview() {
        guard canPreviewNames, let rootID else { return }
        invalidatePreview()
        let requestGeneration = generation
        let files = files, metadata = metadata, included = includedIDs, identity = rootIdentity
        let policy = settings.namingPolicy, profileName = settings.namingProfile.displayName, name = folderName
        let destination = destinationConfiguration
        runWork {
            let leases = try await self.access.acquireMany(Set([rootID] + (destination.map { [$0.root.id] } ?? [])))
            defer { leases.close() }
            let context = try await self.destinationContext(destination, files: files, metadata: metadata,
                included: included, roots: leases.urls, preset: policy.preset, allowFilenameHints: true)
            try Task.checkCancellation()
            guard self.generation == requestGeneration else { return }
            let occupants = try await self.checkedOccupants(context, rootID: rootID, root: leases.urls[rootID],
                identity: identity, files: files, included: included)
            try Task.checkCancellation()
            guard self.generation == requestGeneration else { return }
            if let refreshed = context.refreshedConfiguration {
                self.destinationConfiguration = refreshed
                self.rebuildRows()
            }
            self.namePreview = NamePreviewModel(folderName: name, files: files, selections: metadata,
                includedIDs: included, currentPolicy: policy, currentProfileName: profileName,
                rootIdentity: identity, destinations: context.destinations, additionalRoots: context.additionalRoots,
                destinationOccupants: occupants, plannedDirectories: context.plannedDirectories, rootURLs: leases.urls)
        }
    }

    func dismissNamePreview() {
        namePreview?.cancel()
        namePreview = nil
    }

    func prepareDestination() {
        guard canChooseDestination else { return }
        let kinds = Set(rows.filter { includedIDs.contains($0.id) && $0.snapshot.kind != .sidecar }
            .compactMap { DestinationMediaKind.from(Self.batchKind($0)) })
        guard !kinds.isEmpty else {
            errorMessage = String(localized: "Include media files and identify their media types before choosing a destination.")
            return
        }
        invalidatePreview()
        destinationEditor = DestinationModel(requiredKinds: DestinationMediaKind.allCases.filter(kinds.contains),
                                            namingPreset: settings.namingPolicy.preset ?? .standard)
    }

    func chooseDestinationFolder() {
        guard !isBusy, let editor = destinationEditor else { return }
        let panel = folderPanel()
        panel.message = String(localized: "Choose the destination or library root. Its layout will be detected and reviewed. Only the source's local APFS volume can receive files.")
        panel.prompt = String(localized: "Choose Destination")
        panel.begin { [weak self, weak editor] response in
            guard response == .OK, let url = panel.url, let self, let editor,
                  self.destinationEditor === editor, !editor.isClosed, !self.isBusy else { return }
            let request = editor.beginLoading()
            let requestGeneration = self.generation
            self.runWork {
                do {
                    let grant = try await self.access.add(url, role: .destination)
                    let lease = try await self.access.acquire(grant.id)
                    defer { lease.close() }
                    let inventory = try await self.coordinator.destinationInventory(root: lease.url, rootID: grant.id, cancellation: self.cancellation)
                    try Task.checkCancellation()
                    guard self.generation == requestGeneration, self.destinationEditor === editor else { return }
                    try await self.access.validateRootIdentity(inventory.rootIdentity, for: grant.id)
                    try Task.checkCancellation()
                    guard self.generation == requestGeneration, self.destinationEditor === editor else { return }
                    if let source = self.rootIdentity, source.volumeUUID != inventory.rootIdentity.volumeUUID || source.device != inventory.rootIdentity.device {
                        throw AppModelError.message(String(localized: "Choose a destination on the same local APFS volume as the source. Cross-volume transfers are not supported."))
                    }
                    editor.install(inventory, folderURL: lease.url, request: request)
                } catch {
                    editor.fail(error is CancellationError ? String(localized: "Destination check cancelled. Choose the folder again.") : error.localizedDescription,
                                request: request)
                }
            }
        }
    }

    func dismissDestination() {
        destinationEditor?.cancel()
        destinationEditor = nil
    }

    func confirmDestination() -> String? {
        guard !isBusy, let configuration = destinationEditor?.configuration() else {
            return String(localized: "Choose and check an existing destination for each included media type.")
        }
        destinationConfiguration = configuration
        refreshReviewInputs()
        statusMessage = String(localized: "Destination saved for this workspace. Review Changes before moving any files.")
        return nil
    }

    func useOriginalFolders() {
        let choosingDestination = destinationEditor != nil && !isBusy && !isEditingFileMetadata &&
            batchMetadata == nil && namePreview == nil && animeMapping == nil && previewPlan == nil
        guard canStartWorkspaceAction || choosingDestination else { return }
        destinationConfiguration = nil
        refreshReviewInputs()
        statusMessage = String(localized: "Renamed files will stay in their current folders.")
    }

    func preparePreview() {
        guard canPreview, let rootID else { return }
        invalidatePreview()
        let jobGeneration = generation
        let files = files, metadata = metadata, included = includedIDs, policy = settings.namingPolicy, identity = rootIdentity
        let destination = destinationConfiguration
        runWork {
            let roots = Set([rootID] + (destination.map { [$0.root.id] } ?? []))
            let leases = try await self.access.acquireMany(roots)
            defer { leases.close() }
            let context = try await self.destinationContext(destination, files: files, metadata: metadata,
                included: included, roots: leases.urls, preset: policy.preset, allowFilenameHints: false)
            try Task.checkCancellation()
            guard self.generation == jobGeneration else { return }
            let occupants = try await self.checkedOccupants(context, rootID: rootID, root: leases.urls[rootID],
                identity: identity, files: files, included: included)
            try Task.checkCancellation()
            guard self.generation == jobGeneration else { return }
            let rootDirectoryNames = leases.urls.mapValues(\.lastPathComponent)
            let plan = try await self.worker.runCancellable { flag in
                try RenamePlanner.plan(rootID: rootID, rootIdentity: identity, generation: jobGeneration, files: files,
                    selections: metadata, selectedIDs: included, policy: policy,
                    destinations: context.destinations, additionalRoots: context.additionalRoots,
                    destinationOccupants: occupants, plannedDirectories: context.plannedDirectories,
                    rootDirectoryNames: rootDirectoryNames) {
                        if flag.isCancelled { throw CancellationError() }
                    }
            }
            try Task.checkCancellation()
            guard self.generation == jobGeneration else { return }
            let issues = try await self.coordinator.preflight(roots: leases.urls, plan: plan)
            try Task.checkCancellation()
            guard self.generation == jobGeneration else { return }
            let review = try await self.makePresentation(plan, mode: .changes, additionalIssues: issues,
                                                         files: files, rootURLs: leases.urls)
            try Task.checkCancellation()
            guard self.generation == jobGeneration else { return }
            if let refreshed = context.refreshedConfiguration { self.destinationConfiguration = refreshed }
            self.installPreview(review)
        }
    }

    /// Use the same conservative collision rules for both comparisons.
    /// The review still runs its own preflight against the finished plan.
    private func checkedOccupants(_ context: DestinationContext, rootID: UUID, root: URL?,
                                  identity: FileIdentity?, files: [FileSnapshot],
                                  included: Set<UUID>) async throws -> [DestinationOccupant] {
        guard let root, let identity else { throw FolderAccessError.missingGrant }
        // Volumes without stable identity still support a scan-only comparison.
        guard !identity.volumeUUID.isEmpty else { return context.occupants }
        return try await coordinator.previewOccupants(root: root, rootID: rootID, expectedRoot: identity,
            files: files, includedIDs: included, destinationOccupants: context.occupants, cancellation: cancellation)
    }

    private struct DestinationContext: Sendable {
        let destinations: [UUID: RenameDestination]
        let additionalRoots: [RenameRoot]
        let occupants: [DestinationOccupant]
        let plannedDirectories: [PlannedDirectory]
        var refreshedConfiguration: DestinationConfiguration? = nil
    }

    private func destinationContext(_ configuration: DestinationConfiguration?, files: [FileSnapshot],
                                    metadata: [UUID: MetadataSelection], included: Set<UUID>, roots: [UUID: URL],
                                    preset: NamingPreset?, allowFilenameHints: Bool) async throws -> DestinationContext {
        guard let configuration else {
            return DestinationContext(destinations: [:], additionalRoots: [], occupants: [], plannedDirectories: [])
        }
        guard let url = roots[configuration.root.id] else { throw FolderAccessError.missingGrant }
        let inventory = try await coordinator.destinationInventory(root: url, rootID: configuration.root.id, cancellation: cancellation)
        try Task.checkCancellation()
        guard configuration.root.identity.matchesObject(inventory.rootIdentity, allowDeviceChange: true) else {
            throw AppModelError.message(String(localized: "The destination folder changed. Choose it again before reviewing changes."))
        }
        if let issue = inventory.applyEligibility { throw AppModelError.message(issue) }
        try await access.validateRootIdentity(inventory.rootIdentity, for: configuration.root.id)
        try Task.checkCancellation()
        if configuration.mode == .organizedLibrary {
            guard let preset, preset == .plex || preset == .jellyfin else {
                throw AppModelError.message(String(localized: "Organized library folders need a Plex or Jellyfin naming profile, including a compatible Custom base. Choose a profile or change the destination layout."))
            }
            let initial = try await worker.runCancellable { flag in
                // An excluded category cannot authorize or block another one.
                // A later inclusion rechecks its route against a fresh inventory.
                var checked: Set<DestinationMediaKind> = []
                var routes = configuration.routes
                var required: [RenameDestination] = []
                for file in files where included.contains(file.id) && file.kind != .sidecar {
                    guard !flag.isCancelled else { throw CancellationError() }
                    guard let selection = metadata[file.id], selection.confirmed,
                          let kind = DestinationMediaKind.from(selection.kind),
                          let route = configuration.routes[kind], checked.insert(kind).inserted else { continue }
                    guard route.rootID == inventory.rootID,
                          let current = inventory.directories.first(where: { $0.destination.parentComponents == route.parentComponents }),
                          let expected = route.parentIdentity, let actual = current.destination.parentIdentity,
                          expected.matchesObject(actual, allowDeviceChange: true) else {
                        throw AppModelError.message(String(localized: "A selected category folder changed. Choose the destination again."))
                    }
                    // Use the exact spelling and identity of this verified inventory
                    // for every subsequent descent, including the final resolution.
                    routes[kind] = current.destination
                    required.append(current.destination)
                }
                let verified = DestinationConfiguration(root: configuration.root, folderURL: url,
                    routes: routes, mode: configuration.mode, directories: inventory.directories)
                let plan = Self.organizationPlan(verified, files: files, metadata: metadata,
                    included: included, preset: preset, directories: inventory.directories)
                return (plan: plan, configuration: verified, required: required)
            }
            var organization = initial.plan
            guard organization.issues.isEmpty else {
                throw AppModelError.message(organization.issues.map(\.message).joined(separator: "\n"))
            }
            var knownDirectories = inventory.directories
            let maximumDepth = organization.requestedPaths.values.map(\.count).max() ?? 0
            if maximumDepth > 0 {
                for depth in 1...maximumDepth {
                    let prefixes = Set(organization.requestedPaths.values.filter { $0.count >= depth }.map { Array($0.prefix(depth)) })
                    if prefixes.isEmpty { continue }
                    let discovered = try await coordinator.resolveDestinations(root: url, rootID: configuration.root.id,
                        requestedPaths: Array(prefixes), requiredDirectories: initial.required, cancellation: cancellation)
                    try Task.checkCancellation()
                    guard configuration.root.identity.matchesObject(discovered.rootIdentity, allowDeviceChange: true) else {
                        throw AppModelError.message(String(localized: "The destination changed while resolving its folders. Choose it again."))
                    }
                    let updatedIDs = Set(discovered.directories.map { Data($0.id.utf8) })
                    knownDirectories.removeAll { updatedIDs.contains(Data($0.id.utf8)) }
                    knownDirectories += discovered.directories
                    let directorySnapshot = knownDirectories
                    organization = try await worker.run {
                        Self.organizationPlan(initial.configuration, files: files, metadata: metadata,
                            included: included, preset: preset, directories: directorySnapshot)
                    }
                    guard organization.issues.isEmpty else {
                        throw AppModelError.message(organization.issues.map(\.message).joined(separator: "\n"))
                    }
                }
            }
            let resolved = try await coordinator.resolveDestinations(root: url, rootID: configuration.root.id,
                requestedPaths: Array(Set(organization.requestedPaths.values)), requiredDirectories: initial.required,
                cancellation: cancellation)
            try Task.checkCancellation()
            guard configuration.root.identity.matchesObject(resolved.rootIdentity, allowDeviceChange: true) else {
                throw AppModelError.message(String(localized: "The destination changed while resolving its folders. Choose it again."))
            }
            if let issue = resolved.applyEligibility { throw AppModelError.message(issue) }
            let finalPaths = organization.requestedPaths
            let discovered = knownDirectories
            return try await worker.run {
                let targets = try Self.indexDirectories(resolved.directories)
                var destinations: [UUID: RenameDestination] = [:]
                for (id, path) in finalPaths {
                    guard let target = targets[Self.folderKey(path)] else {
                        throw AppModelError.message(String(localized: "A destination folder could not be resolved safely. Choose the destination again."))
                    }
                    destinations[id] = target.destination
                }
                // Keep the exact spelling of deeper existing folders, e.g. "Season 1".
                // This is presentation evidence only. Every review rereads the grants.
                let parents = discovered.filter { targets[Self.folderKey($0.destination.parentComponents)] == nil }
                let refreshed = DestinationConfiguration(root: configuration.root, folderURL: url, routes: initial.configuration.routes,
                    mode: configuration.mode, directories: parents + resolved.directories)
                return DestinationContext(destinations: destinations,
                    additionalRoots: [RenameRoot(id: resolved.rootID, identity: resolved.rootIdentity)],
                    occupants: resolved.directories.flatMap(\.occupants), plannedDirectories: resolved.plannedDirectories,
                    refreshedConfiguration: refreshed)
            }
        }
        let routes = configuration.routes
        return try await worker.runCancellable { flag in
            try Self.flatDestinationContext(routes: routes, inventory: inventory, files: files,
                metadata: metadata, included: included, allowFilenameHints: allowFilenameHints, cancellation: flag)
        }
    }

    /// Resolve each used category once against this freshly checked inventory.
    /// A subsequent preview or review must revalidate its own directory identities.
    private nonisolated static func flatDestinationContext(
        routes: [DestinationMediaKind: RenameDestination], inventory: DestinationInventory, files: [FileSnapshot],
        metadata: [UUID: MetadataSelection], included: Set<UUID>, allowFilenameHints: Bool,
        cancellation: FileOperationCancellation
    ) throws -> DestinationContext {
        var destinations: [UUID: RenameDestination] = [:]
        var resolved: [DestinationMediaKind: RenameDestination] = [:]
        var usedDirectories: [String: DestinationDirectory] = [:]
        for file in files {
            guard !cancellation.isCancelled else { throw CancellationError() }
            guard included.contains(file.id), file.kind != .sidecar else { continue }
            let mediaKind = metadata[file.id]?.kind ?? (allowFilenameHints
                ? (file.kind == .audio ? .music : FilenameParser.parse(file.leafName).kind) : .unknown)
            guard let kind = DestinationMediaKind.from(mediaKind),
                  let route = routes[kind] else {
                throw AppModelError.message(String(localized: "Every included file needs an identified media type and a destination for that type. Edit metadata or choose the destination again."))
            }
            if let destination = resolved[kind] {
                destinations[file.id] = destination
                continue
            }
            guard let current = inventory.directories.first(where: { $0.destination.parentComponents == route.parentComponents }),
                  let previousIdentity = route.parentIdentity, let currentIdentity = current.destination.parentIdentity,
                  previousIdentity.matchesObject(currentIdentity, allowDeviceChange: true) else {
                throw AppModelError.message(String(localized: "An existing destination folder changed or is unavailable. Choose the destination again."))
            }
            resolved[kind] = current.destination
            destinations[file.id] = current.destination
            usedDirectories[current.id] = current
        }
        let occupants = usedDirectories.values.flatMap(\.occupants)
        return DestinationContext(destinations: destinations,
            additionalRoots: [RenameRoot(id: inventory.rootID, identity: inventory.rootIdentity)], occupants: occupants,
            plannedDirectories: [])
    }

    /// All components come from one validated grant. Retain exact UTF-8 spellings in lookup keys.
    private nonisolated static func folderKey(_ components: [String]) -> Data {
        Data(components.joined(separator: "/").utf8)
    }

    private nonisolated static func indexDirectories(_ directories: [DestinationDirectory]) throws -> [Data: DestinationDirectory] {
        var result: [Data: DestinationDirectory] = [:]
        for directory in directories {
            let key = folderKey(directory.destination.parentComponents)
            guard result.updateValue(directory, forKey: key) == nil else {
                throw AppModelError.message(String(localized: "A destination folder could not be resolved safely. Choose the destination again."))
            }
        }
        return result
    }

    private nonisolated static func organizationPlan(_ configuration: DestinationConfiguration, files: [FileSnapshot],
        metadata: [UUID: MetadataSelection], included: Set<UUID>, preset: NamingPreset,
        directories: [DestinationDirectory], includedIDsForReview: Set<UUID>? = nil) -> LibraryOrganizationPlan {
        LibraryOrganization.plan(files: files, selections: metadata, selectedIDs: included, preset: preset,
            root: configuration.root, rootPathComponents: configuration.folderURL.pathComponents,
            directories: directories.map { LibraryDirectorySnapshot(destination: $0.destination,
                occupantNames: $0.occupantNames, directoryNames: $0.directoryNames) },
            categoryDirectories: Dictionary(uniqueKeysWithValues: configuration.routes.map { ($0.key.mediaKind, $0.value) }),
            includedIDsForReview: includedIDsForReview)
    }

    func dismissPreview() {
        guard !isApplying else { return }
        preparedReview = nil
    }

    func applyPreview() {
        guard canApplyPreview, let review = preparedReview else { return }
        let plan = review.plan
        let reviewedRootPaths = review.rootPaths
        isApplying = true
        settings.isLocked = true
        statusMessage = "Renaming reviewed files…"
        preparedReview = nil
        runWork {
            defer { self.isApplying = false; self.settings.isLocked = false }
            // The displayed eligibility is only a UI hint. Verify the frozen
            // value afresh before acquiring grants. Execution retains preflight.
            let intact = try await self.worker.runCancellable { _ in plan.validateDigest() }
            guard intact else { throw FileSystemError.failure("The reviewed plan changed. Review a new preview.") }
            let leases = try await self.access.acquireMany(Set([plan.rootID] + (plan.additionalRoots ?? []).map(\.id)))
            defer { leases.close() }
            guard let root = leases.urls[plan.rootID] else { throw FolderAccessError.missingGrant }
            let requiredRoots = Set([plan.rootID] + (plan.additionalRoots ?? []).map(\.id))
            guard Self.reviewedRootPathsMatch(reviewedRootPaths, current: leases.urls, requiredIDs: requiredRoots) else {
                throw AppModelError.message(String(localized: "A reviewed source or destination folder changed location. Reopen Review Changes to inspect its current full paths before applying. No files were changed."))
            }
            #if DEBUG
            self.fixtureInterruptionGate?.arm(forSyntheticFixture: plan.rootID == self.fixtureRootID)
            #endif
            let report: ExecutionReport
            do {
                report = try await self.coordinator.execute(roots: leases.urls, plan: plan, cancellation: self.cancellation)
            } catch FileSystemError.cancelled {
                self.statusMessage = String(localized: "Stopped before renaming. No files were changed. Existing reviewed metadata is preserved.")
                return
            }
            self.statusMessage = Self.executionStatus(report)
            self.errorMessage = report.message
            await self.loadHistory()
            self.generation = UUID()
            self.cancellation = FileOperationCancellation()
            await self.refreshAfterExecution(report) {
                // History can belong to a different source. Never transfer the
                // active workspace's inclusions or destination to that grant.
                if let activeID = self.rootID, activeID != plan.rootID {
                    let active = try await self.access.acquire(activeID)
                    defer { active.close() }
                    self.folderURL = active.url
                    try await self.performScan(root: active.url, rootID: activeID, generation: self.generation)
                } else {
                    if self.rootID == nil {
                        self.selectionLimitedToImport = true
                        self.pendingImport = nil
                        self.destinationConfiguration = nil
                    }
                    self.rootID = plan.rootID
                    self.folderURL = root
                    try await self.performScan(root: root, rootID: plan.rootID, generation: self.generation)
                }
            }
        }
    }

    private static func executionStatus(_ report: ExecutionReport) -> String {
        let completed = report.entries.filter { $0.outcome == .completed }.count
        return report.isComplete
            ? String(localized: "Completed \(completed) file changes. Review History for details or Undo.")
            : String(localized: "Stopped after \(completed) file changes. Review History for recovery.")
    }

    // Refresh can fail after durable file changes. Keep their recorded outcome
    // separate from the new inventory's readiness; neither changes rename authority.
    private func refreshAfterExecution(_ report: ExecutionReport,
                                       refresh: @MainActor () async throws -> Void) async {
        let outcome = Self.executionStatus(report)
        var warnings = [report.message, errorMessage].compactMap { $0 }
        if warnings.count == 2, warnings[0] == warnings[1] { warnings.removeLast() }
        errorMessage = warnings.isEmpty ? nil : warnings.joined(separator: "\n\n")
        statusMessage = outcome
        scanComplete = false
        do {
            try await refresh()
            let refreshDetails = statusMessage == outcome ? "" : statusMessage
            statusMessage = outcome
            if !scanComplete {
                statusMessage += " " + String(localized: "Library refresh is incomplete. Rescan before reviewing more changes.")
            }
            if !refreshDetails.isEmpty { statusMessage += " " + refreshDetails }
        } catch is CancellationError {
            scanComplete = false
            statusMessage = outcome + " " + String(localized: "Library refresh was cancelled. Rescan before reviewing more changes.")
        } catch FileSystemError.cancelled {
            scanComplete = false
            statusMessage = outcome + " " + String(localized: "Library refresh was cancelled. Rescan before reviewing more changes.")
        } catch {
            scanComplete = false
            statusMessage = outcome + " " + String(localized: "Library refresh failed. Rescan before reviewing more changes.")
            let refreshWarning = String(localized: "The file operation is recorded in History. Library refresh failed: \(error.localizedDescription)")
            warnings.append(refreshWarning)
            errorMessage = warnings.joined(separator: "\n\n")
        }
    }

    private nonisolated static func reviewedRootPathsMatch(_ reviewed: [UUID: String], current: [UUID: URL],
                                                          requiredIDs: Set<UUID>) -> Bool {
        requiredIDs.allSatisfy { id in
            guard let expected = reviewed[id], let actual = current[id]?.path else { return false }
            return expected.utf8.elementsEqual(actual.utf8)
        }
    }

    func prepareUndo(_ item: HistoryItem) { prepareHistory(item, recovery: nil) }
    func prepareRecovery(_ item: HistoryItem, restoreOriginalNames: Bool = false) {
        prepareHistory(item, recovery: restoreOriginalNames ? .restoreOriginalNames : .continueRenaming)
    }

    func refreshHistory() {
        guard canStartWorkspaceAction else { return }
        runWork { await self.loadHistory() }
    }

    func cancelWork() {
        cancellation.cancel()
        importPanel?.cancel(nil)
        if isApplying { statusMessage = "Stopping after the current file group is safe…" }
        else {
            workTask?.cancel()
            statusMessage = "Cancelling…"
        }
    }

    func waitForSafeTermination() async {
        cancelWork()
        await workTask?.value
    }

    private func folderPanel() -> NSOpenPanel {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.prompt = "Choose Folder"
        panel.message = "Choose a folder of movies, TV episodes, or music. Scanning is local and does not change files."
        return panel
    }

    private func selectFolder(_ url: URL) {
        guard canStartWorkspaceAction else { return }
        invalidatePreview()
        runWork { try await self.loadFolder(url) }
    }

    private func loadFolder(_ url: URL, selectedFiles: SelectedMediaFiles? = nil) async throws {
        let request = generation
        let grant = try await access.add(url)
        try Task.checkCancellation()
        guard generation == request else { return }
        // Retire every old presentation before the first await for the new grant.
        // An unavailable root must never acquire the previous folder's row labels.
        presentationGeneration = UUID()
        filterGeneration = UUID()
        presentationTask?.cancel()
        filterTask?.cancel()
        presentationDirty = false
        workspace = WorkspaceRows()
        visible = WorkspaceRows()
        counts = [:]
        visibleIncludedCount = 0
        indexedFiles = [:]
        indexedFileGeneration = nil
        scanComplete = false
        activeScan = nil
        rootIdentity = nil
        requestedManualEditRowID = nil
        membership = ScanMembership()
        rootID = grant.id
        folderURL = url
        destinationConfiguration = nil
        selectionLimitedToImport = selectedFiles != nil
        pendingImport = selectedFiles
        files = []; metadata = [:]; originalProviderMetadata = [:]; metadataRevisions = [:]
        artwork.reset()
        includedIDs = []; candidates = [:]; candidateSearchErrors = [:]; selection = []; providerURLs = [:]; rowErrors = [:]
        let lease = try await access.acquire(grant.id)
        defer { lease.close() }
        try Task.checkCancellation()
        guard generation == request else { return }
        folderURL = lease.url
        try await performScan(root: lease.url, rootID: grant.id, generation: request)
    }

    private func observeFiles(_ batch: [FileSnapshot], importedIDs: Set<UUID>?) -> Set<UUID> {
        let changes = membership.observe(batch, includeNew: !selectionLimitedToImport, importedIDs: importedIDs)
        artwork.observeLocalPaths(in: batch)
        for id in changes.renamed { clearResults(for: id) }
        for id in changes.invalidated {
            if metadata.removeValue(forKey: id) != nil { reviewInvalidatedDuringScan = true }
            originalProviderMetadata[id] = nil
            metadataRevisions[id] = nil
            artwork.discard(id)
            candidates[id] = nil
            candidateSearchErrors[id] = nil
            providerURLs[id] = nil
            rowErrors[id] = nil
        }
        return changes.included
    }

    private func performScan(root: URL, rootID: UUID, generation jobGeneration: UUID) async throws {
        scanComplete = false
        reviewInvalidatedDuringScan = false
        let imported = pendingImport
        let recursive = settings.includeSubfolders
        let scanID = UUID()
        activeScan = scanID
        defer { activeScan = nil }
        files = []
        includedIDs = []
        let result = try await coordinator.scan(root: root, request: ScanRequest(rootID: rootID, recursive: recursive), cancellation: cancellation) { [weak self] progress in
            Task { @MainActor in
                guard let self, self.generation == jobGeneration, self.activeScan == scanID else { return }
                let batch = progress.files
                let picks = imported.map { $0.matchingIDs(in: batch, complete: false) ?? [] }
                let included = self.observeFiles(batch, importedIDs: picks)
                self.files.append(contentsOf: batch)
                self.includedIDs.formUnion(included)
                self.statusMessage = "Scanning… \(self.files.count) supported files found"
                self.rebuildRows()
            }
        }
        guard generation == jobGeneration else { return }
        activeScan = nil
        try await access.validateRootIdentity(result.rootIdentity, for: rootID)
        try Task.checkCancellation()
        guard generation == jobGeneration else { return }
        rootIdentity = result.rootIdentity
        files = result.files
        let currentIDs = Set(files.map(\.id))
        selection.formIntersection(currentIDs)
        if result.isComplete && recursive {
            artwork.retainVisibleFiles(currentIDs)
            candidates = candidates.filter { currentIDs.contains($0.key) }
            candidateSearchErrors = candidateSearchErrors.filter { currentIDs.contains($0.key) }
        }
        if let imported {
            // A cancelled scan can be retried with the original identities. A
            // completed scan consumes the request, even when a file went missing.
            if result.isComplete { pendingImport = nil }
            guard let matches = imported.matchingIDs(in: files, complete: result.isComplete) else {
                membership.resetChoices()
                includedIDs = observeFiles(files, importedIDs: [])
                rebuildRows()
                throw AppModelError.message("Some imported files changed or are unavailable. Import the files again before reviewing changes.")
            }
            includedIDs = observeFiles(files, importedIDs: matches)
        } else {
            includedIDs = observeFiles(files, importedIDs: nil)
        }
        scanComplete = result.isComplete
        scannedRecursively = recursive
        rowErrors = [:]
        rebuildRows()
        statusMessage = result.isComplete ? "\(files.count) supported files · \(result.skippedCount) skipped" : "Scan incomplete. \(files.count) files found; rescan before applying."
        if reviewInvalidatedDuringScan {
            statusMessage += " · " + String(localized: "Changed files need a fresh metadata review.")
        }
        if selectionLimitedToImport, includedIDs.isEmpty, pendingImport == nil {
            statusMessage += " · " + String(localized: "No files are included. Select files and choose Library → Include Selected Files to start a reviewed operation.")
        }
        if let reason = result.applyEligibility { statusMessage += " · Preview only: \(reason)" }
        if !result.issues.isEmpty { statusMessage += " · " + result.issues.prefix(3).joined(separator: " ") }
    }

    private func searchRows(_ ids: Set<UUID>, request: CatalogSearchRequest?) -> Bool {
        guard !rows.isEmpty, request == nil ? canMatch : canUseCandidateSheet else { return false }
        let targets = rows.filter {
            ids.contains($0.id) && $0.snapshot.kind != .sidecar && $0.statusKind != .skipped &&
                isCurrentSnapshot($0.snapshot) && metadata[$0.id] == $0.metadata
        }
        guard !targets.isEmpty, request == nil || targets.count == 1 else { return false }
        invalidatePreview()
        let jobGeneration = generation
        let posterSession = artwork.generation
        let videoProviderID = settings.providerID
        let musicProviderID = settings.musicProviderID
        let language = settings.language
        for row in targets { clearResults(for: row.id) }
        rebuildRows()
        runWork(onFinish: { self.rebuildRows() }) {
            let (batch, invalid) = try await self.worker.runCancellable { cancellation in
                var batch = CatalogSearchBatch()
                var invalid: [UUID: ProviderError] = [:]
                for row in targets {
                    guard !cancellation.isCancelled else { throw CancellationError() }
                    let provider = row.isMusic ? musicProviderID : videoProviderID
                    let query: CatalogSearchRequest
                    do {
                        query = try request ?? Self.suggestedSearch(for: row, provider: provider, language: language)
                    } catch let error as ProviderError {
                        invalid[row.id] = error
                        continue
                    }
                    try batch.append(query, for: row.id)
                }
                return (batch, invalid)
            }
            try Task.checkCancellation()
            guard self.generation == jobGeneration else { return }
            for (id, error) in invalid {
                let message = error.localizedDescription
                self.candidateSearchErrors[id] = CandidateFailure(request: nil, message: message)
            }
            var matched = 0
            var empty = 0
            var paused: [ProviderID: ProviderError] = [:]
            for (index, group) in batch.groups.enumerated() {
                try Task.checkCancellation()
                guard self.generation == jobGeneration else { return }
                let query = group.request
                let providerID = query.provider
                self.statusMessage = String(localized: "Searching \(providerID.displayName) · \(index + 1) of \(batch.groups.count)…")
                do {
                    if let failure = paused[providerID] { throw failure }
                    let provider = try await self.settings.provider(providerID)
                    try Task.checkCancellation()
                    guard self.generation == jobGeneration else { return }
                    let result = try await query.search(using: provider)
                    try Task.checkCancellation()
                    guard self.generation == jobGeneration else { return }
                    // Opt-in may happen while searching. Revocation or a cache
                    // reset still invalidates the original session.
                    if self.settings.showCatalogPosters {
                        self.artwork.register(result, rows: group.fileIDs, session: posterSession)
                    }
                    for id in group.fileIDs { self.candidates[id] = result }
                    if result.candidates.isEmpty { empty += group.fileIDs.count }
                    else { matched += group.fileIDs.count }
                } catch is CancellationError { throw CancellationError() }
                catch {
                    try Task.checkCancellation()
                    guard self.generation == jobGeneration else { return }
                    if let failure = error as? ProviderError, failure.pausesCatalogBatch { paused[providerID] = failure }
                    let message = self.settings.providerErrorMessage(error, for: providerID)
                    for id in group.fileIDs {
                        self.candidateSearchErrors[id] = CandidateFailure(request: query, message: message)
                    }
                }
            }
            let attention = targets.count - matched - empty
            if request == nil {
                // The user can change the selection while a workspace search is running.
                // Report the submitted files without referring to a selection-specific button.
                self.statusMessage = String(localized: "Search complete · \(matched) with results · \(empty) with no matches · \(attention) to check")
            } else if attention > 0 {
                self.statusMessage = String(localized: "Search needs attention. Check the details in Choose Match…")
            } else if matched > 0 {
                self.statusMessage = String(localized: "Search complete. Select a result to inspect the match.")
            } else {
                self.statusMessage = String(localized: "No matches to review. Check the search details or enter metadata manually.")
            }
        }
        return true
    }

    private nonisolated static func suggestedSearch(for row: LibraryRow, provider: ProviderID,
                                                    language: String) throws -> CatalogSearchRequest {
        let kind: MediaKind
        if row.isMusic { kind = .music }
        else if provider == .jikan {
            kind = row.metadata?.confirmed == true && row.metadata?.kind == .movie ? .movie : .series
        } else {
            let inferred = row.metadata?.kind ?? row.parsed.kind
            kind = inferred == .episode || inferred == .series ? .series : .movie
        }
        return try CatalogSearchRequest(provider: provider, kind: kind, value: row.title, language: language,
            year: row.year.map(String.init), artist: row.isMusic ? row.artist : nil, album: row.isMusic ? row.album : nil)
    }

    private func prepareHistory(_ item: HistoryItem, recovery: RecoveryDirection?) {
        guard canStartWorkspaceAction else { return }
        invalidatePreview()
        let requestGeneration = generation
        runWork {
            let leases = try await self.access.acquireMany(Set(item.requiredRootIDs))
            defer { leases.close() }
            let plan: RenamePlan
            if let recovery { plan = try await self.coordinator.recoveryPlan(roots: leases.urls, operationID: item.id, direction: recovery) }
            else { plan = try await self.coordinator.undoPlan(roots: leases.urls, operationID: item.id) }
            try Task.checkCancellation()
            guard self.generation == requestGeneration else { return }
            let issues = try await self.coordinator.preflight(roots: leases.urls, plan: plan)
            try Task.checkCancellation()
            guard self.generation == requestGeneration else { return }
            let review = try await self.makePresentation(plan, mode: recovery == nil ? .undo : .recovery,
                                                         additionalIssues: issues, files: [], rootURLs: leases.urls)
            try Task.checkCancellation()
            guard self.generation == requestGeneration else { return }
            self.generation = plan.generation
            self.installPreview(review)
        }
    }

    private func makePresentation(_ plan: RenamePlan, mode: ReviewPresentation.Mode, additionalIssues: [PlanIssue],
                                  files: [FileSnapshot], rootURLs: [UUID: URL]) async throws -> ReviewPresentation {
        try await worker.runCancellable { flag in
            try ReviewPresentation(plan: plan, mode: mode, additionalIssues: additionalIssues,
                                   files: files, rootURLs: rootURLs) {
                if flag.isCancelled { throw CancellationError() }
            }
        }
    }

    private func installPreview(_ review: ReviewPresentation) {
        preparedReview = review
        if review.mode == .changes {
            rowErrors = review.workspaceErrors
        }
        rebuildRows()
        statusMessage = review.issues.isEmpty ? Self.readyForReview : Self.blockedReview
    }

    private static let readyForReview = "Review the exact names before applying."
    private static let blockedReview = "Resolve the preview issues before applying."

    private func loadHistory() async {
        do {
            let operations = try await coordinator.history()
            var leases: [FolderLease] = []
            defer { for lease in leases { lease.close() } }
            var rootURLs: [UUID: URL] = [:]
            for id in Set(operations.flatMap(\.requiredRootIDs)) {
                if let lease = try? await access.acquire(id) {
                    leases.append(lease)
                    rootURLs[id] = lease.url
                }
            }
            history = operations.map { operation in
                let outcomes = Dictionary(operation.outcomes.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
                return HistoryItem(id: operation.id, rootID: operation.rootID, requiredRootIDs: operation.requiredRootIDs,
                    rootIdentities: operation.rootIdentities,
                    title: "\(operation.entries.filter { !$0.isUnchanged }.count) File Changes",
                    status: operation.isComplete ? "Completed" : (operation.isResolved ? "Recovered" : "Needs Recovery"),
                    createdAt: operation.createdAt, detail: operation.message ?? "Names and identity checks are retained in the local operation journal.",
                    canUndo: operation.canReview && operation.isComplete && !operation.entries.isEmpty,
                    needsRecovery: operation.canReview && !operation.entries.isEmpty && !operation.isComplete,
                    isComplete: operation.isComplete, isResolved: operation.isResolved,
                    rows: operation.entries.map { ReviewRow($0, rootURLs: rootURLs, outcome: outcomes[$0.id], isResolved: operation.isResolved) })
            }
        } catch { errorMessage = error.localizedDescription }
    }

    private func runWork(onFinish: (@MainActor () -> Void)? = nil,
                         _ operation: @escaping @MainActor () async throws -> Void) {
        guard !isBusy else { onFinish?(); return }
        isBusy = true
        cancellation = FileOperationCancellation()
        workTask = Task {
            defer {
                isBusy = false
                workTask = nil
                onFinish?()
            }
            do { try await operation() }
            catch is CancellationError { statusMessage = "Cancelled. Existing reviewed metadata is preserved." }
            catch FileSystemError.cancelled { statusMessage = "Cancelled. Existing reviewed metadata is preserved." }
            catch {
                errorMessage = error.localizedDescription
                statusMessage = "This operation needs attention."
                await loadHistory()
            }
        }
    }

    private func settingsChanged() {
        guard !isApplying else { return }
        artwork.clearSearchResults()
        candidates = [:]
        candidateSearchErrors = [:]
        refreshReviewInputs()
    }

    private func invalidatePreview() {
        guard !isApplying else { return }
        dismissNamePreview()
        dismissBatchMetadata()
        dismissDestination()
        dismissAnimeMapping()
        generation = UUID()
        preparedReview = nil
    }

    /// A collision belongs to the whole reviewed plan. After an edit, drop
    /// both peers' diagnostics and derive current naming and catalog errors
    /// again. Merely inspecting a blocker must leave those diagnostics visible.
    private func refreshReviewInputs() {
        rowErrors = [:]
        if statusMessage == Self.readyForReview || statusMessage == Self.blockedReview {
            statusMessage = String(localized: "Choose Review Changes to check the updated names and destinations.")
        }
        invalidatePreview()
        rebuildRows()
    }

    private func rebuildRows() {
        guard !isPreparingRows else { presentationDirty = true; return }
        isPreparingRows = true
        presentationDirty = false
        let revision = UUID()
        presentationGeneration = revision
        let files = files, metadata = metadata, included = includedIDs, errors = rowErrors
        let searchFailures = candidateSearchErrors.mapValues(\.message)
        let emptySearches = Set(candidates.compactMap { $0.value.candidates.isEmpty ? $0.key : nil })
        let fileRevision = fileGeneration
        let urls = providerURLs, policy = settings.namingPolicy, destination = destinationConfiguration
        let sourceRootName = folderURL?.lastPathComponent
        presentationTask = Task {
            defer {
                isPreparingRows = false
                if presentationDirty { rebuildRows() }
            }
            do {
                let (updated, index, updatedCounts) = try await worker.run {
                    let updated = Self.makeRows(files: files, metadata: metadata, included: included, errors: errors, searchFailures: searchFailures, emptySearches: emptySearches, urls: urls, policy: policy, destination: destination, sourceRootName: sourceRootName)
                    let index = Dictionary(files.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                    var counts: [LibraryFilter: Int] = [.all: updated.count]
                    for row in updated {
                        let filter: LibraryFilter = switch row.statusKind {
                        case .needsReview: .needsReview
                        case .ready: .ready
                        case .conflict: .conflicts
                        case .skipped: .skipped
                        }
                        counts[filter, default: 0] += 1
                    }
                    return (WorkspaceRows(updated), index, counts)
                }
                guard !Task.isCancelled, presentationGeneration == revision, !presentationDirty else { return }
                indexedFiles = index
                indexedFileGeneration = fileRevision
                // Opt-in can happen while a rescan is still publishing the new index.
                if settings.showCatalogPosters && fileRevision == fileGeneration {
                    artwork.activatePendingReviews(files: index, metadata: metadata, activeCatalog: settings.providerID)
                }
                workspace = updated
                counts = updatedCounts
                updateVisibleRows()
            } catch { errorMessage = error.localizedDescription }
        }
    }

    private func updateVisibleRows() {
        filterTask?.cancel()
        let revision = UUID(); filterGeneration = revision
        let rows = rows, filter = filter, search = searchText.trimmingCharacters(in: .whitespacesAndNewlines), sort = sortOrder
        let mediaFilter = mediaFilter, inclusionFilter = inclusionFilter, rootPath = folderURL?.path ?? ""
        filterTask = Task {
            do {
                let (result, includedCount) = try await worker.runCancellable { cancellation in
                    var matches: [LibraryRow] = []
                    for row in rows {
                        guard !cancellation.isCancelled else { throw CancellationError() }
                        let matchesFilter = switch filter {
                        case .all: true
                        case .needsReview: row.statusKind == .needsReview
                        case .ready: row.statusKind == .ready
                        case .conflicts: row.statusKind == .conflict
                        case .skipped: row.statusKind == .skipped
                        }
                        let kind = row.metadata?.kind ?? row.parsed.kind
                        let matchesMedia = switch mediaFilter {
                        case .all: true
                        case .movies: !row.isMusic && row.snapshot.kind != .sidecar && kind == .movie
                        case .episodes: !row.isMusic && row.snapshot.kind != .sidecar && (kind == .episode || kind == .series)
                        case .music: row.isMusic
                        }
                        let matchesInclusion = switch inclusionFilter {
                        case .all: true
                        case .included: row.included
                        case .excluded: !row.included
                        }
                        let matchesSearch = search.isEmpty || [row.currentName, row.proposedName ?? "", row.title,
                            row.artist, row.album, row.albumArtist, row.episodeTitle,
                            rootPath + "/" + row.snapshot.relativePath].contains { $0.localizedStandardContains(search) }
                        if matchesFilter && matchesMedia && matchesInclusion && matchesSearch { matches.append(row) }
                    }
                    guard !cancellation.isCancelled else { throw CancellationError() }
                    let sorted = matches.sorted(using: sort)
                    return (WorkspaceRows(sorted), sorted.reduce(0) { $0 + ($1.included ? 1 : 0) })
                }
                guard !Task.isCancelled, filterGeneration == revision else { return }
                visible = result
                visibleIncludedCount = includedCount
            } catch is CancellationError {
                // Replaced search/facet work never publishes or raises an alert.
            } catch { errorMessage = error.localizedDescription }
        }
    }

    private nonisolated static func makeRows(files: [FileSnapshot], metadata: [UUID: MetadataSelection], included: Set<UUID>,
                                             errors: [UUID: String], searchFailures: [UUID: String], emptySearches: Set<UUID>,
                                             urls: [UUID: URL], policy: NamingPolicy, destination: DestinationConfiguration?, sourceRootName: String? = nil) -> [LibraryRow] {
        let organization: LibraryOrganizationPlan?
        if let destination, destination.mode == .organizedLibrary, let preset = policy.preset,
           preset == .plex || preset == .jellyfin {
            // Keep excluded rows legible without letting them block the included library.
            organization = Self.organizationPlan(destination, files: files, metadata: metadata,
                included: Set(files.filter { $0.kind != .sidecar }.map(\.id)), preset: preset,
                directories: destination.directories, includedIDsForReview: included)
        } else { organization = nil }
        let existingParents = (try? indexDirectories(destination?.directories ?? [])) ?? [:]
        let organizationIssues = Dictionary(grouping: organization?.issues ?? [], by: \.fileID)
        let groups = SidecarAssociator.groups(in: files)
        let byID = Dictionary(uniqueKeysWithValues: files.map { ($0.id, $0) })
        let attachments = Dictionary(uniqueKeysWithValues: groups.map { ($0.primaryID, $0.sidecars.compactMap { byID[$0.fileID]?.leafName }) })
        let associatedIDs = Set(groups.flatMap { $0.sidecars.map(\.fileID) })
        return files.filter { $0.kind != .sidecar || !associatedIDs.contains($0.id) }.map { file in
            let parsed = FilenameParser.parse(file.leafName)
            let selection = metadata[file.id]
            var proposed: String?
            var statusKind: RowStatus = .needsReview
            var status = "Needs Review"
            if file.kind == .sidecar { status = "Unassociated sidecar"; statusKind = .skipped }
            else if let selection {
                do {
                    let name = try NamingEngine.destinationLeaf(for: file, metadata: selection, policy: policy)
                    proposed = name
                    status = name.utf8.elementsEqual(file.leafName.utf8) ? "Unchanged" : "Ready"
                    statusKind = .ready
                    if let destination {
                        if destination.mode == .organizedLibrary {
                            guard let organization else {
                                throw AppModelError.message(String(localized: "Choose Plex or Jellyfin to organize library folders."))
                            }
                            if let issue = organizationIssues[nil]?.first ?? organizationIssues[file.id]?.first {
                                throw AppModelError.message(issue.message)
                            }
                            guard let path = organization.requestedPaths[file.id] else {
                                throw AppModelError.message(String(localized: "Confirm the metadata needed for this library folder."))
                            }
                            let existing = existingParents[folderKey(path)]
                            if existing?.destination.parentIdentity?.matchesObject(file.parentIdentity, allowDeviceChange: true) != true {
                                status = String(localized: "Ready to Organize")
                            }
                        } else {
                            guard let kind = DestinationMediaKind.from(selection.kind), let route = destination.routes[kind] else {
                                throw AppModelError.message(String(localized: "Choose a destination for this media type."))
                            }
                            if route.parentIdentity?.matchesObject(file.parentIdentity, allowDeviceChange: true) != true {
                                status = String(localized: "Ready to Move")
                            }
                        }
                    }
                    let parentName: String?
                    if let destination {
                        if destination.mode == .organizedLibrary {
                            parentName = organization?.requestedPaths[file.id]?.last ?? destination.folderURL.lastPathComponent
                        } else if let kind = DestinationMediaKind.from(selection.kind), let route = destination.routes[kind] {
                            parentName = route.parentComponents.last ?? destination.folderURL.lastPathComponent
                        } else { parentName = nil }
                    } else { parentName = file.parentComponents.last ?? sourceRootName }
                    // Match the planner. Strip only the original extension from
                    // the validated leaf so a dotted title stays intact.
                    let ext = file.pathExtension
                    let basename = ext.isEmpty ? name : String(name.dropLast(ext.count + 1))
                    if let issue = RenamePlanner.jellyfinMovieVersionIssue(
                        destinationBasename: basename,
                        metadata: selection, policy: policy, parentDirectoryName: parentName, fileID: file.id) {
                        throw AppModelError.message(issue.message)
                    }
                } catch { status = error.localizedDescription; statusKind = .conflict }
            }
            if let error = errors[file.id] { status = error; statusKind = .conflict }
            else if statusKind == .needsReview {
                if let failure = searchFailures[file.id] { status = failure }
                else if emptySearches.contains(file.id) {
                    status = String(localized: "No catalog titles found. Edit the search or enter metadata manually.")
                }
            }
            return LibraryRow(snapshot: file, parsed: parsed, metadata: selection, proposedName: proposed,
                organizedParent: organization?.requestedPaths[file.id],
                included: included.contains(file.id), status: status, statusKind: statusKind,
                sidecarNames: attachments[file.id] ?? [], providerURL: selection?.catalogURL ?? urls[file.id])
        }
    }

    private nonisolated static func candidateID(_ candidate: MetadataCandidate) -> String {
        [candidate.identity.provider.rawValue, candidate.identity.kind.rawValue, candidate.identity.recordID,
         candidate.identity.releaseID ?? candidate.music?.releaseID ?? "", candidate.identity.trackID ?? "",
         candidate.music?.discNumber.map(String.init) ?? "", candidate.music?.trackNumber.map(String.init) ?? ""].joined(separator: ":")
    }

    private func createFixture() async throws {
        let fixtureRoot = supportURL.appendingPathComponent("SyntheticMedia", isDirectory: true)
        let manifestURL = supportURL.appendingPathComponent("fixture-identity.json")
        let id = try await worker.run {
            if FileManager.default.fileExists(atPath: manifestURL.path) {
                return try JSONDecoder().decode(UUID.self, from: Data(contentsOf: manifestURL))
            }
            try FileManager.default.createDirectory(at: fixtureRoot, withIntermediateDirectories: true)
            let fixtures = ["Arrival.2016.1080p.mkv", "Arrival.2016.1080p.en.forced.srt", "Severance.S01E02.1080p.mkv"]
            for name in fixtures {
                let destination = fixtureRoot.appendingPathComponent(name)
                if !FileManager.default.fileExists(atPath: destination.path) {
                    try Data("Synthetic ReelFinch UI fixture: \(name)\n".utf8).write(to: destination, options: .withoutOverwriting)
                }
            }
            let id = UUID()
            try JSONEncoder().encode(id).write(to: manifestURL, options: .atomic)
            return id
        }
        access.registerFixture(fixtureRoot, id: id)
        fixtureRootID = id
        rootID = id
        folderURL = fixtureRoot
        scan()
    }
}
