import XCTest

@MainActor
final class MemoryRestorerUITests: XCTestCase {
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
        // The simulator's Photos can have the same photo from earlier runs.
        let saveAnyway = app.alerts.buttons["Save anyway"]
        if saveAnyway.waitForExistence(timeout: 30) {
            capture("already-in-photos")
            saveAnyway.tap()
        }
        XCTAssertTrue(app.buttons["Saved"].waitForExistence(timeout: 10))

        // Opened again, it says that the photo is already there.
        app.buttons["Close"].tap()
        XCTAssertTrue(app.buttons["Close"].waitForNonExistence(timeout: 5))
        memories.element(boundBy: 1).tap()
        XCTAssertTrue(app.staticTexts["October 10, 2024"].waitForExistence(timeout: 5))
        // The picture shown has to be the one that was opened, so there is another one before it.
        app.swipeRight()
        XCTAssertTrue(app.staticTexts["October 10, 2024"].waitForNonExistence(timeout: 5))
        app.swipeLeft()
        XCTAssertTrue(app.staticTexts["October 10, 2024"].waitForExistence(timeout: 5))
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(app.alerts["Already in Photos"].waitForExistence(timeout: 30))
        app.alerts.buttons["OK"].tap()
        XCTAssertTrue(app.buttons["Already in Photos"].waitForExistence(timeout: 5))
        app.buttons["Delete"].firstMatch.tap()
        // A video from the same second comes next, and it is not saved.
        XCTAssertTrue(app.buttons["Already in Photos"].waitForNonExistence(timeout: 5))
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

    /// Also grants photo access, which the saver tests in MemoryRestorerTests rely on.
    func testSavingToPhotosTwiceSkipsEverything() throws {
        let app = launch(export: "small")
        app.buttons["Show my memories"].tap()
        for round in 1...2 {
            app.buttons["Save"].tap()
            app.buttons["Save to Photos"].tap()
            if round == 1 { allowPhotoAccess() }
            XCTAssertTrue(app.buttons["Open Photos"].waitForExistence(timeout: 90))
            let notNow = app.alerts.buttons["Not now"]
            if notNow.waitForExistence(timeout: 2) { notNow.tap() }
            if round == 2 {
                XCTAssertTrue(app.staticTexts["Nothing new was saved"].exists)
                capture("saved-again")
            }
            app.buttons["Close"].tap()
        }
    }

    /// Only what is in Photos right now counts, however it was saved and whatever the app remembers.
    func testSavingAgainWhatWasDeletedFromPhotos() throws {
        var app = launch(export: "again")
        app.buttons["Show my memories"].tap()
        XCTAssertEqual(saveTwoTogether(in: app), "2 memories added to Photos")
        XCTAssertEqual(saveTwoTogether(in: app), "Nothing new was saved")
        XCTAssertEqual(saveAlone(in: app), "Already in Photos")
        app.terminate()

        app = launch(export: "again", extra: ["-emptiesAlbum", "YES"], resets: false) { self.allowDeletion(in: $0) }
        app.buttons["Show my memories"].tap()
        XCTAssertEqual(saveAlone(in: app), "Saved")
        XCTAssertEqual(saveTwoTogether(in: app), "1 memory added to Photos")
        XCTAssertEqual(saveTwoTogether(in: app), "Nothing new was saved")
    }

    /// The first two in the album. Returns the headline.
    private func saveTwoTogether(in app: XCUIApplication) -> String {
        let memories = app.buttons.matching(identifier: "memory")
        XCTAssertTrue(memories.firstMatch.waitForExistence(timeout: 10))
        app.buttons["Select"].tap()
        for index in 0...1 {
            memories.element(boundBy: index).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(app.staticTexts["2 selected"].waitForExistence(timeout: 5))
        app.buttons["Save"].tap()
        app.buttons["Save to Photos"].tap()
        allowPhotoAccess()
        XCTAssertTrue(app.buttons["Open Photos"].waitForExistence(timeout: 30))
        let headline = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'added to Photos' OR label == 'Nothing new was saved'"))
        let label = headline.firstMatch.label
        app.buttons["Close"].tap()
        XCTAssertTrue(app.buttons["Open Photos"].waitForNonExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        return label
    }

    /// The first one in the album. Returns what the button says afterwards.
    private func saveAlone(in app: XCUIApplication) -> String {
        let memories = app.buttons.matching(identifier: "memory")
        XCTAssertTrue(memories.firstMatch.waitForExistence(timeout: 10))
        memories.firstMatch.tap()
        app.buttons["Save"].firstMatch.tap()
        allowPhotoAccess()
        let isCopy = app.alerts["Already in Photos"].waitForExistence(timeout: 5)
        if isCopy { app.alerts.buttons["OK"].tap() }
        let label = ["Saved", "Already in Photos"].first { app.buttons[$0].waitForExistence(timeout: 5) } ?? "Nothing"
        app.buttons["Close"].tap()
        XCTAssertTrue(app.buttons["Close"].waitForNonExistence(timeout: 5))
        return label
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
        app.buttons["Start swiping"].tap()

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
        let memories = app.buttons.matching(identifier: "memory")
        XCTAssertTrue(memories.firstMatch.waitForExistence(timeout: 10))
        // The album has to know where its photos are also after it has been left.
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(memories.firstMatch.waitForNonExistence(timeout: 5))
        app.tabBars.buttons["Album"].tap()
        XCTAssertTrue(memories.firstMatch.waitForExistence(timeout: 5))
        app.buttons["Select"].tap()
        // The first month has one photo, so photos 1 to 3 form the next row and 4 to 6 the one below.
        let start = memories.element(boundBy: 1).coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        let end = memories.element(boundBy: 5).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let corner = memories.element(boundBy: 2).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: corner)
        XCTAssertTrue(app.staticTexts["2 selected"].waitForExistence(timeout: 5))
        // Starting on a selected one deselects.
        corner.press(forDuration: 0.05, thenDragTo: start)
        XCTAssertTrue(app.staticTexts["0 selected"].waitForExistence(timeout: 5))
        start.press(forDuration: 0.05, thenDragTo: corner)
        XCTAssertTrue(app.staticTexts["2 selected"].waitForExistence(timeout: 5))
        memories.element(boundBy: 3).coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: memories.element(boundBy: 3).coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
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
        app.tabBars.buttons["Settings"].tap()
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
        XCTAssertTrue(delete.waitForExistence(timeout: 240))
        sleep(1)
        capture("delete-zips")
        let warning = NSPredicate(format: "label BEGINSWITH 'Look through your memories in Photos'")
        XCTAssertTrue(app.staticTexts.matching(warning).firstMatch.exists)
        if !app.alerts.firstMatch.exists { delete.tap() }
        app.alerts.buttons["Delete"].tap()
        XCTAssertTrue(app.tabBars.firstMatch.waitForNonExistence(timeout: 10))
        let left = try files.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".zip") }
        XCTAssertEqual(left, [])

