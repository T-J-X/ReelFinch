import SwiftUI
import ReelFinchDomain

// MARK: - Adaptive Liquid Glass Chrome (macOS 15.7+ Deployment Gated)

struct AdaptiveGlassChrome<S: Shape>: ViewModifier {
    var shape: S
    var tint: Color?
    var interactive: Bool

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            let baseGlass: Glass = (tint != nil) ? .regular.tint(tint!) : .regular
            let configuredGlass = interactive ? baseGlass.interactive() : baseGlass
            content
                .glassEffect(configuredGlass, in: shape)
                .contentShape(shape)
        } else {
            content
                .background {
                    shape
                        .fill(.regularMaterial)
                        .overlay {
                            shape.stroke(Color.white.opacity(0.18), lineWidth: 0.5)
                        }
                }
                .contentShape(shape)
        }
    }
}

extension View {
    func adaptiveGlass<S: Shape>(in shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(AdaptiveGlassChrome(shape: shape, tint: tint, interactive: interactive))
    }
}

struct AdaptiveGlassContainer<Content: View>: View {
    var spacing: CGFloat
    @ViewBuilder var content: () -> Content

    init(spacing: CGFloat = 8, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

// MARK: - Magnetic Match Bridge View

@MainActor
struct MagneticMatchBridgeView: View {
    let model: LibraryModel
    @Binding var editingRow: LibraryRow?
    @Binding var candidateRow: LibraryRow?

    var body: some View {
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                BridgeNavigation(model: model, proxy: proxy)
                Divider()
                bridgeList
            }
            .onAppear {
                if model.selection.count == 1, let id = model.selection.first {
                    proxy.scrollTo(id, anchor: .center)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("magneticMatchBridge")
    }

    // MARK: - Paired Dual Rail List

    private var bridgeList: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 4) {
                ForEach(model.visibleRows) { row in
                    HStack(spacing: 8) {
                        sourceRowCard(for: row)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        centerRailControls(for: row)
                            .frame(width: 60)

                        targetRowCard(for: row)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 2)
                    .id(row.id)
                }
            }
            .padding(.vertical, 6)
        }
    }

    // MARK: - Row Cards

