import XCTest
import CryptoKit
import Darwin

@MainActor
final class AdditionalUITests: XCTestCase {
    private func launch(session: String = UUID().uuidString, fixture: Bool = false, appearance: String? = nil, interruptAfterFirstRename: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        rejectUnexpectedUIInterruptions()
        let app = XCUIApplication()
        addTeardownBlock { @MainActor in
            if app.state != .notRunning { app.terminate() }
        }
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "--ui-testing", "--ui-test-session", session]
        if fixture { app.launchArguments.append("--ui-fixture") }
        if let appearance { app.launchArguments += ["-AppleInterfaceStyle", appearance] }
        if interruptAfterFirstRename { app.launchArguments.append("--ui-interrupt-after-first-rename") }
        app.launch()
        XCTAssertTrue(app.buttons["chooseFolder"].waitForExistence(timeout: 10))
        return app
    }

    private func openProviderSettings(_ app: XCUIApplication) {
        app.typeKey(",", modifierFlags: .command)
        let tab = app.descendants(matching: .any).matching(identifier: "Providers").firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 5))
        tab.click()
        XCTAssertTrue(app.secureTextFields["tmdbToken"].waitForExistence(timeout: 5))
    }

    private func replaceText(_ field: XCUIElement, with value: String) {
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click()
        field.typeKey("a", modifierFlags: .command)
        field.typeText(value)
    }

    private func waitUntilEnabled(_ element: XCUIElement, _ enabled: Bool = true) {
        XCTAssertTrue(element.waitForExistence(timeout: 5))
        let condition = NSPredicate(format: "enabled == %@", NSNumber(value: enabled))
        let expectation = XCTNSPredicateExpectation(predicate: condition, object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed)
    }

    private func attachScreenshot(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.windows["workspace"].screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testIsolatedKeychainSaveRelaunchAndRemove() {
        let session = UUID().uuidString
        let app = launch(session: session)
        defer { app.terminate() }
        openProviderSettings(app)
        let remove = app.buttons["removeTMDbCredential"]
        waitUntilEnabled(remove, false)

        // This deliberately invalid token stays in this session's isolated Keychain service.
        replaceText(app.secureTextFields["tmdbToken"], with: "synthetic-ui-fixture-\(UUID().uuidString)")
        app.buttons["saveTMDbToken"].click()
        waitUntilEnabled(remove)
        XCTAssertTrue((app.secureTextFields["tmdbToken"].value as? String ?? "").isEmpty)

        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["chooseFolder"].waitForExistence(timeout: 10))
        openProviderSettings(app)
        waitUntilEnabled(remove)
        remove.click()
        waitUntilEnabled(remove, false)
        let removalSettled = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "Save Token"), object: app.buttons["saveTMDbToken"])
        XCTAssertEqual(XCTWaiter.wait(for: [removalSettled], timeout: 5), .completed)

        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["chooseFolder"].waitForExistence(timeout: 10))
        openProviderSettings(app)
        waitUntilEnabled(remove, false)
    }

    func testMissingCredentialsStillAllowsManualEpisodePreview() {
        let app = launch(fixture: true)
        defer { app.terminate() }
        let table = app.descendants(matching: .any).matching(identifier: "libraryTable").firstMatch
        let episode = table.staticTexts["Severance.S01E02.1080p.mkv"].firstMatch
        XCTAssertTrue(episode.waitForExistence(timeout: 10))
        episode.click()
        waitUntilEnabled(app.buttons["matchFiles"], false)
        let missingCredential = app.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH %@ OR value BEGINSWITH %@",
                        "Add a TMDb API Read Access Token", "Add a TMDb API Read Access Token")).firstMatch
        XCTAssertTrue(missingCredential.waitForExistence(timeout: 5))
        XCTAssertTrue(missingCredential.label.contains("TMDb API Read Access Token") ||
                      (missingCredential.value as? String)?.contains("TMDb API Read Access Token") == true)
        XCTAssertTrue(app.buttons["workspaceProviderSetup"].isEnabled)

        // Exclude the unrelated, unconfirmed movie before reviewing this episode.
        let movie = table.staticTexts["Arrival.2016.1080p.mkv"].firstMatch
        XCTAssertTrue(movie.exists)
        movie.click()
        app.menuBars.menuBarItems["Library"].click()
        app.menuItems["Exclude Selected Files"].click()
        episode.click()
        app.buttons["workspaceEditMetadata"].click()
        replaceText(app.textFields["manualTitle"], with: "Severance")
        replaceText(app.textFields["manualSeason"], with: "1")
        replaceText(app.textFields["manualEpisodes"], with: "2")
        replaceText(app.textFields["manualEpisodeTitle"], with: "Half Loop")
        app.typeKey(.return, modifierFlags: [])
        waitUntilEnabled(app.buttons["reviewChanges"])
        app.typeKey("r", modifierFlags: [.command, .shift])
        let rename = app.buttons["renameFiles"]
        waitUntilEnabled(rename)
        XCTAssertTrue(app.staticTexts["Severance - S01E02 - Half Loop.mkv"].firstMatch.exists)
        attachScreenshot(app, named: "Offline manual episode preview")

        // Settings changes invalidate the frozen review before another apply is possible.
        app.typeKey(",", modifierFlags: .command)
        let namingTab = app.descendants(matching: .any).matching(identifier: "Naming").firstMatch
        XCTAssertTrue(namingTab.waitForExistence(timeout: 5))
        namingTab.click()
        app.descendants(matching: .any).matching(identifier: "Use Preset Template").firstMatch.click()
        app.menuItems["Omit Episode Titles"].click()
        app.typeKey("w", modifierFlags: .command)
        XCTAssertFalse(rename.exists)
        waitUntilEnabled(app.buttons["reviewChanges"])
        app.typeKey("r", modifierFlags: [.command, .shift])
        waitUntilEnabled(rename)
        XCTAssertTrue(app.staticTexts["Severance - S01E02.mkv"].firstMatch.exists)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(episode.waitForExistence(timeout: 5), "Dismissing a preview must preserve the original filename")
    }

    func testLightAppearanceAndKeyboardFolderCommand() {
        let app = launch(appearance: "Light")
        defer { app.terminate() }
        XCTAssertFalse(app.buttons["chooseFolder"].label.isEmpty)
        XCTAssertFalse(app.buttons["toggleInspector"].label.isEmpty)
        app.typeKey("i", modifierFlags: [.command, .option])
        app.typeKey("i", modifierFlags: [.command, .option])
        app.typeKey("o", modifierFlags: .command)
        XCTAssertTrue(app.windows["open-panel"].waitForExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(app.buttons["chooseFolder"].waitForExistence(timeout: 5))
        attachScreenshot(app, named: "Light appearance and keyboard commands")
    }

    func testInterruptedSyntheticRenameRecoversAfterRelaunch() throws {
        let session = UUID().uuidString
        let app = launch(session: session, fixture: true, interruptAfterFirstRename: true)
        defer { app.terminate() }
        let movie = app.staticTexts["Arrival.2016.1080p.mkv"].firstMatch
        XCTAssertTrue(movie.waitForExistence(timeout: 10))
        let fixtureSuffix = "/ReelFinch/UITests/\(session)/SyntheticMedia"
        let sourcePanel = app.descendants(matching: .any).matching(identifier: "sourceWorkflow").firstMatch
        let sourcePath = sourcePanel.staticTexts["sourceFolderPath"].firstMatch
        XCTAssertTrue(sourcePath.waitForExistence(timeout: 5), "Evidence must use this session's visible synthetic path")
        let rawPath = sourcePath.label.isEmpty ? try XCTUnwrap(sourcePath.value as? String) : sourcePath.label
        let pathDiagnostic = XCTAttachment(string: "Session: \(session)\nSource path label: \(sourcePath.label)\nSource path value: \(String(describing: sourcePath.value))\nSelected path text: \(rawPath)\nSource path AX element:\n\(sourcePath.debugDescription)")
        pathDiagnostic.name = "Actual UUID fixture source path accessibility"
        pathDiagnostic.lifetime = .keepAlways
        add(pathDiagnostic)
        let path = rawPath.hasSuffix("/") ? String(rawPath.dropLast()) : rawPath
        let fixtureRoot = URL(fileURLWithPath: path, isDirectory: true)
        guard path.hasPrefix("/"), path.hasSuffix(fixtureSuffix),
              rawPath == path || rawPath == path + "/", fixtureRoot.path == path,
              fixtureRoot.standardizedFileURL.path == path else {
            throw fixtureEvidenceFailure("The visible source is not this UUID session's synthetic fixture")
        }
        let support = fixtureRoot.deletingLastPathComponent()
        let fixtureID = try JSONDecoder().decode(UUID.self, from: readFixtureFile(support.appending(path: "fixture-identity.json")).data)
        let rootIdentity = try readFixtureDirectoryIdentity(fixtureRoot)
        let journalDirectory = support.appending(path: "Journal", directoryHint: .isDirectory)
        _ = try readFixtureDirectoryIdentity(journalDirectory)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: journalDirectory.path).filter { $0.hasSuffix(".rflog") }.isEmpty)
        let destinations = ["Arrival.2016.1080p.mkv": "Arrival (2016).mkv",
                            "Arrival.2016.1080p.en.forced.srt": "Arrival (2016).en.forced.srt"]
        let originalNames = Array(destinations.keys) + ["Severance.S01E02.1080p.mkv"]
        let originals = try Dictionary(uniqueKeysWithValues: originalNames.map { name in
            let evidence = try readFixtureFile(fixtureRoot.appending(path: name))
            XCTAssertEqual(evidence.data, Data("Synthetic ReelFinch UI fixture: \(name)\n".utf8))
            return (name, evidence)
        })
        try assertFixtureFiles(originals, at: fixtureRoot)
        app.checkBoxes["Include Severance.S01E02.1080p.mkv"].click()
        movie.click()
        app.buttons["workspaceEditMetadata"].click()
        replaceText(app.textFields["manualTitle"], with: "Arrival")
        replaceText(app.textFields["manualYear"], with: "2016")
        app.buttons["saveMetadata"].click()
        waitUntilEnabled(app.buttons["reviewChanges"])
        app.buttons["reviewChanges"].click()
        let rename = app.buttons["renameFiles"]
        waitUntilEnabled(rename)
        XCTAssertTrue(app.staticTexts["Arrival (2016).en.forced.srt"].firstMatch.exists)
        try assertFixtureFiles(originals, at: fixtureRoot)
        rename.click()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10), "The armed fixture app must stop before recovery")

        // Termination alone cannot prove the hook ran. Require its performed-but-unrecorded staging state.
        let journalNames = try FileManager.default.contentsOfDirectory(atPath: journalDirectory.path).filter { $0.hasSuffix(".rflog") }
        XCTAssertEqual(journalNames.count, 1, "Only this fresh session's reviewed operation may exist")
        let journalName = try XCTUnwrap(journalNames.first)
        let operationID = try XCTUnwrap(UUID(uuidString: String(journalName.dropLast(".rflog".count))))
        XCTAssertEqual(journalName, operationID.uuidString + ".rflog")
        let journalURL = journalDirectory.appending(path: journalName)
        let interruptedJournal = try readFixtureFile(journalURL)
        let records = try readFixtureJournal(interruptedJournal.data, operationID: operationID)
        XCTAssertEqual(records.map(\.kind), ["header", "intent"], "The first durable intent must have no recorded outcome")
        let header = try XCTUnwrap(records.first)
        let plan = try XCTUnwrap(header.plan)
        XCTAssertEqual(header.schema, 1, "This fixture reviews same-parent renames without directory creation")
        XCTAssertEqual(header.rootIdentity, rootIdentity)
        XCTAssertEqual(plan.rootID, fixtureID)
        XCTAssertEqual(plan.rootIdentity, rootIdentity)
        XCTAssertEqual(plan.entries.count, destinations.count)
        XCTAssertEqual(Set(plan.entries.map { $0.source.relativeComponents.joined(separator: "/") }), Set(destinations.keys))
        for entry in plan.entries {
            let sourceName = try XCTUnwrap(entry.source.relativeComponents.first)
            XCTAssertEqual(entry.source.relativeComponents, [sourceName])
            XCTAssertEqual(entry.source.rootID, fixtureID)
            XCTAssertEqual(entry.source.parentIdentity, rootIdentity)
            XCTAssertEqual(entry.source.identity, try XCTUnwrap(originals[sourceName]).identity)
            XCTAssertEqual(entry.destinationLeaf, destinations[sourceName])
        }
        let intent = try XCTUnwrap(records.last)
        let entry = try XCTUnwrap(plan.entries.first { $0.id == intent.entryID })
        let sourceName = try XCTUnwrap(entry.source.relativeComponents.first)
        let stagedName = ".reelfinch-\(operationID.uuidString)-0.tmp"
        XCTAssertEqual(intent.from, sourceName)
        XCTAssertEqual(intent.to, stagedName)
        XCTAssertEqual(intent.expected, entry.source.identity)
        var interruptedFiles = originals
        interruptedFiles.removeValue(forKey: sourceName)
        interruptedFiles[stagedName] = try XCTUnwrap(originals[sourceName])
        try assertFixtureFiles(interruptedFiles, at: fixtureRoot)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixtureRoot.appending(path: sourceName).path))
        let evidence = XCTAttachment(data: interruptedJournal.data, uniformTypeIdentifier: "public.data")
        evidence.name = "UUID fixture header and pending intent \(operationID.uuidString).rflog"
        evidence.lifetime = .keepAlways
        add(evidence)
        let boundary = XCTAttachment(string: "Session: \(session)\nFixture grant: \(fixtureID)\nOperation: \(operationID)\nDurable records: header, intent; no outcome\nObserved exclusive staging: \(sourceName) → \(stagedName)\nOriginal source absent; staged bytes and volume/device/inode/birth/mtime/size/link identity unchanged; remaining fixtures unchanged. This proves the hook-compatible namespace/journal state, not the process exit code.")
        boundary.name = "Observed interruption boundary"
        boundary.lifetime = .keepAlways
        add(boundary)

        app.launchArguments.removeAll { $0 == "--ui-interrupt-after-first-rename" }
        app.launch()
        XCTAssertTrue(app.buttons["chooseFolder"].waitForExistence(timeout: 10))
        let interruptedID = "history-\(operationID.uuidString)"
        let interrupted = app.descendants(matching: .any).matching(identifier: interruptedID).firstMatch
        XCTAssertTrue(interrupted.waitForExistence(timeout: 10))
        try assertFixtureFiles(interruptedFiles, at: fixtureRoot)
        XCTAssertEqual(try readFixtureFile(journalURL).data, interruptedJournal.data, "Relaunch must retain the unknown outcome")
        interrupted.click()
        let recovery = app.descendants(matching: .any).matching(identifier: "reviewRecovery").firstMatch
        waitUntilEnabled(recovery)
        let recoveryStatus = app.descendants(matching: .any).matching(identifier: "historyOperationStatus").firstMatch
        XCTAssertTrue(recoveryStatus.label.contains("Recovery Required") ||
                      (recoveryStatus.value as? String)?.contains("Recovery Required") == true)
        recovery.click()
        app.menuItems["Continue Reviewed Changes…"].click()
        waitUntilEnabled(rename)
        XCTAssertTrue(app.staticTexts["Arrival (2016).mkv"].firstMatch.exists)
        try assertFixtureFiles(interruptedFiles, at: fixtureRoot)
        XCTAssertEqual(try readFixtureFile(journalURL).data, interruptedJournal.data, "Recovery review is read-only")
        attachScreenshot(app, named: "Recovery review after abrupt fixture interruption")
        rename.click()

        let completed = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'history-' AND identifier != %@", interruptedID)).firstMatch
        XCTAssertTrue(completed.waitForExistence(timeout: 10))
        XCTAssertTrue(recovery.waitForNonExistence(timeout: 5))
        completed.click()
        waitUntilEnabled(app.buttons["reviewUndo"])
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "value == 'Completed' OR label == 'Completed'")).firstMatch.exists)
        app.descendants(matching: .any).matching(identifier: "filter-all").firstMatch.click()
        XCTAssertTrue(app.staticTexts["Arrival (2016).mkv"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Arrival.2016.1080p.mkv"].firstMatch.exists)
        var recoveredFiles = originals
        for (originalName, destinationName) in destinations {
            recoveredFiles.removeValue(forKey: originalName)
            recoveredFiles[destinationName] = try XCTUnwrap(originals[originalName])
        }
        try assertFixtureFiles(recoveredFiles, at: fixtureRoot)
        let completedID = try XCTUnwrap(UUID(uuidString: String(completed.identifier.dropFirst("history-".count))))
        let recoveredJournal = try readFixtureFile(journalDirectory.appending(path: completedID.uuidString + ".rflog"))
        let recoveredRecords = try readFixtureJournal(recoveredJournal.data, operationID: completedID)
        XCTAssertEqual(recoveredRecords.first?.relatedOperationID, operationID)
        XCTAssertEqual(recoveredRecords.last?.kind, "complete")
        for (originalName, destinationName) in destinations {
            let outcome = try XCTUnwrap(recoveredRecords.last { $0.kind == "outcome" && $0.to == destinationName })
            XCTAssertEqual(outcome.expected, try XCTUnwrap(originals[originalName]).identity)
        }
        let resolvedJournal = try readFixtureFile(journalURL)
        XCTAssertEqual(Data(resolvedJournal.data.prefix(interruptedJournal.data.count)), interruptedJournal.data)
        let resolvedRecords = try readFixtureJournal(resolvedJournal.data, operationID: operationID)
        XCTAssertEqual(resolvedRecords.map(\.kind), ["header", "intent", "resolved"])
        XCTAssertEqual(resolvedRecords.last?.relatedOperationID, completedID)
        attachScreenshot(app, named: "Recovered fixture rename")
    }

    private func fixtureEvidenceFailure(_ message: String) -> NSError {
        NSError(domain: "ReelFinchInterruptedFixtureEvidence", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    private func fixtureIdentity(_ info: stat, at url: URL) throws -> FixtureIdentity {
        let volume = try XCTUnwrap(url.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString)
        return FixtureIdentity(volumeUUID: volume, device: UInt64(UInt32(bitPattern: info.st_dev)), inode: UInt64(info.st_ino),
                               birthSeconds: Int64(info.st_birthtimespec.tv_sec), birthNanoseconds: Int64(info.st_birthtimespec.tv_nsec),
                               modificationSeconds: Int64(info.st_mtimespec.tv_sec), modificationNanoseconds: Int64(info.st_mtimespec.tv_nsec),
                               size: UInt64(max(0, info.st_size)), linkCount: UInt64(info.st_nlink))
    }

    private func readFixtureDirectoryIdentity(_ url: URL) throws -> FixtureIdentity {
        let descriptor = Darwin.open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw fixtureEvidenceFailure("Cannot read this fixture directory: \(url.path)") }
        defer { Darwin.close(descriptor) }
        var info = stat()
        guard Darwin.fstat(descriptor, &info) == 0 else { throw fixtureEvidenceFailure("Cannot inspect this fixture directory") }
        return try fixtureIdentity(info, at: url)
    }

    private func readFixtureFile(_ url: URL) throws -> FixtureFileEvidence {
        let descriptor = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw fixtureEvidenceFailure("Cannot read this session's evidence: \(url.path)") }
        defer { Darwin.close(descriptor) }
        var info = stat()
        guard Darwin.fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_nlink == 1, info.st_size > 0, info.st_size <= 1024 * 1024 else {
            throw fixtureEvidenceFailure("Fixture evidence must be a bounded regular file without hard links")
        }
        let identity = try fixtureIdentity(info, at: url)
        var data = Data(count: Int(info.st_size))
        try data.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
            var offset = 0
            while offset < bytes.count {
                let count = Darwin.read(descriptor, bytes.baseAddress!.advanced(by: offset), bytes.count - offset)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { throw fixtureEvidenceFailure("Cannot read the complete fixture evidence") }
                offset += count
            }
        }
        var after = stat()
        guard Darwin.fstat(descriptor, &after) == 0, try fixtureIdentity(after, at: url) == identity else {
            throw fixtureEvidenceFailure("Fixture evidence changed while being read")
        }
        return FixtureFileEvidence(data: data, identity: identity)
    }

    private func assertFixtureFiles(_ expected: [String: FixtureFileEvidence], at root: URL) throws {
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: root.path)), Set(expected.keys),
                       "The exact synthetic namespace must match; no source, destination or staging file may be lost or added")
        for (name, evidence) in expected {
            let actual = try readFixtureFile(root.appending(path: name))
            XCTAssertEqual(actual.data, evidence.data, "Synthetic bytes changed: \(name)")
            XCTAssertEqual(actual.identity, evidence.identity, "Synthetic identity changed: \(name)")
        }
    }

    private func readFixtureJournal(_ data: Data, operationID: UUID) throws -> [FixtureJournalRecord] {
        var records: [FixtureJournalRecord] = []
        var offset = 0
        while offset < data.count {
            guard data.count - offset >= 36 else { throw fixtureEvidenceFailure("The fixture journal has an incomplete frame") }
            let length = data[offset..<(offset + 4)].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
            guard length > 0, Int(length) <= data.count - offset - 36 else {
                throw fixtureEvidenceFailure("The fixture journal has an invalid frame length")
            }
            let end = offset + 36 + Int(length)
            let payload = Data(data[(offset + 36)..<end])
            guard Data(SHA256.hash(data: payload)) == Data(data[(offset + 4)..<(offset + 36)]) else {
                throw fixtureEvidenceFailure("The fixture journal checksum does not match")
            }
            let record = try JSONDecoder().decode(FixtureJournalRecord.self, from: payload)
            guard (1...3).contains(record.schema), record.schema == (records.first?.schema ?? record.schema),
                  record.operationID == operationID, record.sequence == records.count + 1,
                  (records.isEmpty ? record.kind == "header" && record.plan != nil && record.rootIdentity != nil : record.kind != "header") else {
                throw fixtureEvidenceFailure("The fixture journal records are inconsistent")
            }
            records.append(record)
            offset = end
        }
        guard !records.isEmpty else { throw fixtureEvidenceFailure("The fixture journal has no durable header") }
        return records
    }

    private struct FixtureIdentity: Decodable, Equatable {
        let volumeUUID: String
        let device: UInt64
        let inode: UInt64
        let birthSeconds: Int64
        let birthNanoseconds: Int64
        let modificationSeconds: Int64
        let modificationNanoseconds: Int64
        let size: UInt64
        let linkCount: UInt64
    }

    private struct FixtureFileEvidence {
        let data: Data
        let identity: FixtureIdentity
    }

    private struct FixtureJournalRecord: Decodable {
        let schema: Int
        let operationID: UUID
        let sequence: Int
        let kind: String
        let plan: FixturePlan?
        let rootIdentity: FixtureIdentity?
        let entryID: UUID?
        let from: String?
        let to: String?
        let expected: FixtureIdentity?
        let relatedOperationID: UUID?
    }

    private struct FixturePlan: Decodable {
        let rootID: UUID
        let rootIdentity: FixtureIdentity?
        let entries: [FixtureEntry]
    }

    private struct FixtureEntry: Decodable {
        let id: UUID
        let source: FixtureSource
        let destinationLeaf: String
    }

    private struct FixtureSource: Decodable {
        let rootID: UUID
        let relativeComponents: [String]
        let identity: FixtureIdentity
        let parentIdentity: FixtureIdentity
    }

    func testDarkAppearanceAtMinimumWindowSize() {
        let app = launch(fixture: true, appearance: "Dark")
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["Arrival.2016.1080p.mkv"].firstMatch.waitForExistence(timeout: 10))
        let window = app.windows["workspace"]
        XCTAssertTrue(window.exists)
        let originalSize = window.frame.size
        let corner = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(CGVector(dx: -2, dy: -2))
        corner.click(forDuration: 0.2, thenDragTo: corner.withOffset(CGVector(dx: -600, dy: -400)))
        XCTAssertGreaterThanOrEqual(window.frame.width, 900)
        XCTAssertGreaterThanOrEqual(window.frame.height, 600)
        if originalSize.width > 950 { XCTAssertLessThan(window.frame.width, originalSize.width) }
        if originalSize.height > 680 { XCTAssertLessThan(window.frame.height, originalSize.height) }
        let size = XCTAttachment(string: "Original window: \(originalSize). Resized window: \(window.frame.size). Native chrome is included; the test name alone does not establish an exact 900×600 content viewport.")
        size.name = "Actual resized native window dimensions"
        size.lifetime = .keepAlways
        add(size)
        attachScreenshot(app, named: "Dark appearance at minimum window size")
        let regionFrames = ["sourceWorkflow", "metadataNamingWorkflow", "libraryTable", "workspaceComparison", "destinationWorkflow", "workspaceStatus", "reviewChanges"].map { identifier in
            let region = app.descendants(matching: .any).matching(identifier: identifier).firstMatch
            return region.exists ? "\(identifier): \(region.frame), enabled=\(region.isEnabled)" : "\(identifier): absent"
        }
        let frames = XCTAttachment(string: "Window: \(window.frame)\n" + regionFrames.joined(separator: "\n"))
        frames.name = "Actual narrow workspace region frames"
        frames.lifetime = .keepAlways
        add(frames)
        XCTAssertTrue(app.buttons["chooseFolder"].isHittable)
        XCTAssertTrue(app.buttons["reviewChanges"].isHittable)
        let table = app.descendants(matching: .any).matching(identifier: "libraryTable").firstMatch
        XCTAssertTrue(table.staticTexts["Arrival.2016.1080p.mkv"].firstMatch.isHittable,
                      "Narrow controls must leave a selectable file row visible")
        let toolbar = window.toolbars.firstMatch
        XCTAssertTrue(toolbar.exists)
        let contentTop = toolbar.frame.maxY
        for identifier in ["sourceWorkflow", "metadataNamingWorkflow"] {
            let panel = app.descendants(matching: .any).matching(identifier: identifier).firstMatch
            XCTAssertTrue(panel.exists)
            XCTAssertGreaterThanOrEqual(panel.frame.minY, contentTop - 1,
                                        "Primary workflow headings must remain below native window chrome")
        }
        table.staticTexts["Arrival.2016.1080p.mkv"].firstMatch.click()
        let comparison = app.descendants(matching: .any).matching(identifier: "workspaceComparison").firstMatch
        let destination = app.descendants(matching: .any).matching(identifier: "destinationWorkflow").firstMatch
        XCTAssertEqual(comparison.frame.height, 190, accuracy: 1)
        XCTAssertGreaterThanOrEqual(comparison.frame.minY, contentTop - 1)
        XCTAssertLessThanOrEqual(comparison.frame.maxY, destination.frame.minY + 1,
                                 "The full selected-file comparison must remain above the footer")
        XCTAssertTrue(comparison.staticTexts["Arrival.2016.1080p.mkv"].firstMatch.exists)
        attachScreenshot(app, named: "Selected file comparison after native resize")
    }
}
