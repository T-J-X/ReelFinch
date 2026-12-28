import SwiftUI
import ReelFinchDomain

private enum SidebarDestination: Hashable {
    case workspace(LibraryFilter)
    case history(UUID)
}

private enum LibrarySheet: Identifiable {
    case manual(LibraryRow)
    case candidates(LibraryRow)
    case namePreview(NamePreviewModel)
    case batchMetadata(BatchMetadataModel)
    case destination(DestinationModel)
    case animeMapping(AnimeMappingModel)
    case review(UUID)

    var id: String {
        switch self {
        case .manual(let row): "manual-\(row.id)"
        case .candidates(let row): "candidates-\(row.id)"
        case .namePreview(let model): "name-preview-\(ObjectIdentifier(model))"
        case .batchMetadata(let model): "batch-metadata-\(ObjectIdentifier(model))"
        case .destination(let model): "destination-\(ObjectIdentifier(model))"
        case .animeMapping(let model): "anime-mapping-\(ObjectIdentifier(model))"
        case .review(let id): "review-\(id)"
        }
    }

    var fileEditor: LibraryModel.FileEditor? {
        switch self {
        case .manual: .manual
        case .candidates: .candidates
        default: nil
        }
    }

    var kind: Kind {
        switch self {
        case .manual: .manual
        case .candidates: .candidates
        case .namePreview: .namePreview
        case .batchMetadata: .batchMetadata
        case .destination: .destination
        case .animeMapping: .animeMapping
        case .review: .review
        }
    }

    enum Kind: Equatable { case manual, candidates, namePreview, batchMetadata, destination, animeMapping, review }
}

private enum LibraryDropRegion: Hashable {
    case sidebar, workspace, inspector
}

@MainActor
struct LibraryView: View {
    @Bindable var model: LibraryModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var destination: SidebarDestination? = .workspace(.all)
    @State private var inspectorPresented = true
    @State private var footerBounds: CGRect = .zero
    @State private var sheet: LibrarySheet?
    @State private var presentedSheet: LibrarySheet?
    @State private var pendingSheet: LibrarySheet?
    @State private var isDismissingSheet = false
    @State private var targetedDropRegions: Set<LibraryDropRegion> = []

    private var metadataCommandTarget: LibraryMetadataEditCommandTarget {
        LibraryMetadataEditCommandTarget(
            model: model,
            editingRow: editingBinding,
            canPresentEditor: Binding(get: { canPresentMetadataEditor }, set: { _ in })
        )
    }

    var body: some View {
        NavigationSplitView {
            GeometryReader { sidebarAllocation in
                WorkspaceSidebar(model: model, destination: $destination)
                    .frame(width: sidebarAllocation.size.width, height: columnHeight(in: sidebarAllocation), alignment: .top)
                    .modifier(LibraryDropReceiver(model: model, region: .sidebar, targetedRegions: $targetedDropRegions))
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 205, max: 260)
        } detail: {
            // Keep the split column's independent allocation boundary.
            GeometryReader { geometry in
                WorkspaceDetail(model: model, destination: $destination, editingRow: editingBinding, candidateRow: candidateBinding)
                    .frame(width: geometry.size.width, height: columnHeight(in: geometry), alignment: .top)
                    .modifier(LibraryDropReceiver(model: model, region: .workspace, targetedRegions: $targetedDropRegions))
            }
            .inspector(isPresented: $inspectorPresented) {
                GeometryReader { inspectorAllocation in
                    LibraryInspector(model: model, editingRow: editingBinding, candidateRow: candidateBinding)
                        .frame(width: inspectorAllocation.size.width, height: columnHeight(in: inspectorAllocation), alignment: .top)
                        .modifier(LibraryDropReceiver(model: model, region: .inspector, targetedRegions: $targetedDropRegions))
                }
                .inspectorColumnWidth(min: 245, ideal: 285, max: 370)
            }
        }
        .navigationTitle("ReelFinch")
        .focusedSceneValue(\.libraryMetadataEditor, metadataCommandTarget)
        .focusedValue(\.libraryMetadataEditor, metadataCommandTarget)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    Button("Load Folder…", systemImage: "folder.badge.plus") {
                        destination = .workspace(.all)
                        model.chooseFolder()
                    }
                    .keyboardShortcut("o", modifiers: .command)
                    Button("Load Files…", systemImage: "doc.badge.plus") {
                        destination = .workspace(.all)
                        model.chooseFiles()
                    }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
                } label: {
                    Label("Add Media", systemImage: "plus")
                }
                .disabled(!model.canStartWorkspaceAction)
                .help("Load a source folder or selected movie, TV, and music files")
                .accessibilityIdentifier("toolbarAddMedia")

