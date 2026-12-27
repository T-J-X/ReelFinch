import XCTest

@MainActor
final class DestinationHierarchyUITests: XCTestCase {
    func testThreeMediaKindsCreateReviewedHierarchyAndUndo() throws {
        continueAfterFailure = false
        rejectUnexpectedUIInterruptions()
        let session = UUID().uuidString
        let fixture = try HierarchyFixture(session: session)
        defer { try? FileManager.default.removeItem(at: fixture.root) }

        let app = XCUIApplication()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "--ui-testing", "--ui-test-session", session]
        app.launch()
        defer { app.terminate() }
        let load = element("chooseFolder", in: app)
        waitUntilEnabled(load)
        load.click()
        chooseFolder(fixture.source, in: app)
        let table = element("libraryTable", in: app)
        XCTAssertTrue(table.staticTexts[fixture.movie.originalName].firstMatch.waitForExistence(timeout: 15))

        // These are catalog preferences only. No Search, credentials, or live requests are used.
        selectMenuItem("TheTVDB", from: "workspaceVideoProvider", in: app)
        selectMenuItem("MusicBrainz", from: "workspaceMusicProvider", in: app)
        selectMenuItem("iTunes", from: "workspaceMusicProvider", in: app)
        selectMenuItem("Plex", from: "namingPresetMenu", in: app)
        XCTAssertTrue(controlText(element("workspaceVideoProvider", in: app)).contains("TheTVDB"),
                      "Changing filename style must not switch the chosen catalog")
        XCTAssertTrue(controlText(element("workspaceMusicProvider", in: app)).contains("iTunes"))

        editMetadata(for: fixture.movie.originalName, fields: [
            ("manualTitle", "Arrival"), ("manualYear", "2016")
        ], in: app)
        editMetadata(for: fixture.episode.originalName, fields: [
            ("manualTitle", "Severance"), ("manualYear", "2022"), ("manualSeason", "1"),
            ("manualEpisodes", "2"), ("manualEpisodeTitle", "Half Loop")
        ], in: app)
        editMetadata(for: fixture.music.originalName, fields: [
            ("manualTitle", "Blue Hour"), ("manualYear", "2024"),
            ("manualArtist", "Harbor Lights"), ("manualAlbumArtist", "Harbor Lights"),
            ("manualAlbum", "Night Signals"), ("manualTrack", "3"),
            ("manualDisc", "1"), ("manualDiscCount", "1")
        ], in: app)

        let destination = element("chooseDestination", in: app)
        waitUntilEnabled(destination)
        destination.click()
        let chooseDestination = element("destinationChooseFolder", in: app)
        waitUntilEnabled(chooseDestination)
        chooseDestination.click()
        chooseFolder(fixture.destination, in: app)
        selectMenuItem("Organize Library Folders", from: "destinationLayout", in: app)
        let saveDestination = element("saveDestination", in: app)
        waitUntilEnabled(saveDestination)
        saveDestination.click()
        XCTAssertTrue(saveDestination.waitForNonExistence(timeout: 5))

        // Keep the last edited track selected. Standard can still render a
        // filename, but the saved hierarchy needs Plex or Jellyfin for its path.
        let trackPath = fixture.targetURL(for: fixture.music).path
        assertMusicComparison(fixture, name: fixture.music.newName, target: trackPath, change: "Rename & Move", in: app)
        selectMenuItem("Standard", from: "namingPresetMenu", in: app)
        assertMusicComparison(fixture, name: "Harbor Lights - Blue Hour.FLAC",
                              target: "Choose Plex or Jellyfin to organize library folders.", change: "No Proposal", in: app)
        selectMenuItem("Plex", from: "namingPresetMenu", in: app)
        assertMusicComparison(fixture, name: fixture.music.newName, target: trackPath, change: "Rename & Move", in: app)
        try fixture.assertOriginalsUnchanged()
        try fixture.assertDestinationContainsOnlySentinel()

        let review = element("reviewChanges", in: app)
        waitUntilEnabled(review)
        review.click()
        let apply = element("renameFiles", in: app)
        waitUntilEnabled(apply)
        let folders = element("reviewPlannedDirectories", in: app)
        XCTAssertTrue(folders.exists,
                      "Every new folder must be part of the frozen review")
        for path in fixture.plannedDirectoryPaths {
            let label = folders.descendants(matching: .staticText).matching(
                NSPredicate(format: "label == %@ OR value == %@", path, path)
            ).firstMatch
            XCTAssertTrue(label.waitForExistence(timeout: 5), "The frozen review is missing a planned folder")
        }
        assertReviewedPaths(fixture, in: app)
        try fixture.assertOriginalsUnchanged()
        try fixture.assertDestinationContainsOnlySentinel()

        // Back must discard the reviewed plan without creating the missing hierarchy.
        let back = element("reviewBack", in: app)
        XCTAssertTrue(back.exists)
        back.click()
        XCTAssertTrue(apply.waitForNonExistence(timeout: 5))
        try fixture.assertOriginalsUnchanged()
        try fixture.assertDestinationContainsOnlySentinel()
        waitUntilEnabled(review)
        review.click()
        waitUntilEnabled(apply)
        assertReviewedPaths(fixture, in: app)
        attachWorkspace(app, name: "Frozen hierarchy and full path review")
        apply.click()

