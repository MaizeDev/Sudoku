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
    private func launch(viewport: String? = nil, completedToday: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SUDOKU_UITEST"] = "1"
        app.launchEnvironment["SUDOKU_TEST_VIEWPORT"] = viewport
        if completedToday { app.launchEnvironment["SUDOKU_TEST_DAILY_COMPLETED"] = "1" }
        #if os(macOS)
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES"]
        #endif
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
        return app.windows.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@ OR title == %@ OR identifier == %@", title, title, title)
        ).firstMatch
        #else
        // iPad 的顶部标签按钮不一定有 TabBar 父节点。
        return app.buttons[title].firstMatch
        #endif
    }

    @MainActor
    func testHomeShowsAllCoreEntries() {
        let app = launch()
        XCTAssertTrue(app.buttons["home_daily"].waitForExistence(timeout: 10))
        XCTAssertTrue(tab("统计", in: app).exists)
        XCTAssertTrue(app.buttons["start_EASY"].exists)
        XCTAssertTrue(app.buttons["pick_EXTREME"].exists)
        XCTAssertTrue(app.buttons["home_today_action"].exists)
        #if os(iOS)
        XCTAssertEqual(app.buttons["start_EASY"].label, "新游戏")
        #endif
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
        XCTAssertTrue(app.buttons["tool_autonotes"].exists)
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
    func testGameViewportMatrix() {
        #if os(macOS)
        let cases = ["800x600x0", "920x620x0", "1080x800x0"]
        #else
        let cases = UIDevice.current.userInterfaceIdiom == .pad
            ? ["590x720x0", "790x720x0"]
            : ["320x568x0", "375x667x0", "390x844x0"] + (1...5).map { "320x568x\($0)" }
        #endif
        for viewport in cases {
            XCTContext.runActivity(named: viewport) { activity in
                let app = launch(viewport: viewport)
                let start = app.buttons["start_EASY"]
                XCTAssertTrue(start.waitForExistence(timeout: 8))
                start.selectControl(in: app)
                XCTAssertTrue(app.buttons["game_pause"].waitForExistence(timeout: 8))
                let cell = app.buttons["cell_0"]
                XCTAssertTrue(cell.exists)
                cell.selectControl(in: app)
                XCTAssertTrue(cell.isSelected)
                #if os(iOS)
                for _ in 0..<3 {
                    if app.buttons["digit_9"].exists && app.buttons["digit_9"].isHittable { break }
                    app.scrollViews.firstMatch.swipeUp()
                }
                #endif
                app.buttons["tool_notes"].selectControl(in: app)
                app.buttons["digit_9"].selectControl(in: app)
                let hint = app.buttons["tool_hint"]
                hint.selectControl(in: app)
                let close = app.buttons["hint_close"]
                XCTAssertTrue(close.waitForExistence(timeout: 6))
                activity.add(XCTAttachment(screenshot: app.screenshot()))
                close.selectControl(in: app)
                XCTAssertTrue(hint.waitForExistence(timeout: 4))
                app.terminate()
            }
        }
    }

    #if os(iOS)
    @MainActor
    func testSheetHomeAndInGameMistakeSetting() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        let app = launch()
        func capture(_ name: String) {
            let image = XCTAttachment(screenshot: app.screenshot())
            image.name = name
            image.lifetime = .keepAlways
            add(image)
        }
        tab("设置", in: app).tap()
        app.buttons["settings_difficulty_style"].tap()
        app.buttons["按钮弹层"].tap()
        tab("首页", in: app).tap()
        let start = app.buttons["home_new_game"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertEqual(start.label, "新游戏")
        capture("Home")
        start.tap()
        app.buttons["start_EASY"].tap()
        let more = app.buttons["game_more"]
        XCTAssertTrue(more.waitForExistence(timeout: 8))
        capture("Game")
        more.tap()
        let limit = app.switches["game_mistake_limit"].firstMatch
        XCTAssertTrue(limit.waitForExistence(timeout: 5))
        XCTAssertEqual(limit.value as? String, "1")
        limit.tap()
        XCTAssertEqual(limit.value as? String, "0")
        capture("Settings")
        app.buttons["game_settings_close"].tap()
        app.buttons["game_back"].tap()
        XCTAssertTrue(app.buttons["home_continue"].waitForExistence(timeout: 5))
        capture("Resume")
        tab("设置", in: app).tap()
        XCTAssertEqual(app.switches["settings_mistake_limit"].firstMatch.value as? String, "0")
    }

    @MainActor
    func testPortraitGameFits14ProSafeArea() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        // 393 × 852 pt 去掉顶部 59、底部 34，测量的是安全区内的留白。
        for size in [0, 6, 7] {
            let app = launch(viewport: "393x759x\(size)")
            app.buttons["start_EASY"].tap()
            let key = app.buttons["digit_9"]
            XCTAssertTrue(key.waitForExistence(timeout: 8))
            XCTAssertTrue(key.isHittable)
            let viewportTop = app.buttons["game_back"].frame.minY - 8
            XCTAssertGreaterThanOrEqual(viewportTop + 759 - key.frame.maxY, 71)
            let stats = app.staticTexts["game_difficulty"]
            XCTAssertTrue(stats.label.contains("入门"))
            XCTAssertEqual(stats.frame.midY, app.staticTexts["game_timer"].frame.midY, accuracy: 2)
            XCTAssertLessThan(stats.frame.maxY, app.buttons["cell_0"].frame.minY)
            XCTAssertLessThan(app.buttons["cell_80"].frame.maxY, app.buttons["tool_undo"].frame.minY)
            XCTAssertLessThan(app.buttons["tool_hint"].frame.maxY, key.frame.minY)
            let image = XCTAttachment(screenshot: app.screenshot())
            image.name = "14Pro-\(size)"
            image.lifetime = .keepAlways
            add(image)
            app.terminate()
        }
    }

    @MainActor
    func testPhoneKeypadClearanceAndUnlockInNotes() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        let app = launch()
        app.buttons["start_EASY"].tap()
        let one = app.buttons["digit_1"]
        XCTAssertTrue(one.waitForExistence(timeout: 8))
        XCTAssertGreaterThanOrEqual(app.frame.maxY - one.frame.maxY, 90)
        XCTAssertTrue(app.buttons["tool_hint"].label.contains("剩余 3 次"))
        one.press(forDuration: 0.8)
        XCTAssertTrue(one.isSelected)
        let notes = app.buttons["tool_notes"]
        notes.tap()
        one.tap()
        notes.tap()
        for digit in [2, 3] {
            let key = app.buttons["digit_\(digit)"]
            key.tap()
            XCTAssertFalse(key.isSelected)
        }
    }

    @MainActor
    func testRotationKeepsSelectionAndControls() {
        let device = XCUIDevice.shared
        defer { device.orientation = .portrait }
        let app = launch()
        app.buttons["start_EASY"].tap()
        let cell = app.buttons["cell_0"]
        XCTAssertTrue(cell.waitForExistence(timeout: 8))
        cell.tap()
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            device.orientation = orientation
            XCTAssertTrue(cell.isSelected)
            XCTAssertTrue(app.buttons["digit_9"].exists)
            XCTAssertTrue(app.buttons["tool_hint"].isHittable)
        }
    }

    @MainActor
    func testBackgroundTerminateAndRestoreNotes() {
        let app = XCUIApplication()
        app.launchEnvironment = ["SUDOKU_UITEST": "1", "SUDOKU_TEST_RELAUNCH": "reset"]
        app.launch()
        app.buttons["start_EASY"].tap()
        let cell = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'cell_' AND label CONTAINS '空'")).firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 8))
        let target = app.buttons[cell.identifier]
        target.tap()
        app.buttons["tool_notes"].tap()
        app.buttons["digit_1"].tap()
        XCTAssertTrue(target.label.contains("笔记 1"))
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 6))
        app.terminate()
        app.launchEnvironment["SUDOKU_TEST_RELAUNCH"] = "restore"
        app.launch()
        XCTAssertTrue(app.buttons["home_continue"].waitForExistence(timeout: 8))
        app.buttons["home_continue"].tap()
        XCTAssertTrue(target.waitForExistence(timeout: 6))
        XCTAssertTrue(target.label.contains("笔记 1"))
        app.buttons["tool_undo"].tap()
        XCTAssertTrue(target.label.contains("空"))
    }

    @MainActor
    func testAccessibleBoardNotesHistoryAndHint() throws {
        let app = launch()
        let start = app.buttons["start_EASY"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()
        let cell = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'cell_' AND label CONTAINS '空'" )).firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 6))
        let target = app.buttons[cell.identifier]
        target.tap()
        XCTAssertTrue(target.isSelected)
        app.buttons["tool_notes"].tap()
        app.buttons["digit_1"].tap()
        XCTAssertTrue(target.label.contains("笔记 1"))
        app.buttons["tool_undo"].tap()
        XCTAssertTrue(target.label.contains("空"))
        app.buttons["tool_redo"].tap()
        XCTAssertTrue(target.label.contains("笔记 1"))
        app.buttons["tool_erase"].tap()
        XCTAssertTrue(target.label.contains("空"))
        app.buttons["tool_notes"].tap()
        app.buttons["tool_autonotes"].tap()
        XCTAssertTrue(target.label.contains("笔记"))
        app.buttons["tool_undo"].tap()
        XCTAssertTrue(target.label.contains("空"))
        app.buttons["tool_hint"].tap()
        XCTAssertTrue(app.buttons["hint_close"].waitForExistence(timeout: 5))
        app.buttons["hint_close"].tap()
        XCTAssertTrue(app.buttons["tool_hint"].label.contains("剩余 2 次"))
    }
    #endif

    @MainActor
    func testCompletedDailyShowsResultFromDateAndFooter() {
        let app = launch(completedToday: true)
        let today = app.buttons["home_daily"]
        XCTAssertTrue(today.waitForExistence(timeout: 8))
        XCTAssertTrue(today.label.contains("已完成"))
        for entry in [today, app.buttons["home_today_action"]] {
            entry.selectControl(in: app)
            let result = app.staticTexts["daily_result"]
            XCTAssertTrue(result.waitForExistence(timeout: 5))
            XCTAssertTrue(result.label.contains("08:13"))
            XCTAssertFalse(app.buttons["daily_primary"].exists)
            app.buttons["daily_close"].selectControl(in: app)
            XCTAssertTrue(today.waitForExistence(timeout: 5))
        }
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "Completed day"
        image.lifetime = .keepAlways
        add(image)
    }

    #if os(iOS)
    @MainActor
    func testDailyStartResumeAndPastReplacementPrompt() {
        let app = launch()
        app.buttons["home_today_action"].tap()
        let start = app.buttons["daily_primary"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "Start challenge"
        image.lifetime = .keepAlways
        add(image)
        start.tap()
        let cell = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'cell_' AND label CONTAINS '空'")).firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 8))
        let target = app.buttons[cell.identifier]
        target.tap()
        app.buttons["tool_notes"].tap()
        app.buttons["digit_1"].tap()
        app.buttons["game_back"].tap()
        let today = app.buttons["home_daily"]
        XCTAssertTrue(today.waitForExistence(timeout: 5))
        XCTAssertTrue(today.label.contains("进行中"))
        today.tap()
        XCTAssertEqual(start.label, "继续挑战")
        start.tap()
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        XCTAssertTrue(target.label.contains("笔记 1"))
        app.buttons["game_back"].tap()
        app.buttons["上个月"].tap()
        let past = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'calendar_' AND label CONTAINS '未玩'")).firstMatch
        past.tap()
        XCTAssertEqual(start.label, "开始挑战")
        start.tap()
        XCTAssertTrue(app.buttons["replace_confirm"].waitForExistence(timeout: 5))
        app.buttons["取消"].tap()
        XCTAssertTrue(app.buttons["home_continue"].waitForExistence(timeout: 5))
    }
    #endif

    @MainActor
    func testDailyAndStatsAndSettingsNavigation() {
        let app = launch()
        XCTAssertTrue(app.buttons["home_daily"].waitForExistence(timeout: 10))
        app.buttons["home_daily"].selectControl(in: app)
        XCTAssertTrue(app.buttons["daily_primary"].waitForExistence(timeout: 6))
        app.buttons["daily_cancel"].selectControl(in: app)
        XCTAssertTrue(app.buttons["home_daily"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["home_continue"].exists)
        tab("统计", in: app).selectControl(in: app)
        XCTAssertTrue(app.buttons["stats_tab_ALL"].waitForExistence(timeout: 6))
        #if os(iOS)
        XCTAssertTrue(app.buttons["stats_tab_ALL"].isSelected)
        app.buttons["stats_tab_EASY"].tap()
        XCTAssertTrue(app.buttons["stats_tab_EASY"].isSelected)
        #endif
        tab("设置", in: app).selectControl(in: app)
        let settings = app.descendants(matching: .any)
        XCTAssertTrue(settings["settings_sound"].waitForExistence(timeout: 6))
        XCTAssertTrue(settings["settings_difficulty_style"].exists)
        XCTAssertTrue(settings["settings_note_behavior"].exists)
        XCTAssertTrue(settings["settings_mistake_limit"].exists)
        // 小屏上「重置」可能在屏幕外，Form 懒加载需先滚动
        if !settings["settings_reset"].exists { app.swipeUp() }
        XCTAssertTrue(settings["settings_reset"].waitForExistence(timeout: 3))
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
