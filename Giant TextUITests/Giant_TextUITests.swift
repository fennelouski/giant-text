//
//  Giant_TextUITests.swift
//  Giant TextUITests
//
//  Created by Nathan Fennel on 7/27/25.
//

import XCTest
#if os(iOS)
import UIKit
#endif

#if !os(tvOS)

final class Giant_TextUITests: XCTestCase {

    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.

        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false

        // In UI tests it's important to set the initial state - such as interface orientation - required for your tests before they run. The setUp method is a good place to do this.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    @MainActor
    func testWelcomeScreenTouchHandling() throws {
        // Reset UserDefaults to ensure welcome screen shows
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-welcome-screen"]
        app.launch()
        
        // Wait for app to launch and welcome screen to appear
        let welcomeScreen = app.otherElements["WelcomeView"]
        XCTAssertTrue(welcomeScreen.waitForExistence(timeout: 5), "Welcome screen should appear")
        
        // Test that we can tap the "Get Started" button
        let getStartedButton = app.buttons["GetStartedButton"]
        XCTAssertTrue(getStartedButton.exists, "Get Started button should exist")
        XCTAssertTrue(getStartedButton.isEnabled, "Get Started button should be enabled")
        
        capture(app, name: "Welcome")
        // Test tapping the button
        getStartedButton.tap()
        
        // Verify the welcome screen disappears
        XCTAssertTrue(welcomeScreen.waitForNonExistence(timeout: 5), "Welcome screen should disappear after tapping Get Started")
    }
    
    @MainActor
    func testWelcomeScreenScrolling() throws {
        // Reset UserDefaults to ensure welcome screen shows
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-welcome-screen"]
        app.launch()
        
        // Wait for welcome screen to appear
        let welcomeScreen = app.otherElements["WelcomeView"]
        XCTAssertTrue(welcomeScreen.waitForExistence(timeout: 5), "Welcome screen should appear")
        
        // Test scrolling by attempting to scroll the welcome screen
        let scrollView = welcomeScreen.scrollViews.firstMatch
        XCTAssertTrue(scrollView.exists, "ScrollView should exist in welcome screen")
        
        // Perform a scroll gesture
        scrollView.swipeUp()
        
        // Verify the scroll view is still accessible
        XCTAssertTrue(scrollView.exists, "ScrollView should still exist after scrolling")
    }
    