                Button("Inspector", systemImage: "sidebar.right") { inspectorPresented.toggle() }
                    .keyboardShortcut("i", modifiers: [.command, .option])
                    .help("Show or hide file details")
                    .accessibilityIdentifier("toggleInspector")
            }
        }
        .searchable(text: $model.searchText, placement: .toolbar, prompt: "Search names, metadata, artists, albums or paths")
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if case .history = destination {
                EmptyView()
            } else {
                VStack(spacing: 0) {
                    Divider()
                    WorkspaceFooter(model: model)
                }
                .fixedSize(horizontal: false, vertical: true)
                .background(.bar)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { footerBounds = $0 }
            }
        }
        .overlay {
            if !targetedDropRegions.isEmpty && model.canStartWorkspaceAction {
                MediaDropTargetView()
                    .allowsHitTesting(false)
            }
        }
        .onChange(of: destination) { _, value in
            if case .workspace(let filter) = value { model.filter = filter }
        }
        .onChange(of: sheet?.id, initial: true) { _, _ in
            if let sheet { model.fileEditor = sheet.fileEditor }
        }
        .onChange(of: model.previewPlan != nil, initial: true) { _, available in
            if available, let plan = model.previewPlan { present(.review(plan.id)) }
            else { dismissRoute(.review) }
        }
        .onChange(of: model.namePreview != nil, initial: true) { _, available in
            if available, let preview = model.namePreview { present(.namePreview(preview)) }
            else { dismissRoute(.namePreview) }
        }
        .onChange(of: model.batchMetadata != nil, initial: true) { _, available in
            if available, let batch = model.batchMetadata { present(.batchMetadata(batch)) }
            else { dismissRoute(.batchMetadata) }
        }
        .onChange(of: model.destinationEditor != nil, initial: true) { _, available in
            if available, let editor = model.destinationEditor { present(.destination(editor)) }
            else { dismissRoute(.destination) }
        }
        .onChange(of: model.animeMapping != nil, initial: true) { _, available in
            if available, let mapping = model.animeMapping { present(.animeMapping(mapping)) }
            else { dismissRoute(.animeMapping) }
        }
        .onChange(of: model.requestedManualEditRowID, initial: true) { _, id in
            guard let id else { return }
            model.clearRequestedManualEdit()
            guard canPresentMetadataEditor, model.selectedRow?.id == id,
                  let row = model.editingRow(for: id) else { return }
            present(.manual(row))
        }
        .sheet(item: sheetBinding, onDismiss: dismissSheet) { route in
            switch route {
            case .manual(let row):
                // Context actions can address a file outside the current selection.
                // Do not inherit a different file’s individual review queue.
                let reviewRows = model.selection.isEmpty || model.selection.contains(row.id) ? model.metadataEditorRows : []
                ManualMetadataSheet(row: row, model: model, reviewRows: reviewRows.contains(where: { $0.id == row.id }) ? reviewRows : [])
            case .candidates(let row):
                let reviewRows = model.candidateReviewRows
                CandidateSheet(row: row, model: model, reviewRows: reviewRows.contains(where: { $0.id == row.id }) ? reviewRows : [],
                               onManualEdit: editFromCandidates)
            case .namePreview(let preview): NamePreviewSheet(model: preview)
            case .batchMetadata(let batch): BatchMetadataSheet(model: batch, library: model)
            case .destination(let editor): DestinationSheet(model: editor, library: model)
            case .animeMapping(let mapping): AnimeMappingSheet(model: mapping, library: model)
            case .review: RenameReviewSheet(model: model, onInspectFile: { destination = .workspace(.all) })
            }
        }
        .alert("ReelFinch Needs Attention", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .onDisappear {
            model.fileEditor = nil
        }
        .frame(minWidth: 900, minHeight: 652)
    }

    private var canPresentMetadataEditor: Bool {
        guard case .workspace = destination else { return false }
        return sheet == nil && presentedSheet == nil && pendingSheet == nil && !isDismissingSheet &&
            model.errorMessage == nil && model.canEditSelectedMetadata
    }

    private func columnHeight(in geometry: GeometryProxy) -> CGFloat {
        if case .history = destination { return geometry.size.height }
        guard footerBounds.height > 0 else { return geometry.size.height }
        // Native hosts may propose either the full or already reduced column.
        // Limit the leaf to the measured footer boundary in their shared space.
        return min(geometry.size.height, max(0, footerBounds.minY - geometry.frame(in: .global).minY))
    }

    private var editingBinding: Binding<LibraryRow?> {
        Binding(get: { if case .manual(let row) = sheet { row } else { nil } }, set: { row in
            if let row { present(.manual(row)) }
            else { dismissRoute(.manual) }
        })
    }

    private var candidateBinding: Binding<LibraryRow?> {
        Binding(get: { if case .candidates(let row) = sheet { row } else { nil } }, set: { row in
            if let row { present(.candidates(row)) }
            else { dismissRoute(.candidates) }
        })
    }

    private var sheetBinding: Binding<LibrarySheet?> {
        Binding(get: { sheet }, set: { route in
            if let route { present(route) }
            else { beginSheetDismissal() }
        })
    }

    private func editFromCandidates(_ row: LibraryRow) {
        guard sheet?.kind == .candidates, !isDismissingSheet, pendingSheet == nil,
              model.canUseCandidateSheet else { return }
        present(.manual(row))
    }

    private func present(_ route: LibrarySheet) {
        guard sheet?.id != route.id, pendingSheet?.id != route.id else { return }
        if presentedSheet == nil && !isDismissingSheet {
            model.fileEditor = route.fileEditor
            presentedSheet = route
            sheet = route
        } else {
            pendingSheet = route
            beginSheetDismissal()
        }
    }

    private func dismissRoute(_ kind: LibrarySheet.Kind) {
        if pendingSheet?.kind == kind { pendingSheet = nil }
        if sheet?.kind == kind { beginSheetDismissal() }
    }

    private func beginSheetDismissal() {
        guard presentedSheet != nil else { return }
        // Keep the local-edit guard until native dismissal finishes.
        isDismissingSheet = true
        sheet = nil
    }

    private func dismissSheet() {
        let dismissed = presentedSheet
        presentedSheet = nil
        sheet = nil
        switch dismissed {
        case .manual, .candidates:
            model.fileEditor = nil
        case .namePreview(let preview) where model.namePreview === preview:
            model.dismissNamePreview()
        case .batchMetadata(let batch) where model.batchMetadata === batch:
            model.dismissBatchMetadata()
        case .destination(let editor) where model.destinationEditor === editor:
            model.dismissDestination()
        case .animeMapping(let mapping) where model.animeMapping === mapping:
            model.dismissAnimeMapping()
        case .review(let id) where model.previewPlan?.id == id && !model.isApplying:
            model.dismissPreview()
        default: break
        }
        isDismissingSheet = false
        let next = pendingSheet
        pendingSheet = nil
        if let next, isCurrent(next) { present(next) }
    }

    private func isCurrent(_ route: LibrarySheet) -> Bool {
        switch route {
        case .manual(let row): model.editorSource(for: row) != nil
        case .candidates(let row): model.currentRow(for: row.snapshot) != nil
        case .namePreview(let preview): model.namePreview === preview
        case .batchMetadata(let batch): model.batchMetadata === batch
        case .destination(let editor): model.destinationEditor === editor
        case .animeMapping(let mapping): model.animeMapping === mapping
        case .review(let id): model.previewPlan?.id == id
        }
    }
}

