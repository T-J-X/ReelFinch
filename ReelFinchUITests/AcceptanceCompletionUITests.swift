import XCTest

@MainActor
final class AcceptanceCompletionUITests: XCTestCase {
    private func launch(session: String = UUID().uuidString, argumentDefaults: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        rejectUnexpectedUIInterruptions()
        let app = XCUIApplication()
        addTeardownBlock { @MainActor in
            if app.state != .notRunning { app.terminate() }
        }
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "--ui-testing", "--ui-test-session", session] + argumentDefaults
        app.launch()
        XCTAssertTrue(app.buttons["chooseFolder"].waitForExistence(timeout: 10))
        return app
    }

    func testManualQueueKeyboardNavigationRetainsSavedEpisodeFacts() throws {
        let names = ["Harbor.S01E01.mkv", "Harbor.S01E02.mkv"]
        let fixture = try AcceptanceFixture(names: names)
        defer { fixture.remove() }
        let app = launch()
        defer { app.terminate() }
        importFolder(fixture.root, in: app, expectedCount: names.count)
        selectRow(names[0], in: app)
        let edit = element("workspaceEditMetadata", in: app)
        waitUntilEnabled(edit)
        edit.click()
        assertText("File 1 of 2", at: "manualQueuePosition", in: app)
        fill([("manualTitle", "Harbor Stories"), ("manualYear", "2024"),
              ("manualSeason", "1"), ("manualEpisodes", "1"),
              ("manualEpisodeTitle", "Dawn")], in: app)
        waitUntilEnabled(element("saveMetadataNext", in: app))
        app.typeKey(.rightArrow, modifierFlags: [.command, .option])
        assertText("File 2 of 2", at: "manualQueuePosition", in: app)
        XCTAssertEqual(app.textFields["manualEpisodes"].value as? String, "2")
        fill([("manualTitle", "Harbor Stories"), ("manualYear", "2024"),
              ("manualSeason", "1"), ("manualEpisodeTitle", "Tide")], in: app)
        app.typeKey(.leftArrow, modifierFlags: [.command, .option])
        assertText("File 1 of 2", at: "manualQueuePosition", in: app)
        XCTAssertEqual(app.textFields["manualTitle"].value as? String, "Harbor Stories")
        XCTAssertEqual(app.textFields["manualEpisodes"].value as? String, "1")
        XCTAssertEqual(app.textFields["manualEpisodeTitle"].value as? String, "Dawn")
        app.typeKey(.rightArrow, modifierFlags: [.command, .option])
        assertText("File 2 of 2", at: "manualQueuePosition", in: app)
        XCTAssertEqual(app.textFields["manualEpisodeTitle"].value as? String, "Tide")
        replaceText(app.textFields["manualEpisodeTitle"], with: "Discard this unsaved edit")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(element("saveMetadata", in: app).waitForNonExistence(timeout: 5))

        openReview(in: app)
        let review = element("reviewTable", in: app)
        XCTAssertTrue(review.staticTexts["Harbor Stories - S01E01 - Dawn.mkv"].firstMatch.exists)
        XCTAssertTrue(review.staticTexts["Harbor Stories - S01E02 - Tide.mkv"].firstMatch.exists)
        attachWindow(app, name: "Saved episode queue after keyboard navigation and cancel")
        app.buttons["reviewBack"].click()
        try fixture.assertUnchanged()
    }

    func testBatchPerFileMusicCorrectionsPreserveOtherTrackAndResetReview() throws {
        let names = ["01 - Blue Hour.flac", "02 - Red Sky.flac"]
        let fixture = try AcceptanceFixture(names: names)
        defer { fixture.remove() }
        let app = launch()
        defer { app.terminate() }
        importFolder(fixture.root, in: app, expectedCount: names.count)
        for (index, name) in names.enumerated() {
            editMetadata(for: name, fields: [
                ("manualTitle", index == 0 ? "Blue Hour" : "Red Sky"),
                ("manualArtist", "Harbor Lights"), ("manualAlbumArtist", "Harbor Lights"),
                ("manualAlbum", "Before the Batch"), ("manualTrack", String(index + 1)),
                ("manualDisc", "1"), ("manualDiscCount", "1"), ("manualYear", "2024")
            ], in: app)
        }
        selectRow(names[0], in: app)
        app.typeKey("a", modifierFlags: .command)
        let batch = element("workspaceBatchMetadata", in: app)
        waitUntilEnabled(batch)
        app.typeKey("e", modifierFlags: [.command, .shift])
        XCTAssertTrue(element("batchMetadataTable", in: app).waitForExistence(timeout: 10))
        selectSegment("Set", in: "batchMode-album", app: app)
        replaceText(app.textFields["batchValue-album"], with: "Night Signals")
        let batchTable = element("batchMetadataTable", in: app)
        waitUntilEnabled(batchTable)
        batchTable.staticTexts[names[0]].firstMatch.click()
        waitUntilEnabled(element("batchCorrectFile", in: app))
        app.buttons["batchCorrectFile"].click()
        replaceText(app.textFields["batchIndividualTrack"], with: "3")
        let reviewed = element("batchMetadataReviewed", in: app)
        waitUntilEnabled(reviewed)
        reviewed.click()
        waitUntilEnabled(element("confirmBatchMetadata", in: app))
        replaceText(app.textFields["batchIndividualTitle"], with: "Blue Dawn")
        waitForValue("0", on: reviewed)
        waitUntilEnabled(element("confirmBatchMetadata", in: app), false)
        waitUntilEnabled(batchTable)
        batchTable.staticTexts[names[1]].firstMatch.click()
        waitForValue("2", on: app.textFields["batchIndividualTrack"])
        waitForValue("Red Sky", on: app.textFields["batchIndividualTitle"])
        waitUntilEnabled(batchTable)
        batchTable.staticTexts[names[0]].firstMatch.click()
        waitForValue("3", on: app.textFields["batchIndividualTrack"])
        waitForValue("Blue Dawn", on: app.textFields["batchIndividualTitle"])
        waitUntilEnabled(reviewed)
        reviewed.click()
        let confirm = element("confirmBatchMetadata", in: app)
        waitUntilEnabled(confirm)
        confirm.click()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
        for (index, name) in names.enumerated() {
            selectRow(name, in: app)
            waitUntilEnabled(element("workspaceEditMetadata", in: app))
            app.buttons["workspaceEditMetadata"].click()
            XCTAssertEqual(app.textFields["manualTrack"].value as? String, index == 0 ? "3" : "2")
            XCTAssertEqual(app.textFields["manualTitle"].value as? String, index == 0 ? "Blue Dawn" : "Red Sky")
            XCTAssertEqual(app.textFields["manualAlbum"].value as? String, "Night Signals")
            XCTAssertEqual(app.textFields["manualDisc"].value as? String, "1")
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(element("saveMetadata", in: app).waitForNonExistence(timeout: 5))
        }
        selectMenuItem("Plex", from: "namingPresetMenu", in: app)
        openReview(in: app)
        let review = element("reviewTable", in: app)
        XCTAssertTrue(review.staticTexts["03 - Blue Dawn.flac"].firstMatch.exists)
        XCTAssertTrue(review.staticTexts["02 - Red Sky.flac"].firstMatch.exists)
        attachWindow(app, name: "Per-file music corrections with shared album and preserved track")
        app.buttons["reviewBack"].click()
        try fixture.assertUnchanged()
    }

    func testSearchAndFacetsPreserveSelectionAndInclusionAcrossPreview() throws {
        let names = ["Arrival.2016.mkv", "Harbor.S01E02.mkv", "03 - Blue Hour.flac"]
        let fixture = try AcceptanceFixture(names: names)
        defer { fixture.remove() }
        let app = launch()
        defer { app.terminate() }
        importFolder(fixture.root, in: app, expectedCount: names.count)
        selectRow(names[1], in: app)
        app.menuBars.menuBarItems["Library"].click()
        app.menuItems["Exclude Selected Files"].click()
        assertText("3 of 3 shown · 2 included", at: "libraryFilterSummary", in: app)
        selectMenuItem("Music", from: "libraryMediaFilter", in: app)
        assertText("1 of 3 shown · 2 included", at: "libraryFilterSummary", in: app)
        assertText("1 included file is hidden", at: "hiddenIncludedFiles", in: app, contains: true)
        assertSelectedName(names[1], in: app)
        let search = app.searchFields.firstMatch
        replaceText(search, with: "No matching synthetic file")
        assertText("0 of 3 shown · 2 included", at: "libraryFilterSummary", in: app)
        assertSelectedName(names[1], in: app)
        app.buttons["resetLibraryFilters"].click()
        assertText("3 of 3 shown · 2 included", at: "libraryFilterSummary", in: app)
        XCTAssertEqual(search.value as? String, "")
        for (index, name) in names.enumerated() {
            XCTAssertEqual(String(describing: app.checkBoxes["Include \(name)"].value ?? ""), index == 1 ? "0" : "1")
        }
        selectMenuItem("Excluded", from: "libraryInclusionFilter", in: app)
        assertText("1 of 3 shown · 2 included", at: "libraryFilterSummary", in: app)
        assertSelectedName(names[1], in: app)
        waitUntilEnabled(element("previewNames", in: app))
        app.typeKey("p", modifierFlags: [.command, .shift])
        let preview = element("namePreviewTable", in: app)
        XCTAssertTrue(preview.waitForExistence(timeout: 10))
        XCTAssertTrue(preview.staticTexts[names[0]].firstMatch.exists)
        XCTAssertTrue(preview.staticTexts[names[2]].firstMatch.exists)
        XCTAssertFalse(preview.staticTexts[names[1]].firstMatch.exists,
                       "Selected excluded files must not enter the included-file preview")
        app.buttons["closeNamePreview"].click()
        XCTAssertTrue(preview.waitForNonExistence(timeout: 5))
        assertText("1 of 3 shown · 2 included", at: "libraryFilterSummary", in: app)
        assertSelectedName(names[1], in: app)
        try fixture.assertUnchanged()
    }

    func testCustomTemplateReplacementCancelAndConfirmRetainMetadata() throws {
        let name = "Arrival.2016.1080p.mkv"
        let fixture = try AcceptanceFixture(names: [name])
        defer { fixture.remove() }
        let app = launch()
        defer { app.terminate() }
        importFolder(fixture.root, in: app, expectedCount: 1)
        editMetadata(for: name, fields: [("manualTitle", "Arrival"), ("manualYear", "2016")], in: app)
        app.buttons["workspaceNamingSettings"].click()
        let custom = "Reviewed - {title} ({year})"
        replaceText(app.textFields["movieTemplate"], with: custom)
        assertValue("Custom", at: "namingPreset", in: app)
        selectMenuItem("Plex", from: "namingPreset", in: app)
        let cancel = element("cancelNamingPresetReplacement", in: app)
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.click()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.textFields["movieTemplate"].value as? String, custom)
        assertValue("Custom", at: "namingPreset", in: app)
        app.typeKey("w", modifierFlags: .command)
        openReview(in: app)
        XCTAssertTrue(element("reviewTable", in: app).staticTexts["Reviewed - Arrival (2016).mkv"].firstMatch.exists)
        app.buttons["reviewBack"].click()
        selectMenuItem("Jellyfin", from: "namingPresetMenu", in: app)
        let replace = element("confirmNamingPresetReplacement", in: app)
        XCTAssertTrue(replace.waitForExistence(timeout: 5))
        replace.click()
        XCTAssertTrue(replace.waitForNonExistence(timeout: 5))
        openReview(in: app)
        XCTAssertTrue(element("reviewTable", in: app).staticTexts["Arrival (2016).mkv"].firstMatch.exists)
        app.buttons["reviewBack"].click()
        selectRow(name, in: app)
        app.buttons["workspaceEditMetadata"].click()
        XCTAssertEqual(app.textFields["manualTitle"].value as? String, "Arrival")
        XCTAssertEqual(app.textFields["manualYear"].value as? String, "2016")
        app.typeKey(.escape, modifierFlags: [])
        try fixture.assertUnchanged()
    }

    func testDestinationSearchKeepsChosenRouteAndPreviewReadOnly() throws {
        let name = "Arrival.2016.1080p.mkv"
        let fixture = try AcceptanceFixture(names: [name], destinationChildren: ["Movies", "Films", "Music"])
        defer { fixture.remove() }
        let app = launch()
        defer { app.terminate() }
        importFolder(fixture.root, in: app, expectedCount: 1)
        editMetadata(for: name, fields: [("manualTitle", "Arrival"), ("manualYear", "2016")], in: app)
        app.buttons["chooseDestination"].click()
        waitUntilEnabled(element("destinationChooseFolder", in: app))
        app.buttons["destinationChooseFolder"].click()
        chooseFolder(try XCTUnwrap(fixture.destination), in: app)
        selectMenuItem("Existing Category Folders", from: "destinationLayout", in: app)
        let save = element("saveDestination", in: app)
        waitUntilEnabled(save, false)
        let folders = element("destinationFolderList", in: app)
        let movies = folders.descendants(matching: .any).matching(
            NSPredicate(format: "value == %@", try XCTUnwrap(fixture.destination).appending(path: "Movies").path)).firstMatch
        XCTAssertTrue(movies.waitForExistence(timeout: 5))
        if !folders.isHittable {
            folders.hover()
        }
        movies.click()
        waitUntilEnabled(save)
        app.typeKey("f", modifierFlags: .command)
        let search = app.textFields["destinationFolderSearch"]
        replaceText(search, with: "Music")
        XCTAssertTrue(folders.staticTexts["Current Choice Outside Search"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(movies.exists, "The selected Movies folder stays pinned while searching Music")
        waitUntilEnabled(save)
        replaceText(search, with: "No matching synthetic folder")
        let noMatchesPrefix = "No checked folders match this search"
        let noMatches = folders.staticTexts.matching(NSPredicate(
            format: "label BEGINSWITH %@ OR value BEGINSWITH %@", noMatchesPrefix, noMatchesPrefix)).firstMatch
        XCTAssertTrue(noMatches.waitForExistence(timeout: 5))
        XCTAssertTrue(staticText(noMatches)?.hasPrefix(noMatchesPrefix) == true)
        waitUntilEnabled(save)
        save.click()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))
        openReview(in: app)
        let row = element("reviewTable", in: app).staticTexts[name].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.click()
        let comparison = element("reviewComparison", in: app)
        assertExactText(try XCTUnwrap(fixture.destination).appending(path: "Movies/Arrival (2016).mkv").path,
                        on: comparison.staticTexts["newComparisonPath"])
        app.buttons["reviewBack"].click()
        try fixture.assertUnchanged()
    }

    func testDuplicateBasenameManualQueueKeepsExactSourcePathsAndReviewBindings() throws {
        let fixture = try DuplicateBasenameFixture(fileExtension: "mkv")
        defer { fixture.remove() }
        let app = launch()
        defer { app.terminate() }
        waitForValue("1", on: app.checkBoxes["Include Subfolders"])
        importFolder(fixture.root, in: app, expectedCount: 2)
        let sourcePaths = Set(fixture.mediaURLs.map(\.path))
        let rowIDs = try discoverWorkspaceRows(by: sourcePaths, in: app)
        let firstPath = fixture.mediaURLs[0].path
        let secondPath = fixture.mediaURLs[1].path
        let titles = [firstPath: "North Harbor", secondPath: "South Harbor"]
        let years = [firstPath: "2024", secondPath: "2025"]
        let firstRow = element("libraryTable", in: app).outlineRows
            .containing(.checkBox, identifier: try XCTUnwrap(rowIDs[firstPath])).firstMatch
        XCTAssertTrue(firstRow.waitForExistence(timeout: 5))
        clickRow(firstRow)
        requireExactText(firstPath, on: element("workspaceComparison", in: app).staticTexts["currentComparisonPath"])
        let edit = element("workspaceEditMetadata", in: app)
        waitUntilEnabled(edit)
        edit.click()
        requireExactText(firstPath, on: element("manualSourcePath", in: app))
        fillIdentified([("manualTitle", try XCTUnwrap(titles[firstPath])),
                        ("manualYear", try XCTUnwrap(years[firstPath]))],
                       sourcePath: firstPath, sourceIdentifier: "manualSourcePath", in: app)

        // Queue order need not match the table's order. Follow the available neighbor,
        // and use its full path to prove which UUID-backed file was opened.
        let next = element("saveMetadataNext", in: app)
        let previous = element("saveMetadataPrevious", in: app)
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertTrue(previous.waitForExistence(timeout: 5))
        XCTAssertNotEqual(next.isEnabled, previous.isEnabled)
        let forward = next.isEnabled ? next : previous
        let backward = next.isEnabled ? previous : next
        forward.click()
        requireExactText(secondPath, on: element("manualSourcePath", in: app))
        fillIdentified([("manualTitle", try XCTUnwrap(titles[secondPath])),
                        ("manualYear", try XCTUnwrap(years[secondPath]))],
                       sourcePath: secondPath, sourceIdentifier: "manualSourcePath", in: app)
        waitUntilEnabled(backward)
        backward.click()
        requireExactText(firstPath, on: element("manualSourcePath", in: app))
        waitForValue(try XCTUnwrap(titles[firstPath]), on: app.textFields["manualTitle"])
        waitForValue(try XCTUnwrap(years[firstPath]), on: app.textFields["manualYear"])
        waitUntilEnabled(forward)
        forward.click()
        requireExactText(secondPath, on: element("manualSourcePath", in: app))
        waitForValue(try XCTUnwrap(titles[secondPath]), on: app.textFields["manualTitle"])
        waitForValue(try XCTUnwrap(years[secondPath]), on: app.textFields["manualYear"])
        let save = element("saveMetadata", in: app)
        waitUntilEnabled(save)
        save.click()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))
        try fixture.assertUnchanged()

        openReview(in: app)
        try assertDuplicateReview(fixture, proposedNames: [
            "North Harbor (2024).mkv", "South Harbor (2025).mkv"
        ], in: app)
        attachWindow(app, name: "Duplicate movie basenames retain exact queue and frozen paths")
        app.buttons["reviewBack"].click()
        XCTAssertTrue(element("renameFiles", in: app).waitForNonExistence(timeout: 5))
        try fixture.assertUnchanged()
    }

    func testDualRailKeepsDuplicateSourcesPairedThroughNavigationEditsAndReview() throws {
        let fixture = try DuplicateBasenameFixture(fileExtension: "mkv")
        defer { fixture.remove() }
        let app = launch()
        defer { app.terminate() }
        importFolder(fixture.root, in: app, expectedCount: 2)

        // Both labels are clip.mkv. Bind the controls to the file identities discovered
        // in the standard table before changing layouts, regardless of sort order.
        let first = fixture.mediaURLs[0]
        let second = fixture.mediaURLs[1]
        let rowIDs = try discoverWorkspaceRows(by: [first.path, second.path], in: app)
        let firstToggle = try XCTUnwrap(rowIDs[first.path])
        let firstID = String(firstToggle.dropFirst("include-".count))
        let secondID = String(try XCTUnwrap(rowIDs[second.path]).dropFirst("include-".count))
        let firstRow = element("libraryTable", in: app).outlineRows
            .containing(.checkBox, identifier: firstToggle).firstMatch
        clickRow(firstRow)
        requireExactText(first.path, on: element("workspaceComparison", in: app).staticTexts["currentComparisonPath"])
        selectSegment("Dual Rail", in: "libraryLayoutMode", app: app)
        assertDualRailPair(first, id: firstID, proposal: nil, in: app)

        let previous = element("bridgePreviousFile", in: app)
        let next = element("bridgeNextFile", in: app)
        XCTAssertTrue(previous.waitForExistence(timeout: 5))
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertNotEqual(previous.isEnabled, next.isEnabled)
        let toSecond = next.isEnabled ? next : previous
        let toFirst = next.isEnabled ? previous : next

        editDualRailFile(first, id: firstID, title: "North Harbor", year: "2024", in: app)
        assertDualRailPair(first, id: firstID, proposal: "North Harbor (2024).mkv", in: app)
        waitUntilEnabled(toSecond)
        toSecond.click()
        assertDualRailPair(second, id: secondID, proposal: nil, in: app)
        waitUntilEnabled(toSecond, false)
        editDualRailFile(second, id: secondID, title: "South Harbor", year: "2025", in: app)
        assertDualRailPair(second, id: secondID, proposal: "South Harbor (2025).mkv", in: app)

        waitUntilEnabled(toFirst)
        toFirst.click()
        assertDualRailPair(first, id: firstID, proposal: "North Harbor (2024).mkv", in: app)
        editDualRailFile(first, id: firstID, title: "North Pier", year: "2024", in: app)
        assertDualRailPair(first, id: firstID, proposal: "North Pier (2024).mkv", in: app)
        waitUntilEnabled(toSecond)
        toSecond.click()
        assertDualRailPair(second, id: secondID, proposal: "South Harbor (2025).mkv", in: app)

        // The match sheet must start from this file's saved title. Close without searching.
        let match = element("bridgeChooseMatch-\(secondID)", in: app)
        waitUntilEnabled(match)
        waitUntilHittable(match)
        match.click()
        let query = app.textFields["candidateSearch"]
        waitForValue("South Harbor", on: query)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(query.waitForNonExistence(timeout: 5))
        assertDualRailPair(second, id: secondID, proposal: "South Harbor (2025).mkv", in: app)
        try fixture.assertUnchanged()

        openReview(in: app)
        try assertDuplicateReview(fixture, proposedNames: [
            "North Pier (2024).mkv", "South Harbor (2025).mkv"
        ], in: app)
        app.buttons["reviewBack"].click()
        XCTAssertTrue(element("renameFiles", in: app).waitForNonExistence(timeout: 5))
        try fixture.assertUnchanged()
    }

    func testDuplicateBasenameBatchMusicCorrectionsKeepExactSourcePathsAndReviewBindings() throws {
        let fixture = try DuplicateBasenameFixture(fileExtension: "flac")
        defer { fixture.remove() }
        let app = launch()
        defer { app.terminate() }
        waitForValue("1", on: app.checkBoxes["Include Subfolders"])
        importFolder(fixture.root, in: app, expectedCount: 2)
        // An empty selection edits both included music files together.
        let batch = element("workspaceBatchMetadata", in: app)
        waitUntilEnabled(batch)
        batch.click()
        let table = element("batchMetadataTable", in: app)
        waitUntilEnabled(table)
        let rows = try discoverBatchRows(by: Set(fixture.mediaURLs.map(\.path)), in: app)
        let sharedSourcePath = fixture.mediaURLs[0].path
        let sharedRow = try XCTUnwrap(rows[sharedSourcePath])
        clickRow(sharedRow)
        requireExactText(sharedSourcePath, on: element("batchComparisonSourcePath", in: app))
        for (field, value) in [("artist", "Harbor Lights"), ("album", "Night Signals"),
                               ("albumArtist", "Harbor Lights"), ("year", "2024"),
                               ("disc", "1"), ("discCount", "1")] {
            requireExactText(sharedSourcePath, on: element("batchComparisonSourcePath", in: app))
            selectSegment("Set", in: "batchMode-\(field)", app: app)
            requireExactText(sharedSourcePath, on: element("batchComparisonSourcePath", in: app))
            replaceText(app.textFields["batchValue-\(field)"], with: value)
            let updating = app.staticTexts["Updating metadata review…"]
            if updating.waitForExistence(timeout: 1) {
                _ = updating.waitForNonExistence(timeout: 10)
            }
            waitUntilEnabled(table)
        }
        selectSegment("Per File", in: "batchEditorMode", app: app)
        let titles = ["Blue Hour", "Red Sky"]
        let tracks = ["3", "7"]
        for (index, url) in fixture.mediaURLs.enumerated() {
            waitUntilEnabled(table)
            let row = try XCTUnwrap(rows[url.path])
            clickRow(row)
            requireExactText(url.path, on: element("batchComparisonSourcePath", in: app))
            requireExactText(url.path, on: element("batchIndividualSourcePath", in: app))
            fillIdentified([("batchIndividualTitle", titles[index]), ("batchIndividualTrack", tracks[index])],
                           sourcePath: url.path, sourceIdentifier: "batchIndividualSourcePath",
                           comparisonIdentifier: "batchComparisonSourcePath", in: app)
            waitUntilEnabled(table)
        }
        // Revisit each bound row after regeneration to prove corrections stayed with its UUID.
        for (index, url) in fixture.mediaURLs.enumerated() {
            waitUntilEnabled(table)
            let row = try XCTUnwrap(rows[url.path])
            clickRow(row)
            requireExactText(url.path, on: element("batchComparisonSourcePath", in: app))
            requireExactText(url.path, on: element("batchIndividualSourcePath", in: app))
            waitForValue(titles[index], on: app.textFields["batchIndividualTitle"])
            waitForValue(tracks[index], on: app.textFields["batchIndividualTrack"])
        }
        let reviewed = element("batchMetadataReviewed", in: app)
        waitUntilEnabled(reviewed)
        reviewed.click()
        let confirm = element("confirmBatchMetadata", in: app)
        waitUntilEnabled(confirm)
        confirm.click()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
        try fixture.assertUnchanged()
        selectMenuItem("Plex", from: "namingPresetMenu", in: app)
        openReview(in: app)
        try assertDuplicateReview(fixture, proposedNames: ["03 - Blue Hour.flac", "07 - Red Sky.flac"], in: app)
        attachWindow(app, name: "Duplicate music basenames retain exact Per File and frozen paths")
        app.buttons["reviewBack"].click()
        XCTAssertTrue(element("renameFiles", in: app).waitForNonExistence(timeout: 5))
        try fixture.assertUnchanged()
    }

    func testArgumentInitializedDVDOrderDisplaysHonestlyAndUseAiredPersists() throws {
        let session = UUID().uuidString
        // Foundation argument defaults provide the unsupported initial value. This
        // does not claim acceptance of an initially persisted DVD preference.
        let app = launch(session: session, argumentDefaults: ["-provider", "tmdb", "-episodeOrder", "dvd"])
        defer { app.terminate() }
        assertValue("TMDb", at: "workspaceVideoProvider", in: app)
        assertText("TV order: DVD", at: "workspaceEpisodeOrder", in: app)
        app.typeKey(",", modifierFlags: .command)
        let providers = element("Providers", in: app)
        XCTAssertTrue(providers.waitForExistence(timeout: 5))
        providers.click()
        requireExactText("DVD", on: element("settingsEpisodeOrder", in: app))
        let useAired = element("settingsUseAiredOrder", in: app)
        waitUntilEnabled(useAired)
        XCTAssertTrue(useAired.isHittable)
        useAired.click()
        requireExactText("Aired", on: element("settingsEpisodeOrder", in: app))
        XCTAssertTrue(useAired.waitForNonExistence(timeout: 5))
        app.typeKey("w", modifierFlags: .command)
        assertText("TV order: Aired", at: "workspaceEpisodeOrder", in: app)
        app.terminate()

        let relaunched = launch(session: session)
        defer { relaunched.terminate() }
        assertValue("TMDb", at: "workspaceVideoProvider", in: relaunched)
        assertText("TV order: Aired", at: "workspaceEpisodeOrder", in: relaunched)
        relaunched.typeKey(",", modifierFlags: .command)
        let reopenedProviders = element("Providers", in: relaunched)
        XCTAssertTrue(reopenedProviders.waitForExistence(timeout: 5))
        reopenedProviders.click()
        requireExactText("Aired", on: element("settingsEpisodeOrder", in: relaunched))
        XCTAssertFalse(element("settingsUseAiredOrder", in: relaunched).exists)
        let scope = XCTAttachment(string: "Fresh UUID session; initial TMDb/DVD values supplied through Foundation argument defaults, followed by explicit Settings Use Aired and relaunch in the same session without those defaults. Verifies argument-initialized DVD presentation and persisted Aired recovery only; no initial persisted-DVD claim and no catalog requests.")
        scope.name = "Episode order scenario scope"
        scope.lifetime = .keepAlways
        add(scope)
    }

    func testNativeAccessibilityAuditEmptyWorkspaceAndAllSettingsTabs() throws {
        let app = launch()
        defer { app.terminate() }
        try audit(app, named: "Empty workspace accessibility")
        app.typeKey(",", modifierFlags: .command)
        for tab in ["General", "Appearance", "Providers", "Naming", "Privacy"] {
            let control = element(tab, in: app)
            XCTAssertTrue(control.waitForExistence(timeout: 5))
            control.click()
            try audit(app, named: "\(tab) Settings accessibility")
        }
    }

    func testNativeAccessibilityAuditSyntheticWorkspaceMetadataAndReview() throws {
        let name = "Arrival.2016.1080p.mkv"
        let fixture = try AcceptanceFixture(names: [name])
        defer { fixture.remove() }
        let app = launch()
        defer { app.terminate() }
        importFolder(fixture.root, in: app, expectedCount: 1)
        selectRow(name, in: app)
        try audit(app, named: "Synthetic selected workspace accessibility")
        app.buttons["workspaceEditMetadata"].click()
        fill([("manualTitle", "Arrival"), ("manualYear", "2016")], in: app)
        try audit(app, named: "Offline metadata editor accessibility")
        app.buttons["saveMetadata"].click()
        XCTAssertTrue(element("saveMetadata", in: app).waitForNonExistence(timeout: 5))
        openReview(in: app)
        try audit(app, named: "Frozen rename review accessibility")
        app.buttons["reviewBack"].click()
        try fixture.assertUnchanged()
    }

    func testPerformanceImportFilterAndPreviewFiveHundredSyntheticFiles() throws {
        let names = (1...500).map { String(format: "Synthetic.%04d.2024.mkv", $0) }
        let fixture = try AcceptanceFixture(names: names)
        defer { fixture.remove() }
        let app = launch()
        defer { app.terminate() }
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        options.invocationOptions = [.manuallyStart, .manuallyStop]
        measure(metrics: [XCTClockMetric(), XCTCPUMetric(application: app), XCTMemoryMetric(application: app)],
                options: options) {
            // Relaunch/setup are excluded. Each sample imports, filters, and previews the same bounded fixture.
            app.terminate()
            app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "--ui-testing", "--ui-test-session", UUID().uuidString]
            app.launch()
            XCTAssertTrue(app.buttons["chooseFolder"].waitForExistence(timeout: 10))
            app.buttons["chooseFolder"].click()
            prepareFolderPath(fixture.root, in: app)
            startMeasuring()
            app.windows["open-panel"].buttons["OKButton"].click()
            assertText("500 of 500 shown · 500 included", at: "libraryFilterSummary", in: app, timeout: 30)
            replaceText(app.searchFields.firstMatch, with: "Synthetic.0250")
            assertText("1 of 500 shown · 500 included", at: "libraryFilterSummary", in: app)
            app.buttons["resetLibraryFilters"].click()
            assertText("500 of 500 shown · 500 included", at: "libraryFilterSummary", in: app)
            waitUntilEnabled(element("previewNames", in: app))
            app.buttons["previewNames"].click()
            let preview = element("namePreviewTable", in: app)
            XCTAssertTrue(preview.waitForExistence(timeout: 30))
            waitUntilEnabled(preview)
            XCTAssertTrue(preview.staticTexts[names[0]].firstMatch.waitForExistence(timeout: 30),
                          "Preview readiness requires a generated fixture row")
            let proposedName = "Synthetic 0001 (2024).mkv"
            XCTAssertTrue(preview.staticTexts[proposedName].firstMatch.waitForExistence(timeout: 10))
            let comparison = element("namePreviewComparison", in: app)
            for (identifier, expected) in [
                ("currentComparisonName", names[0]),
                ("newComparisonName", proposedName),
                ("currentComparisonPath", fixture.root.appending(path: names[0]).path),
                ("newComparisonPath", fixture.root.appending(path: proposedName).path)
            ] {
                let control = comparison.staticTexts[identifier]
                XCTAssertTrue(control.waitForExistence(timeout: 5))
                waitForText(expected, on: control, timeout: 10)
                XCTAssertEqual(staticText(control), expected)
            }
            XCTAssertFalse(preview.staticTexts["Preview Unavailable"].firstMatch.exists,
                           "Name preview generation must succeed before measuring stops")
            XCTAssertTrue(app.staticTexts["500 included files"].firstMatch.exists)
            stopMeasuring()
            let comparisonDiagnostic = XCTAttachment(string: comparison.debugDescription)
            comparisonDiagnostic.name = "Actual 500-file preview comparison elements"
            comparisonDiagnostic.lifetime = .keepAlways
            add(comparisonDiagnostic)
            app.buttons["closeNamePreview"].click()
            XCTAssertTrue(preview.waitForNonExistence(timeout: 5))
        }
        try fixture.assertUnchanged()
        let context = XCTAttachment(string: "500 synthetic movies; 3 measured iterations plus XCTest warmup; clock, target-process CPU and memory metrics. Measures native folder import through filter/reset and read-only Preview Names readiness, including generated-row and exact name/path waits. No performance baseline or latency/frame-rate threshold was asserted.")
        context.name = "Performance scenario scope"
        context.lifetime = .keepAlways
        add(context)
    }

    private func requireExactText(_ expected: String, on control: XCUIElement,
                                  file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(control.waitForExistence(timeout: 10), file: file, line: line)
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@ OR value == %@", expected, expected), object: control)
        let result = XCTWaiter.wait(for: [expectation], timeout: 10)
        if result != .completed {
            let diagnostic = XCTAttachment(string: control.debugDescription)
            diagnostic.name = "Exact text mismatch: \(control.identifier)"
            diagnostic.lifetime = .keepAlways
            add(diagnostic)
        }
        XCTAssertEqual(result, .completed, file: file, line: line)
        let label = control.label
        let value = control.value as? String
        XCTAssertTrue(label == expected || value == expected,
                      "Expected exact text \(expected); actual label \(label), actual String value \(value ?? "<none>").",
                      file: file, line: line)
    }

    private func unmappedSourcePath(_ expectedPaths: Set<String>, on control: XCUIElement) throws -> String {
        XCTAssertTrue(control.waitForExistence(timeout: 10))
        let paths = Array(expectedPaths)
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label IN %@ OR value IN %@", argumentArray: [paths, paths]), object: control)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 10), .completed)
        let path = try XCTUnwrap(staticText(control), "The selected file must expose a real source path.")
        XCTAssertTrue(expectedPaths.contains(path), "Unexpected or already-mapped selected source path: \(path)")
        requireExactText(path, on: control)
        return path
    }

    private func clickRow(_ row: XCUIElement) {
        let label = row.staticTexts.firstMatch
        if label.waitForExistence(timeout: 5) {
            let expectation = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "isHittable == true"), object: label)
            if XCTWaiter.wait(for: [expectation], timeout: 5) == .completed {
                label.click()
                return
            }
        }
        row.click()
    }

    private func discoverWorkspaceRows(by expectedPaths: Set<String>, in app: XCUIApplication) throws -> [String: String] {
        let table = element("libraryTable", in: app)
        waitUntilEnabled(table)
        let rows = table.outlineRows.allElementsBoundByAccessibilityElement
        XCTAssertEqual(rows.count, expectedPaths.count)
        let currentPath = element("workspaceComparison", in: app).staticTexts["currentComparisonPath"]
        var rowIDs: [String: String] = [:]
        for row in rows {
            let toggles = row.checkBoxes.matching(NSPredicate(format: "identifier BEGINSWITH 'include-'"))
            XCTAssertEqual(toggles.count, 1)
            let toggle = toggles.firstMatch
            let identifier = toggle.identifier
            _ = try XCTUnwrap(UUID(uuidString: String(identifier.dropFirst("include-".count))),
                              "The workspace row must retain its UUID include identifier.")
            waitForValue("1", on: toggle)
            XCTAssertTrue(row.isHittable)
            clickRow(row)
            let path = try unmappedSourcePath(expectedPaths.subtracting(rowIDs.keys), on: currentPath)
            XCTAssertNil(rowIDs.updateValue(identifier, forKey: path))
            waitForValue("1", on: toggle)
        }
        XCTAssertEqual(Set(rowIDs.keys), expectedPaths)
        XCTAssertEqual(Set(rowIDs.values).count, expectedPaths.count)
        for (path, identifier) in rowIDs {
            let row = table.outlineRows.containing(.checkBox, identifier: identifier).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            XCTAssertTrue(row.isHittable)
            clickRow(row)
            requireExactText(path, on: currentPath)
        }
        return rowIDs
    }

    private func discoverBatchRows(by expectedPaths: Set<String>, in app: XCUIApplication) throws -> [String: XCUIElement] {
        let table = element("batchMetadataTable", in: app)
        waitUntilEnabled(table)
        let updating = app.staticTexts["Updating metadata review…"]
        if updating.waitForExistence(timeout: 2) {
            _ = updating.waitForNonExistence(timeout: 15)
        }
        let elements = table.outlineRows.allElementsBoundByAccessibilityElement
        XCTAssertEqual(elements.count, expectedPaths.count)
        let currentPath = element("batchComparisonSourcePath", in: app)
        var rows: [String: XCUIElement] = [:]
        for row in elements {
            clickRow(row)
            let path = try unmappedSourcePath(expectedPaths.subtracting(rows.keys), on: currentPath)
            XCTAssertNil(rows.updateValue(row, forKey: path))
        }
        XCTAssertEqual(Set(rows.keys), expectedPaths)
        for (path, row) in rows {
            clickRow(row)
            requireExactText(path, on: currentPath)
        }
        return rows
    }

    private func fillIdentified(_ fields: [(String, String)], sourcePath: String, sourceIdentifier: String,
                                comparisonIdentifier: String? = nil, in app: XCUIApplication) {
        for (identifier, value) in fields {
            requireExactText(sourcePath, on: element(sourceIdentifier, in: app))
            if let comparisonIdentifier {
                requireExactText(sourcePath, on: element(comparisonIdentifier, in: app))
            }
            replaceText(app.textFields[identifier], with: value)
        }
    }

    private func assertDualRailPair(_ source: URL, id: String, proposal: String?, in app: XCUIApplication) {
        let comparison = element("workspaceComparison", in: app)
        requireExactText(source.path, on: comparison.staticTexts["currentComparisonPath"])
        requireExactText(source.lastPathComponent, on: element("bridgeSource-\(id)", in: app))
        requireExactText(proposal ?? "No Proposal", on: element("bridgeProposal-\(id)", in: app))
        waitForValue("1", on: element("bridgeInclude-\(id)", in: app))
        if let proposal {
            requireExactText(proposal, on: comparison.staticTexts["newComparisonName"])
            let destination = source.deletingLastPathComponent().appending(path: proposal)
            requireExactText(destination.path, on: comparison.staticTexts["newComparisonPath"])
        }
    }

    private func editDualRailFile(_ source: URL, id: String, title: String, year: String, in app: XCUIApplication) {
        let edit = element("editRow-\(id)", in: app)
        waitUntilEnabled(edit)
        waitUntilHittable(edit)
        edit.click()
        fillIdentified([("manualTitle", title), ("manualYear", year)],
                       sourcePath: source.path, sourceIdentifier: "manualSourcePath", in: app)
        let save = element("saveMetadata", in: app)
        waitUntilEnabled(save)
        save.click()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))
    }

    private func assertDuplicateReview(_ fixture: DuplicateBasenameFixture, proposedNames: [String],
                                       in app: XCUIApplication) throws {
        XCTAssertEqual(proposedNames.count, fixture.mediaURLs.count)
        let table = element("reviewTable", in: app)
        let rows = table.outlineRows.allElementsBoundByAccessibilityElement
        XCTAssertEqual(rows.count, fixture.mediaURLs.count)
        let comparison = element("reviewComparison", in: app)
        for (index, source) in fixture.mediaURLs.enumerated() {
            let matchingRows = rows.filter { row in
                row.staticTexts.matching(NSPredicate(format: "label == %@ OR value == %@", source.path, source.path)).firstMatch.exists
            }
            XCTAssertEqual(matchingRows.count, 1, "Each duplicate filename must retain a unique frozen source path.")
            let targetRow = matchingRows[0]
            let changeCell = targetRow.cells.element(boundBy: 2)
            if changeCell.waitForExistence(timeout: 2) && changeCell.isHittable {
                changeCell.click()
            } else {
                targetRow.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).click()
            }
            requireExactText(source.path, on: comparison.staticTexts["currentComparisonPath"])
            requireExactText(source.lastPathComponent, on: comparison.staticTexts["currentComparisonName"])
            requireExactText(proposedNames[index], on: comparison.staticTexts["newComparisonName"])
            let target = source.deletingLastPathComponent().appending(path: proposedNames[index])
            requireExactText(target.path, on: comparison.staticTexts["newComparisonPath"])
            XCTAssertLessThan(comparison.staticTexts["currentComparisonName"].frame.minX,
                              comparison.staticTexts["newComparisonName"].frame.minX)
            XCTAssertFalse(FileManager.default.fileExists(atPath: target.path),
                           "Frozen review must not write the proposed filename.")
        }
        try fixture.assertUnchanged()
    }

    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func waitUntilEnabled(_ control: XCUIElement, _ enabled: Bool = true) {
        XCTAssertTrue(control.waitForExistence(timeout: 15))
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "enabled == %@", NSNumber(value: enabled)), object: control)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 15), .completed)
    }

    private func waitUntilHittable(_ control: XCUIElement, timeout: TimeInterval = 15) {
        XCTAssertTrue(control.waitForExistence(timeout: timeout))
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isHittable == true"), object: control)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: timeout), .completed)
    }

    private func waitForValue(_ value: String, on control: XCUIElement) {
        XCTAssertTrue(control.waitForExistence(timeout: 5))
        let predicate: NSPredicate
        if let numericValue = Int(value) {
            predicate = NSPredicate(format: "value == %@ OR value == %@", value, NSNumber(value: numericValue))
        } else {
            predicate = NSPredicate(format: "value == %@", value)
        }
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: control)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 10), .completed)
    }

    private func assertText(_ expected: String, at identifier: String, in app: XCUIApplication,
                            contains: Bool = false, timeout: TimeInterval = 10) {
        let control = element(identifier, in: app)
        XCTAssertTrue(control.waitForExistence(timeout: timeout))
        waitForText(expected, on: control, contains: contains, timeout: timeout)
        let actual = staticText(control)
        if contains {
            XCTAssertTrue(actual?.contains(expected) == true)
        } else {
            XCTAssertEqual(actual, expected)
        }
    }

    private func waitForText(_ expected: String, on control: XCUIElement,
                             contains: Bool = false, timeout: TimeInterval = 10) {
        let predicate = NSPredicate(format: contains
            ? "label CONTAINS %@ OR value CONTAINS %@"
            : "label == %@ OR value == %@", expected, expected)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: control)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: timeout), .completed)
    }

    private func staticText(_ control: XCUIElement) -> String? {
        let label = control.label
        if !label.isEmpty { return label }
        guard let value = control.value as? String, !value.isEmpty else { return nil }
        return value
    }

    private func assertExactText(_ expected: String, on control: XCUIElement,
                                 _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(control.waitForExistence(timeout: 5), file: file, line: line)
        let diagnostic = XCTAttachment(string: control.debugDescription)
        diagnostic.name = "Actual text element: \(control.identifier)"
        diagnostic.lifetime = .keepAlways
        add(diagnostic)
        XCTAssertEqual(staticText(control), expected, message, file: file, line: line)
    }

    private func assertValue(_ expected: String, at identifier: String, in app: XCUIApplication) {
        let control = element(identifier, in: app)
        XCTAssertTrue(control.waitForExistence(timeout: 5))
        XCTAssertEqual(control.value as? String, expected)
    }

    private func replaceText(_ field: XCUIElement, with value: String) {
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        if !field.isHittable {
            field.hover()
        }
        XCTAssertTrue(field.isEnabled)
        field.click()
        field.typeKey("a", modifierFlags: .command)
        field.typeText(value)
        // End editing so validation and debounced snapshots see the final value.
        field.typeKey(.tab, modifierFlags: [])
    }

    private func fill(_ fields: [(String, String)], in app: XCUIApplication) {
        for (identifier, value) in fields { replaceText(app.textFields[identifier], with: value) }
    }

    private func prepareFolderPath(_ folder: URL, in app: XCUIApplication) {
        let panel = app.windows["open-panel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        app.typeKey("g", modifierFlags: [.command, .shift])
        let field = panel.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText(folder.path + "\n")
        waitUntilEnabled(panel.buttons["OKButton"])
    }

    private func chooseFolder(_ folder: URL, in app: XCUIApplication) {
        prepareFolderPath(folder, in: app)
        let panel = app.windows["open-panel"]
        panel.buttons["OKButton"].click()
        XCTAssertTrue(panel.waitForNonExistence(timeout: 10))
    }

    private func importFolder(_ folder: URL, in app: XCUIApplication, expectedCount: Int) {
        app.buttons["chooseFolder"].click()
        chooseFolder(folder, in: app)
        assertText("\(expectedCount) of \(expectedCount) shown · \(expectedCount) included",
                   at: "libraryFilterSummary", in: app, timeout: 20)
    }

    private func selectRow(_ name: String, in app: XCUIApplication) {
        let table = element("libraryTable", in: app)
        XCTAssertTrue(table.waitForExistence(timeout: 10))
        let row = table.staticTexts[name].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        let edit = element("workspaceEditMetadata", in: app)
        for _ in 0..<5 {
            row.click()
            if edit.waitForExistence(timeout: 1) && edit.isEnabled {
                return
            }
        }
    }

    private func assertSelectedName(_ name: String, in app: XCUIApplication) {
        let current = element("workspaceComparison", in: app).staticTexts["currentComparisonName"]
        assertExactText(name, on: current, "Filtering must preserve the selected file's identity")
    }

    private func editMetadata(for name: String, fields: [(String, String)], in app: XCUIApplication) {
        selectRow(name, in: app)
        let edit = element("workspaceEditMetadata", in: app)
        waitUntilEnabled(edit)
        edit.click()
        fill(fields, in: app)
        let save = element("saveMetadata", in: app)
        waitUntilEnabled(save)
        save.click()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))
    }

    private func selectSegment(_ title: String, in identifier: String, app: XCUIApplication) {
        let picker = element(identifier, in: app)
        if picker.waitForExistence(timeout: 5) {
            let segment = picker.descendants(matching: .any).matching(NSPredicate(format: "label == %@", title)).firstMatch
            if segment.waitForExistence(timeout: 5) {
                if !segment.isHittable {
                    picker.hover()
                }
                segment.click()
                return
            }
        }
        let directSegment = app.radioButtons[title]
        XCTAssertTrue(directSegment.waitForExistence(timeout: 5))
        if !directSegment.isHittable {
            directSegment.hover()
        }
        directSegment.click()
    }

    private func selectMenuItem(_ title: String, from identifier: String, in app: XCUIApplication) {
        let picker = element(identifier, in: app)
        waitUntilEnabled(picker)
        if !picker.isHittable {
            picker.hover()
        }
        picker.click()
        let item = app.menuItems[title]
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        XCTAssertTrue(item.isEnabled)
        XCTAssertTrue(item.isHittable)
        item.click()
    }

    private func openReview(in app: XCUIApplication) {
        let review = element("reviewChanges", in: app)
        waitUntilEnabled(review)
        review.click()
        waitUntilEnabled(element("renameFiles", in: app))
    }

    private func audit(_ app: XCUIApplication, named name: String) throws {
        let screenshot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
        // Selected SDK declares these six categories on macOS. No issue handler suppresses failures.
        try app.performAccessibilityAudit(for: [.contrast, .elementDetection, .hitRegion,
            .sufficientElementDescription, .action, .parentChild])
    }

    private func attachWindow(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.windows["workspace"].screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

private struct AcceptanceFixture {
    let root: URL
    let destination: URL?
    let contents: [String: Data]
    let identities: [String: AcceptanceFileIdentity]
    let destinationChildren: [String]

    init(names: [String], destinationChildren: [String] = []) throws {
        let session = UUID().uuidString
        let base = FileManager.default.temporaryDirectory
            .appending(path: "ReelFinch-Acceptance-\(session)", directoryHint: .isDirectory)
            .resolvingSymlinksInPath()
        root = base.appending(path: "Source", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var payloads: [String: Data] = [:]
        var fileIdentities: [String: AcceptanceFileIdentity] = [:]
        for name in names {
            let url = root.appending(path: name)
            let bytes = Data("Disposable ReelFinch acceptance fixture \(session): \(name)\n".utf8)
            try bytes.write(to: url, options: .withoutOverwriting)
            payloads[name] = bytes
            fileIdentities[name] = try AcceptanceFileIdentity(url)
        }
        contents = payloads
        identities = fileIdentities
        self.destinationChildren = destinationChildren
        if destinationChildren.isEmpty {
            destination = nil
        } else {
            let target = base.appending(path: "Destination", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
            for child in destinationChildren {
                try FileManager.default.createDirectory(at: target.appending(path: child, directoryHint: .isDirectory),
                                                        withIntermediateDirectories: false)
            }
            destination = target
        }
    }

    func assertUnchanged() throws {
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: root.path)), Set(contents.keys))
        for (name, bytes) in contents {
            let url = root.appending(path: name)
            XCTAssertEqual(try Data(contentsOf: url), bytes)
            XCTAssertEqual(try AcceptanceFileIdentity(url), identities[name])
        }
        if let destination {
            XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: destination.path)), Set(destinationChildren))
            for child in destinationChildren {
                XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: destination.appending(path: child).path).isEmpty)
            }
        }
    }

    func remove() {
        try? FileManager.default.removeItem(at: root.deletingLastPathComponent())
    }
}

