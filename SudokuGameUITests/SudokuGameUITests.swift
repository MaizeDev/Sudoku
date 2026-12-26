//
//  SudokuGameUITests.swift
//  SudokuGameUITests
//
//  端到端 UI 冒烟测试（iOS 模拟器 / macOS）。
//  通过启动环境变量 SUDOKU_UITEST=1 使用内存存储，避免污染真实数据。
//

import XCTest

final class SudokuGameUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SUDOKU_UITEST"] = "1"
        app.launch()
        #if os(macOS)
        app.activate()
        _ = app.wait(for: .runningForeground, timeout: 5)
        #endif
        return app
    }

    @MainActor
    private func tab(_ title: String, in app: XCUIApplication) -> XCUIElement {
        #if os(macOS)
        return app.buttons.matching(
            NSPredicate(format: "label == %@ OR title == %@ OR identifier == %@", title, title, title)
        ).firstMatch
        #else
        return app.tabBars.buttons[title]
        #endif
    }

    @MainActor
    func testHomeShowsAllCoreEntries() {
        let app = launch()
        XCTAssertTrue(app.buttons["home_daily"].waitForExistence(timeout: 10))
        XCTAssertTrue(tab("统计", in: app).exists)
        XCTAssertTrue(app.buttons["start_EASY"].exists)
        XCTAssertTrue(app.buttons["pick_EXTREME"].exists)
    }

    @MainActor
    func testStartEasyInputPauseResumeRestartAbandon() {
        let app = launch()
        let start = app.buttons["start_EASY"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.selectControl(in: app)
        // 对局页
        XCTAssertTrue(app.buttons["game_pause"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["digit_1"].exists)
        XCTAssertTrue(app.buttons["game_more"].exists)
        XCTAssertFalse(app.buttons["tool_autonotes"].exists)
        // 暂停 / 继续
        app.buttons["game_pause"].selectControl(in: app)
        XCTAssertTrue(app.buttons["paused_resume"].waitForExistence(timeout: 5))
        app.buttons["paused_resume"].selectControl(in: app)
        XCTAssertTrue(app.buttons["game_pause"].waitForExistence(timeout: 5))
        // 重开
        app.buttons["game_pause"].selectControl(in: app)
        XCTAssertTrue(app.buttons["paused_restart"].waitForExistence(timeout: 5))
        app.buttons["paused_restart"].selectControl(in: app)
        XCTAssertTrue(app.buttons["game_pause"].waitForExistence(timeout: 5))
        // 放弃返回首页
        app.buttons["game_pause"].selectControl(in: app)
        XCTAssertTrue(app.buttons["paused_abandon"].waitForExistence(timeout: 5))
        app.buttons["paused_abandon"].selectControl(in: app)
        XCTAssertTrue(app.buttons["home_daily"].waitForExistence(timeout: 8))
    }

    @MainActor
    func testDailyAndStatsAndSettingsNavigation() {
        let app = launch()
        XCTAssertTrue(app.buttons["home_daily"].waitForExistence(timeout: 10))
        app.buttons["home_daily"].selectControl(in: app)
        XCTAssertTrue(app.buttons["daily_primary"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["每日挑战"].exists || app.navigationBars["每日挑战"].exists)
        // 回到首页：统一返回按钮
        XCTAssertTrue(app.buttons["nav_home"].waitForExistence(timeout: 5))
        app.buttons["nav_home"].selectControl(in: app)
        tab("统计", in: app).selectControl(in: app)
        XCTAssertTrue(app.buttons["stats_tab_ALL"].waitForExistence(timeout: 6))
        tab("设置", in: app).selectControl(in: app)
        let settings = app.descendants(matching: .any)
        XCTAssertTrue(settings["settings_sound"].waitForExistence(timeout: 6))
        XCTAssertTrue(settings["settings_difficulty_style"].exists)
        // 小屏上「重置」可能在屏幕外，Form 懒加载需先滚动
        if !settings["settings_reset"].exists { app.swipeUp() }
        XCTAssertTrue(settings["settings_reset"].waitForExistence(timeout: 3))
        XCTAssertFalse(settings["settings_note_behavior"].exists)
    }
}

@MainActor
private extension XCUIElement {
    func selectControl(in app: XCUIApplication) {
        #if os(macOS)
        app.activate()
        _ = app.wait(for: .runningForeground, timeout: 5)
        click()
        #else
        tap()
        #endif
    }
}