@MainActor
private struct LibraryDropReceiver: ViewModifier {
    let model: LibraryModel
    let region: LibraryDropRegion
    @Binding var targetedRegions: Set<LibraryDropRegion>

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .dropDestination(for: URL.self) { urls, _ in
                guard !urls.isEmpty, urls.allSatisfy(\.isFileURL), model.canStartWorkspaceAction else { return false }
                targetedRegions.removeAll()
                model.requestDroppedItems(urls)
                return true
            } isTargeted: { targeted in
                if targeted { targetedRegions.insert(region) }
                else { targetedRegions.remove(region) }
            }
    }
}

@MainActor
private struct WorkspaceSidebar: View {
    let model: LibraryModel
    @Binding var destination: SidebarDestination?

    var body: some View {
        VStack(spacing: 0) {
            SourceWorkflowPanel(model: model, chooseFolder: loadFolder, chooseFiles: loadFiles)
            Divider()
            List(selection: $destination) {
                Section("Workspace") {
                    ForEach(LibraryFilter.allCases) { filter in
                        Label {
                            HStack {
                                Text(filter.title)
                                Spacer()
                                let count = model.count(for: filter)
                                Text(count, format: .number)
                                    .font(.caption.monospacedDigit().weight(count > 0 ? .semibold : .regular))
                                    .foregroundStyle(filterBadgeColor(for: filter, count: count))
                            }
                        } icon: {
                            Image(systemName: filter.symbol)
                                .foregroundStyle(filterIconColor(for: filter))
                        }
                        .tag(SidebarDestination.workspace(filter))
                        .accessibilityIdentifier("filter-\(filter.rawValue)")
                    }
                }
                Section("History") {
                    if model.history.isEmpty {
                        Text("No renames yet")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(model.history) { item in
                        HistorySidebarRow(item: item)
                            .tag(SidebarDestination.history(item.id))
                    }
                }
            }
            .listStyle(.sidebar)
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Image(systemName: "lock.shield")
                Text("Your media stays local")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding()
        }
    }

    private func loadFolder() {
        destination = .workspace(.all)
        model.chooseFolder()
    }

    private func loadFiles() {
        destination = .workspace(.all)
        model.chooseFiles()
    }

    private func filterBadgeColor(for filter: LibraryFilter, count: Int) -> AnyShapeStyle {
        guard count > 0 else { return AnyShapeStyle(.secondary) }
        switch filter {
        case .ready: return AnyShapeStyle(Color.green)
        case .needsReview: return AnyShapeStyle(Color.orange)
        case .conflicts: return AnyShapeStyle(Color.red)
        default: return AnyShapeStyle(.secondary)
        }
    }

    private func filterIconColor(for filter: LibraryFilter) -> Color {
        switch filter {
        case .ready: return .green
        case .needsReview: return .orange
        case .conflicts: return .red
        case .skipped: return .secondary
        case .all: return .accentColor
        }
    }
}

private extension LibraryFilter {
    var symbol: String {
        switch self {
        case .all: "doc.on.doc"
        case .needsReview: "questionmark.circle"
        case .ready: "checkmark.circle"
        case .conflicts: "exclamationmark.triangle"
        case .skipped: "minus.circle"
        }
    }
}

@MainActor
private struct WorkspaceDetail: View {
    @Bindable var model: LibraryModel
    @Binding var destination: SidebarDestination?
    @Binding var editingRow: LibraryRow?
    @Binding var candidateRow: LibraryRow?