    private func sourceRowCard(for row: LibraryRow) -> some View {
        HStack(spacing: 8) {
            Toggle("Include \(row.currentName)", isOn: Binding(
                get: { row.included },
                set: { model.setIncluded(row.id, $0) }
            ))
            .labelsHidden()
            .controlSize(.small)
            .disabled(!model.canStartWorkspaceAction || row.statusKind == .skipped)
            .help("Checked files enter the review. Selecting a row only shows its details.")
            .accessibilityIdentifier("bridgeInclude-\(row.id.uuidString)")

            Button { model.selection = [row.id] } label: {
                sourceLabel(for: row)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(model.currentPath(for: row))
            .accessibilityLabel(row.currentName)
            .accessibilityValue(row.relativeFolder)
            .accessibilityAddTraits(model.selection.contains(row.id) ? .isSelected : [])
            .accessibilityIdentifier("bridgeSource-\(row.id.uuidString)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            Color.secondary.opacity(model.selection.contains(row.id) ? 0.08 : 0.03),
            in: RoundedRectangle(cornerRadius: 8)
        )
    }

    private func sourceLabel(for row: LibraryRow) -> some View {
        HStack(spacing: 8) {
            // Keep the symbol's layout footprint when a poster appears or is removed.
            let source = model.artwork.source(for: row, activeCatalog: model.settings.providerID)
            Image(systemName: row.mediaSymbol)
                .foregroundStyle(row.isMusic ? Color.purple : Color.accentColor)
                .font(.body)
                .opacity(source == nil ? 1 : 0)
                .overlay {
                    if let source {
                        PosterTile(store: model.artwork, source: source, width: 20)
                            .accessibilityHidden(true)
                    }
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(row.currentName)
                    .font(.system(.body, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(.primary)

                HStack(spacing: 4) {
                    Text(row.kindLabel)
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)
                    if !row.relativeFolder.isEmpty {
                        Text(row.relativeFolder)
                            .font(.caption2.monospaced())
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.secondary)
                    } else if let ext = row.currentName.split(separator: ".").last {
                        Text(String(ext).uppercased())
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 3))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func centerRailControls(for row: LibraryRow) -> some View {
        HStack(spacing: 6) {
            Button {
                guard let current = selectForEditing(row) else { return }
                candidateRow = current
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .adaptiveGlass(in: Circle(), interactive: true)
            .disabled(!model.canStartWorkspaceAction || row.statusKind == .skipped)
            .help("Choose Match…")
            .accessibilityLabel("Choose Match…")
            .accessibilityValue(row.currentName)
            .accessibilityIdentifier("bridgeChooseMatch-\(row.id.uuidString)")

            Image(systemName: row.statusKind.symbol)
                .font(.caption)
                .foregroundStyle(row.statusKind == .conflict ? Color.orange : (row.statusKind == .ready ? Color.green : Color.secondary))
                .help(row.status)
                .accessibilityLabel(row.status)
        }
    }

    private func targetRowCard(for row: LibraryRow) -> some View {
        HStack(spacing: 8) {
            if let proposedName = row.proposedName {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.right.circle.fill")
                            .foregroundStyle(.tint)
                            .font(.caption)
                        Text(proposedName)
                            .font(.system(.body, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(proposedName.utf8.elementsEqual(row.currentName.utf8) ? Color.secondary : Color.primary)
                            .help(proposedName)
                            .accessibilityIdentifier("bridgeProposal-\(row.id.uuidString)")
                    }

                    HStack(spacing: 4) {
                        if row.isMusic {
                            if !row.track.isEmpty {
                                Text("#\(row.track)")
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(Color.purple.opacity(0.15), in: RoundedRectangle(cornerRadius: 3))
                                    .foregroundStyle(Color.purple)
                            }
                            if !row.artist.isEmpty {
                                Text(row.artist)
                                    .font(.system(size: 9, weight: .medium))
                                    .lineLimit(1)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 3))
                                    .foregroundStyle(.secondary)
                            }
                        } else {
                            if let season = row.season {
                                Text(season > 999 ? "Season \(season)" : String(format: "S%02d", season))
                                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 3))
                                    .foregroundStyle(Color.accentColor)
                            }
                            if !row.edition.isEmpty {
                                Text(row.edition)
                                    .font(.system(size: 9, weight: .medium))
                                    .lineLimit(1)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 3))
                                    .foregroundStyle(Color.orange)
                            }
                        }
                    }
                }
            } else {
                Text("No Proposal")
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .accessibilityIdentifier("bridgeProposal-\(row.id.uuidString)")
            }
            Spacer(minLength: 0)

            Button("Edit…") {
                guard let current = selectForEditing(row) else { return }
                editingRow = current
            }
            .font(.caption2)
            .buttonStyle(.plain)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .adaptiveGlass(in: Capsule(), interactive: true)
            .disabled(!model.canStartWorkspaceAction || row.statusKind == .skipped)
            .help("Edit Metadata…")
            .accessibilityLabel("Edit Metadata…")
            .accessibilityValue(row.currentName)
            .accessibilityIdentifier("editRow-\(row.id.uuidString)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            row.proposedName != nil ? Color.accentColor.opacity(0.06) : Color.secondary.opacity(0.03),
            in: RoundedRectangle(cornerRadius: 8)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            model.selection = [row.id]
        }
    }

    private func selectForEditing(_ row: LibraryRow) -> LibraryRow? {
        guard model.canStartWorkspaceAction, let current = model.editingRow(for: row.id),
              current.snapshot == row.snapshot, current.metadata == row.metadata else { return nil }
        model.selection = [current.id]
        return current
    }
}

/// Navigation changes the workspace selection. Source and proposal always travel together.
@MainActor
private struct BridgeNavigation: View {
    let model: LibraryModel
    let proxy: ScrollViewProxy
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let rows = model.visibleRows
        let selectedID = model.selection.count == 1 ? model.selection.first : nil
        let index = selectedID.flatMap { id in rows.firstIndex { $0.id == id } }
        let previous = index.map { $0 - 1 } ?? (rows.count - 1)
        let next = index.map { $0 + 1 } ?? 0
        HStack(spacing: 8) {
            Label("Current Name", systemImage: "folder")
                .font(.headline)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

            AdaptiveGlassContainer(spacing: 6) {
                HStack(spacing: 6) {
                    Button { select(previous) } label: {
                        Image(systemName: "chevron.up")
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .adaptiveGlass(in: Circle(), interactive: true)
                    .disabled(!rows.indices.contains(previous))
                    .help("Select the previous visible file")
                    .accessibilityLabel("Select the previous visible file")
                    .accessibilityIdentifier("bridgePreviousFile")

                    if rows.isEmpty {
                        Text("No Files in This View")
                    } else if let index {
                        Text("File \(index + 1) of \(rows.count)")
                            .monospacedDigit()
                    } else {
                        Text("Select a File")
                    }

                    Button { select(next) } label: {
                        Image(systemName: "chevron.down")
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .adaptiveGlass(in: Circle(), interactive: true)
                    .disabled(!rows.indices.contains(next))
                    .help("Select the next visible file")
                    .accessibilityLabel("Select the next visible file")
                    .accessibilityIdentifier("bridgeNextFile")
                }
                .font(.caption.bold())
                .disabled(!model.canStartWorkspaceAction)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .adaptiveGlass(in: Capsule())
            }
            .fixedSize()

            Label("New Name", systemImage: "arrow.right.circle")
                .font(.headline)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(.bar)
    }

    private func select(_ index: Int) {
        guard model.canStartWorkspaceAction, model.visibleRows.indices.contains(index) else { return }
        let id = model.visibleRows[index].id
        model.selection = [id]
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
            proxy.scrollTo(id, anchor: .center)
        }
    }
}