private struct DuplicateBasenameFixture {
    let root: URL
    let mediaURLs: [URL]
    private let base: URL
    private let contents: [String: Data]
    private let identities: [String: AcceptanceFileIdentity]
    private let directoryIdentities: [String: AcceptanceFileIdentity]
    private let namespaces: [String: Set<String>]

    init(fileExtension: String) throws {
        let session = UUID().uuidString
        base = FileManager.default.temporaryDirectory
            .appending(path: "ReelFinch-DuplicateBasenames-\(session)", directoryHint: .isDirectory)
            .resolvingSymlinksInPath()
        root = base.appending(path: "Source", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let source = root
        let leaf = "clip.\(fileExtension)"
        mediaURLs = ["A", "B"].map { source.appending(path: "\($0)/\(leaf)") }
        namespaces = ["": ["A", "B", "keep-root.txt"],
                      "A": [leaf, "keep-A.txt"], "B": [leaf, "keep-B.txt"]]
        for name in ["A", "B"] {
            try FileManager.default.createDirectory(at: source.appending(path: name), withIntermediateDirectories: false)
        }
        var payloads: [String: Data] = [:]
        var fileIdentities: [String: AcceptanceFileIdentity] = [:]
        for name in ["keep-root.txt", "A/\(leaf)", "A/keep-A.txt", "B/\(leaf)", "B/keep-B.txt"] {
            let url = source.appending(path: name)
            let bytes = Data("Disposable duplicate-basename fixture \(session): \(name)\n".utf8)
            try bytes.write(to: url, options: .withoutOverwriting)
            payloads[name] = bytes
            fileIdentities[name] = try AcceptanceFileIdentity(url)
        }
        contents = payloads
        identities = fileIdentities
        directoryIdentities = try Dictionary(uniqueKeysWithValues: ["", "A", "B"].map { name in
            let directory = name.isEmpty ? source : source.appending(path: name)
            return (name, try AcceptanceFileIdentity(directory))
        })
    }

    func assertUnchanged() throws {
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: base.path)), ["Source"])
        for (name, expected) in namespaces {
            let directory = name.isEmpty ? root : root.appending(path: name)
            XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: directory.path)), expected)
            XCTAssertEqual(try AcceptanceFileIdentity(directory), directoryIdentities[name])
        }
        for (name, bytes) in contents {
            let url = root.appending(path: name)
            XCTAssertEqual(try Data(contentsOf: url), bytes)
            XCTAssertEqual(try AcceptanceFileIdentity(url), identities[name])
        }
        XCTAssertNotEqual(contents["A/\(mediaURLs[0].lastPathComponent)"],
                          contents["B/\(mediaURLs[1].lastPathComponent)"])
    }

    func remove() { try? FileManager.default.removeItem(at: base) }
}

private struct AcceptanceFileIdentity: Equatable {
    let device: UInt64
    let inode: UInt64

    init(_ url: URL) throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        device = try XCTUnwrap(attributes[.systemNumber] as? NSNumber).uint64Value
        inode = try XCTUnwrap(attributes[.systemFileNumber] as? NSNumber).uint64Value
    }
}