        // The rest of Photos can be cleaned too.
        let clean = app.buttons["clean-photos"]
        XCTAssertTrue(clean.waitForExistence(timeout: 5))
        capture("clean-prompt")
        app.buttons["Add new memories"].tap()
        XCTAssertTrue(app.staticTexts["Ready for the new ones"].waitForExistence(timeout: 5))
        app.buttons["Next"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Your newest memory'")).firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        capture("guide-new-range")
        app.buttons["Close"].tap()
        XCTAssertTrue(app.buttons["Close"].waitForNonExistence(timeout: 5))
        clean.tap()
        XCTAssertTrue(app.buttons["Start swiping"].waitForExistence(timeout: 20))
        let count = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'left to swipe'")).firstMatch
        let before = try XCTUnwrap(Int(count.label.filter(\.isNumber)))
        app.buttons["Start swiping"].tap()
        let card = app.descendants(matching: .any)["card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        sleep(2)
        capture("clean-swipe")
        card.swipeLeft()
        sleep(1)
        card.swipeRight()
        sleep(1)
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["\((before - 2).formatted(.number.locale(Locale(identifier: "en_US")))) left to swipe"].waitForExistence(timeout: 5))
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
        app.buttons["open-filter"].tap()
        app.buttons["Only videos"].tap()
        sleep(1)
        capture("swipe-filter")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.staticTexts["7 left to swipe"].waitForExistence(timeout: 5))
        app.buttons["Start swiping"].tap()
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

    func testFindingBadPhotos() throws {
        let app = launch(export: "small")
        app.buttons["Show my memories"].tap()
        app.tabBars.buttons["Swipe"].tap()
        app.buttons["open-recommended"].tap()
        sleep(1)
        capture("find-suggestions")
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
        app.navigationBars.buttons["Swipe"].tap()
        XCTAssertTrue(app.buttons["open-removed"].waitForExistence(timeout: 5))
    }

    func testChoosingBetweenTheSamePhotoWithAndWithoutText() throws {
        let app = launch(export: "copies")
        app.buttons["Show my memories"].tap()
        app.tabBars.buttons["Swipe"].tap()
        app.buttons["open-recommended"].tap()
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
        // With nothing left to recommend, the page only offers to go through everything.
        app.buttons["Done"].tap()
        app.navigationBars.buttons["Swipe"].tap()
        XCTAssertTrue(app.buttons["Start swiping"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["open-recommended"].exists)
        capture("swipe-nothing-recommended")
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

        // The short one can be chosen the first time too.
        app.buttons["How to get your files"].tap()
        app.buttons["Only new ones"].tap()
        XCTAssertTrue(app.staticTexts["Ready for the new ones"].waitForExistence(timeout: 5))
        for step in 1...3 {
            XCTAssertTrue(app.staticTexts["Step \(step) of 3"].waitForExistence(timeout: 5))
            app.buttons[step == 3 ? "Done" : "Next"].tap()
        }
        XCTAssertTrue(app.buttons["Add ZIP files"].waitForExistence(timeout: 5))
    }

    func testGuideAsksToSaveTheOldOnesFirst() throws {
        let app = launch(export: "small")
        app.buttons["Show my memories"].tap()
        app.tabBars.buttons["Settings"].tap()
        app.buttons["How to get your files"].tap()
        app.buttons["Only new ones"].tap()
        XCTAssertTrue(app.buttons["Save the old ones"].waitForExistence(timeout: 5))
        sleep(1)
        capture("guide-new-old-zips")
        app.buttons["Save the old ones"].tap()
        XCTAssertTrue(app.buttons["Save to Photos"].waitForExistence(timeout: 5))
    }

    private func launch(export: String?, keepsZips: Bool = true, extra: [String] = [], resets: Bool = true,
                        afterLaunch: (XCUIApplication) -> Void = { _ in }) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-resetStorage", resets ? "YES" : "NO",
                               "-backupFolder", Self.output.appending(path: "backup").path] + extra
        if let export { app.launchArguments += ["-export", Self.output.appending(path: export).path] }
        let backup = Self.output.appending(path: "backup")
        try? FileManager.default.removeItem(at: backup)
        try? FileManager.default.createDirectory(at: backup, withIntermediateDirectories: true)
        app.launch()
        afterLaunch(app)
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