        waitForFiles(fixture.files.map { fixture.targetURL(for: $0) })
        try fixture.assertMovedFiles()
        let history = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'history-'")).firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 15))
        history.click()
        let undo = element("reviewUndo", in: app)
        waitUntilEnabled(undo)
        undo.click()
        waitUntilEnabled(apply)
        let undoTable = element("reviewTable", in: app)
        let movedMovie = undoTable.staticTexts[fixture.movie.newName].firstMatch
        XCTAssertTrue(movedMovie.waitForExistence(timeout: 5))
        movedMovie.click()
        let comparison = element("reviewComparison", in: app)
        assertExactText(fixture.targetURL(for: fixture.movie).path,
                        on: comparison.staticTexts["currentComparisonPath"])
        assertExactText(fixture.source.appending(path: fixture.movie.originalName).path,
                        on: comparison.staticTexts["newComparisonPath"])
        apply.click()
        waitForFiles(fixture.files.map { fixture.source.appending(path: $0.originalName) })
        try fixture.assertOriginalsUnchanged()
        try fixture.assertNoMovedFilesOrStaging()
        // Empty directories are intentionally retained after Undo; never require recursive deletion.
        XCTAssertEqual(try Data(contentsOf: fixture.sentinelURL), fixture.sentinelBytes)
        attachWorkspace(app, name: "Hierarchy Undo restored all synthetic media")
    }

    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func waitUntilEnabled(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 15))
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == 1"), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 15), .completed)
        XCTAssertTrue(element.isHittable)
    }

    private func chooseFolder(_ directory: URL, in app: XCUIApplication) {
        let panel = app.windows["open-panel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        app.typeKey("g", modifierFlags: [.command, .shift])
        let field = panel.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText(directory.path + "\n")
        let choose = panel.buttons["OKButton"]
        waitUntilEnabled(choose)
        choose.click()
        XCTAssertTrue(panel.waitForNonExistence(timeout: 10))
    }

    private func selectMenuItem(_ title: String, from identifier: String, in app: XCUIApplication) {
        let picker = element(identifier, in: app)
        waitUntilEnabled(picker)
        picker.click()
        let item = app.menuItems[title]
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        XCTAssertTrue(item.isEnabled)
        XCTAssertTrue(item.isHittable)
        item.click()
    }

    private func controlText(_ control: XCUIElement) -> String {
        control.label + " " + (control.value as? String ?? "")
    }

    private func editMetadata(for originalName: String, fields: [(String, String)], in app: XCUIApplication) {
        let row = element("libraryTable", in: app).staticTexts[originalName].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.click()
        let edit = element("workspaceEditMetadata", in: app)
        waitUntilEnabled(edit)
        edit.click()
        for (identifier, value) in fields {
            let field = app.textFields[identifier]
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.click()
            field.typeKey("a", modifierFlags: .command)
            field.typeText(value)
        }
        let save = element("saveMetadata", in: app)
        waitUntilEnabled(save)
        save.click()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))
    }

    private func assertMusicComparison(_ fixture: HierarchyFixture, name: String, target: String,
                                       change: String, in app: XCUIApplication) {
        let comparison = element("workspaceComparison", in: app)
        assertExactText(fixture.source.appending(path: fixture.music.originalName).path,
                        on: comparison.staticTexts["currentComparisonPath"])
        assertExactText(name, on: comparison.staticTexts["newComparisonName"])
        assertExactText(target, on: comparison.staticTexts["newComparisonPath"])
        let indicator = comparison.descendants(matching: .any).matching(identifier: "comparisonChangeIndicator").firstMatch
        assertExactText(change, on: indicator)
    }

    private func assertReviewedPaths(_ fixture: HierarchyFixture, in app: XCUIApplication) {
        let table = element("reviewTable", in: app)
        let comparison = element("reviewComparison", in: app)
        for file in fixture.files {
            let row = table.staticTexts[file.originalName].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            row.click()
            let currentName = comparison.staticTexts["currentComparisonName"]
            let newName = comparison.staticTexts["newComparisonName"]
            assertExactText(file.originalName, on: currentName)
            assertExactText(file.newName, on: newName)
            XCTAssertLessThan(currentName.frame.minX, newName.frame.minX)
            assertExactText(fixture.source.appending(path: file.originalName).path,
                            on: comparison.staticTexts["currentComparisonPath"])
            assertExactText(fixture.targetURL(for: file).path,
                            on: comparison.staticTexts["newComparisonPath"])
        }
    }

    private func assertExactText(_ expected: String, on control: XCUIElement,
                                 file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(control.waitForExistence(timeout: 5), file: file, line: line)
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@ OR value == %@", expected, expected), object: control)
        let result = XCTWaiter.wait(for: [expectation], timeout: 5)
        let diagnostic = XCTAttachment(string: control.debugDescription)
        diagnostic.name = "Actual text element: \(control.identifier)"
        diagnostic.lifetime = .keepAlways
        add(diagnostic)
        XCTAssertEqual(result, .completed, file: file, line: line)
        XCTAssertTrue(control.label == expected || (control.value as? String) == expected,
                      "The comparison must expose the exact reviewed name or full path.", file: file, line: line)
    }

    private func waitForFiles(_ urls: [URL]) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            urls.allSatisfy { FileManager.default.fileExists(atPath: $0.path) }
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 20), .completed)
    }

    private func attachWorkspace(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.windows["workspace"].screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

private struct HierarchyFile {
    let originalName: String
    let targetComponents: [String]
    let bytes: Data
    let identity: HierarchyFileIdentity
    var newName: String { targetComponents.last! }
}

private struct HierarchyFileIdentity: Equatable {
    let device: UInt64
    let inode: UInt64

    init(_ url: URL) throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        device = try XCTUnwrap(attributes[.systemNumber] as? NSNumber).uint64Value
        inode = try XCTUnwrap(attributes[.systemFileNumber] as? NSNumber).uint64Value
    }
}

