import SwiftUI

enum LibraryViewMode: String, CaseIterable, Identifiable {
    case table = "Table"
    case bridge = "Dual Rail"
    var id: String { rawValue }
}

@MainActor
struct LibraryTable: View {
    @Bindable var model: LibraryModel
    @Binding var editingRow: LibraryRow?
    @Binding var candidateRow: LibraryRow?
    let showAllFiles: () -> Void
    @State private var viewMode: LibraryViewMode = .table

    var body: some View {
        GeometryReader { allocation in
            // Stacked filters can scroll instead of consuming the file-row viewport.
            let facetsHeight = min(100, max(44, allocation.size.height * 0.4))
            VStack(spacing: 0) {
                ScrollView {
                    LibraryFacetBar(mediaFilter: $model.mediaFilter, inclusionFilter: $model.inclusionFilter,
                        viewMode: $viewMode,
                        hasActiveFilters: model.filter != .all || model.mediaFilter != .all || model.inclusionFilter != .all || !model.searchText.isEmpty,
                        shownCount: model.visibleRows.count, totalCount: model.rows.count,
                        includedCount: model.includedCount, hiddenIncludedCount: model.hiddenIncludedCount,
                        showAllFiles: showAllFiles)
                }
                .frame(height: facetsHeight)
                Divider()
                GeometryReader { rowsAllocation in
                    if viewMode == .table {
                        LibraryRowsTable(model: model, editingRow: $editingRow, candidateRow: $candidateRow, showAllFiles: showAllFiles)
                            .frame(width: rowsAllocation.size.width, height: rowsAllocation.size.height)
                    } else {
                        MagneticMatchBridgeView(model: model, editingRow: $editingRow, candidateRow: $candidateRow)
                            .frame(width: rowsAllocation.size.width, height: rowsAllocation.size.height)
                    }
                }
                .frame(height: max(0, allocation.size.height - facetsHeight - 1))
                .clipped()
            }
            .frame(width: allocation.size.width, height: allocation.size.height, alignment: .top)
        }
    }
}

private struct LibraryFacetBar: View {
    @Binding var mediaFilter: LibraryMediaFilter
    @Binding var inclusionFilter: LibraryInclusionFilter
    @Binding var viewMode: LibraryViewMode
    let hasActiveFilters: Bool
    let shownCount: Int
    let totalCount: Int
    let includedCount: Int
    let hiddenIncludedCount: Int
    let showAllFiles: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    LibraryMediaPicker(selection: $mediaFilter)
                        .fixedSize()
                    LibraryInclusionPicker(selection: $inclusionFilter)
                        .fixedSize()
                    Picker("Layout", selection: $viewMode) {
                        Image(systemName: "tablecells").accessibilityLabel("Table").tag(LibraryViewMode.table).help("Table View")
                        Image(systemName: "rectangle.split.2x1").accessibilityLabel("Dual Rail").tag(LibraryViewMode.bridge).help("Dual Rail Split")
                    }
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                    .fixedSize()
                    .accessibilityIdentifier("libraryLayoutMode")
                    Spacer(minLength: 0)
                    LibraryFilterReset(isEnabled: hasActiveFilters, showAllFiles: showAllFiles)
                        .fixedSize()
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        LibraryMediaPicker(selection: $mediaFilter)
                        LibraryInclusionPicker(selection: $inclusionFilter)
                        Picker("Layout", selection: $viewMode) {
                            Image(systemName: "tablecells").accessibilityLabel("Table").tag(LibraryViewMode.table).help("Table View")
                            Image(systemName: "rectangle.split.2x1").accessibilityLabel("Dual Rail").tag(LibraryViewMode.bridge).help("Dual Rail Split")
                        }
                        .pickerStyle(.segmented)
                        .controlSize(.small)
                        .fixedSize()
                        .accessibilityIdentifier("libraryLayoutMode")
                    }
                    LibraryFilterReset(isEnabled: hasActiveFilters, showAllFiles: showAllFiles)
                }
            }
            Text("\(shownCount) of \(totalCount) shown · \(includedCount) included",
                 comment: "Library filter summary: visible file count, total loaded count, and all included file count.")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("libraryFilterSummary")
            if hiddenIncludedCount > 0 {
                Label {
                    if hiddenIncludedCount == 1 {
                        Text("1 included file is hidden and still enters the review.")
                    } else {
                        Text("\(hiddenIncludedCount) included files are hidden and still enter the review.",
                             comment: "Count of checked files hidden by search or filters. They remain part of the rename review.")
                    }
                } icon: {
                    Image(systemName: "checkmark.circle")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("hiddenIncludedFiles")
            }
        }
        .controlSize(.small)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .help("Filters change which rows are shown. They do not change selection or inclusion.")
    }
}

private struct LibraryMediaPicker: View {
    @Binding var selection: LibraryMediaFilter

