import XCTest

/// Drives the main flows on a demo library and keeps a screenshot of every screen.
final class ScreenshotTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    override func tearDown() {
        // What was on screen when something went wrong.
        if (testRun?.failureCount ?? 0) > 0 { shot("99-failure") }
    }

    private func launch(demo: Bool, language: String = "en") {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-language", language] + (demo ? ["-demoLibrary"] : [])
        app.launch()
    }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 1.2)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "\(element)", file: file, line: line)
        element.tap()
    }

    private func closeSheet() {
        let button = app.buttons["closeSheet"]
        tap(button)
        XCTAssertTrue(button.waitForNonExistence(timeout: 5), "sheet stayed open")
    }

    /// A tap on a menu that is still unfolding can miss, so the menu has to be seen closing.
    private func playerStyle(_ name: String) {
        tap(app.buttons["playerMenu"])
        let item = app.buttons[name]
        tap(item)
        if !item.waitForNonExistence(timeout: 5) { item.tap() }
        XCTAssertTrue(item.waitForNonExistence(timeout: 5), "menu stayed open")
    }

    func testOnboarding() {
        launch(demo: false)
        XCTAssertTrue(app.buttons["importMusic"].waitForExistence(timeout: 20))
        shot("01-onboarding")
    }

    func testMainScreens() {
        launch(demo: true)
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 30))
        shot("02-home")
        app.swipeUp()
        shot("03-home-scrolled")
        app.swipeDown()
        app.swipeDown()

        tap(app.tabBars.buttons["Library"])
        shot("04-library")
        tap(element("library.songs"))
        shot("05-songs")
        app.staticTexts["Aurora Drift"].firstMatch.tap()

        tap(element("miniPlayer"))
        XCTAssertTrue(element("playPause").waitForExistence(timeout: 10))
        shot("06-now-playing")
        element("playPause").tap()
        element("playPause").tap()
        tap(app.buttons["Lyrics"])
        shot("07-lyrics")
        closeSheet()
        tap(app.buttons["Equalizer"].firstMatch)
        tap(app.buttons["Bass Boost"])
        shot("08-equalizer")
        tap(app.buttons["Done"].firstMatch)
        tap(app.buttons["Queue"])
        shot("09-queue")
        closeSheet()
        playerStyle("Visualizer")
        shot("10-visualizer")
        playerStyle("Immersive")
        shot("11-immersive")
        playerStyle("Classic")
        tap(element("closePlayer"))
        XCTAssertTrue(element("closePlayer").waitForNonExistence(timeout: 10), "player stayed open")

        tap(app.tabBars.buttons["Playlists"])
        shot("12-playlists")
        tap(app.staticTexts["Night Drive"])
        shot("13-playlist")

        tap(app.tabBars.buttons["Search"])
        let field = app.searchFields.firstMatch
        tap(field)
        field.typeText("severnii")
        XCTAssertTrue(app.staticTexts["Северный свет"].waitForExistence(timeout: 5), "transliterated search")
        shot("14-search")
    }

    func testRecapSettingsAndTransfer() {
        launch(demo: true)
        tap(app.tabBars.buttons["Library"])
        tap(element("library.recap"))
        shot("15-recap")
        tap(app.tabBars.buttons["Home"])
        tap(element("settings"))
        shot("16-settings")
        tap(app.buttons["Done"])
        tap(app.tabBars.buttons["Library"])
        app.navigationBars.buttons.firstMatch.tap()
        tap(app.buttons["Add Music"])
        tap(app.buttons["Wi-Fi Transfer"])
        XCTAssertTrue(element("transferCode").waitForExistence(timeout: 10))
        shot("17-transfer")
        tap(app.buttons["Done"].firstMatch)

        // A closed service is refused without touching the network.
        tap(app.buttons["Add Music"])
        tap(app.buttons["Download from Link"])
        let field = app.textFields["linkField"]
        tap(field)
        field.typeText("youtube.com/watch")
        tap(app.buttons["findMusic"])
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'YouTube'")).firstMatch.waitForExistence(timeout: 5))
        shot("17b-link")
    }

    func testRussianAndRomanian() {
        launch(demo: true, language: "ru")
        XCTAssertTrue(app.tabBars.buttons["Главная"].waitForExistence(timeout: 30))
        shot("18-home-ru")
        app.terminate()
        launch(demo: true, language: "ro")
        XCTAssertTrue(app.tabBars.buttons["Acasă"].waitForExistence(timeout: 30))
        shot("19-home-ro")
    }
}
