import Foundation
import Observation
import ReelFinchDomain
import ReelFinchFileSystem

enum DestinationMediaKind: String, CaseIterable, Identifiable, Sendable {
    case movies, television, music
    var id: String { rawValue }
    var title: LocalizedStringResource {
        switch self { case .movies: "Movies"; case .television: "TV Series & Episodes"; case .music: "Music" }
    }
    static func from(_ kind: MediaKind) -> Self? {
        switch kind { case .movie: .movies; case .series, .episode: .television; case .music: .music; default: nil }
    }
    var mediaKind: MediaKind {
        switch self { case .movies: .movie; case .television: .episode; case .music: .music }
    }
}

struct DestinationConfiguration: Sendable {
    let root: RenameRoot
    let folderURL: URL
    let routes: [DestinationMediaKind: RenameDestination]
    let mode: DestinationRoutingMode
    let directories: [DestinationDirectory]
    var summary: String { String(localized: "Move to \(folderURL.lastPathComponent)") }
}

enum DestinationRoutingMode: String, CaseIterable, Identifiable, Sendable {
    case selectedFolder, organizedLibrary, libraryFolders
    var id: String { rawValue }
    var title: LocalizedStringResource {
        switch self {
        case .libraryFolders: "Existing Category Folders"
        case .selectedFolder: "Selected Folder"
        case .organizedLibrary: "Organize Library Folders"
        }
    }

    var description: LocalizedStringResource {
        switch self {
        case .selectedFolder:
            "All included media goes directly into the granted folder. This layout does not propose subfolders."
        case .libraryFolders:
            "Choose an existing folder for each media type. Files go directly into those folders; this layout does not propose subfolders."
        case .organizedLibrary:
            "Reuse a compatible library layout and propose only missing descendants from confirmed metadata. Every proposed folder appears in Review Changes."
        }
    }
}

/// Display-only information from the checked inventory; it never determines a route's identity.
struct DestinationFolderChoice: Identifiable, Sendable {
    let id: String
    let name: String
    let relativePath: String
    let fullPath: String
    let isGrantedFolder: Bool
    let recognizedKind: DestinationMediaKind?

    var context: LocalizedStringResource {
        switch (isGrantedFolder, recognizedKind) {
        case (true, .movies): "Granted folder · recognized movie category name"
        case (true, .television): "Granted folder · recognized TV category name"
        case (true, .music): "Granted folder · recognized music category name"
        case (true, nil): "Granted destination folder"
        case (false, .movies): "Recognized movie category name"
        case (false, .television): "Recognized TV category name"
        case (false, .music): "Recognized music category name"
        case (false, nil): "Existing folder"
        }
    }
}

/// Destination preferences are proposals. Folder creation and moves need a separate frozen review.
@MainActor @Observable
final class DestinationModel {
    let requiredKinds: [DestinationMediaKind]
    let namingPreset: NamingPreset?
    var mode: DestinationRoutingMode = .libraryFolders
    private(set) var inventory: DestinationInventory?
    private(set) var folderURL: URL?
    private(set) var isLoading = false
    var errorMessage: String?
    var folderSearchText = "" {
        didSet { updateVisibleFolderChoices() }
    }
    private(set) var folderChoices: [DestinationFolderChoice] = []
    private(set) var visibleFolderChoices: [DestinationFolderChoice] = []
    private var choicesByID: [String: DestinationFolderChoice] = [:]
    private var visibleFolderIDs: Set<String> = []
    private var selections: [DestinationMediaKind: String] = [:]
    private var requestID = UUID()
    private(set) var isClosed = false

    init(requiredKinds: [DestinationMediaKind], namingPreset: NamingPreset? = nil) {
        self.requiredKinds = requiredKinds
        self.namingPreset = namingPreset
        if let namingPreset { mode = namingPreset == .plex || namingPreset == .jellyfin ? .organizedLibrary : .selectedFolder }
    }

    var folders: [DestinationDirectory] { inventory?.directories ?? [] }
    var canConfirm: Bool {
        guard !isClosed, !isLoading, errorMessage == nil, inventory?.applyEligibility == nil,
              let inventory, !requiredKinds.isEmpty else { return false }
        if mode == .selectedFolder { return inventory.directories.contains { $0.destination.parentComponents.isEmpty } }
        if mode == .organizedLibrary {
            guard supportsOrganization else { return false }
            return requiredKinds.allSatisfy { kind in
                if let chosen = selections[kind] { return inventory.directories.contains { $0.id == chosen } }
                return matchingDirectories(for: kind).count <= 1
            }
        }
        return requiredKinds.allSatisfy { kind in
            inventory.directories.contains { $0.id == selections[kind] }
        }
    }

