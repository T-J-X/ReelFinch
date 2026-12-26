import XCTest

@MainActor
final class ReelFinchUITests: XCTestCase {
    private func launch(session: String = UUID().uuidString, fixture: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        rejectUnexpectedUIInterruptions()
        let app = XCUIApplication()
        addTeardownBlock { @MainActor in
            if app.state != .notRunning { app.terminate() }
        }
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "--ui-testing", "--ui-test-session", session]
        if fixture { app.launchArguments.append("--ui-fixture") }
        app.launch()
        XCTAssertTrue(app.buttons["chooseFolder"].waitForExistence(timeout: 10))
        return app
    }

    func testEmptyStateAndFolderPanelCancellation() throws {
        let app = launch()
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["Choose a folder to start."].firstMatch.exists)
        app.buttons["chooseFolder"].click()
        let panel = app.windows["open-panel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        let cancel = panel.buttons["CancelButton"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.click()
        XCTAssertTrue(panel.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["chooseFolder"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["reviewChanges"].exists)
        XCTAssertFalse(app.buttons["reviewChanges"].isEnabled)
    }

    func testSandboxFolderGrantAndBookmarkRelaunch() throws {
        let session = UUID().uuidString
        let root = FileManager.default.temporaryDirectory.appending(path: "ReelFinch-UI-\(session)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let fixtureName = "Arrival.2016.1080p.mkv"
        let payload = Data("ReelFinch disposable movie fixture".utf8)
        try payload.write(to: root.appending(path: fixtureName))
        let app = launch(session: session)
        defer { app.terminate() }
        app.buttons["chooseFolder"].click()
        app.typeKey("g", modifierFlags: [.command, .shift])
        let pathField = app.textFields.firstMatch
        XCTAssertTrue(pathField.waitForExistence(timeout: 5))
        pathField.typeText(root.path + "\n")
        let open = app.windows["open-panel"].buttons["OKButton"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.click()
        XCTAssertTrue(app.staticTexts[fixtureName].firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(try Data(contentsOf: root.appending(path: fixtureName)), payload)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts[fixtureName].firstMatch.waitForExistence(timeout: 10), "Bookmark must restore authorised folder after relaunch")
    }

    func testManualRenameSidecarHistoryAndUndo() throws {
        let session = UUID().uuidString
        let root = FileManager.default.temporaryDirectory.appending(path: "ReelFinch-Workflow-\(session)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let original = "Arrival.2016.1080p.mkv"
        let subtitle = "Arrival.2016.1080p.en.forced.srt"
        let movieBytes = Data("Disposable movie payload".utf8)
        let subtitleBytes = Data("Disposable subtitle payload".utf8)
        try movieBytes.write(to: root.appending(path: original))
        try subtitleBytes.write(to: root.appending(path: subtitle))
        let app = launch(session: session)
        defer { app.terminate() }
        app.buttons["chooseFolder"].click()
        app.typeKey("g", modifierFlags: [.command, .shift])
        let pathField = app.textFields.firstMatch
        XCTAssertTrue(pathField.waitForExistence(timeout: 5))
        pathField.typeText(root.path + "\n")
        let open = app.windows["open-panel"].buttons["OKButton"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.click()
        let row = app.descendants(matching: .any)["libraryTable"].staticTexts[original].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.click()
        app.buttons["workspaceEditMetadata"].click()
        let title = app.textFields["manualTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.click()
        title.typeKey("a", modifierFlags: .command)
        title.typeText("Arrival")
        let year = app.textFields["manualYear"]
        year.click()
        year.typeKey("a", modifierFlags: .command)
        year.typeText("2016")
        app.buttons["saveMetadata"].click()
        let review = app.buttons["reviewChanges"]
        XCTAssertTrue(review.waitForExistence(timeout: 5))
        review.click()
        let rename = app.buttons["renameFiles"]
        XCTAssertTrue(rename.waitForExistence(timeout: 10))
        XCTAssertTrue(rename.isEnabled)
        XCTAssertTrue(app.staticTexts["Arrival (2016).en.forced.srt"].firstMatch.exists)
        let metadataSource = app.buttons["frozenMetadataSource"]
        XCTAssertTrue(metadataSource.waitForExistence(timeout: 5))
        XCTAssertTrue(metadataSource.isEnabled)
        metadataSource.click()
        XCTAssertTrue(app.staticTexts["Reviewed Metadata Source"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Manual Metadata"].exists)
        let reviewedMetadata = XCTAttachment(screenshot: app.windows["workspace"].screenshot())
        reviewedMetadata.name = "Read-only frozen manual metadata source"
        reviewedMetadata.lifetime = .keepAlways
        add(reviewedMetadata)
        XCTAssertTrue(app.buttons["closeFrozenMetadataEvidence"].exists)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "frozenMetadataEvidence").firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertTrue(rename.exists, "Dismissing metadata details must retain the frozen review")
        XCTAssertTrue(rename.isEnabled)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(rename.waitForNonExistence(timeout: 5), "Ordinary Escape must still return from review after details close")
        XCTAssertEqual(try Data(contentsOf: root.appending(path: original)), movieBytes)
        XCTAssertEqual(try Data(contentsOf: root.appending(path: subtitle)), subtitleBytes)
        XCTAssertTrue(review.waitForExistence(timeout: 5))
        XCTAssertTrue(review.isEnabled)
        review.click()
        XCTAssertTrue(rename.waitForExistence(timeout: 10))
        XCTAssertTrue(rename.isEnabled)
        let preview = XCTAttachment(screenshot: app.windows["workspace"].screenshot())
        preview.name = "Exact rename preview"
        preview.lifetime = .keepAlways
        add(preview)
        rename.click()
        let expected = NSPredicate { _, _ in
            FileManager.default.fileExists(atPath: root.appending(path: "Arrival (2016).mkv").path)
        }
        expectation(for: expected, evaluatedWith: nil)
        waitForExpectations(timeout: 10)
        XCTAssertEqual(try Data(contentsOf: root.appending(path: "Arrival (2016).mkv")), movieBytes)
        XCTAssertEqual(try Data(contentsOf: root.appending(path: "Arrival (2016).en.forced.srt")), subtitleBytes)
        let history = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'history-' ")).firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        history.click()
        XCTAssertTrue(metadataSource.waitForExistence(timeout: 5))
        metadataSource.click()
        XCTAssertTrue(app.staticTexts["Recorded Metadata Source"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Manual Metadata"].exists)
        let recordedMetadata = XCTAttachment(screenshot: app.windows["workspace"].screenshot())
        recordedMetadata.name = "Retained metadata in completed History"
        recordedMetadata.lifetime = .keepAlways
        add(recordedMetadata)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "frozenMetadataEvidence").firstMatch.waitForNonExistence(timeout: 5))
        let undo = app.buttons["reviewUndo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        undo.click()
        XCTAssertTrue(rename.waitForExistence(timeout: 10))
        XCTAssertTrue(rename.isEnabled)
        rename.click()
        let restored = NSPredicate { _, _ in
            FileManager.default.fileExists(atPath: root.appending(path: original).path)
        }
        expectation(for: restored, evaluatedWith: nil)
        waitForExpectations(timeout: 10)
        XCTAssertEqual(try Data(contentsOf: root.appending(path: original)), movieBytes)
        XCTAssertEqual(try Data(contentsOf: root.appending(path: subtitle)), subtitleBytes)
        XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath: root.path).contains { $0.hasPrefix(".reelfinch-") })
    }
}
