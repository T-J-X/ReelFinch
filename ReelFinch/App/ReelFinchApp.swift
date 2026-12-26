import AppKit
import Observation
import SwiftUI

@main
@MainActor
struct ReelFinchApp: App {
    @NSApplicationDelegateAdaptor(ReelFinchAppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow
    @State private var model = LibraryModel()
    @State private var icons = makeIconPreferences()
    @State private var requestedInitialWorkspace = false

    private static func makeIconPreferences() -> AppIconPreferences {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--ui-testing") {
            let index = arguments.firstIndex(of: "--ui-test-session")
            let session = index.flatMap { arguments.indices.contains($0 + 1) ? UUID(uuidString: arguments[$0 + 1]) : nil } ?? UUID()
            guard let preferences = UserDefaults(suiteName: "app.reelfinch.UITests.\(session.uuidString)") else {
                preconditionFailure("Unable to isolate UI-test icon preferences")
            }
            return AppIconPreferences(preferences: preferences)
        }
        return AppIconPreferences()
    }

    var body: some Scene {
        Window("ReelFinch", id: "workspace") {
            LibraryView(model: model)
                .task {
                    appDelegate.model = model
                    await model.start()
                }
        }
        .defaultSize(width: 1180, height: 760)
        .windowToolbarStyle(.unified)
        .defaultLaunchBehavior(.presented)
        .restorationBehavior(.disabled)
        .onChange(of: appDelegate.hasLaunched, initial: true) { _, hasLaunched in
            if hasLaunched, !requestedInitialWorkspace {
                requestedInitialWorkspace = true
                icons.apply(to: NSApp)
                openWindow(id: "workspace")
            }
        }
        .onChange(of: icons.style) { _, _ in
            if appDelegate.hasLaunched { icons.apply(to: NSApp) }
        }
        .onChange(of: appDelegate.appearanceRevision) { _, _ in
            if appDelegate.hasLaunched { icons.apply(to: NSApp) }
        }
        .commands {
            WorkspaceWindowCommands()
            WorkspaceImportCommands(model: model)
            ReelFinchLibraryCommands(model: model, canBatchEdit: model.canBatchEdit, batchEdit: model.prepareBatchMetadata)
            SidebarCommands()
        }
        Settings {
            SettingsView(model: model.settings, icons: icons)
        }
        MenuBarExtra(isInserted: $icons.showMenuBarIcon) {
            ReelFinchMenuBarView(model: model, canBatchEdit: model.canBatchEdit, batchEdit: model.prepareBatchMetadata)
        } label: {
            Image("ReelFinchMenuBarMark")
                .renderingMode(.template)
                .accessibilityLabel("ReelFinch")
        }
        .menuBarExtraStyle(.menu)
    }
}

@MainActor
private struct WorkspaceImportCommands: Commands {
    let model: LibraryModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Load Folder…", action: chooseFolder)
                .keyboardShortcut("o")
                .disabled(!model.canStartWorkspaceAction)
            Button("Load Files…", action: chooseFiles)
                .keyboardShortcut("o", modifiers: [.command, .shift])
                .disabled(!model.canStartWorkspaceAction)
        }
    }

    private func chooseFolder() {
        openWindow(id: "workspace")
        NSApp.activate()
        model.chooseFolder()
    }

    private func chooseFiles() {
        openWindow(id: "workspace")
        NSApp.activate()
        model.chooseFiles()
    }
}

@MainActor
private struct WorkspaceWindowCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(before: .windowArrangement) {
            Button("Show Workspace") { openWindow(id: "workspace") }
                .keyboardShortcut("0", modifiers: .command)
        }
    }
}

@MainActor @Observable
final class ReelFinchAppDelegate: NSObject, NSApplicationDelegate {
    weak var model: LibraryModel?
    var hasLaunched = false
    var appearanceRevision = 0
    @ObservationIgnored private var appearanceObservation: NSKeyValueObservation?

    func applicationDidFinishLaunching(_ notification: Notification) {
        hasLaunched = true
        appearanceObservation = NSApp.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.appearanceRevision &+= 1
            }
        }
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--ui-testing"),
           let index = arguments.firstIndex(of: "-AppleInterfaceStyle"),
           arguments.indices.contains(index + 1) {
            NSApp.appearance = NSAppearance(named: arguments[index + 1] == "Dark" ? .darkAqua : .aqua)
        }
        #endif
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model, model.isApplying else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "A rename is in progress"
        alert.informativeText = "ReelFinch can stop after the current group finishes. Completed changes will remain in History."
        alert.addButton(withTitle: "Keep Working")
        alert.addButton(withTitle: "Stop After Current Group")
        if alert.runModal() == .alertSecondButtonReturn { model.cancelWork() }
        return .terminateCancel
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
