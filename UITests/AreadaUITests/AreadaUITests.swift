// SPDX-License-Identifier: AGPL-3.0-only
import XCTest

final class AreadaUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestSeedLibrary"]
        app.launch()
        return app
    }

    func testHomeLibraryLoadsSeededBooksAndFolders() {
        let app = launchApp()
        XCTAssertTrue(app.staticTexts["home_title"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["folder_row_Fiction"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["book_row_Guide"].exists)
        XCTAssertTrue(app.buttons["book_row_Novel"].exists)
        XCTAssertTrue(app.buttons["book_row_Sample Story"].exists)
        XCTAssertTrue(app.buttons["book_row_Manual"].exists)
        XCTAssertTrue(app.buttons["book_row_Welcome Note"].exists)
    }

    func testTabSwitchingAndSortFilterPanels() {
        let app = launchApp()
        XCTAssertTrue(app.buttons["home_tab_Reading"].waitForExistence(timeout: 10))

        app.buttons["home_tab_Reading"].tap()
        XCTAssertTrue(app.staticTexts["No books in Reading"].waitForExistence(timeout: 5))

        app.buttons["home_tab_Bookmarks"].tap()
        XCTAssertTrue(app.staticTexts["No bookmarks yet"].waitForExistence(timeout: 5))

        app.buttons["home_tab_Collection"].tap()

        app.buttons["home_sort_button"].tap()
        XCTAssertTrue(app.buttons["Date added"].waitForExistence(timeout: 5))
        app.buttons["Name"].tap()

        app.buttons["home_filter_button"].tap()
        XCTAssertTrue(app.buttons["PDF"].waitForExistence(timeout: 5))
        app.buttons["PDF"].tap()
        XCTAssertTrue(app.buttons["book_row_Manual"].waitForExistence(timeout: 5))

        app.buttons["home_filter_button"].tap()
        app.buttons["All"].tap()
        XCTAssertTrue(app.buttons["book_row_Guide"].waitForExistence(timeout: 5))
    }

    func testGuidePopupAndSettingsThemeSwitch() {
        let app = launchApp()
        XCTAssertTrue(app.buttons["home_guide_button"].waitForExistence(timeout: 10))
        app.buttons["home_guide_button"].tap()
        XCTAssertTrue(app.staticTexts["Guide"].waitForExistence(timeout: 5))
        app.buttons["Close"].tap()

        app.buttons["home_settings_button"].tap()
        XCTAssertTrue(app.otherElements["reader_settings_sheet"].waitForExistence(timeout: 5))
        app.buttons["Sepia"].tap()
        app.buttons["Dark"].tap()
        app.buttons["Day"].tap()
        app.buttons["settings_done_button"].tap()
        XCTAssertTrue(app.staticTexts["home_title"].waitForExistence(timeout: 5))
    }

    func testOpenMarkdownReaderAndReturnToLibrary() {
        let app = launchApp()
        XCTAssertTrue(app.buttons["book_row_Guide"].waitForExistence(timeout: 10))
        app.buttons["book_row_Guide"].tap()

        XCTAssertTrue(app.buttons["reader_back_button"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 10))

        app.buttons["reader_back_button"].tap()
        XCTAssertTrue(app.staticTexts["home_title"].waitForExistence(timeout: 5))
    }

    func testOpenEpubReaderTocAndBookmark() {
        let app = launchApp()
        XCTAssertTrue(app.buttons["book_row_Sample Story"].waitForExistence(timeout: 10))
        app.buttons["book_row_Sample Story"].tap()

        XCTAssertTrue(app.buttons["reader_back_button"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 10))

        // Toggle reader chrome visible by tapping bookmark button if chrome is shown
        if app.buttons["reader_bookmark_button"].waitForExistence(timeout: 3) {
            app.buttons["reader_bookmark_button"].tap()
        }
        if app.buttons["reader_toc_button"].waitForExistence(timeout: 3) {
            app.buttons["reader_toc_button"].tap()
            XCTAssertTrue(app.otherElements["reader_toc_overlay"].waitForExistence(timeout: 5))
            // Dismiss TOC overlay by tapping below the panel
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.92)).tap()
        }
        XCTAssertTrue(app.buttons["reader_back_button"].waitForExistence(timeout: 5))
        app.buttons["reader_back_button"].tap()
        XCTAssertTrue(app.staticTexts["home_title"].waitForExistence(timeout: 5))
    }

    func testOpenFb2ReaderAndReturn() {
        let app = launchApp()
        XCTAssertTrue(app.buttons["book_row_Novel"].waitForExistence(timeout: 10))
        app.buttons["book_row_Novel"].tap()
        XCTAssertTrue(app.buttons["reader_back_button"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 10))
        app.buttons["reader_back_button"].tap()
        XCTAssertTrue(app.staticTexts["home_title"].waitForExistence(timeout: 5))
    }

    func testOpenPdfReaderAndReturn() {
        let app = launchApp()
        XCTAssertTrue(app.buttons["book_row_Manual"].waitForExistence(timeout: 10))
        app.buttons["book_row_Manual"].tap()
        XCTAssertTrue(app.buttons["reader_back_button"].waitForExistence(timeout: 10))
        app.buttons["reader_back_button"].tap()
        XCTAssertTrue(app.staticTexts["home_title"].waitForExistence(timeout: 5))
    }

    func testCreateNoteEditInsertTimestampAndSave() {
        let app = launchApp()
        XCTAssertTrue(app.buttons["home_add_note_button"].waitForExistence(timeout: 10))
        app.buttons["home_add_note_button"].tap()

        XCTAssertTrue(app.buttons["text_reader_save_button"].waitForExistence(timeout: 10))
        let editor = app.textViews["note_text_editor"]
        if editor.waitForExistence(timeout: 5) {
            editor.tap()
            editor.typeText("First line")
        }
        if app.buttons["note_timestamp_button"].waitForExistence(timeout: 5) {
            app.buttons["note_timestamp_button"].tap()
        }
        app.buttons["text_reader_save_button"].tap()
        XCTAssertTrue(app.staticTexts["home_title"].waitForExistence(timeout: 8))
    }

    func testOpenWelcomeNoteAndToggleBookmark() {
        let app = launchApp()
        XCTAssertTrue(app.buttons["book_row_Welcome Note"].waitForExistence(timeout: 10))
        app.buttons["book_row_Welcome Note"].tap()

        XCTAssertTrue(app.buttons["text_reader_bookmark_button"].waitForExistence(timeout: 10))
        app.buttons["text_reader_bookmark_button"].tap()
        app.buttons["text_reader_save_button"].tap()

        XCTAssertTrue(app.staticTexts["home_title"].waitForExistence(timeout: 8))
        app.buttons["home_tab_Bookmarks"].tap()
        XCTAssertTrue(app.staticTexts["Welcome Note"].waitForExistence(timeout: 5))
    }
}
