import AppKit
import SwiftUI

@MainActor
final class LibraryMetadataEditCommandTarget {
    private let model: LibraryModel
    private let editingRow: Binding<LibraryRow?>
    private let canPresentEditor: Binding<Bool>

    init(model: LibraryModel, editingRow: Binding<LibraryRow?>, canPresentEditor: Binding<Bool>) {
        self.model = model
        self.editingRow = editingRow
        self.canPresentEditor = canPresentEditor
    }

    var canPerform: Bool {
        canPresentEditor.wrappedValue && model.canEditSelectedMetadata
    }

    func perform() {
        guard canPerform, let row = model.selectedRow else { return }
        editingRow.wrappedValue = row
    }
}

extension FocusedValues {
    @Entry var libraryMetadataEditor: LibraryMetadataEditCommandTarget?
}

@MainActor
struct ReelFinchLibraryCommands: Commands {
    let model: LibraryModel
    let canBatchEdit: Bool
    let batchEdit: @MainActor () -> Void
    @Environment(\.openWindow) private var openWindow
    @FocusedValue(\.libraryMetadataEditor) private var metadataEditor

    private var canEditMetadata: Bool {
        if let metadataEditor {
            return metadataEditor.canPerform
        }
        return model.canEditSelectedMetadata
    }

    var body: some Commands {
        CommandMenu("Library") {
            Button("Preview Names…", action: previewNames)
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .disabled(!model.canPreviewNames)
            Button("Edit Metadata…", action: editMetadata)
                .keyboardShortcut("e", modifiers: [.command, .option])
                .disabled(!canEditMetadata)
                .help("Select one file to enter or correct metadata manually, including offline")
            Button("Batch Edit Metadata…", action: editBatchMetadata)
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(!canBatchEdit)
                .help(model.batchEditGuidance ?? "Edit shared metadata without changing individual episode, track, or part numbers")
            Button("Choose Destination…", action: chooseDestination)
                .disabled(!model.canChooseDestination)
            Button("Search Catalogs", action: searchCatalogs)
                .keyboardShortcut("m", modifiers: [.command, .shift])
                .disabled(!model.canMatch)
                .help(model.catalogSearchGuidance)
            Button("Review Changes…", action: reviewChanges)
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(!model.canPreview)
            Divider()
            Button("Include Selected Files") { model.includeSelection(true) }
                .disabled(model.selection.isEmpty || !model.canStartWorkspaceAction)
            Button("Exclude Selected Files") { model.includeSelection(false) }
                .disabled(model.selection.isEmpty || !model.canStartWorkspaceAction)
            Divider()
            Button("Rescan Folder", action: rescan)
                .disabled(model.folderURL == nil || !model.canStartWorkspaceAction)
            if model.isBusy {
                Divider()
                Button(cancelTitle, action: model.cancelWork)
            }
        }
    }

    private var cancelTitle: LocalizedStringKey {
        model.isApplying ? "Stop After Current Group" : "Cancel Current Operation"
    }

    private func showWorkspace() {
        openWindow(id: "workspace")
        NSApp.activate()
    }

    private func previewNames() {
        showWorkspace()
        model.prepareNamePreview()
    }

    private func editMetadata() {
        guard canEditMetadata else { return }
        showWorkspace()
        if let metadataEditor, metadataEditor.canPerform {
            metadataEditor.perform()
        } else if model.canEditSelectedMetadata {
            model.requestManualEdit()
        }
    }

    private func editBatchMetadata() {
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

    private func rescan() {
        showWorkspace()
        model.scan()
    }
}