private struct HierarchyFixture {
    let root: URL
    let source: URL
    let destination: URL
    let files: [HierarchyFile]
    let sentinelBytes: Data
    var movie: HierarchyFile { files[0] }
    var episode: HierarchyFile { files[2] }
    var music: HierarchyFile { files[3] }
    var sentinelURL: URL { destination.appending(path: "keep-me.txt") }
    var plannedDirectoryPaths: [String] {
        Array(Set(files.flatMap { file in
            (1..<file.targetComponents.count).map { count in
                file.targetComponents.prefix(count).reduce(destination) { $0.appending(path: $1) }.path
            }
        })).sorted()
    }

    init(session: String) throws {
        root = FileManager.default.temporaryDirectory
            .appending(path: "ReelFinch-Hierarchy-\(session)", directoryHint: .isDirectory)
            .resolvingSymlinksInPath()
        source = root.appending(path: "Source", directoryHint: .isDirectory)
        destination = root.appending(path: "Destination", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        sentinelBytes = Data("Untouched synthetic destination sentinel \(session)\n".utf8)
        try sentinelBytes.write(to: destination.appending(path: "keep-me.txt"), options: .withoutOverwriting)
        let descriptions: [(String, [String])] = [
            ("Arrival.2016.1080p.mkv", ["Movies", "Arrival (2016)", "Arrival (2016).mkv"]),
            ("Arrival.2016.1080p.en.forced.srt", ["Movies", "Arrival (2016)", "Arrival (2016).en.forced.srt"]),
            ("Severance.S01E02.1080p.mkv", ["TV Shows", "Severance (2022)", "Season 01", "Severance (2022) - S01E02 - Half Loop.mkv"]),
            ("Harbor.Lights-Blue.Hour.FLAC", ["Music", "Harbor Lights", "Night Signals", "03 - Blue Hour.FLAC"])
        ]
        let sourceURL = source
        files = try descriptions.map { name, target in
            let url = sourceURL.appending(path: name)
            let bytes = Data("Disposable ReelFinch hierarchy media \(session): \(name)\n".utf8)
            try bytes.write(to: url, options: .withoutOverwriting)
            return HierarchyFile(originalName: name, targetComponents: target, bytes: bytes,
                                 identity: try HierarchyFileIdentity(url))
        }
    }

    func targetURL(for file: HierarchyFile) -> URL {
        file.targetComponents.reduce(destination) { $0.appending(path: $1) }
    }

    func assertOriginalsUnchanged() throws {
        for file in files {
            let url = source.appending(path: file.originalName)
            XCTAssertEqual(try Data(contentsOf: url), file.bytes)
            XCTAssertEqual(try HierarchyFileIdentity(url), file.identity)
        }
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: source.path)), Set(files.map(\.originalName)))
    }

    func assertDestinationContainsOnlySentinel() throws {
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: destination.path), ["keep-me.txt"])
        XCTAssertEqual(try Data(contentsOf: sentinelURL), sentinelBytes)
    }

    func assertMovedFiles() throws {
        for file in files {
            let target = targetURL(for: file)
            XCTAssertEqual(try Data(contentsOf: target), file.bytes)
            XCTAssertEqual(try HierarchyFileIdentity(target), file.identity)
            XCTAssertFalse(FileManager.default.fileExists(atPath: source.appending(path: file.originalName).path))
        }
        XCTAssertEqual(try Data(contentsOf: sentinelURL), sentinelBytes)
        try assertNoStaging()
    }

    func assertNoMovedFilesOrStaging() throws {
        for file in files { XCTAssertFalse(FileManager.default.fileExists(atPath: targetURL(for: file).path)) }
        try assertNoStaging()
    }

    private func assertNoStaging() throws {
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        for case let url as URL in enumerator {
            XCTAssertFalse(url.lastPathComponent.hasPrefix(".reelfinch-"), "A synthetic file remained in staging")
        }
    }
}
