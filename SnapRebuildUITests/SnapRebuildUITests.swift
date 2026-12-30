import XCTest

@MainActor
final class SnapRebuildUITests: XCTestCase {
    private static let output = URL(filePath: #filePath).deletingLastPathComponent()
        .appending(path: "../testdata/out").standardizedFileURL

    override func setUp() async throws {
        continueAfterFailure = false
    }

    func testRebuildBrowseFillInAndSave() throws {
        let app = launch(export: "small")
        capture("summary")
        app.buttons["Show my memories"].tap()

        let memories = app.buttons.matching(identifier: "memory")
        XCTAssertTrue(memories.firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        capture("album")

        memories.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 5))
        sleep(1)
        capture("viewer")
        app.swipeLeft()
        XCTAssertTrue(app.staticTexts["October 10, 2024"].waitForExistence(timeout: 5))
        app.buttons["Save"].firstMatch.tap()
        allowPhotoAccess()
        XCTAssertTrue(app.buttons["Saved"].waitForExistence(timeout: 10))
        app.buttons["Delete"].firstMatch.tap()
        // A video from the same second comes next, and it is not saved.
        XCTAssertTrue(app.buttons["Saved"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["October 10, 2024"].exists)
        app.swipeDown(velocity: .fast)
        XCTAssertTrue(app.buttons["Close"].waitForNonExistence(timeout: 5))

        app.tabBars.buttons["Unsure"].tap()
        let unsure = app.buttons.matching(identifier: "unsure")
        XCTAssertTrue(unsure.firstMatch.waitForExistence(timeout: 5))
        let count = unsure.count
        XCTAssertEqual(count, 6)
        sleep(1)
        capture("unsure")
        unsure.firstMatch.tap()
        XCTAssertTrue(app.buttons["Looks good, add to the album"].waitForExistence(timeout: 5))
        sleep(2)
        capture("fill-in")
        app.buttons["Looks good, add to the album"].tap()
        XCTAssertTrue(app.buttons["Looks good, add to the album"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(unsure.count, count - 1)

        app.tabBars.buttons["Album"].tap()
        app.buttons["Save"].tap()
        sleep(1)
        capture("save")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'ZIP files'")).firstMatch.tap()
        app.buttons["Everything"].tap()
        sleep(1)
        capture("save-everything")
        app.buttons["Only Snapchat"].tap()
        app.buttons["Choose a folder and start"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'ready'")).firstMatch.waitForExistence(timeout: 20))
        capture("saved")
    }

    /// Also grants photo access, which the saver tests in SnapRebuildTests rely on.
    func testSavingToPhotosTwiceSkipsEverything() throws {
        let app = launch(export: "small")
        app.buttons["Show my memories"].tap()
        for round in 1...2 {
            app.buttons["Save"].tap()
            app.buttons["Save to Photos"].tap()
            if round == 1 { allowPhotoAccess() }
            XCTAssertTrue(app.buttons["Open Photos"].waitForExistence(timeout: 30))
            let notNow = app.alerts.buttons["Not now"]
            if notNow.waitForExistence(timeout: 2) { notNow.tap() }
            if round == 2 {
                XCTAssertTrue(app.staticTexts["0 memories added to Photos"].exists)
                capture("saved-again")
            }
            app.buttons["Close"].tap()
        }
    }

    /// iOS shows its own question in front of the app.
    private func allowDeletion(in app: XCUIApplication) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let labels = NSPredicate(format: "label IN %@", ["Delete", "Radera"])
        for _ in 1...10 {
            for owner in [app, springboard] {
                let button = owner.alerts.buttons.matching(labels).firstMatch
                if button.exists { return button.tap() }
            }
            sleep(1)
        }
        XCTFail("iOS did not ask before deleting")
    }

    private func allowNotifications() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let button = springboard.alerts.buttons.matching(NSPredicate(format: "label IN %@", ["Allow", "Tillåt"])).firstMatch
        if button.waitForExistence(timeout: 5) { button.tap() }
    }

    private func allowPhotoAccess() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let labels = ["Allow Full Access", "Tillåt full åtkomst"]
        let button = springboard.buttons.matching(NSPredicate(format: "label IN %@", labels)).firstMatch
        if button.waitForExistence(timeout: 5) { button.tap() }
    }

    func testSwipingRemovesPhotosFromTheAlbum() throws {
        let app = launch(export: "small")
        app.buttons["Show my memories"].tap()
        app.tabBars.buttons["Swipe"].tap()
        XCTAssertTrue(app.staticTexts["19 left to swipe"].waitForExistence(timeout: 5))
        sleep(1)
        capture("swipe-start")
        app.buttons["Start"].tap()

        let card = app.descendants(matching: .any)["card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        sleep(1)
        capture("swipe")
        card.swipeLeft()
        XCTAssertTrue(app.staticTexts["2 of 19"].waitForExistence(timeout: 5))
        card.swipeRight()
        XCTAssertTrue(app.staticTexts["3 of 19"].waitForExistence(timeout: 5))
        app.buttons["Remove"].tap()
        XCTAssertTrue(app.staticTexts["4 of 19"].waitForExistence(timeout: 5))
        app.buttons["Undo"].tap()
        XCTAssertTrue(app.staticTexts["3 of 19"].waitForExistence(timeout: 5))
        card.swipeUp()
        XCTAssertTrue(app.staticTexts["4 of 19"].waitForExistence(timeout: 5))
        app.buttons["Maybe"].tap()
        XCTAssertTrue(app.staticTexts["5 of 19"].waitForExistence(timeout: 5))
        card.swipeDown()
        XCTAssertTrue(app.staticTexts["5 of 19"].exists)
        app.buttons["Close"].tap()

        XCTAssertTrue(app.staticTexts["15 left to swipe"].waitForExistence(timeout: 5))
        sleep(1)
        capture("swipe-maybe")
        app.buttons["open-maybe"].tap()
        XCTAssertTrue(app.staticTexts["1 of 2"].waitForExistence(timeout: 5))
        // Undo puts it back among the maybes, not among those never swiped.
        card.swipeRight()
        XCTAssertTrue(app.staticTexts["2 of 2"].waitForExistence(timeout: 5))
        app.buttons["Undo"].tap()
        XCTAssertTrue(app.staticTexts["1 of 2"].waitForExistence(timeout: 5))
        card.swipeRight()
        XCTAssertTrue(app.staticTexts["2 of 2"].waitForExistence(timeout: 5))
        app.buttons["Close"].tap()
        XCTAssertTrue(app.buttons["open-maybe"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["open-maybe"].label.contains("Maybe (1)"))
        XCTAssertTrue(app.staticTexts["15 left to swipe"].exists)
        app.buttons["open-removed"].tap()
        app.buttons["removed"].firstMatch.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.swipeRight()
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["removed"].firstMatch.waitForNonExistence(timeout: 5))
    }

    func testDraggingSelectsAndDeletes() throws {
        let app = launch(export: "large")
        app.buttons["Show my memories"].tap()
        app.buttons["Select"].tap()
        let memories = app.buttons.matching(identifier: "memory")
        // The first month has one photo, so photos 1 to 3 form the next row and 4 to 6 the one below.
        let start = memories.element(boundBy: 1).coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        let end = memories.element(boundBy: 5).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let corner = memories.element(boundBy: 2).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: corner)
        XCTAssertTrue(app.staticTexts["2 selected"].waitForExistence(timeout: 5))
        corner.press(forDuration: 0.05, thenDragTo: memories.element(boundBy: 3).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        XCTAssertTrue(app.staticTexts["3 selected"].waitForExistence(timeout: 5))
        memories.element(boundBy: 4).coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).press(forDuration: 0.05, thenDragTo: end)
        XCTAssertTrue(app.staticTexts["5 selected"].waitForExistence(timeout: 5))
        capture("selecting")

        app.buttons["Delete"].firstMatch.tap()
        sleep(1)
        capture("delete-photos")
        app.alerts.buttons["Delete"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Select"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Swipe"].tap()
        XCTAssertTrue(app.buttons["open-removed"].waitForExistence(timeout: 5))

        app.buttons["open-removed"].tap()
        XCTAssertTrue(app.buttons["removed"].firstMatch.waitForExistence(timeout: 5))
        let statistics = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Photos removed' AND NOT label BEGINSWITH '0'")).firstMatch
        XCTAssertTrue(statistics.exists)
        app.buttons["Empty"].tap()
        XCTAssertTrue(app.alerts.buttons["Delete"].waitForExistence(timeout: 5))
        capture("empty-removed")
        app.alerts.buttons["Delete"].tap()
        XCTAssertTrue(app.staticTexts["Removed is empty"].waitForExistence(timeout: 5))
        XCTAssertTrue(statistics.exists, "The statistics stay")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["total-removed"].firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        capture("emptied")
    }

    func testDeletingZipsAfterSaving() throws {
        let files = FileManager.default
        let folder = Self.output.appending(path: "deletable")
        try? files.removeItem(at: folder)
        try files.copyItem(at: Self.output.appending(path: "fresh"), to: folder)

        let app = launch(export: "deletable")
        app.buttons["Show my memories"].tap()
        app.buttons["Select"].tap()
        app.buttons.matching(identifier: "memory").element(boundBy: 0)
            .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.staticTexts["1 selected"].waitForExistence(timeout: 5))
        app.buttons["Save"].tap()
        app.buttons["Save to Photos"].tap()
        allowPhotoAccess()
        // Nothing can be deleted while most of it is not saved.
        let progress = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '1 of ' AND label ENDSWITH 'are saved'")).firstMatch
        XCTAssertTrue(progress.waitForExistence(timeout: 30))
        let delete = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Free up'")).firstMatch
        sleep(1)
        XCTAssertFalse(delete.exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        capture("some-saved")
        app.buttons["Close"].tap()

        app.buttons["Cancel"].tap()
        app.buttons["Save"].tap()
        app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Include'")).firstMatch
            .coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        app.buttons["Save to Photos"].tap()
        XCTAssertTrue(delete.waitForExistence(timeout: 60))
        sleep(1)
        capture("delete-zips")
        if !app.alerts.firstMatch.exists { delete.tap() }
        app.alerts.buttons["Delete"].tap()
        XCTAssertTrue(app.tabBars.firstMatch.waitForNonExistence(timeout: 10))
        let left = try files.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".zip") }
        XCTAssertEqual(left, [])