    var supportsOrganization: Bool { namingPreset == .plex || namingPreset == .jellyfin }
    var hasFolderSearch: Bool { !folderSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var grantedFolderName: String? {
        guard let folderURL else { return nil }
        return folderURL.lastPathComponent.isEmpty ? folderURL.path : folderURL.lastPathComponent
    }
    var organizationDescription: String {
        String(localized: "Uses the current \(namingPreset?.displayName ?? "Standard") naming profile. Missing library folders are proposed from confirmed metadata and listed in Review Changes.")
    }

    func automaticFolderLabel(for kind: DestinationMediaKind) -> LocalizedStringResource {
        matchingDirectories(for: kind).count > 1 ? "Choose a matching category folder…" : "Detect layout or propose missing folders"
    }

    private func matchingDirectories(for kind: DestinationMediaKind) -> [DestinationDirectory] {
        folders.filter { directory in
            guard directory.destination.parentComponents.count == 1,
                  let leaf = directory.destination.parentComponents.last else { return false }
            return Self.recognizedKind(leaf) == kind
        }
    }

    subscript(folderFor kind: DestinationMediaKind) -> String {
        get { selections[kind] ?? "" }
        set { selections[kind] = newValue.isEmpty ? nil : newValue; errorMessage = nil }
    }

    func selectedFolderChoice(for kind: DestinationMediaKind) -> DestinationFolderChoice? {
        selections[kind].flatMap { choicesByID[$0] }
    }

    func selectedFolderIsOutsideSearch(for kind: DestinationMediaKind) -> Bool {
        guard let selected = selections[kind] else { return false }
        return choicesByID[selected] != nil && !visibleFolderIDs.contains(selected)
    }

    func beginLoading() -> UUID {
        requestID = UUID()
        inventory = nil
        folderURL = nil
        selections = [:]
        folderChoices = []
        choicesByID = [:]
        folderSearchText = ""
        errorMessage = nil
        isLoading = true
        return requestID
    }

    func install(_ inventory: DestinationInventory, folderURL: URL, request: UUID) {
        guard !isClosed, requestID == request else { return }
        self.inventory = inventory
        self.folderURL = folderURL
        folderChoices = inventory.directories.map { directory in
            let components = directory.destination.parentComponents
            let isGrantedFolder = components.isEmpty
            let name = components.last ?? (folderURL.lastPathComponent.isEmpty ? folderURL.path : folderURL.lastPathComponent)
            let path = components.reduce(folderURL) { $0.appendingPathComponent($1, isDirectory: true) }.path
            return DestinationFolderChoice(id: directory.id, name: name,
                relativePath: components.joined(separator: "/"), fullPath: path,
                isGrantedFolder: isGrantedFolder,
                recognizedKind: isGrantedFolder || components.count == 1 ? Self.recognizedKind(name) : nil)
        }.sorted { lhs, rhs in
            if lhs.isGrantedFolder != rhs.isGrantedFolder { return lhs.isGrantedFolder }
            return lhs.relativePath.localizedStandardCompare(rhs.relativePath) == .orderedAscending
        }
        choicesByID = Dictionary(folderChoices.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        updateVisibleFolderChoices()
        isLoading = false
        for kind in requiredKinds {
            let matches = matchingDirectories(for: kind)
            if Self.recognizedKind(folderURL.lastPathComponent) == kind,
               let root = inventory.directories.first(where: { $0.destination.parentComponents.isEmpty }) {
                selections[kind] = root.id
            } else if matches.count == 1 { selections[kind] = matches[0].id }
        }
    }

    func fail(_ message: String, request: UUID) {
        guard !isClosed, requestID == request else { return }
        isLoading = false
        errorMessage = message
    }

    func cancel() { isClosed = true; requestID = UUID() }

    func configuration() -> DestinationConfiguration? {
        guard canConfirm, let inventory, let folderURL else { return nil }
        var routes: [DestinationMediaKind: RenameDestination] = [:]
        for kind in requiredKinds {
            if mode == .organizedLibrary, selections[kind] == nil { continue }
            let directory = inventory.directories.first {
                mode == .selectedFolder ? $0.destination.parentComponents.isEmpty : $0.id == selections[kind]
            }
            guard let directory else { return nil }
            routes[kind] = directory.destination
        }
        return DestinationConfiguration(root: RenameRoot(id: inventory.rootID, identity: inventory.rootIdentity),
                                        folderURL: folderURL, routes: routes, mode: mode, directories: inventory.directories)
    }

    func folderLabel(_ directory: DestinationDirectory) -> String {
        directory.destination.parentComponents.isEmpty
            ? String(localized: "Selected Folder") : directory.destination.parentComponents.joined(separator: "/")
    }

    func selectionHint(for kind: DestinationMediaKind) -> LocalizedStringResource {
        if selections[kind] != nil {
            return mode == .organizedLibrary
                ? "Start from this existing folder. Compatible library descendants are reused or proposed from confirmed metadata; review decides the exact paths."
                : "Files go directly into this existing folder. This layout does not propose library descendants."
        }
        if mode == .organizedLibrary, matchingDirectories(for: kind).count <= 1 {
            return "Confirmed metadata determines any folders to create. Existing matching folders are reused."
        }
        return "Choose an existing folder. Ambiguous matches need your selection."
    }

    private func updateVisibleFolderChoices() {
        let terms = folderSearchText.split(whereSeparator: \.isWhitespace).map(String.init)
        visibleFolderChoices = terms.isEmpty ? folderChoices : folderChoices.filter { choice in
            terms.allSatisfy { choice.fullPath.localizedStandardContains($0) }
        }
        visibleFolderIDs = Set(visibleFolderChoices.map(\.id))
    }

    private static func recognizedKind(_ name: String) -> DestinationMediaKind? {
        let normalized = name.lowercased().filter { !$0.isWhitespace && $0 != "-" && $0 != "_" }
        return switch normalized {
        case "movies", "movie", "films", "film": .movies
        case "tv", "television", "tvshows", "tvseries", "series", "shows": .television
        case "music": .music
        default: nil
        }
    }
}
