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
        return app
    }

    @MainActor
    func testHomeShowsAllCoreEntries() {
        let app = launch()
        XCTAssertTrue(app.staticTexts["数独"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["home_daily"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["统计"].exists)
        XCTAssertTrue(app.buttons["start_EASY"].exists)
        XCTAssertTrue(app.buttons["start_EXTREME"].exists)
        XCTAssertTrue(app.buttons["开始新局"].exists || app.staticTexts["开始新局"].exists)
    }

    @MainActor
    func testStartEasyInputPauseResumeRestartAbandon() {
        let app = launch()
        let start = app.buttons["start_EASY"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()
        // 对局页
        XCTAssertTrue(app.buttons["game_pause"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["digit_1"].exists)
        // 选中顶栏计时器已出现则说明对局已载入
        // 暂停 / 继续
        app.buttons["game_pause"].tap()
        XCTAssertTrue(app.buttons["paused_resume"].waitForExistence(timeout: 5))
        app.buttons["paused_resume"].tap()
        XCTAssertTrue(app.buttons["game_pause"].waitForExistence(timeout: 5))
        // 重开
        app.buttons["game_pause"].tap()
        XCTAssertTrue(app.buttons["paused_restart"].waitForExistence(timeout: 5))
        app.buttons["paused_restart"].tap()
        XCTAssertTrue(app.buttons["game_pause"].waitForExistence(timeout: 5))
        // 放弃返回首页
        app.buttons["game_pause"].tap()
        XCTAssertTrue(app.buttons["paused_abandon"].waitForExistence(timeout: 5))
        app.buttons["paused_abandon"].tap()
        XCTAssertTrue(app.buttons["home_daily"].waitForExistence(timeout: 8))
    }

    @MainActor
    func testDailyAndStatsAndSettingsNavigation() {
        let app = launch()
        XCTAssertTrue(app.buttons["home_daily"].waitForExistence(timeout: 10))
        app.buttons["home_daily"].tap()
        XCTAssertTrue(app.buttons["daily_primary"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["每日挑战"].exists || app.navigationBars["每日挑战"].exists)
        // 回到首页：统一返回按钮
        XCTAssertTrue(app.buttons["nav_home"].waitForExistence(timeout: 5))
        app.buttons["nav_home"].tap()
        app.tabBars.buttons["统计"].tap()
        XCTAssertTrue(app.buttons["stats_tab_ALL"].waitForExistence(timeout: 6))
        app.tabBars.buttons["设置"].tap()
        XCTAssertTrue(app.buttons["settings_note_behavior"].waitForExistence(timeout: 6) || app.staticTexts["笔记"].exists)
    }
}
