import AppKit
import SwiftUI

@MainActor
struct ReelFinchMenuBarView: View {
    let model: LibraryModel
    let canBatchEdit: Bool
    let batchEdit: @MainActor () -> Void
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Text("ReelFinch")
            .font(.headline)
        if model.isBusy {
            Text(model.statusMessage)
            Button(cancelTitle, action: model.cancelWork)
                .accessibilityIdentifier("menuBarCancelWork")
        } else if model.folderURL != nil {
            Text("\(model.includedCount) files included")
        } else {
            Text("Add movies, TV episodes, or music to start.")
        }
        Divider()
        Button("Show Workspace", systemImage: "macwindow", action: showWorkspace)
            .accessibilityIdentifier("menuBarShowWorkspace")
        Button("Load Folder…", systemImage: "folder.badge.plus", action: chooseFolder)
            .disabled(!model.canStartWorkspaceAction)
        Button("Load Files…", systemImage: "doc.badge.plus", action: chooseFiles)
            .disabled(!model.canStartWorkspaceAction)
        Divider()
        Button("Preview Names…", systemImage: "eye", action: previewNames)
            .disabled(!model.canPreviewNames)
        Button("Batch Edit Metadata…", systemImage: "square.and.pencil", action: editMetadata)
            .disabled(!canBatchEdit)
            .help(model.batchEditGuidance ?? "Edit shared metadata without changing individual episode, track, or part numbers")
        Button("Choose Destination…", systemImage: "folder", action: chooseDestination)
            .disabled(!model.canChooseDestination)
        Button("Search Catalogs", systemImage: "magnifyingglass", action: searchCatalogs)
            .disabled(!model.canMatch)
            .help(model.catalogSearchGuidance)
        Button("Review Changes…", systemImage: "rectangle.split.2x1", action: reviewChanges)
            .disabled(!model.canPreview)
        Divider()
        Button("Settings…", systemImage: "gearshape", action: showSettings)
        Button("Quit ReelFinch") { NSApp.terminate(nil) }
    }

    private var cancelTitle: LocalizedStringKey {
        model.isApplying ? "Stop After Current Group" : "Cancel Current Operation"
    }

    private func showWorkspace() {
        openWindow(id: "workspace")
        NSApp.activate()
    }

    private func chooseFolder() {
        showWorkspace()
        model.chooseFolder()
    }

    private func chooseFiles() {
        showWorkspace()
        model.chooseFiles()
    }

    private func previewNames() {
        showWorkspace()
        model.prepareNamePreview()
    }

    private func editMetadata() {
        showWorkspace()
        batchEdit()
    }

    private func chooseDestination() {
        showWorkspace()
        model.prepareDestination()
    }

    private func searchCatalogs() {
        showWorkspace()
        model.matchSelection()
    }

    private func reviewChanges() {
        showWorkspace()
        model.preparePreview()
    }

    private func showSettings() {
        openSettings()
        NSApp.activate()
    }
}
