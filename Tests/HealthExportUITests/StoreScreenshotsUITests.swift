import XCTest

/// Captures the five app screens the App Store screenshots are built around,
/// once per interface language, into `docs/appstore/raw/<language>/`.
///
/// It runs only when asked, because it launches the app thirty-odd times:
/// `scripts/capture_store_screens.sh` sets it up and runs it. The backup
/// server shown in Settings is whatever the simulator has stored; fill it in
/// once by hand.
final class StoreScreenshotsUITests: XCTestCase {
    /// Folder name → the value for -AppleLanguages. Folder names match the
    /// first part of the store locale (`ar` for ar-SA, `no` for Norwegian).
    private let languages: [(folder: String, code: String)] = [
        ("en", "en"), ("ar", "ar"), ("ca", "ca"), ("cs", "cs"), ("da", "da"),
        ("de", "de"), ("el", "el"), ("es", "es"), ("fi", "fi"), ("fr", "fr"),
        ("he", "he"), ("hi", "hi"), ("hr", "hr"), ("hu", "hu"), ("id", "id"),
        ("it", "it"), ("ja", "ja"), ("ko", "ko"), ("ms", "ms"), ("no", "nb"),
        ("nl", "nl"), ("pl", "pl"), ("pt-BR", "pt-BR"), ("pt-PT", "pt-PT"),
        ("ro", "ro"), ("ru", "ru"), ("sk", "sk"), ("sv", "sv"), ("th", "th"),
        ("tr", "tr"), ("uk", "uk"), ("vi", "vi"), ("zh-Hans", "zh-Hans"),
        ("zh-Hant", "zh-Hant"),
    ]

    func testCaptureStoreScreens() throws {
        let environment = ProcessInfo.processInfo.environment
        let output = try XCTUnwrap(
            environment["STORE_SCREENSHOTS"],
            "set TEST_RUNNER_STORE_SCREENSHOTS to the output folder"
        )
        let only = environment["STORE_LANGUAGES"].flatMap { $0.isEmpty ? nil : Set($0.split(separator: ",").map(String.init)) }

        try prepare()
        for language in languages where only?.contains(language.folder) ?? true {
            let folder = URL(fileURLWithPath: output).appendingPathComponent(language.folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try capture(language.code, into: folder)
        }
    }

    /// Every format on and the daily backup filled in, so each screen shows
    /// everything the app can do. The server is a placeholder.
    private func prepare() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 20))

        let formats = app.buttons["data.formats"]
        XCTAssertTrue(reveal(formats, in: app))
        formats.tap()
        for format in ["format.ndjson", "format.csv", "format.xml", "format.sqlite"] {
            let row = app.buttons[format]
            XCTAssertTrue(row.waitForExistence(timeout: 10), "\(format) missing")
            if !row.isSelected { row.tap() }
        }
        app.navigationBars.buttons.element(boundBy: 0).tap()
        settle(app)

        app.buttons["settings"].tap()
        settle(app)
        let password = app.secureTextFields.firstMatch
        if password.exists, (password.value as? String ?? "").filter({ $0 == "•" }).isEmpty {
            password.tap()
            password.typeText("store-screenshot")
        }
        let automatic = app.switches["settings.automatic"]
        if automatic.exists, automatic.value as? String != "1" {
            automatic.switches.firstMatch.exists ? automatic.switches.firstMatch.tap() : automatic.tap()
        }
        // Settings are saved when the sheet closes.
        app.navigationBars.buttons.element(boundBy: app.navigationBars.buttons.count - 1).tap()
        settle(app)
    }

    private func capture(_ code: String, into folder: URL) throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(\(code))", "-AppleLocale", code.replacingOccurrences(of: "-", with: "_")]
        app.launch()
        defer { app.terminate() }

        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 20), "\(code): the main screen never appeared")
        try save("01-main", into: folder)

        for (identifier, name) in [("data.formats", "02-formats"), ("data.other", "03-data"), ("data.sampleTypes", "04-types")] {
            let row = app.buttons[identifier]
            XCTAssertTrue(reveal(row, in: app), "\(code): \(identifier) never came into view")
            row.tap()
            settle(app)
            try save(name, into: folder)
            app.navigationBars.buttons.element(boundBy: 0).tap()
            settle(app)
        }

        app.buttons["settings"].tap()
        settle(app)
        try save("05-settings", into: folder, fromHost: true)
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        let safeBottom = app.frame.maxY - 160
        for _ in 0..<10 {
            if element.exists, element.isHittable, element.frame.maxY < safeBottom { return true }
            app.swipeUp()
            settle(app)
        }
        return false
    }

    /// Navigation pushes animate; a capture mid-animation shows two screens.
    private func settle(_ app: XCUIApplication) {
        _ = app.staticTexts.firstMatch.waitForExistence(timeout: 2)
        Thread.sleep(forTimeInterval: 1.2)
    }

    /// XCUIScreen leaves secure fields blank, so the Settings capture is asked
    /// of the host instead: the test drops `<name>.request` and the host loop
    /// in scripts/capture_store_screens.sh answers it with `simctl io`.
    private func save(_ name: String, into folder: URL, fromHost: Bool = false) throws {
        let png = folder.appendingPathComponent("\(name).png")
        guard fromHost else {
            try XCUIScreen.main.screenshot().pngRepresentation.write(to: png)
            return
        }
        try? FileManager.default.removeItem(at: png)
        let request = folder.appendingPathComponent("\(name).request")
        try Data().write(to: request)
        let deadline = Date().addingTimeInterval(30)
        while FileManager.default.fileExists(atPath: request.path), Date() < deadline {
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: png.path), "the host never captured \(name)")
    }
}
