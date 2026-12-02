import XCTest
import Vision

final class QueueTouchTests: XCTestCase {
    let app = XCUIApplication()
    var header: XCUIElement { app.staticTexts["player-header"] }
    var table: XCUIElement { app.tables["retrine.queue"] }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func grip() -> XCUICoordinate {
        let cell = table.cells.containing(NSPredicate(format: "label == %@", "Song 2")).firstMatch
        XCTAssertTrue(cell.exists, app.debugDescription)
        return cell.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
            .withOffset(CGVector(dx: -28, dy: 0))
    }

    func testPullStartingOnGripDoesNotDismiss() {
        app.launchArguments = ["-updateOnTouch"]
        app.launch()
        let start = grip()
        start.press(forDuration: 0, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 360)),
                    withVelocity: XCUIGestureVelocity(rawValue: 4800), thenHoldForDuration: 0)
        XCTAssertNotEqual(header.label, "Dismissed")
        XCTAssertTrue(table.isHittable)

        let title = header.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        title.press(forDuration: 0, thenDragTo: title.withOffset(CGVector(dx: 0, dy: 140)))
        XCTAssertEqual(header.label, "Dismissed")
    }

    func testQuickGripDragSubmitsReorder() {
        app.launchArguments = ["-delayForQueuePan"]
        app.launch()
        let target = table.cells.containing(NSPredicate(format: "label == %@", "Song 0")).firstMatch
        let drop = target.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.1))
        grip().press(forDuration: 0, thenDragTo: drop, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertEqual(header.label, "Song 2 at 0")
    }

    func testAutoscrollingDrop() throws {
        app.launchArguments = ["-holdQueueAcknowledgement"]
        app.launch()
        let bottom = table.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.99))
        grip().press(forDuration: 0.35, thenDragTo: bottom, withVelocity: .slow, thenHoldForDuration: 6)
        let screenshot = app.screenshot()
        let slot = Int(header.label.components(separatedBy: " ").last ?? "") ?? -1
        XCTAssertGreaterThan(slot, 12, "Drop must be beyond the initially visible rows: \(header.label)")
        let picture = XCTAttachment(screenshot: screenshot)
        picture.name = "Autoscrolled drop"
        picture.lifetime = .keepAlways
        add(picture)
        let titles = VNRecognizeTextRequest()
        titles.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: XCTUnwrap(screenshot.image.cgImage)).perform([titles])
        let visible = (titles.results ?? []).sorted { $0.boundingBox.midY > $1.boundingBox.midY }
            .compactMap { $0.topCandidates(1).first?.string }
        // Song 2 moved down: the track immediately above its new slot was originally at that slot.
        for number in (slot - 3)...slot {
            XCTAssertTrue(visible.contains("Song \(number)"), "Missing Song \(number) after drop: \(visible)")
        }
        let songs = visible.filter { $0.hasPrefix("Song ") && Int($0.dropFirst(5)) != nil }
        let moved = try XCTUnwrap(songs.firstIndex(of: "Song 2"), "Dropped title not rendered: \(visible)")
        XCTAssertEqual(songs.prefix(moved).last, "Song \(slot)", "Wrong dropped order: \(songs)")
        let row = table.cells.containing(NSPredicate(format: "label == %@", "Song \(slot - 5)")).firstMatch
        XCTAssertTrue(row.isHittable)
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.5))
        let before = row.frame.midY
        start.press(forDuration: 0, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 180)))
        XCTAssertNotEqual(header.label, "Dismissed")
        XCTAssertGreaterThan(row.frame.midY, before)
    }

    func testPullFromToggleScrollsQueue() {
        app.launch()
        let song = table.cells.containing(NSPredicate(format: "label == %@", "Song 2")).firstMatch
        let before = song.frame.midY
        let toggle = app.buttons["AutoMix"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        toggle.tap()
        XCTAssertEqual(app.buttons["AutoMix"].value as? String, "On")
        toggle.press(forDuration: 0, thenDragTo: toggle.withOffset(CGVector(dx: 0, dy: -90)))
        XCTAssertLessThan(song.frame.midY, before)
        XCTAssertEqual(app.buttons["AutoMix"].value as? String, "On")
        song.tap()
        XCTAssertEqual(header.label, "Song 2")
    }

    func pullFromFirstRowPastList() {
        let song = table.cells.containing(NSPredicate(format: "label == %@", "Song 0")).firstMatch
        let body = song.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
        let outside = table.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 1))
            .withOffset(CGVector(dx: 0, dy: 30))
        body.press(forDuration: 0, thenDragTo: outside, withVelocity: .slow, thenHoldForDuration: 0)
    }

    func offsets() throws -> (minimum: Double, current: Double) {
        let values = try XCTUnwrap(header.value as? String).split(separator: " ")
        XCTAssertEqual(values.count, 2)
        return (try XCTUnwrap(Double(values[0])), try XCTUnwrap(Double(values[1])))
    }

    func checkTopPull(_ arguments: [String]) throws {
        app.launchArguments = arguments
        app.launch()
        XCTAssertEqual(try offsets().current, 0, accuracy: 1, "Start at the absolute top, in pixels")
        pullFromFirstRowPastList()
        XCTAssertEqual(header.label, "Player", "No outer dismiss may begin")
        let end = try offsets()
        print("Inset-adjusted pixels (\(arguments)): minimum during pull \(end.minimum), settled \(end.current)")
        XCTAssertLessThan(end.minimum, -1, "The table must move under the finger")
        XCTAssertEqual(end.current, 0, accuracy: 1, "The table must spring back after release")
        let outside = header.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        outside.press(forDuration: 0, thenDragTo: outside.withOffset(CGVector(dx: 0, dy: 220)))
        XCTAssertEqual(header.label, arguments.contains("-overlay") ? "Overlay dismiss began" : "Dismissed")
    }

    func testBodyPullAtAbsoluteTop() throws {
        try checkTopPull(["-overlay"])
    }

    func testShortQueuePullAtAbsoluteTop() throws {
        try checkTopPull(["-shortQueue"])
    }

    func testPullFromUpcomingRevealsHistory() throws {
        app.launchArguments = ["-overlay", "-history"]
        app.launch()
        XCTAssertGreaterThan(try offsets().current, 1, "Upcoming must start below History")
        pullFromFirstRowPastList()
        XCTAssertEqual(try offsets().current, 0, accuracy: 1)
        let earlier = table.staticTexts["Earlier song"].firstMatch
        XCTAssertTrue(earlier.exists && table.frame.contains(earlier.frame))
        XCTAssertEqual(header.label, "Player")
        table.buttons["Clear"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.staticTexts["Hide the history shown on this page? Your Spotify history and upcoming songs won't change."].exists)
    }
}