        // The rest of Photos can be cleaned too.
        let clean = app.buttons["clean-photos"]
        XCTAssertTrue(clean.waitForExistence(timeout: 5))
        capture("clean-prompt")
        clean.tap()
        XCTAssertTrue(app.buttons["Start"].waitForExistence(timeout: 20))
        let count = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'left to swipe'")).firstMatch
        let before = try XCTUnwrap(Int(count.label.filter(\.isNumber)))
        app.buttons["Start"].tap()
        let card = app.descendants(matching: .any)["card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        sleep(2)
        capture("clean-swipe")
        card.swipeLeft()
        sleep(1)
        card.swipeRight()
        sleep(1)
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["\(before - 2) left to swipe"].waitForExistence(timeout: 5))
        sleep(1)
        capture("clean-start")
        app.buttons["open-removed"].tap()
        let deletePhoto = app.buttons["Delete 1 from Photos"]
        XCTAssertTrue(deletePhoto.waitForExistence(timeout: 5))
        sleep(1)
        capture("clean-removed")
        deletePhoto.tap()
        allowDeletion(in: app)
        XCTAssertTrue(app.alerts.buttons["OK"].waitForExistence(timeout: 10))
        app.alerts.buttons["OK"].tap()
        XCTAssertTrue(app.buttons["removed"].firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Size, about'")).firstMatch.exists, "The statistics stay")
    }

