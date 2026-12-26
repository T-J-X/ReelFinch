import AppKit
import XCTest

@MainActor
final class MusicAndImportUITests: XCTestCase {
    private func launch(session: String = UUID().uuidString) -> XCUIApplication {
        continueAfterFailure = false
        rejectUnexpectedUIInterruptions()
        let app = XCUIApplication()
        addTeardownBlock { @MainActor in
            if app.state != .notRunning { app.terminate() }
        }
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "--ui-testing", "--ui-test-session", session]
        app.launch()
        XCTAssertTrue(app.buttons["chooseFolder"].waitForExistence(timeout: 10))
        return app
    }

    private func makeFixtureDirectory(_ purpose: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "ReelFinch-\(purpose)-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func selectFolder(_ directory: URL, in app: XCUIApplication, panelAlreadyOpen: Bool = false) {
        if !panelAlreadyOpen { app.buttons["chooseFolder"].click() }
        let panel = app.windows["open-panel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        app.typeKey("g", modifierFlags: [.command, .shift])
        let pathField = app.textFields.firstMatch
        XCTAssertTrue(pathField.waitForExistence(timeout: 5))
        pathField.typeText(directory.path + "\n")
        let choose = panel.buttons["OKButton"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5))
        choose.click()
    }

    private func replaceText(_ field: XCUIElement, with value: String) {
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click()
        field.typeKey("a", modifierFlags: .command)
        field.typeText(value)
    }

    private func waitUntilEnabled(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 10))
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == 1"), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 10), .completed)
    }

    private func openNamingSettings(_ app: XCUIApplication) {
        app.typeKey(",", modifierFlags: .command)
        let naming = app.windows.descendants(matching: .any).matching(identifier: "Naming").firstMatch
        XCTAssertTrue(naming.waitForExistence(timeout: 5))
        naming.click()
    }

    private func selectPreset(_ name: String, in app: XCUIApplication) {
        let picker = app.windows.descendants(matching: .any).matching(identifier: "namingPreset").firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.click()
        app.menuItems[name].click()
    }

    private func waitForFile(_ file: URL) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            FileManager.default.fileExists(atPath: file.path)
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 10), .completed)
    }

    private func attachScreenshot(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.windows["workspace"].screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testManualMusicPresetApplyAndUndoPreserveAudioBytes() throws {
        let directory = try makeFixtureDirectory("Music")
        defer { try? FileManager.default.removeItem(at: directory) }
        let original = "Harbor.Lights-Blue.Hour.FLAC"
        let audio = Data("ReelFinch disposable audio fixture; no decoded media or tags.\n".utf8)
        let lyricsName = "Harbor.Lights-Blue.Hour.lrc"
        let lyrics = Data("Disposable unrelated lyrics fixture.\n".utf8)
        try audio.write(to: directory.appending(path: original))
        try lyrics.write(to: directory.appending(path: lyricsName))
        let app = launch()
        defer { app.terminate() }
        selectFolder(directory, in: app)
        let row = app.descendants(matching: .any)["libraryTable"].staticTexts[original].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.click()
        app.buttons["workspaceEditMetadata"].click()
        replaceText(app.textFields["manualTitle"], with: "Blue Hour")
        replaceText(app.textFields["manualArtist"], with: "Harbor Lights")
        replaceText(app.textFields["manualAlbum"], with: "Night Signals")
        replaceText(app.textFields["manualAlbumArtist"], with: "Harbor Lights")
        replaceText(app.textFields["manualTrack"], with: "3")
        replaceText(app.textFields["manualDisc"], with: "1")
        replaceText(app.textFields["manualDiscCount"], with: "1")
        replaceText(app.textFields["manualYear"], with: "2024")
        app.buttons["saveMetadata"].click()

        let review = app.buttons["reviewChanges"]
        waitUntilEnabled(review)
        review.click()
        let rename = app.buttons["renameFiles"]
        waitUntilEnabled(rename)
        XCTAssertTrue(app.staticTexts["Harbor Lights - Blue Hour.FLAC"].firstMatch.exists)
        XCTAssertEqual(try Data(contentsOf: directory.appending(path: original)), audio)

        openNamingSettings(app)
        selectPreset("Plex", in: app)
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(rename.waitForNonExistence(timeout: 5), "Changing the preset must invalidate the frozen preview")
        waitUntilEnabled(review)
        review.click()
        waitUntilEnabled(rename)
        let renamed = "03 - Blue Hour.FLAC"
        XCTAssertTrue(app.staticTexts[renamed].firstMatch.exists)
        let comparison = app.descendants(matching: .any)["reviewComparison"]
        XCTAssertTrue(comparison.waitForExistence(timeout: 5))
        let currentName = comparison.staticTexts["currentComparisonName"]
        let newName = comparison.staticTexts["newComparisonName"]
        XCTAssertTrue(currentName.waitForExistence(timeout: 5))
        XCTAssertTrue(newName.waitForExistence(timeout: 5))
        let namesEvidence = XCTAttachment(string: "Comparison frame: \(comparison.frame)\nCurrent: \(currentName.debugDescription)\nCurrent label: \(currentName.label)\nCurrent value: \(String(describing: currentName.value))\nNew: \(newName.debugDescription)\nNew label: \(newName.label)\nNew value: \(String(describing: newName.value))\nApply: \(rename.debugDescription)")
        namesEvidence.name = "Exact music comparison accessibility"
        namesEvidence.lifetime = .keepAlways
        add(namesEvidence)
        attachScreenshot(app, named: "Music comparison before reachability checks")
        XCTAssertTrue(currentName.label == original || currentName.value as? String == original)
        XCTAssertTrue(newName.label == renamed || newName.value as? String == renamed)
        // Selectable read-only text exposes its content and bounds without an action hit point.
        for name in [currentName, newName] {
            let frame = name.frame
            XCTAssertTrue(frame.origin.x.isFinite && frame.origin.y.isFinite &&
                          frame.width.isFinite && frame.height.isFinite)
            XCTAssertGreaterThan(frame.width, 0)
            XCTAssertGreaterThan(frame.height, 0)
            XCTAssertTrue(comparison.frame.contains(frame), "Both exact names must be visible inside the comparison")
        }
        XCTAssertTrue(rename.isHittable)
        XCTAssertEqual(try Data(contentsOf: directory.appending(path: original)), audio)
        attachScreenshot(app, named: "Plex music filename review")
        rename.click()
        waitForFile(directory.appending(path: renamed))
        XCTAssertEqual(try Data(contentsOf: directory.appending(path: renamed)), audio)
        XCTAssertEqual(try Data(contentsOf: directory.appending(path: lyricsName)), lyrics)
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: directory.path)), [renamed, lyricsName])

        let history = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'history-'")).firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        history.click()
        let undo = app.buttons["reviewUndo"]
        waitUntilEnabled(undo)
        undo.click()
        waitUntilEnabled(rename)
        XCTAssertTrue(app.staticTexts[original].firstMatch.exists)
        rename.click()
        waitForFile(directory.appending(path: original))
        XCTAssertEqual(try Data(contentsOf: directory.appending(path: original)), audio)
        XCTAssertEqual(try Data(contentsOf: directory.appending(path: lyricsName)), lyrics)
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: directory.path)), [original, lyricsName])
    }

    func testNamingPresetPersistsAcrossRelaunch() {
        let app = launch()
        defer { app.terminate() }
        openNamingSettings(app)
        selectPreset("Jellyfin", in: app)
        let preset = app.windows.descendants(matching: .any).matching(identifier: "namingPreset").firstMatch
        XCTAssertEqual(preset.value as? String, "Jellyfin")
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["chooseFolder"].waitForExistence(timeout: 10))
        openNamingSettings(app)
        XCTAssertTrue(preset.waitForExistence(timeout: 5))
        XCTAssertEqual(preset.value as? String, "Jellyfin")
    }

    func testWorkspaceReopensFromMenuAndAfterRelaunch() {
        let app = launch()
        defer { app.terminate() }
        let workspace = app.windows["workspace"]
        XCTAssertTrue(workspace.waitForExistence(timeout: 5))
        workspace.buttons["_XCUI:CloseWindow"].click()
        XCTAssertTrue(workspace.waitForNonExistence(timeout: 5))
        app.typeKey("0", modifierFlags: .command)
        XCTAssertTrue(workspace.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["chooseFolder"].waitForExistence(timeout: 5))
        workspace.buttons["_XCUI:CloseWindow"].click()
        XCTAssertTrue(workspace.waitForNonExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(workspace.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["chooseFolder"].waitForExistence(timeout: 5))
    }

    func testFinderFileDropIncludesOnlyDroppedAudio() throws {
        let directory = try makeFixtureDirectory("Music-Drop")
        defer { try? FileManager.default.removeItem(at: directory) }
        let droppedName = "01 - Blue Hour.flac"
        let siblingName = "02 - Red Sky.flac"
        let droppedBytes = Data("Synthetic selected audio drop.\n".utf8)
        let siblingBytes = Data("Synthetic excluded audio sibling.\n".utf8)
        let droppedURL = directory.appending(path: droppedName)
        try droppedBytes.write(to: droppedURL)
        try siblingBytes.write(to: directory.appending(path: siblingName))
        let app = launch()
        defer { app.terminate() }

        NSWorkspace.shared.activateFileViewerSelecting([droppedURL])
        let finder = XCUIApplication(bundleIdentifier: "com.apple.finder")
        finder.activate()
        let finderWindow = finder.windows[directory.lastPathComponent]
        XCTAssertTrue(finderWindow.waitForExistence(timeout: 10))
        defer {
            if finderWindow.exists { finderWindow.buttons["_XCUI:CloseWindow"].click() }
        }
        finder.typeKey("2", modifierFlags: .command)
        let titleBar = finderWindow.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 10))
        titleBar.click(forDuration: 0.2, thenDragTo: titleBar.withOffset(CGVector(dx: 20 - finderWindow.frame.minX, dy: 70 - finderWindow.frame.minY)))
        let corner = finderWindow.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(CGVector(dx: -2, dy: -2))
        corner.click(forDuration: 0.2, thenDragTo: corner.withOffset(CGVector(dx: 640 - finderWindow.frame.width, dy: 460 - finderWindow.frame.height)))
        let source = finderWindow.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@ OR value == %@", droppedName, droppedName)).firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        // Keep other Finder windows behind ReelFinch; the fixture window remains visible at the left edge.
        app.activate()
        let dropArea = app.buttons["emptyChooseFolder"]
        XCTAssertTrue(dropArea.isHittable)
        XCTAssertTrue(source.isHittable)
        XCTAssertLessThan(finderWindow.frame.maxX, dropArea.frame.minX)
        let destination = dropArea.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        source.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click(forDuration: 0.4, thenDragTo: destination)

        // A file drop grants the file, so production asks for its parent before scanning siblings.
        selectFolder(directory, in: app, panelAlreadyOpen: true)
        let dropped = app.checkBoxes["Include \(droppedName)"]
        let sibling = app.checkBoxes["Include \(siblingName)"]
        XCTAssertTrue(dropped.waitForExistence(timeout: 10))
        XCTAssertTrue(sibling.waitForExistence(timeout: 5))
        XCTAssertEqual(String(describing: dropped.value ?? ""), "1")
        XCTAssertEqual(String(describing: sibling.value ?? ""), "0")
        XCTAssertEqual(try Data(contentsOf: droppedURL), droppedBytes)
        XCTAssertEqual(try Data(contentsOf: directory.appending(path: siblingName)), siblingBytes)
        attachScreenshot(app, named: "Finder audio drop with sibling excluded")
    }
}
