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
    @Bindable var model: LibraryModel
    @Binding var editingRow: LibraryRow?
    @Binding var candidateRow: LibraryRow?
    
    @State private var pinnedRowIDs: Set<UUID> = []
    @State private var manualProposalOffsets: [UUID: String] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: LibraryModel, editingRow: Binding<LibraryRow?>, candidateRow: Binding<LibraryRow?>) {
        self.model = model
        self._editingRow = editingRow
        self._candidateRow = candidateRow
    }

    public var body: some View {
        VStack(spacing: 0) {
            bridgeHeader
            Divider()
            bridgeList
        }
        .accessibilityIdentifier("magneticMatchBridge")
    }

    // MARK: - Header Controls

    private var bridgeHeader: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "folder")
                    .foregroundStyle(.secondary)
                Text("Source Media Files")
                    .font(.headline)
                Text("(\(model.visibleRows.count))")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Central Tactile Alignment Stepper Pill
            AdaptiveGlassContainer(spacing: 6) {
                HStack(spacing: 6) {
                    Button(action: { shiftUnpinnedProposals(offset: -1) }) {
                        Image(systemName: "chevron.up")
                            .font(.caption.bold())
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .adaptiveGlass(in: Circle(), interactive: true)
                    .help("Shift unpinned proposals up (Offset -1)")
                    .accessibilityLabel("Shift proposals up")
                    .accessibilityIdentifier("shiftProposalsUp")

                    Text("Align")
                        .font(.caption.bold())
                        .padding(.horizontal, 4)

                    Button(action: { shiftUnpinnedProposals(offset: 1) }) {
                        Image(systemName: "chevron.down")
                            .font(.caption.bold())
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .adaptiveGlass(in: Circle(), interactive: true)
                    .help("Shift unpinned proposals down (Offset +1)")
                    .accessibilityLabel("Shift proposals down")
                    .accessibilityIdentifier("shiftProposalsDown")

                    if !pinnedRowIDs.isEmpty {
                        Divider()
                            .frame(height: 14)
                        Button("Unpin All") {
                            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .snappy(duration: 0.25)) {
                                pinnedRowIDs.removeAll()
                            }
                        }
                        .font(.caption2)
                        .buttonStyle(.plain)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .adaptiveGlass(in: Capsule(), tint: .orange.opacity(0.15), interactive: true)
                        .help("Clear all pinned row anchors")
                        .accessibilityIdentifier("unpinAllRows")
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .adaptiveGlass(in: Capsule())
            }

            HStack(spacing: 6) {
                Text("Proposed Target Names")
                    .font(.headline)
                Image(systemName: "arrow.right.circle")
                    .foregroundStyle(.tint)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }

    // MARK: - Paired Dual Rail List

    private var bridgeList: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 4) {
                ForEach(model.visibleRows) { row in
                    HStack(spacing: 8) {
                        // Left Column: Source Media File
                        sourceRowCard(for: row)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        // Center Rail: Pin Toggle & Status Indicator
                        centerRailControls(for: row)
                            .frame(width: 60)

                        // Right Column: Target Proposal
                        targetRowCard(for: row)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 2)
                }
            }
            .padding(.vertical, 6)
        }
    }

    // MARK: - Row Cards

    private func sourceRowCard(for row: LibraryRow) -> some View {
        HStack(spacing: 8) {
            Toggle(isOn: Binding(
                get: { row.included },
                set: { model.setIncluded(row.id, $0) }
            )) {
                EmptyView()
            }
            .labelsHidden()
            .controlSize(.small)
            .disabled(model.isBusy || row.statusKind == .skipped)
            .accessibilityIdentifier("bridgeInclude-\(row.id.uuidString)")

            Image(systemName: row.mediaSymbol)
                .foregroundStyle(row.isMusic ? Color.purple : Color.accentColor)
                .font(.body)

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
                    if let ext = row.currentName.split(separator: ".").last {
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
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            Color.secondary.opacity(model.selection.contains(row.id) ? 0.08 : 0.03),
            in: RoundedRectangle(cornerRadius: 8)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            model.selection = [row.id]
        }
    }

    private func centerRailControls(for row: LibraryRow) -> some View {
        let isPinned = pinnedRowIDs.contains(row.id)
        return HStack(spacing: 6) {
            Button(action: { togglePin(for: row.id) }) {
                Image(systemName: isPinned ? "pin.fill" : "pin")
                    .font(.caption2)
                    .foregroundStyle(isPinned ? Color.orange : Color.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .adaptiveGlass(in: Circle(), tint: isPinned ? .orange.opacity(0.2) : nil, interactive: true)
            .help(isPinned ? "Pinned: Proposal alignment is locked" : "Click to pin alignment anchor")
            .accessibilityIdentifier("pinRow-\(row.id.uuidString)")

            Image(systemName: row.statusKind.symbol)
                .font(.caption)
                .foregroundStyle(row.statusKind == .conflict ? Color.orange : (row.statusKind == .ready ? Color.green : Color.secondary))
                .help(row.status)
        }
    }

    private func targetRowCard(for row: LibraryRow) -> some View {
        let proposed = manualProposalOffsets[row.id] ?? row.proposedName
        let isChanged = proposed != nil && proposed != row.currentName
        return HStack(spacing: 8) {
            if let proposedName = proposed {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.right.circle.fill")
                            .foregroundStyle(.tint)
                            .font(.caption)
                        Text(proposedName)
                            .font(.system(.body, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(isChanged ? Color.primary : Color.secondary)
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
                            if let season = row.metadata?.season ?? row.parsed.season {
                                Text(season > 999 ? "Season \(season)" : String(format: "S%02d", season))
                                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 3))
                                    .foregroundStyle(Color.accentColor)
                            }
                            if let edition = row.metadata?.edition ?? row.parsed.edition, !edition.isEmpty {
                                Text(edition)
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
                Text("— No Target Matched —")
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)

            Button("Edit…") {
                editingRow = row
            }
            .font(.caption2)
            .buttonStyle(.plain)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .adaptiveGlass(in: Capsule(), interactive: true)
            .disabled(model.isBusy || row.statusKind == .skipped)
            .help("Edit metadata for \(row.currentName)")
            .accessibilityIdentifier("editRow-\(row.id.uuidString)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            (proposed != nil) ? Color.accentColor.opacity(0.06) : Color.secondary.opacity(0.03),
            in: RoundedRectangle(cornerRadius: 8)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            model.selection = [row.id]
        }
    }

    // MARK: - Actions

    private func togglePin(for id: UUID) {
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .snappy(duration: 0.25, extraBounce: 0.05)) {
            if pinnedRowIDs.contains(id) {
                pinnedRowIDs.remove(id)
            } else {
                pinnedRowIDs.insert(id)
            }
        }
    }

    private func shiftUnpinnedProposals(offset: Int) {
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .smooth(duration: 0.35)) {
            let unpinnedRows = model.visibleRows.filter { !pinnedRowIDs.contains($0.id) }
            guard !unpinnedRows.isEmpty else { return }

            var unpinnedNames = unpinnedRows.map { manualProposalOffsets[$0.id] ?? $0.proposedName }
            if offset > 0 {
                let last = unpinnedNames.removeLast()
                unpinnedNames.insert(last, at: 0)
            } else if offset < 0 {
                let first = unpinnedNames.removeFirst()
                unpinnedNames.append(first)
            }

            for (index, row) in unpinnedRows.enumerated() {
                if let newProposal = unpinnedNames[index] {
                    manualProposalOffsets[row.id] = newProposal
                } else {
                    manualProposalOffsets.removeValue(forKey: row.id)
                }
            }
        }
    }
}