    func testMovingZipsIntoTheApp() throws {
        let files = FileManager.default
        let folder = Self.output.appending(path: "movable")
        try? files.removeItem(at: folder)
        try files.copyItem(at: Self.output.appending(path: "small"), to: folder)

        let app = launch(export: "movable", keepsZips: false)
        capture("move-zips")
        app.alerts.buttons["Yes, delete from Files"].tap()
        let memories = app.buttons.matching(identifier: "memory")
        XCTAssertTrue(memories.firstMatch.waitForExistence(timeout: 20))
        XCTAssertEqual(try files.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".zip") }, [])
        XCTAssertFalse(app.alerts.firstMatch.exists)

        app.terminate()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(memories.firstMatch.waitForExistence(timeout: 20), "The ZIPs are found again after a restart")
        app.buttons["More"].tap()
        app.buttons["Imported ZIP files"].tap()
        XCTAssertTrue(app.staticTexts["In the app"].firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        capture("moved-zips")
    }

    func testSplitVideos() throws {
        let app = launch(export: "split")
        app.buttons["Show my memories"].tap()
        let memories = app.buttons.matching(identifier: "memory")
        XCTAssertTrue(app.staticTexts["Joining split videos"].waitForNonExistence(timeout: 60))
        XCTAssertEqual(memories.count, 5, "Three joined and two separate")
        sleep(1)
        capture("split-album")
        memories.element(boundBy: 4).tap()
        let position = app.sliders.firstMatch
        XCTAssertTrue(position.waitForExistence(timeout: 20))
        sleep(2)
        capture("split-viewer")
        app.buttons["Close"].tap()

        app.tabBars.buttons["Unsure"].tap()
        app.buttons["Videos (1)"].tap()
        app.buttons["unsure"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Join in this order"].waitForExistence(timeout: 5))
        sleep(3)
        capture("split-order")
        let playing = app.staticTexts["playing-clip"]
        XCTAssertTrue(playing.waitForExistence(timeout: 10))
        XCTAssertEqual(playing.label, "Clip 1 of 3")
        app.buttons.matching(identifier: "clip").element(boundBy: 1).tap()
        XCTAssertTrue(app.staticTexts["Clip 2 of 3"].waitForExistence(timeout: 5))
        sleep(1)
        capture("split-playing")
        app.buttons["Keep this one separate"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Join 2, keep 1 separate"].waitForExistence(timeout: 5))
        sleep(2)
        capture("split-separate")
        app.buttons["Join with the others"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Join in this order"].waitForExistence(timeout: 5))
        app.buttons["Keep this one separate"].firstMatch.tap()
        app.buttons["Join 2, keep 1 separate"].tap()
        XCTAssertTrue(app.buttons["Videos (0)"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Album"].tap()
        XCTAssertEqual(memories.count, 7)

        app.tabBars.buttons["Swipe"].tap()
        app.buttons["Only videos"].tap()
        XCTAssertTrue(app.staticTexts["7 left to swipe"].waitForExistence(timeout: 5))
        app.buttons["Start"].tap()
        sleep(3)
        capture("split-swipe")
        for _ in 1...7 {
            app.buttons["Remove"].tap()
            usleep(700_000)
        }
        capture("split-statistics")
        app.buttons["Done"].tap()
        app.tabBars.buttons["Album"].tap()
        XCTAssertEqual(memories.count, 0)
    }

    func testTimelineReachesTheOldestPhoto() throws {
        let app = launch(export: "large")
        app.buttons["Show my memories"].tap()
        let timeline = app.descendants(matching: .any)["timeline"].firstMatch
        XCTAssertTrue(timeline.waitForExistence(timeout: 5))
        sleep(1)
        capture("large-top")
        let start = timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 300)),
                    withVelocity: .slow, thenHoldForDuration: 2)
        sleep(1)
        capture("large-middle")
        timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 900)))
        sleep(2)
        capture("large-bottom")
        XCTAssertTrue((timeline.value as? String)?.contains("2016") == true, "\(timeline.value ?? "")")
    }

    func testSavingLargeExportAsZip() throws {
        let app = launch(export: "large")
        app.buttons["Show my memories"].tap()
        app.buttons["Save"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'ZIP files'")).firstMatch.tap()
        app.buttons["Choose a folder and start"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'ready'")).firstMatch.waitForExistence(timeout: 300))
        capture("large-saved")
    }

    /// Uses the pretend page in testdata/server.py, which check.sh starts.
    func testDownloadingFromSnapchat() throws {
        let app = launch(export: nil, extra: ["-snapchat", "http://localhost:8765/"])
        app.buttons["Download from Snapchat"].tap()
        let all = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Download all'")).firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 20))
        capture("download-page")
        let count = try XCTUnwrap(Int(all.label.filter(\.isNumber)))
        all.tap()
        allowNotifications()
        // The queue goes on when the view is closed.
        XCTAssertTrue(app.staticTexts["Waiting for its turn"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["Close"].tap()
        sleep(3)
        app.buttons["Download from Snapchat"].tap()
        XCTAssertTrue(app.staticTexts["The link is too old. Download it again."].waitForExistence(timeout: 90))
        // Every ZIP is cut off once and continues by itself.
        let open = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Open \(count - 1) ZIP")).firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 90))
        XCTAssertTrue(app.staticTexts["\(count - 1) of \(count) downloaded"].exists)
        sleep(1)
        capture("downloaded")
        // Only the one that failed is fetched again.
        app.buttons["Download 1 again"].tap()
        XCTAssertTrue(app.buttons["Download 1 again"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Download 1 again"].waitForExistence(timeout: 40))
        XCTAssertTrue(app.staticTexts["\(count - 1) of \(count) downloaded"].exists)
        open.tap()
        XCTAssertTrue(app.buttons["Show my memories"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.alerts.firstMatch.exists, "They are already in the app, so there is nothing to move")
        app.buttons["Show my memories"].tap()
        XCTAssertTrue(app.buttons.matching(identifier: "memory").firstMatch.waitForExistence(timeout: 5))
    }

    /// The app is stopped by iOS during each download and has to start the next one in the background.
    func testDownloadsGoOnInTheBackground() throws {
        let app = launch(export: nil, extra: ["-snapchat", "http://localhost:8765/slow"])
        app.buttons["Download from Snapchat"].tap()
        let all = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Download all'")).firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 20))
        all.tap()
        allowNotifications()
        XCTAssertTrue(app.staticTexts["Starting"].waitForExistence(timeout: 20))
        XCUIDevice.shared.press(.home)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let notification = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Some downloads stopped'")).firstMatch
        XCTAssertTrue(notification.waitForExistence(timeout: 240))
        capture("notification")
        app.activate()
        XCTAssertTrue(app.staticTexts["2 of 3 downloaded"].waitForExistence(timeout: 5))
    }

    /// There is only room for the first ZIP, so the others wait until it is saved and deleted.
    func testDownloadsWaitForSpace() throws {
        let zips = try FileManager.default.contentsOfDirectory(at: Self.output.appending(path: "small"), includingPropertiesForKeys: [.fileSizeKey])
            .filter { $0.pathExtension == "zip" }
        let first = try XCTUnwrap(zips.first { !$0.lastPathComponent.contains("-") }?.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        let app = launch(export: nil, extra: ["-snapchat", "http://localhost:8765/", "-freeSpace", "\(first + 1000)"])
        app.buttons["Download from Snapchat"].tap()
        let all = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Download all'")).firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Everything may not fit'")).firstMatch.exists)
        capture("free-space")
        app.buttons["Clean up Photos"].tap()
        allowPhotoAccess()
        XCTAssertTrue(app.navigationBars["Clean up Photos"].waitForExistence(timeout: 10))
        sleep(2)
        capture("clean-first")
        app.navigationBars["Clean up Photos"].buttons["Close"].tap()
        all.tap()
        allowNotifications()
        XCTAssertTrue(app.buttons["Open 1 ZIP file"].waitForExistence(timeout: 60))
        XCTAssertTrue(app.staticTexts["Waiting for space. Save and delete the first ones."].firstMatch.waitForExistence(timeout: 20))
        let next = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Download the next'")).firstMatch
        XCTAssertFalse(next.exists)
        capture("waiting-for-space")
        app.buttons["Open 1 ZIP file"].tap()
        app.buttons["Show my memories"].tap()
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Download from Snapchat"].tap()
        XCTAssertTrue(next.waitForExistence(timeout: 20))
    }

    func testFindingBadPhotos() throws {
        let app = launch(export: "small")
        app.buttons["Show my memories"].tap()
        app.tabBars.buttons["Swipe"].tap()
        app.buttons["find-suggestions"].tap()
        let suggestions = app.buttons["open-suggestions"]
        XCTAssertTrue(suggestions.waitForExistence(timeout: 60))
        sleep(1)
        capture("suggestions")
        suggestions.tap()
        let card = app.descendants(matching: .any)["card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertFalse((card.value as? String ?? "").isEmpty)
        sleep(1)
        capture("suggested")
        card.swipeLeft()
        app.buttons["Close"].tap()
        XCTAssertTrue(app.buttons["open-removed"].waitForExistence(timeout: 5))
    }

    func testChoosingBetweenTheSamePhotoWithAndWithoutText() throws {
        let app = launch(export: "copies")
        app.buttons["Show my memories"].tap()
        app.tabBars.buttons["Swipe"].tap()
        app.buttons["find-suggestions"].tap()
        XCTAssertTrue(app.buttons["open-suggestions"].waitForExistence(timeout: 60))
        app.buttons["open-suggestions"].tap()
        let card = app.descendants(matching: .any)["card"].firstMatch
        XCTAssertTrue(app.staticTexts["1 of 3"].waitForExistence(timeout: 5))
        XCTAssertEqual(card.value as? String, "Also saved with text")
        sleep(2)
        capture("pair")
        XCTAssertTrue(app.buttons["Remove both"].exists)
        // The one with text is marked and kept, so it is not shown again.
        let right = card.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5))
        right.tap()
        XCTAssertTrue(app.buttons["Remove the other"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Keep both"].exists)
        sleep(1)
        capture("pair-marked")
        card.swipeLeft()
        XCTAssertTrue(app.staticTexts["2 of 3"].waitForExistence(timeout: 5))
        // Tapping again takes the mark away.
        right.tap()
        XCTAssertTrue(app.buttons["Remove the other"].waitForExistence(timeout: 5))
        right.tap()
        XCTAssertTrue(app.buttons["Remove both"].waitForExistence(timeout: 5))
        card.swipeLeft()
        // Three of the same share a card, so none of them is shown again.
        XCTAssertTrue(app.staticTexts["3 of 3"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Remove all"].exists)
        XCTAssertTrue(app.buttons["Keep all"].exists)
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.25)).tap()
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)).tap()
        XCTAssertTrue(app.buttons["Remove the others"].waitForExistence(timeout: 5))
        sleep(2)
        capture("group-marked")
        card.swipeLeft()
        XCTAssertTrue(app.staticTexts["3 kept, 4 removed, 0 maybe"].waitForExistence(timeout: 5))
        app.buttons["Undo last"].tap()
        XCTAssertTrue(app.staticTexts["3 of 3"].waitForExistence(timeout: 5))
        card.swipeRight()
        XCTAssertTrue(app.staticTexts["4 kept, 3 removed, 0 maybe"].waitForExistence(timeout: 5))
    }

    func testSettings() throws {
        let app = launch(export: "small")
        app.buttons["Show my memories"].tap()
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["ZIP files in the app"].waitForExistence(timeout: 5))
        capture("settings")
        app.swipeUp()
        app.buttons["See what takes up space"].tap()
        XCTAssertTrue(XCUIApplication(bundleIdentifier: "com.apple.Preferences").wait(for: .runningForeground, timeout: 10))
        app.activate()
        app.swipeDown()
        app.buttons["Imported ZIP files"].tap()
        XCTAssertTrue(app.buttons["Add ZIP files"].waitForExistence(timeout: 5))
        sleep(1)
        capture("imports")
        app.buttons["Close"].tap()
        app.buttons["Log out from Snapchat"].tap()
        app.alerts.buttons["Log out"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 5))
    }

    func testGuide() throws {
        let app = launch(export: nil)
        capture("start")
        app.buttons["How to get your files"].tap()
        for step in 1...7 {
            XCTAssertTrue(app.staticTexts["Step \(step) of 7"].waitForExistence(timeout: 5))
            sleep(1)
            capture("guide-\(step)")
            app.buttons[step == 7 ? "Done" : "Next"].tap()
        }
        XCTAssertTrue(app.buttons["Add ZIP files"].waitForExistence(timeout: 5))
    }

    private func launch(export: String?, keepsZips: Bool = true, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-resetStorage", "YES",
                               "-backupFolder", Self.output.appending(path: "backup").path] + extra
        if let export { app.launchArguments += ["-export", Self.output.appending(path: export).path] }
        let backup = Self.output.appending(path: "backup")
        try? FileManager.default.removeItem(at: backup)
        try? FileManager.default.createDirectory(at: backup, withIntermediateDirectories: true)
        app.launch()
        if export != nil {
            XCTAssertTrue(app.alerts.buttons["No, keep them in Files"].waitForExistence(timeout: 20))
            if keepsZips {
                app.alerts.buttons["No, keep them in Files"].tap()
                XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 5))
            }
        }
        return app
    }

    private func capture(_ name: String) {
        let folder = Self.output.appending(path: "screens")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: folder.appending(path: "\(name).png"))
    }
}
