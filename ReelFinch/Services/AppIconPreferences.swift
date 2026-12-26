import AppKit
import Observation

/// App-local Dock choices. The system option leaves the bundled icon in control.
enum AppIconStyle: String, CaseIterable, Identifiable, Sendable {
    case system, navy, midnight, copper, forest, plum, graphite, classic

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .system: "System Default"
        case .navy: "Navy"
        case .midnight: "Midnight"
        case .copper: "Copper"
        case .forest: "Forest"
        case .plum: "Plum"
        case .graphite: "Graphite"
        case .classic: "Classic"
        }
    }

    var detail: LocalizedStringResource {
        switch self {
        case .system: "Native macOS appearance."
        case .navy: "Signature blue."
        case .midnight: "Deep blue contrast."
        case .copper: "Warm copper tones."
        case .forest: "Evergreen tones."
        case .plum: "Rich violet tones."
        case .graphite: "Quiet monochrome."
        case .classic: "Original ReelFinch colors."
        }
    }

    /// Named previews include the system option; applying it still restores the native icon.
    var assetName: String {
        switch self {
        case .system, .navy: "DockIconNavy"
        case .midnight: "DockIconMidnight"
        case .copper: "DockIconCopper"
        case .forest: "DockIconForest"
        case .plum: "DockIconPlum"
        case .graphite: "DockIconGraphite"
        case .classic: "DockIconClassic"
        }
    }
}

/// Independent of metadata and naming preferences, so a cosmetic change cannot invalidate a review.
@MainActor @Observable
final class AppIconPreferences {
    var style: AppIconStyle {
        didSet {
            guard style != oldValue else { return }
            preferences.set(style.rawValue, forKey: "appIconStyle")
        }
    }
    var showMenuBarIcon: Bool {
        didSet {
            guard showMenuBarIcon != oldValue else { return }
            preferences.set(showMenuBarIcon, forKey: "showMenuBarIcon")
        }
    }
    private(set) var isUsingDefaultFallback = false

    @ObservationIgnored private let preferences: UserDefaults
    @ObservationIgnored private let resourceBundle: Bundle

    init(preferences: UserDefaults = .standard, resourceBundle: Bundle = .main) {
        self.preferences = preferences
        self.resourceBundle = resourceBundle
        style = AppIconStyle(rawValue: preferences.string(forKey: "appIconStyle") ?? "") ?? .system
        showMenuBarIcon = preferences.object(forKey: "showMenuBarIcon") == nil ? true : preferences.bool(forKey: "showMenuBarIcon")
    }

    /// Resolves a concrete light/dark image without accessing NSApplication or changing its icon.
    func resolvedImage(for appearance: NSAppearance) -> NSImage? {
        guard style != .system else { return nil }
        var resolved: NSImage?
        appearance.performAsCurrentDrawingAppearance {
            guard let source = resourceBundle.image(forResource: NSImage.Name(style.assetName)),
                  let image = source.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
            resolved = NSImage(cgImage: image, size: source.size)
        }
        return resolved
    }

    /// Updates only the running app's Dock icon. Missing artwork restores the bundled icon.
    @discardableResult
    func apply(to application: NSApplication) -> Bool {
        guard style != .system else {
            application.applicationIconImage = nil
            isUsingDefaultFallback = false
            return true
        }
        let image = resolvedImage(for: application.effectiveAppearance)
        application.applicationIconImage = image
        isUsingDefaultFallback = image == nil
        return image != nil
    }
}
