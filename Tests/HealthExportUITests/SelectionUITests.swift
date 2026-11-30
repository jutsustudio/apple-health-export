import XCTest

/// The screen is a list of things to switch on and off, and every one of them
/// once did nothing: a decorative border was sitting above the cards in the
/// hit-testing tree and swallowing the taps. Unit tests cannot see that — the
/// model was always correct — so the check has to go through the interface.
final class SelectionUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// The list is lazy, so a row below the fold is not in the tree at all —
    /// and the Export bar floats over the bottom of the screen, so a row that
    /// is technically hittable can still be underneath it. Scroll until the
    /// row sits clear of the bar.
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        let safeBottom = app.frame.maxY - 160

        for _ in 0..<10 {
            if element.exists, element.isHittable, element.frame.maxY < safeBottom {
                return true
            }
            app.swipeUp()
            _ = app.staticTexts.firstMatch.waitForExistence(timeout: 1)
        }
        return false
    }

    /// Formats live one screen in, behind a summary row.
    private func openFormats(in app: XCUIApplication) {
        let entry = app.buttons["data.formats"]
        XCTAssertTrue(reveal(entry, in: app), "the formats row never came into view")
        entry.tap()
    }

    func testTappingAFormatRowTogglesIt() {
        let app = XCUIApplication()
        app.launch()
        openFormats(in: app)

        let row = app.buttons["format.csv"]
        XCTAssertTrue(row.waitForExistence(timeout: 20), "the formats screen never appeared")

        let before = row.isSelected
        row.tap()
        XCTAssertNotEqual(row.isSelected, before, "tapping the row changed nothing")

        row.tap()
        XCTAssertEqual(row.isSelected, before, "tapping it back did not restore it")
    }

    /// The row is tapped away from its label, where a missing content shape
    /// leaves a hole.
    func testTheWholeRowIsTappableNotJustTheLabel() {
        let app = XCUIApplication()
        app.launch()
        openFormats(in: app)

        let row = app.buttons["format.xml"]
        XCTAssertTrue(row.waitForExistence(timeout: 20))

        let before = row.isSelected
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertNotEqual(row.isSelected, before, "the right-hand end of the row is dead")
    }

    /// The picker is a List, which is a different hit-testing world from the
    /// cards on the first screen.
    func testTappingATypeInsideThePickerTogglesIt() {
        let app = XCUIApplication()
        app.launch()

        let entry = app.buttons["data.sampleTypes"]
        XCTAssertTrue(reveal(entry, in: app), "the sample types row never came into view")
        entry.tap()

        // The list is lazy and sorted by group, so a named type is usually
        // off screen. Searching brings it to the top and exercises the field.
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10), "no search field in the picker")
        search.tap()
        search.typeText("Step Count")

        let row = app.buttons["HKQuantityTypeIdentifierStepCount"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the type list never appeared")

        let before = row.isSelected
        row.tap()
        XCTAssertNotEqual(row.isSelected, before, "tapping a type in the list changed nothing")
    }

    /// A switch that keeps nothing is the same to a person as one that does
    /// not move. This one did both: it was disabled until a destination
    /// existed, and its state was only written when Save was pressed — so
    /// dismissing the sheet by swiping, which is how a sheet is dismissed,
    /// threw the change away.
    func testTheDailySwitchMovesAndIsRemembered() {
        let app = XCUIApplication()
        app.launch()

        app.buttons["settings"].tap()
        let toggle = app.switches["settings.automatic"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), "the settings screen never opened")
        XCTAssertTrue(toggle.isEnabled, "the switch cannot be moved at all")

        let before = toggle.value as? String
        // The row is wide and the control sits at its trailing edge; a tap in
        // the middle lands on the label.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertNotEqual(toggle.value as? String, before, "tapping the switch changed nothing")
        let after = toggle.value as? String

        app.buttons["Done"].tap()
        app.buttons["settings"].tap()
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertEqual(toggle.value as? String, after, "the switch forgot what it was set to")
    }

    func testTheSampleTypesRowOpensThePicker() {
        let app = XCUIApplication()
        app.launch()

        let row = app.buttons["data.sampleTypes"]
        XCTAssertTrue(reveal(row, in: app), "the sample types row never came into view")
        row.tap()

        XCTAssertTrue(app.navigationBars["Sample types"].waitForExistence(timeout: 10),
                      "the picker did not open")
    }
}
