import SwiftUI

struct FilenameChangeView: View {
    let currentName: String
    let proposedName: String?
    var unavailableReason: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            FilenameDetail(label: "Current name", name: currentName)
            Image(systemName: "arrow.down")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            FilenameDetail(label: "New name", name: proposedName ?? unavailableReason ?? "Choose a match or enter metadata to create a proposal.")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct FilenameDetail: View {
    let label: LocalizedStringKey
    let name: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(name)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

struct WorkspaceEmptyView: View {
    let hasFolder: Bool
    let chooseFolder: () -> Void
    let chooseFiles: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(hasFolder ? "No supported media files found" : "Add Movies, TV & Music", systemImage: hasFolder ? "doc.on.doc" : "square.and.arrow.down")
        } description: {
            VStack(spacing: 10) {
                Text(hasFolder ? "Choose another folder, or turn on Include Subfolders and rescan to find media inside existing series and album folders." : "Choose files, choose a folder, or drop them here. Files must share a parent folder; a folder can contain movies, series, and albums.")
                Text("Confirm metadata online or manually, choose a filename style, then compare every change before renaming.")
                    .font(.callout)
            }
            .frame(maxWidth: 390)
        } actions: {
            HStack(spacing: 12) {
                Button(hasFolder ? "Choose Another Folder…" : "Choose Folder…", action: chooseFolder)
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("emptyChooseFolder")
                Button("Choose Files…", action: chooseFiles)
                    .accessibilityIdentifier("emptyChooseFiles")
            }
        }
    }
}

struct MediaDropTargetView: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16)
                .fill(.ultraThinMaterial)
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Color.accentColor.opacity(0.6), style: StrokeStyle(lineWidth: 2.5, dash: [8, 5]))
            VStack(spacing: 12) {
                Image(systemName: "square.and.arrow.down")
                    .font(.system(size: 40))
                    .foregroundStyle(.tint)
                Text("Drop to Import")
                    .font(.title2.bold())
                Text("One folder, or media files from the same folder")
                    .foregroundStyle(.secondary)
                Text("Folder access is checked, and no files change until you review and rename.")
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 410)
            }
            .padding(30)
        }
        .padding(12)
        .adaptiveGlass(in: RoundedRectangle(cornerRadius: 16), tint: Color.accentColor.opacity(0.08))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("mediaDropTarget")
    }
}

struct FilenameComparisonPanel: View {
    let currentName: String?
    let newName: String?
    let relativeFolder: String
    var isSidecar = false
    var unavailableReason: String? = nil

    var body: some View {
        GeometryReader { geometry in
            let paneWidth = max(0, (geometry.size.width - 76) / 2)
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label(isSidecar ? "Subtitle Comparison" : "Filename Comparison", systemImage: isSidecar ? "captions.bubble" : "rectangle.split.2x1")
                            .font(.headline)
                        Spacer()
                        ChangeIndicator(currentName: currentName ?? "", newName: newName)
                            .opacity(currentName == nil ? 0 : 1)
                            .accessibilityHidden(currentName == nil)
                    }
                    HStack(alignment: .top, spacing: 12) {
                        ComparisonNamePane(label: "Current Name", name: currentName ?? "Select one file to compare its name", emphasized: false, identifier: "currentComparisonName")
                            .frame(width: paneWidth, alignment: .topLeading)
                        Image(systemName: "arrow.right")
                            .foregroundStyle(.secondary)
                            .frame(width: 20)
                            .padding(.top, 28)
                            .accessibilityHidden(true)
                        ComparisonNamePane(label: "New Name", name: newName ?? (currentName == nil ? "The new filename appears here" : (unavailableReason ?? "Choose a match or enter metadata")), emphasized: newName != nil && newName != currentName, identifier: "newComparisonName")
                            .frame(width: paneWidth, alignment: .topLeading)
                    }
                    if currentName != nil {
                        Label(relativeFolder.isEmpty ? "Selected Folder" : relativeFolder, systemImage: "folder")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
                .padding(16)
                .frame(width: geometry.size.width, alignment: .leading)
            }
        }
        // Keep the split-view minimum stable as selection and wrapped text change.
        .frame(height: 190)
        .background(.bar)
        .accessibilityElement(children: .contain)
    }
}

private struct ComparisonNamePane: View {
    let label: LocalizedStringKey
    let name: String
    let emphasized: Bool
    let identifier: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(name)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(name)
                .accessibilityIdentifier(identifier)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(10)
        .background(emphasized ? Color.accentColor.opacity(0.09) : Color.secondary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
    }
}

struct ChangeIndicator: View {
    let currentName: String
    let newName: String?

    var body: some View {
        Label(newName == nil ? "No Proposal" : (newName == currentName ? "Unchanged" : "Will Change"), systemImage: newName == nil ? "questionmark.circle" : (newName == currentName ? "equal.circle" : "arrow.right.circle"))
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}