    var body: some View {
        GeometryReader { allocation in
            let showsTable = !model.rows.isEmpty || model.isBusy
            let comparisonHeight: CGFloat = showsTable ? 190 : 0
            let minimumTableHeight: CGFloat = 140
            let dividersHeight: CGFloat = showsTable ? 2 : 1
            let controlsHeight = min(220, max(115, allocation.size.height - comparisonHeight - minimumTableHeight - dividersHeight))
            VStack(spacing: 0) {
                if case .history(let id) = destination, let item = model.history.first(where: { $0.id == id }) {
                    HistoryDetailView(item: item, model: model)
                } else {
                    MetadataNamingWorkflowPanel(model: model, editingRow: $editingRow, candidateRow: $candidateRow)
                    .frame(height: controlsHeight)
                    .clipped()
                    Divider()
                    if model.rows.isEmpty && !model.isBusy {
                        if model.folderURL == nil {
                            ScrollView {
                                ReelFinchWelcomeView(chooseFolder: model.chooseFolder, chooseFiles: model.chooseFiles)
                                    .frame(maxWidth: .infinity)
                            }
                            .defaultScrollAnchor(.center, for: .alignment)
                        } else {
                            ScrollView {
                                WorkspaceEmptyView(hasFolder: true, chooseFolder: model.chooseFolder, chooseFiles: model.chooseFiles)
                                    .frame(maxWidth: .infinity)
                            }
                            .defaultScrollAnchor(.center, for: .alignment)
                        }
                    } else {
                        GeometryReader { geometry in
                            LibraryTable(model: model, editingRow: $editingRow, candidateRow: $candidateRow, showAllFiles: showAllFiles)
                                .frame(width: geometry.size.width, height: geometry.size.height)
                        }
                            // Filters and native rows consume only the space remaining
                            // above the stable comparison host and reserved footer.
                            .frame(height: max(0, allocation.size.height - controlsHeight - comparisonHeight - dividersHeight))
                            .clipped()
                        Divider()
                        WorkspaceComparison(row: model.selectedRow, model: model)
                    }
                }
            }
            .frame(width: allocation.size.width, height: allocation.size.height, alignment: .top)
        }
    }

