#if os(tvOS)
import XCTest

@MainActor
final class TVSignStudioUITests: XCTestCase {
    private func launch(saved: String, hours: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ss-text", "THE FRONT DOOR IS OPEN", "--tv-last-mode", saved, "--tv-hours-ago", hours]
        app.launch()
        return app
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let proof = XCTAttachment(screenshot: app.screenshot())
        proof.name = name
        proof.lifetime = .keepAlways
        add(proof)
    }

    func testAgedLaunchShowsPreviewAndBothRemoteButtonsToggle() {
        let app = launch(saved: "editor", hours: "19")
        let sign = app.buttons["TVFullSign"]
        let field = app.descendants(matching: .any)["TVTextField"]
        XCTAssertTrue(app.buttons["TVControl.edit"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["TVControl.play"].exists)
        XCTAssertFalse(field.exists)
        capture(app, "TV preview - old session")
        XCUIRemote.shared.press(.playPause)
        XCTAssertTrue(sign.waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["TVControl.play"].exists)
        capture(app, "TV full display")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        capture(app, "TV editor before keyboard")
        XCUIRemote.shared.press(.playPause)
        XCTAssertTrue(sign.waitForExistence(timeout: 4))
    }

    func testRecentDisplayAndEditorStatesRestoreWithoutOpeningKeyboard() {
        let display = launch(saved: "display", hours: "17")
        XCTAssertTrue(display.buttons["TVFullSign"].waitForExistence(timeout: 6))
        XCTAssertFalse(display.buttons["TVControl.edit"].exists)
        display.terminate()
        let editor = launch(saved: "editor", hours: "17")
        XCTAssertTrue(editor.descendants(matching: .any)["TVTextField"].waitForExistence(timeout: 6))
        XCTAssertFalse(editor.keyboards.firstMatch.exists)
    }
}
#endif