    @MainActor
    func testWelcomeScreenDismissGesture() throws {
        // Reset UserDefaults to ensure welcome screen shows
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-welcome-screen"]
        app.launch()
        
        // Wait for welcome screen to appear
        let welcomeScreen = app.otherElements["WelcomeView"]
        XCTAssertTrue(welcomeScreen.waitForExistence(timeout: 5), "Welcome screen should appear")
        
        // Test tapping outside the welcome screen to dismiss
        // Tap in the top-left corner of the screen (outside the welcome screen)
        let screen = app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.1))
        screen.tap()
        
        // Verify the welcome screen disappears
        XCTAssertTrue(welcomeScreen.waitForNonExistence(timeout: 5), "Welcome screen should disappear after tapping outside")
    }
    
    @MainActor
    func testWelcomeScreenContentInteraction() throws {
        // Reset UserDefaults to ensure welcome screen shows
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-welcome-screen"]
        app.launch()
        
        // Wait for welcome screen to appear
        let welcomeScreen = app.otherElements["WelcomeView"]
        XCTAssertTrue(welcomeScreen.waitForExistence(timeout: 5), "Welcome screen should appear")
        
        // Test that we can interact with content elements
        let appLogo = welcomeScreen.images["AppLogo"]
        XCTAssertTrue(appLogo.exists, "App logo should exist")
        
        let titleText = welcomeScreen.staticTexts["Welcome to Giant Text!"]
        XCTAssertTrue(titleText.exists, "Title text should exist")
        
        // Test tapping on the welcome screen content (should not dismiss)
        titleText.tap()
        
        // Verify the welcome screen is still visible
        XCTAssertTrue(welcomeScreen.exists, "Welcome screen should still be visible after tapping content")
    }
    
    @MainActor
    func testWelcomeScreenKeyboardNotShown() throws {
        // Reset UserDefaults to ensure welcome screen shows
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-welcome-screen"]
        app.launch()
        
        // Wait for welcome screen to appear
        let welcomeScreen = app.otherElements["WelcomeView"]
        XCTAssertTrue(welcomeScreen.waitForExistence(timeout: 5), "Welcome screen should appear")
        
        // Verify that no keyboard is shown
        let keyboard = app.keyboards.firstMatch
        XCTAssertFalse(keyboard.exists, "Keyboard should not be shown when welcome screen is displayed")
        
        // Test tapping the Get Started button
        let getStartedButton = app.buttons["GetStartedButton"]
        getStartedButton.tap()
        
        XCTAssertTrue(welcomeScreen.waitForNonExistence(timeout: 5), "Welcome screen should disappear")
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "Starting a message should open the editor")
    }

    #if os(iOS)
    @MainActor
    func testTranslationPickerAndPasteRemainAvailable() {
        let app = XCUIApplication()
        app.launchArguments = ["--ss-text", "Hi", "-AppleLanguages", "(en)"]
        app.launch()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let editor = app.textViews["GiantTextEditor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["PasteSignButton"].firstMatch.exists)
        let translation = app.descendants(matching: .any)["TranslateSignButton"].firstMatch
        XCTAssertTrue(translation.waitForExistence(timeout: 5))
        XCTAssertTrue(translation.isHittable)
        translation.press(forDuration: 0.7)
        XCTAssertTrue(app.navigationBars["Languages"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["TranslationSourcePicker"].firstMatch.exists)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] %@", "uncertain")).firstMatch.exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertEqual(editor.value as? String, "Hi")
        let chooser = app.buttons["TranslationLanguagePickerButton"]
        XCTAssertTrue(chooser.waitForExistence(timeout: 5))
        chooser.tap()
        XCTAssertTrue(app.navigationBars["Languages"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testDirectPasteButtonReplacesMultilineSignAndCanUndo() throws {
        // Only run this test in an isolated simulator. Do not copy fixture data
        // to the clipboard of a physical device or a user's regular simulator.
        #if targetEnvironment(simulator)
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"]?.hasPrefix("Giant Paste QA") == true, "Run on a disposable Giant Paste QA simulator only")
        let pasted = "0012\n34 56\n\n789\n"
        UIPasteboard.general.string = pasted
        let app = XCUIApplication()
        app.launchArguments = ["--ss-text", "ORIGINAL SIGN", "-AppleLanguages", "(en)"]
        app.launch()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let editor = app.textViews["GiantTextEditor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let paste = app.descendants(matching: .any)["PasteSignButton"].firstMatch
        XCTAssertTrue(paste.waitForExistence(timeout: 5))
        XCTAssertTrue(paste.isHittable)
        XCTAssertTrue(paste.isEnabled)
        paste.tap()
        let exactText = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", pasted), object: editor)
        XCTAssertEqual(XCTWaiter.wait(for: [exactText], timeout: 5), .completed)
        paste.tap()
        XCTAssertEqual(editor.value as? String, pasted)
        let menu = app.buttons["OverflowMenu"]
        menu.tap()
        app.buttons["Undo"].tap()
        XCTAssertEqual(editor.value as? String, "ORIGINAL SIGN")
        #endif
    }

    @MainActor
    func testTypingAndFormattingKeepKeyboardResponsiveAndPersistText() {
        let app = XCUIApplication()
        app.launchArguments = ["--ss-text", "SEED SIGN", "-AppleLanguages", "(en)"]
        app.launch()
        let menu = app.buttons["OverflowMenu"]
        XCTAssertTrue(menu.waitForNonExistence(timeout: 5))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))

        let editor = app.textViews["GiantTextEditor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let done = app.buttons["done_editing_accessibility"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        let firstBurst = "ABCDEF"
        let clock = ContinuousClock()
        let start = clock.now
        editor.typeText(firstBurst)
        XCTAssertLessThan(start.duration(to: clock.now), .seconds(9), "Typing must not stall the input session")
        XCTAssertTrue((editor.value as? String)?.uppercased().contains(firstBurst) == true)

        let bold = app.buttons["bold"]
        let evidence = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        evidence.name = "After typing before Bold"
        evidence.lifetime = .keepAlways
        add(evidence)
        print("BOLD exists=\(bold.exists) hittable=\(bold.isHittable) frame=\(bold.frame); keyboard=\(app.keyboards.firstMatch.frame); done=\(done.frame)")
        XCTAssertTrue(bold.isHittable)
        let selected = bold.isSelected
        bold.tap()
        XCTAssertNotEqual(bold.isSelected, selected)
        XCTAssertTrue(done.isHittable)
        editor.typeText("GHIJKL")
        let edited = editor.value as? String ?? ""
        XCTAssertTrue(edited.uppercased().contains("ABCDEFGHIJKL"), "Formatting must not reset the insertion point")
        XCTAssertTrue(edited.contains("SEED SIGN"))
        done.tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))

        app.terminate()
        app.launchArguments = ["-AppleLanguages", "(en)"]
        app.launch()
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertEqual(editor.value as? String, edited, "Done must persist the latest typed text")
    }

    @MainActor
    func testLongSignKeepsEditorResponsive() {
        let app = XCUIApplication()
        let sign = Array(repeating: "Bring the wide blue notebook to the front desk", count: 21).joined(separator: " ")
        app.launchArguments = ["--ss-text", sign]
        app.launch()
        let menu = app.buttons["OverflowMenu"]
        XCTAssertTrue(menu.waitForNonExistence(timeout: 5))
        let clock = ContinuousClock()
        let start = clock.now
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        XCTAssertLessThan(start.duration(to: clock.now), .seconds(5))
        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertEqual(editor.value as? String, sign)
    }
    #endif

    @MainActor
    func testOverflowHelpAndEditing() throws {
        exerciseOverflowHelpAndEditing()
    }

    @MainActor
    func testOverflowHelpWithLargeTextAndDarkAppearance() throws {
        exerciseOverflowHelpAndEditing(arguments: ["-appearanceMode", "dark", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
    }

    @MainActor
    private func exerciseOverflowHelpAndEditing(arguments: [String] = []) {
        let app = XCUIApplication()
        app.launchArguments = ["--ss-text", "HELLO"] + arguments
        app.launch()

        let menu = app.buttons["OverflowMenu"]
        XCTAssertTrue(menu.waitForNonExistence(timeout: 5), "Display mode must not show controls")
        capture(app, name: "Display")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "Tap the sign to edit")
        XCTAssertFalse(menu.staticTexts["Options"].exists)
        menu.tap()
        app.buttons["HelpMenuItem"].tap()
        XCTAssertTrue(app.staticTexts["Open editing actions, Settings, and Help."].waitForExistence(timeout: 5))
        capture(app, name: "Help")
        app.buttons["CloseHelpButton"].tap()

        let keyboardTip = app.buttons["Continue"]
        if keyboardTip.waitForExistence(timeout: 2) { keyboardTip.tap() }
        let done = app.buttons["done_editing_accessibility"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        XCTAssertEqual(done.label, "Done editing")
        XCTAssertFalse(done.staticTexts["Done"].exists)
        capture(app, name: "Editor")
        XCTAssertFalse(app.buttons["text_animation"].exists, "No redundant Play control in keyboard")
        done.tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        app.buttons["Settings"].tap()
        let help = app.buttons["SettingsHelpButton"]
        XCTAssertTrue(help.waitForExistence(timeout: 5))
        let animations = ["None", "Bloom", "Jitter", "Ripple"].map { app.buttons[$0] }
        for index in animations.indices {
            for other in animations.indices where other > index {
                XCTAssertFalse(animations[index].frame.intersects(animations[other].frame), "Animation controls must not overlap")
            }
        }
        capture(app, name: "Settings")
        help.tap()
        XCTAssertTrue(app.staticTexts["Open editing actions, Settings, and Help."].waitForExistence(timeout: 5))
    }

    @MainActor
    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testExample() throws {
        // UI tests must launch the application that they test.
        let app = XCUIApplication()
        app.launch()

        // Use XCTAssert and related functions to verify your tests produce the correct results.
    }

    @MainActor
    func testLaunchPerformance() throws {
        // This measures how long it takes to launch your application.
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            XCUIApplication().launch()
        }
    }

    @MainActor
    func testGenerateAppStoreScreenshots() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launch()

        // Dismiss welcome screen if it appears
        let getStartedButton = app.buttons["GetStartedButton"]
        if getStartedButton.waitForExistence(timeout: 2) {
            getStartedButton.tap()
        }

        // Wait a moment for the welcome screen to disappear
        sleep(1)

        // Tap to enter editing mode
        app.tap()
        sleep(1)

        // Enter placeholder text
        let placeholderTexts = [
            "HELLO",
            "SALE\n50% OFF",
            "OPEN",
            "WELCOME",
            "NEW\nARRIVALS"
        ]

        for (index, text) in placeholderTexts.enumerated() {
            // Type the text
            app.typeText(text)
            sleep(1)

            // Tap "Done" button to exit editing mode
            let doneButton = app.buttons["done_editing_accessibility"]
            if doneButton.exists {
                doneButton.tap()
            }
            sleep(1)

            // Take screenshot
            let screenshot = app.screenshot()
            let attachment = XCTAttachment(screenshot: screenshot)
            attachment.name = "screenshot-\(index + 1)"
            attachment.lifetime = .keepAlways
            add(attachment)

            sleep(1)

            // If not the last item, tap to edit again and clear
            if index < placeholderTexts.count - 1 {
                app.tap()
                sleep(1)

                // Select all and delete
                let clearButton = app.buttons["clear_text_accessibility"]
                if clearButton.exists {
                    clearButton.tap()
                }
                sleep(1)
            }
        }
    }
}
#endif