    private func showAllFiles() {
        model.resetWorkspaceFilters()
        destination = .workspace(.all)
    }
}

private struct WorkspaceComparison: View {
    let row: LibraryRow?
    let model: LibraryModel

    var body: some View {
        FileLocationComparisonPanel(currentName: row?.currentName, newName: row?.proposedName,
            currentPath: row.map { model.currentPath(for: $0) }, newPath: row.flatMap { model.destinationPath(for: $0) },
            unavailableReason: row?.statusKind == .needsReview ? nil : row?.status,
            estimatedTarget: model.destinationUsesHierarchy)
            .accessibilityIdentifier("workspaceComparison")
    }
}

@MainActor
private struct WorkspaceFooter: View {
    let model: LibraryModel

    var body: some View {
        VStack(spacing: 0) {
            DestinationWorkflowPanel(model: model)
            Divider()
            HStack(spacing: 12) {
                if model.isBusy { ProgressView().controlSize(.small) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.statusMessage)
                        .font(.callout)
                        .lineLimit(2)
                        .help(model.statusMessage)
                        .accessibilityIdentifier("workspaceStatus")
                    Text("\(model.visibleRows.count) shown · \(model.selection.count) selected · \(model.includedCount) included")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .help("Selecting a row shows its details. Checked files enter the review across all filters.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if model.isBusy {
                    Button(model.isApplying ? "Stop After Current Group" : "Cancel", action: model.cancelWork)
                        .accessibilityIdentifier("cancelWork")
                } else {
                    AdaptiveGlassContainer(spacing: 8) {
                        HStack(spacing: 8) {
                            Button("Preview…", systemImage: "eye", action: model.prepareNamePreview)
                                .disabled(!model.canPreviewNames)
                                .help("Compare formats and paths without confirming metadata or changing files")
                                .accessibilityIdentifier("previewNames")
                            Button("Review Changes…", action: model.preparePreview)
                                .buttonStyle(.borderedProminent)
                                .disabled(!model.canPreview)
                                .help("Review the exact file and folder changes before applying them")
                                .accessibilityIdentifier("reviewChanges")
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }
}