    var body: some View {
        Picker("Media", selection: $selection) {
            ForEach(LibraryMediaFilter.allCases) { filter in
                Text(filter.title).tag(filter)
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("libraryMediaFilter")
    }
}

private struct LibraryInclusionPicker: View {
    @Binding var selection: LibraryInclusionFilter

    var body: some View {
        Picker("Inclusion", selection: $selection) {
            ForEach(LibraryInclusionFilter.allCases) { filter in
                Text(filter.title).tag(filter)
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("libraryInclusionFilter")
    }
}

private struct LibraryFilterReset: View {
    let isEnabled: Bool
    let showAllFiles: () -> Void

    var body: some View {
        Button("Show All Files", action: showAllFiles)
            .disabled(!isEnabled)
            .help("Clear search and every workspace filter without changing selected or included files.")
            .accessibilityIdentifier("resetLibraryFilters")
    }
}

@MainActor
private struct LibraryRowsTable: View {
    @Bindable var model: LibraryModel
    @Binding var editingRow: LibraryRow?
    @Binding var candidateRow: LibraryRow?
    let showAllFiles: () -> Void

    var body: some View {
        Table(model.visibleRows, selection: $model.selection, sortOrder: $model.sortOrder) {
            TableColumn("Include") { row in
                Toggle("Include \(row.currentName)", isOn: Binding(
                    get: { model.isIncluded(row.id) },
                    set: { model.setIncluded($0, for: [row]) }
                ))
                    .labelsHidden()
                    .disabled(!model.canStartWorkspaceAction || row.statusKind == .skipped)
                    .help("Checked files enter the review. Selecting a row only shows its details.")
                    .accessibilityIdentifier("include-\(row.id.uuidString)")
            }
            .width(52)
            TableColumn("Current Name", value: \.currentName) { row in
                Label {
                    Text(row.currentName)
                } icon: {
                    if let source = model.artwork.source(for: row, activeCatalog: model.settings.providerID) {
                        PosterTile(store: model.artwork, source: source, width: 18)
                            .accessibilityHidden(true)
                    } else {
                        Image(systemName: row.mediaSymbol)
                    }
                }
                .lineLimit(1)
                .truncationMode(.middle)
                .help(row.currentName)
                .accessibilityLabel(row.currentName)
                .accessibilityValue(row.kindLabel)
            }
            .width(min: 160, ideal: 250)
            TableColumn("New Name") { row in
                HStack(spacing: 6) {
                    if let proposed = row.proposedName, !proposed.utf8.elementsEqual(row.currentName.utf8) {
                        Image(systemName: "arrow.right.circle")
                            .foregroundStyle(.tint)
                            .accessibilityLabel("Will change")
                    }
                    Text(row.proposedName ?? "—")
                        .foregroundStyle(row.proposedName == nil ? .secondary : .primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(row.proposedName ?? "Choose a match or enter metadata manually")
                        .accessibilityLabel(row.proposedName ?? "No proposed filename")
                }
            }
            .width(min: 160, ideal: 250)
            TableColumn("Status", value: \.status) { row in
                Label(row.status, systemImage: row.statusKind.symbol)
                    .foregroundStyle(row.statusKind == .conflict ? Color.orange : Color.secondary)
                    .lineLimit(1)
            }
            .width(min: 105, ideal: 130)
            TableColumn("Match", value: \.matchLabel)
                .width(min: 100, ideal: 150)
        }
        .contextMenu(forSelectionType: UUID.self) { ids in
            let presented = ids.compactMap { model.visibleRow(for: $0) }
            let available = presented.count == ids.count && presented.contains { $0.statusKind != .skipped }
            Button("Include Selected Files") { model.setIncluded(true, for: presented) }
                .disabled(!available || !model.canStartWorkspaceAction)
            Button("Exclude Selected Files") { model.setIncluded(false, for: presented) }
                .disabled(!available || !model.canStartWorkspaceAction)
            Divider()
            Button("Choose Match…") {
                if let row = editorSource(ids) { candidateRow = row }
            }
            .disabled(editorSource(ids) == nil)
            Button("Edit Metadata…") {
                if let row = editorSource(ids) { editingRow = row }
            }
            .disabled(editorSource(ids) == nil)
        } primaryAction: { ids in
            if let row = editorSource(ids) { editingRow = row }
        }
        .overlay {
            if model.visibleRows.isEmpty && !model.rows.isEmpty {
                ContentUnavailableView {
                    Label("No Files in This View", systemImage: "line.3.horizontal.decrease.circle")
                } description: {
                    Text("Try a different search or workspace filter. Your included files are still included in the review.")
                } actions: {
                    Button("Show All Files", action: showAllFiles)
                }
            }
        }
        .accessibilityIdentifier("libraryTable")
    }

    private func editorSource(_ ids: Set<UUID>) -> LibraryRow? {
        guard ids.count == 1, let id = ids.first, let presented = model.visibleRow(for: id) else { return nil }
        return model.editorSource(for: presented)
    }

}

extension LibraryRow {
    var mediaSymbol: String {
        if snapshot.kind == .sidecar { return "captions.bubble" }
        if isMusic { return "music.note" }
        return (metadata?.kind ?? parsed.kind) == .episode ? "tv" : "film"
    }
}

extension RowStatus {
    var symbol: String {
        switch self {
        case .needsReview: "questionmark.circle"
        case .ready: "checkmark.circle"
        case .conflict: "exclamationmark.triangle"
        case .skipped: "minus.circle"
        }
    }
}
