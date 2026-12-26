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

    func testLoadFilesRescanAndLibraryEditReviewOnlySelectedMovieAndSubtitle() throws {
        var source = try ImportFixture()
        defer { source.remove() }
        let sibling = "Other.2022.mkv"
        let added = "Later.2025.mkv"
        try source.add([movie, subtitle, sibling])
        let app = launch(session: source.session)
        defer { app.terminate() }

        // Start without a folder grant. The second panel must point at this file's parent.
        clickReady(app.buttons["chooseFiles"])
        enterPath(source.root.appending(path: movie).path, prompt: "Import Files", in: app)
        confirmPanel("Import Files", fixture: source, in: app)
        let grant = "Grant access to this containing folder. Only the imported media files and their associated sidecars will be included."
        XCTAssertTrue(app.windows["open-panel"].staticTexts.matching(exactText(grant)).firstMatch.waitForExistence(timeout: 10))
        confirmPanel("Choose Folder", fixture: source, in: app)
        assertInclusion([movie: true, sibling: false], in: app)
        let originalID = inclusionToggle(for: movie, in: app).identifier

        // A new visible primary makes this an observable rescan, even on very fast volumes.
        try source.add([added])
        clickReady(app.buttons["rescanFolder"])
        assertInclusion([movie: true, sibling: false, added: false], in: app)
        XCTAssertEqual(inclusionToggle(for: movie, in: app).identifier, originalID)
        editMovie(in: source, usingShortcut: false, app: app)
        clickReady(app.buttons["reviewChanges"])
        try assertFrozenReview(in: source, app: app)
        try source.assertContents()
        clickReady(app.buttons["reviewBack"])
        XCTAssertTrue(app.buttons["renameFiles"].waitForNonExistence(timeout: 5))
        assertInclusion([movie: true, sibling: false, added: false], in: app)
        try source.assertContents()
    }

    func testHistoryUndoKeepsAnotherActiveFolderAndItsExplicitExclusions() throws {
        var source = try ImportFixture()
        defer { source.remove() }
        try source.add([movie, subtitle])
        var active = try ImportFixture()
        defer { active.remove() }
        let retained = "Active.2023.mkv"
        let excluded = "Excluded.2020.mkv"
        try active.add([retained, excluded])
        let app = launch(session: source.session)
        defer { app.terminate() }

        loadFolder(source, in: app)
        assertInclusion([movie: true], in: app)
        editMovie(in: source, usingShortcut: true, app: app)
        clickReady(app.buttons["reviewChanges"])
        try assertFrozenReview(in: source, app: app)
        try source.assertContents()
        applyReviewedChanges(in: app)
        try source.assertContents(renamed: renames)

        loadFolder(active, in: app)
        assertInclusion([retained: true, excluded: true], in: app)
        clickReady(inclusionToggle(for: excluded, in: app))
        assertInclusion([retained: true, excluded: false], in: app)
        let retainedID = inclusionToggle(for: retained, in: app).identifier
        let history = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'history-'"))
        XCTAssertTrue(history.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(history.count, 1)
        clickReady(history.firstMatch)
        clickReady(app.buttons["reviewUndo"])
        try assertFrozenReview(in: source, undo: true, app: app)
        try source.assertContents(renamed: renames)
        try active.assertContents()
        applyReviewedChanges(in: app)

        // Undo should keep the second folder active while restoring the first.
        require(exactText(active.root.lastPathComponent), on: element("sourceFolderName", in: app))
        clickReady(element("filter-all", in: app))
        assertInclusion([retained: true, excluded: false], in: app)
        XCTAssertEqual(inclusionToggle(for: retained, in: app).identifier, retainedID)
        selectFile(retained, in: active, app: app)
        try source.assertContents()
        try active.assertContents()
    }

    private let movie = "Harbor.2021.1080p.mkv"
    private let subtitle = "Harbor.2021.1080p.en.forced.srt"
    private var renames: [String: String] {
        [movie: "North Pier (2024).mkv", subtitle: "North Pier (2024).en.forced.srt"]
    }

    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func exactText(_ text: String) -> NSPredicate {
        NSPredicate(format: "label == %@ OR value == %@", text, text)
    }

    private func require(_ predicate: NSPredicate, on control: XCUIElement,
                         file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(control.waitForExistence(timeout: 10), file: file, line: line)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: control)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 15), .completed, file: file, line: line)
    }

    private func clickReady(_ control: XCUIElement) {
        require(NSPredicate(format: "enabled == YES AND isHittable == YES"), on: control)
        control.click()
    }

    private func enterPath(_ path: String, prompt: String, in app: XCUIApplication) {
        let panel = app.windows["open-panel"]
        require(exactText(prompt), on: panel.buttons["OKButton"])
        XCTAssertFalse(panel.textFields.firstMatch.exists, "A path field should appear only after Go to Folder.")
        app.typeKey("g", modifierFlags: [.command, .shift])
        let field = panel.textFields.firstMatch
        clickReady(field)
        field.typeKey("a", modifierFlags: .command)
        field.typeText(path)
        require(NSPredicate(format: "value == %@", path), on: field)
        field.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
    }

    private func confirmPanel(_ prompt: String, fixture: ImportFixture, in app: XCUIApplication) {
        let panel = app.windows["open-panel"]
        let confirm = panel.buttons["OKButton"]
        require(exactText(prompt), on: confirm)
        // Require a unique child of this disposable directory before accepting a panel.
        let marker = panel.descendants(matching: .any).matching(exactText(fixture.marker)).firstMatch
        guard marker.waitForExistence(timeout: 10) else {
            XCTFail("The open panel did not expose the expected fixture marker. Nothing was confirmed.")
            return
        }
        clickReady(confirm)
        if prompt == "Choose Folder" {
            XCTAssertTrue(panel.waitForNonExistence(timeout: 10))
            require(exactText(fixture.root.lastPathComponent), on: element("sourceFolderName", in: app))
        }
    }

    private func loadFolder(_ fixture: ImportFixture, in app: XCUIApplication) {
        clickReady(app.buttons["chooseFolder"])
        enterPath(fixture.root.path + "/", prompt: "Choose Folder", in: app)
        confirmPanel("Choose Folder", fixture: fixture, in: app)
    }

    private func inclusionToggle(for name: String, in app: XCUIApplication) -> XCUIElement {
        let table = element("libraryTable", in: app)
        let row = table.outlineRows.containing(.staticText, identifier: name).firstMatch
        let toggle = row.checkBoxes.matching(NSPredicate(format: "identifier BEGINSWITH 'include-'")).firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertNotNil(UUID(uuidString: String(toggle.identifier.dropFirst("include-".count))))
        return toggle
    }

    private func assertInclusion(_ expected: [String: Bool], in app: XCUIApplication) {
        let summary = "\(expected.count) of \(expected.count) shown · \(expected.values.filter { $0 }.count) included"
        require(exactText(summary), on: element("libraryFilterSummary", in: app))
        require(NSPredicate(format: "enabled == YES"), on: app.buttons["rescanFolder"])
        for (name, included) in expected {
            let value = included ? 1 : 0
            require(NSPredicate(format: "value == %@ OR value == %@", String(value), NSNumber(value: value)),
                    on: inclusionToggle(for: name, in: app))
        }
    }

    private func selectFile(_ name: String, in fixture: ImportFixture, app: XCUIApplication) {
        clickReady(element("libraryTable", in: app).staticTexts[name].firstMatch)
        let current = element("workspaceComparison", in: app).staticTexts["currentComparisonPath"]
        require(exactText(fixture.root.appending(path: name).path), on: current)
    }

    private func editMovie(in source: ImportFixture, usingShortcut: Bool, app: XCUIApplication) {
        selectFile(movie, in: source, app: app)
        if usingShortcut {
            app.typeKey("e", modifierFlags: [.command, .option])
        } else {
            clickReady(app.menuBars.menuBarItems["Library"])
            clickReady(app.menuItems["Edit Metadata…"])
        }
        let sourcePath = source.root.appending(path: movie).path
        for (id, value) in [("manualTitle", "North Pier"), ("manualYear", "2024")] {
            require(exactText(sourcePath), on: element("manualSourcePath", in: app))
            let field = app.textFields[id]
            clickReady(field)
            field.typeKey("a", modifierFlags: .command)
            field.typeText(value)
            field.typeKey(.tab, modifierFlags: [])
            require(NSPredicate(format: "value == %@", value), on: field)
        }
        clickReady(app.buttons["saveMetadata"])
        XCTAssertTrue(app.buttons["saveMetadata"].waitForNonExistence(timeout: 5))
        let proposal = element("workspaceComparison", in: app).staticTexts["newComparisonName"]
        require(exactText("North Pier (2024).mkv"), on: proposal)
    }

    private func assertFrozenReview(in source: ImportFixture, undo: Bool = false, app: XCUIApplication) throws {
        require(NSPredicate(format: "enabled == YES"), on: app.buttons["renameFiles"])
        let table = element("reviewTable", in: app)
        XCTAssertTrue(table.waitForExistence(timeout: 10))
        let rows = table.outlineRows.allElementsBoundByAccessibilityElement
        let comparison = element("reviewComparison", in: app)
        XCTAssertEqual(rows.count, renames.count)
        for (original, target) in renames {
            let before = source.root.appending(path: undo ? target : original)
            let after = source.root.appending(path: undo ? original : target)
            let matches = rows.filter { $0.staticTexts.matching(exactText(before.path)).firstMatch.exists }
            XCTAssertEqual(matches.count, 1)
            let row = try XCTUnwrap(matches.first)
            XCTAssertTrue(row.staticTexts.matching(exactText(after.path)).firstMatch.exists)
            XCTAssertTrue(row.staticTexts.matching(exactText(before.lastPathComponent)).firstMatch.exists)
            XCTAssertTrue(row.staticTexts.matching(exactText(after.lastPathComponent)).firstMatch.exists)
            let change = row.cells.element(boundBy: 2)
            if change.exists && change.isHittable {
                change.click()
            } else {
                clickReady(row)
            }
            require(exactText(before.path), on: comparison.staticTexts["currentComparisonPath"])
            require(exactText(after.path), on: comparison.staticTexts["newComparisonPath"])
            XCTAssertFalse(FileManager.default.fileExists(atPath: after.path))
        }
    }

    private func applyReviewedChanges(in app: XCUIApplication) {
        clickReady(app.buttons["renameFiles"])
        XCTAssertTrue(app.buttons["renameFiles"].waitForNonExistence(timeout: 10))
        require(NSPredicate(format: "enabled == YES"), on: app.buttons["rescanFolder"])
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

private struct ImportFixture {
    let session: String
    let root: URL
    let marker: String
    private var files: [String: FileEvidence] = [:]

    init() throws {
        session = UUID().uuidString
        root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appending(path: "ReelFinch-Import-\(session)", directoryHint: .isDirectory)
        marker = "Marker-\(session)"
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        try FileManager.default.createDirectory(at: root.appending(path: marker, directoryHint: .isDirectory),
                                                withIntermediateDirectories: false)
    }

    mutating func add(_ names: [String]) throws {
        for name in names {
            let url = root.appending(path: name)
            let bytes = Data("Synthetic ReelFinch import \(session) \(name)\n".utf8)
            try bytes.write(to: url, options: .withoutOverwriting)
            files[name] = try FileEvidence(url)
        }
    }

    func assertContents(renamed: [String: String] = [:]) throws {
        let expected = Set(files.keys.map { renamed[$0] ?? $0 }).union([marker])
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: root.path)), expected)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: root.appending(path: marker).path).isEmpty)
        for (name, evidence) in files {
            let current = root.appending(path: renamed[name] ?? name)
            XCTAssertEqual(try FileEvidence(current), evidence)
        }
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }

    private struct FileEvidence: Equatable {
        let device: UInt64
        let inode: UInt64
        let bytes: Data

        init(_ url: URL) throws {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            device = try XCTUnwrap(attributes[.systemNumber] as? NSNumber).uint64Value
            inode = try XCTUnwrap(attributes[.systemFileNumber] as? NSNumber).uint64Value
            bytes = try Data(contentsOf: url)
        }
    }
}
