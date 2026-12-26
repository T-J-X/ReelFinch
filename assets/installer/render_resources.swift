import AppKit

// Creates Installer documentation and mechanically composes accepted artwork.
// Does not create NSApplication, launch Installer, or access app preferences.
@main
struct InstallerResources {
    @MainActor
    static func main() throws {
        let base = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let root = base.appendingPathComponent("assets/installer")
        let resources = root.appendingPathComponent("resources")
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        let pages: [(String, [(String, CGFloat, NSFont.Weight, CGFloat)])] = [
            ("welcome", [
                ("ReelFinch", 29, .bold, 4),
                ("Give every file its proper name.", 17, .regular, 20),
                ("MOVIES  ·  TV & ANIME  ·  MUSIC", 10, .semibold, 15),
                ("A clear path from a folder of files to a beautifully named library.", 14, .regular, 14),
                ("Choose your metadata and naming style. Compare current and new names side by side. Review every change before it happens.", 12, .regular, 20),
                ("One app. No extra software.", 13, .semibold, 5),
                ("This installer places ReelFinch in Applications. It adds no background helpers or startup services.", 12, .regular, 0)
            ]),
            ("readme", [
                ("A simple installation", 23, .bold, 18),
                ("Before you continue", 13, .semibold, 5),
                ("Finish any rename or Undo operation, then quit ReelFinch before installing an update.", 12, .regular, 16),
                ("One app in Applications", 13, .semibold, 5),
                ("Only /Applications/ReelFinch.app is installed. There are no extra downloads, background helpers, startup services or server components.", 12, .regular, 16),
                ("A fresh icon. Your settings kept.", 13, .semibold, 5),
                ("Updating replaces the complete app, including its detailed swift icon. Your preferences, folder permissions and rename history stay in place.", 12, .regular, 16),
                ("Your media stays untouched", 13, .semibold, 5),
                ("Installation does not scan, rename or move your media. Those actions stay inside ReelFinch, under your control.", 12, .regular, 16),
                ("Local development build", 13, .semibold, 5),
                ("The app is locally signed. This package is unsigned and has not been notarized by Apple. It is intended for local use.", 12, .regular, 0)
            ]),
            ("conclusion", [
                ("Ready for a tidier library", 23, .bold, 8),
                ("Open ReelFinch from Applications to begin.", 14, .regular, 22),
                ("1   Add your files", 13, .semibold, 5),
                ("Choose a source folder or drop supported files into the left pane.", 12, .regular, 17),
                ("2   Choose metadata & naming", 13, .semibold, 5),
                ("Pick a catalog, confirm the exact movie, episode or track, and choose Standard, Plex, Jellyfin or your own template.", 12, .regular, 17),
                ("3   Review, then rename", 13, .semibold, 5),
                ("Keep files in place or choose a destination. Compare the names and paths in the frozen review before applying changes.", 12, .regular, 22),
                ("Make it yours", 13, .semibold, 5),
                ("Settings → Appearance has paired light and dark Dock icon styles, plus the optional menu-bar item. The menu-bar item runs only while ReelFinch is open.", 12, .regular, 0)
            ])
        ]
        for (name, paragraphs) in pages {
            let text = NSMutableAttributedString()
            for (index, item) in paragraphs.enumerated() {
                let (content, size, weight, after) = item
                let style = NSMutableParagraphStyle()
                style.paragraphSpacing = after
                style.lineSpacing = 2
                let line = content + (index < paragraphs.count - 1 ? "\n" : "")
                text.append(NSAttributedString(string: line, attributes: [
                    .font: NSFont.systemFont(ofSize: size, weight: weight),
                    .paragraphStyle: style
                ]))
            }
            let range = NSRange(location: 0, length: text.length)
            let data = try text.data(from: range, documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
            let url = resources.appendingPathComponent("\(name).rtf")
            try data.write(to: url)
            let reimported = try NSAttributedString(url: url, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
            guard reimported.string == text.string else { throw CocoaError(.fileReadCorruptFile) }
            try renderPreview(reimported, name: name, root: root)
        }
        for (appearance, source) in [
            ("background", "ReelFinch-Default-1024.png"),
            ("background-darkAqua", "ReelFinch-Dark-1024.png")
        ] {
            guard let icon = NSImage(contentsOf: base.appendingPathComponent("assets/brand/v4/\(source)")) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            // Bottom padding clears Installer's button row; the artwork stays in
            // the sidebar, leaving the document's native text background alone.
            let bitmap = try makeBitmap(width: 320, height: 336, size: NSSize(width: 160, height: 168))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            NSGraphicsContext.current?.imageInterpolation = .high
            icon.draw(in: NSRect(x: 34, y: 58, width: 92, height: 92))
            NSGraphicsContext.restoreGraphicsState()
            guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
            try png.write(to: resources.appendingPathComponent("\(appearance).png"))
        }
        print("Created 3 RTF documents and 2 paired native icon backgrounds; RTF text round trips exactly.")
    }

    @MainActor
    private static func makeBitmap(width: Int, height: Int, size: NSSize) throws -> NSBitmapImageRep {
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { throw CocoaError(.fileWriteUnknown) }
        bitmap.size = size
        return bitmap
    }

    @MainActor
    private static func renderPreview(_ text: NSAttributedString, name: String, root: URL) throws {
        let width: CGFloat = 410
        let storage = NSTextStorage(attributedString: text)
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: width, height: 1000))
        container.lineFragmentPadding = 0
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        let glyphs = layout.glyphRange(for: container)
        let height = ceil(layout.usedRect(for: container).height) + 40
        let size = NSSize(width: width + 40, height: height)
        let bitmap = try makeBitmap(width: Int(size.width * 2), height: Int(height * 2), size: size)
        NSGraphicsContext.saveGraphicsState()
        guard let bitmapContext = NSGraphicsContext(bitmapImageRep: bitmap) else { throw CocoaError(.fileWriteUnknown) }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: bitmapContext.cgContext, flipped: true)
        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()
        let transform = NSAffineTransform()
        transform.translateX(by: 20, yBy: height - 20)
        transform.scaleX(by: 1, yBy: -1)
        transform.concat()
        layout.drawBackground(forGlyphRange: glyphs, at: .zero)
        layout.drawGlyphs(forGlyphRange: glyphs, at: .zero)
        NSGraphicsContext.restoreGraphicsState()
        guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: root.appendingPathComponent("\(name)-resource-preview.png"))
        print("\(name): native RTF resource preview, \(Int(height - 40))pt document height at \(Int(width))pt wide; not an Installer screenshot.")
    }
}
