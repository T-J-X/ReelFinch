import SwiftUI

@MainActor
struct DestinationSheet: View {
    @Bindable var model: DestinationModel
    let library: LibraryModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Rename Destination").font(.title2.bold())
                Text("Choose where renamed media belongs on the same local APFS volume. Your reviewed companions move with their video.")
                    .foregroundStyle(.secondary)
                Text("Saving a destination does not move files or create folders. Review Changes shows exact paths and any folders to create before you apply the plan.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 10)
            Divider()
            Form {
                Section("Destination Folder") {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(model.grantedFolderName ?? String(localized: "Choose a folder"))
                                .font(.headline)
                            if let path = model.folderURL?.path {
                                Text(path).font(.caption).foregroundStyle(.secondary)
                                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer()
                        Button("Choose…", action: library.chooseDestinationFolder)
                            .disabled(model.isLoading || library.isBusy)
                            .fixedSize()
                            .help("Choose a destination root or an exact nested folder. Only that folder and its immediate subfolders are checked here.")
                            .accessibilityLabel("Choose Destination Folder")
                            .accessibilityIdentifier("destinationChooseFolder")
                    }
                    if model.isLoading { ProgressView("Checking existing folders…") }
                }
                if model.inventory != nil {
                    Section("Routing") {
                        Picker("Destination Layout", selection: $model.mode) {
                            ForEach(DestinationRoutingMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                                    .disabled(mode == .organizedLibrary && !model.supportsOrganization)
                            }
                        }
                        .accessibilityIdentifier("destinationLayout")
                        .help("Choose direct placement into existing folders, or review missing descendants with a Plex or Jellyfin naming profile.")
                        Text(model.mode.description)
                            .font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if !model.supportsOrganization {
                            Text("Choose Plex or Jellyfin in the workspace naming profile to organize library folders. Custom templates can use a Plex or Jellyfin base.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if model.mode == .organizedLibrary {
                            Text(model.organizationDescription).font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    if model.mode != .selectedFolder {
                        Section("Existing Folder Browser") {
                            DestinationFolderBrowser(model: model)
                        }
                        Section("Current Routes") {
                            ForEach(model.requiredKinds) { kind in
                                DestinationRouteSummary(kind: kind,
                                    choice: model.selectedFolderChoice(for: kind),
                                    automaticLabel: model.mode == .organizedLibrary ? model.automaticFolderLabel(for: kind) : nil,
                                    hint: model.selectionHint(for: kind),
                                    isOutsideSearch: model.selectedFolderIsOutsideSearch(for: kind))
                            }
                        }
                    }
                    Section {
                        Text("ReelFinch recognizes existing Movies/Films, TV/Series/TV Shows and Music folders. Ambiguous matches need your selection.")
                        Text("Organize Library Folders proposes movie, series/season or artist/album folders from confirmed metadata. Review includes every new folder before anything is created. Music tags stay unchanged.")
                    }
                    .font(.caption).foregroundStyle(.secondary)
                    Section {
                        DestinationConflictGuidance()
                    }
                }
            }
            .formStyle(.grouped)
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                if let message = model.errorMessage ?? model.inventory?.applyEligibility {
                    Label(message, systemImage: "exclamationmark.circle")
                        .font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                    Text("Choose an eligible folder, or use Keep Current Folders to return to in-place naming. Review will check the source files again.")
                        .font(.caption).foregroundStyle(.secondary)
                } else if model.inventory != nil, !model.canConfirm, !model.isLoading {
                    Label("Choose a destination for each included media type above. If several folders match, select the intended folder.",
                          systemImage: "folder.badge.questionmark")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("destinationSelectionNeeded")
                }
                HStack {
                    Button("Cancel", role: .cancel) { library.dismissDestination(); dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button("Keep Current Folders") { library.useOriginalFolders(); dismiss() }
                        .disabled(library.isBusy)
                    Spacer()
                    Button("Use Destination") {
                        if let message = library.confirmDestination() { model.errorMessage = message }
                        else { dismiss() }
                    }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .disabled(!model.canConfirm || library.isBusy)
                    .help("Save the destination proposal. No file moves or folder creation occur until the separate review is applied.")
                    .accessibilityIdentifier("saveDestination")
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
        .frame(minWidth: 680, idealWidth: 760, maxWidth: 860, minHeight: 740, idealHeight: 800)
    }
}

@MainActor
private struct DestinationFolderBrowser: View {
    @Bindable var model: DestinationModel
    @State private var browsingKind: DestinationMediaKind
    @FocusState private var focusedControl: FocusedControl?

    private enum FocusedControl: Hashable { case search, folders }

    init(model: DestinationModel) {
        self.model = model
        _browsingKind = State(initialValue: model.requiredKinds.first ?? .movies)
    }

    private var folderSelection: Binding<String?> {
        Binding {
            let selected = model[folderFor: browsingKind]
            return selected.isEmpty && model.mode != .organizedLibrary ? nil : selected
        } set: { selected in
            // A native list can report nil when its rows change. Filtering never clears a route.
            guard let selected, selected != model[folderFor: browsingKind] else { return }
            model[folderFor: browsingKind] = selected
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Configure Route For", selection: $browsingKind) {
                ForEach(model.requiredKinds) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .accessibilityIdentifier("destinationRouteKind")
            .help("Select the media type whose destination you want to change. The other routes keep their choices.")

            HStack(spacing: 8) {
                Button {
                    focusedControl = .search
                } label: {
                    Label("Find Destination Folder", systemImage: "magnifyingglass")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.plain)
                .keyboardShortcut("f", modifiers: .command)
                .help("Find a checked destination folder (⌘F).")
                TextField("Search folder names or paths", text: $model.folderSearchText)
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedControl, equals: .search)
                    .onSubmit { focusedControl = .folders }
                    .accessibilityLabel("Search Existing Destination Folders")
                    .accessibilityIdentifier("destinationFolderSearch")
                    .help("Filters checked folder paths. Searching keeps every current route choice.")
                Button {
                    model.folderSearchText = ""
                    focusedControl = .search
                } label: {
                    Label("Clear Folder Search", systemImage: "xmark.circle.fill")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.plain)
                .disabled(model.folderSearchText.isEmpty)
                .help("Show all checked folders without changing any route.")
            }

            List(selection: folderSelection) {
                if model.mode == .organizedLibrary {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(model.automaticFolderLabel(for: browsingKind), systemImage: "folder.badge.gearshape")
                        Text("Let the reviewed metadata determine the compatible layout. Ambiguous category matches still need your choice.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .tag("")
                }
                if model.selectedFolderIsOutsideSearch(for: browsingKind),
                   let selected = model.selectedFolderChoice(for: browsingKind) {
                    Section("Current Choice Outside Search") {
                        DestinationFolderRow(choice: selected).tag(selected.id)
                    }
                }
                Section {
                    ForEach(model.visibleFolderChoices) { choice in
                        DestinationFolderRow(choice: choice).tag(choice.id)
                    }
                    if model.visibleFolderChoices.isEmpty {
                        Text("No checked folders match this search. Clear the search to see them all; your current choices are kept.")
                            .font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } header: {
                    if model.hasFolderSearch { Text("Matching Existing Folders") }
                    else { Text("Existing Folders") }
                }
            }
            .listStyle(.inset)
            .frame(height: 240)
            .focused($focusedControl, equals: .folders)
            .accessibilityLabel("Existing folders for \(String(localized: browsingKind.title))")
            .accessibilityIdentifier("destinationFolderList")
            .help("Choose a folder for the selected media type. Use the arrow keys while the list has focus.")

            Text("\(model.visibleFolderChoices.count) of \(model.folderChoices.count) checked folders")
                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            Text("Only the granted folder and its checked immediate subfolders are listed. To use a deeper existing folder, select it with Choose… above.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct DestinationFolderRow: View {
    let choice: DestinationFolderChoice

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: choice.isGrantedFolder ? "folder.fill" : "folder")
                .foregroundStyle(.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(choice.name).font(.callout.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                Text(choice.context).font(.caption).foregroundStyle(.secondary)
                Text(choice.fullPath).font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(choice.name), \(String(localized: choice.context))")
        .accessibilityValue(choice.fullPath)
        .help(choice.fullPath)
    }
}

private struct DestinationRouteSummary: View {
    let kind: DestinationMediaKind
    let choice: DestinationFolderChoice?
    let automaticLabel: LocalizedStringResource?
    let hint: LocalizedStringResource
    let isOutsideSearch: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(kind.title).font(.headline)
            if let choice {
                Text(choice.name).font(.callout.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                Text(choice.context).font(.caption).foregroundStyle(.secondary)
                Text(choice.fullPath)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Selected destination for \(String(localized: kind.title))")
                    .accessibilityValue(choice.fullPath)
                if isOutsideSearch {
                    Label("Outside the current search · choice kept", systemImage: "checkmark.circle")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else if let automaticLabel {
                Text(automaticLabel).font(.callout)
            } else {
                Text("Choose an existing folder in the browser above.").font(.callout)
            }
            Text(hint).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct DestinationConflictGuidance: View {
    var body: some View {
        DisclosureGroup("If a Destination Is Blocked") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Several category folders match: choose the intended Movies, TV or Music folder in Routing.")
                Text("An existing title, year, season or catalog ID disagrees: choose the matching library folder, or return to the workspace and review the metadata. ReelFinch stays within the folder you granted.")
                Text("Metadata is missing: confirm the movie or series title and year, or the music album artist and album, before proposing library folders.")
                Text("The volume is unsupported: choose a writable local APFS destination on the same volume as the source. Network shares and cross-volume moves are unavailable.")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}
