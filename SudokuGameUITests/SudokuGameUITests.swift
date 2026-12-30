//
//  SudokuGameUITests.swift
//  SudokuGameUITests
//
//  端到端 UI 冒烟测试（iOS 模拟器 / macOS）。
//  通过启动环境变量 SUDOKU_UITEST=1 使用内存存储，避免污染真实数据。
//

import XCTest

final class SudokuGameUITests: XCTestCase {
    #if os(iOS) && DEBUG && HINT_PLAYTHROUGH
    /// 专项构建才启用固定题和加速讲解，不写入日常存档。
    @MainActor
    func testExtremeHintPlaythrough() async throws {
        let app = launch(theme: "LIGHT", hintPlaythrough: true)
        let hint = app.buttons["tool_hint"]
        let apply = app.buttons["hint_apply"]
        let next = app.buttons["hint_next"]
        XCTAssertTrue(hint.waitForExistence(timeout: 10))
        capture("Start", in: app)
        var sawChain = false
        for i in 1...63 {
            XCTAssertTrue(hint.isEnabled)
            hint.tap()
            let title = app.staticTexts["hint_title"].label
            print("Hint \(i): \(title)")
            if title.contains("AIC") {
                sawChain = true
                for frame in 0..<20 {
                    capture("AIC-\(frame)", in: app)
                    if !next.exists { break }
                    next.tap()
                }
            }
            XCTAssertTrue(apply.waitForExistence(timeout: 4), "第 \(i) 步无应用按钮")
            XCTAssertTrue(apply.isHittable)
            if i == 1 || i == 63 || !["唯一余数", "隐性唯一"].contains(title) {
                capture("Step-\(i)-\(title)", in: app)
            }
            apply.tap()
        }
        XCTAssertTrue(sawChain)
        XCTAssertTrue(app.staticTexts["每日挑战完成"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '失误 0' AND label CONTAINS '提示 63'")).firstMatch.exists)
        try await Task.sleep(for: .seconds(2))
        capture("Completion", in: app)
    }
    #endif

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(completedToday: Bool = false, lastCell: Bool = false, theme: String? = nil, stats: Bool = false, hintPlaythrough: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SUDOKU_UITEST"] = "1"
        if stats { app.launchEnvironment["SUDOKU_TEST_STATS"] = "1" }
        if hintPlaythrough { app.launchEnvironment["SUDOKU_HINT_PLAYTHROUGH"] = "1" }
        if let theme { app.launchEnvironment["SUDOKU_TEST_THEME"] = theme }
        if lastCell { app.launchEnvironment["SUDOKU_TEST_LAST_CELL"] = "1" }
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
    private func capture(_ name: String, in app: XCUIApplication) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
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
    private func startEasy(in app: XCUIApplication) {
        let start = app.buttons["home_new_game"]
        #if os(iOS)
        let wasForeground = app.state == .runningForeground
        var canTapStart = wasForeground && start.wait(for: \.isHittable, toEqual: true, timeout: 10)
        let state = app.state
        if state == .runningBackground || state == .runningBackgroundSuspended {
            // 仅在确认退到后台时恢复一次，不重新启动或无条件重试点击。
            app.activate()
        }
        if !wasForeground || state != .runningForeground {
            canTapStart = app.wait(for: .runningForeground, timeout: 5)
                && start.wait(for: \.isHittable, toEqual: true, timeout: 10)
        }
        guard app.state == .runningForeground else {
            XCTFail("无法点击「新游戏」：数独不在前台")
            return
        }
        guard canTapStart else {
            XCTFail("数独在前台，但「新游戏」按钮不可点击（home_new_game）")
            return
        }
        #else
        XCTAssertTrue(start.waitForExistence(timeout: 10), "首页未显示「新游戏」按钮")
        #endif
        start.selectControl(in: app)
        let easy = app.buttons["start_EASY"]
        guard easy.waitForExistence(timeout: 5) else {
            XCTFail(app.state == .runningForeground
                ? "点击「新游戏」后未显示「入门」难度选项（start_EASY）"
                : "点击「新游戏」后失去前台，未等到难度选项")
            return
        }
        easy.selectControl(in: app)
    }

    @MainActor
    func testHomeNewGamePauseResumeRestartAndAbandon() {
        let app = launch(completedToday: true, theme: "DARK")
        XCTContext.runActivity(named: "首页入口可用，难度尚未展开") { _ in
            XCTAssertTrue(app.buttons["home_daily"].waitForExistence(timeout: 10))
            XCTAssertTrue(tab("统计", in: app).exists)
            XCTAssertTrue(app.buttons["home_new_game"].exists)
            XCTAssertFalse(app.buttons["start_EASY"].exists)
            XCTAssertTrue(app.buttons["home_today_action"].exists)
            XCTAssertFalse(app.buttons["home_continue"].exists)
        }
        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .phone {
            XCTContext.runActivity(named: "深色：无继续卡时新游戏按钮居中") { _ in
                checkNewGamePosition(in: app)
            }
        }
        #endif
        XCTContext.runActivity(named: "入门新局显示对局控件") { _ in
            startEasy(in: app)
            XCTAssertTrue(app.buttons["game_pause"].waitForExistence(timeout: 8))
            XCTAssertTrue(app.buttons["digit_1"].exists)
            XCTAssertTrue(app.buttons["game_more"].exists)
            XCTAssertTrue(app.buttons["tool_autonotes"].exists)
        }
        XCTContext.runActivity(named: "暂停后继续") { _ in
            app.buttons["game_pause"].selectControl(in: app)
            XCTAssertTrue(app.buttons["paused_resume"].waitForExistence(timeout: 5))
            app.buttons["paused_resume"].selectControl(in: app)
            XCTAssertTrue(app.buttons["game_pause"].waitForExistence(timeout: 5))
        }
        XCTContext.runActivity(named: "从暂停页重开") { _ in
            app.buttons["game_pause"].selectControl(in: app)
            XCTAssertTrue(app.buttons["paused_restart"].waitForExistence(timeout: 5))
            app.buttons["paused_restart"].selectControl(in: app)
            XCTAssertTrue(app.buttons["game_pause"].waitForExistence(timeout: 5))
        }
        XCTContext.runActivity(named: "放弃后返回首页") { _ in
            app.buttons["game_pause"].selectControl(in: app)
            XCTAssertTrue(app.buttons["paused_abandon"].waitForExistence(timeout: 5))
            app.buttons["paused_abandon"].selectControl(in: app)
            XCTAssertTrue(app.buttons["home_daily"].waitForExistence(timeout: 8))
        }
    }

    @MainActor
    func testSettingsAndInGamePreferences() {
        let app = launch(theme: "LIGHT")
        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .phone {
            changeInGamePreferences(in: app)
        }
        #endif
        XCTContext.runActivity(named: "全局设置控件及局内修改同步") { _ in
            tab("设置", in: app).selectControl(in: app)
            let settings = app.descendants(matching: .any)
            XCTAssertTrue(settings["settings_sound"].waitForExistence(timeout: 6))
            XCTAssertFalse(settings["settings_difficulty_style"].exists)
            XCTAssertTrue(settings["settings_note_behavior"].exists)
            XCTAssertTrue(settings["settings_mistake_limit"].exists)
            #if os(iOS)
            if UIDevice.current.userInterfaceIdiom == .phone {
                XCTAssertEqual(app.switches["settings_mistake_limit"].firstMatch.value as? String, "0")
            }
            #endif
            // 小屏上「重置」可能在屏幕外，Form 懒加载需先滚动
            if !settings["settings_reset"].exists { app.swipeUp() }
            XCTAssertTrue(settings["settings_reset"].waitForExistence(timeout: 3))
        }
    }

    #if os(iOS)
    @MainActor
    private func checkNewGamePosition(in app: XCUIApplication) {
        let start = app.buttons["home_new_game"]
        let calendarFooter = app.buttons["home_today_action"]
        let homeTab = tab("首页", in: app)
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertTrue(start.isHittable)
        XCTAssertTrue(calendarFooter.isHittable)
        XCTAssertTrue(homeTab.isHittable)
        XCTAssertGreaterThan(start.frame.minY, calendarFooter.frame.maxY)
        XCTAssertLessThan(start.frame.maxY, homeTab.frame.minY)
        let midpoint = (calendarFooter.frame.maxY + homeTab.frame.minY) / 2
        // AX 框不包含日历卡片底部内边距及标签栏玻璃外沿。
        XCTAssertEqual(start.frame.midY, midpoint, accuracy: 20)
        capture("Dark · Home without Continue", in: app)
    }

    @MainActor
    private func changeInGamePreferences(in app: XCUIApplication) {
        XCTContext.runActivity(named: "浅色：首页进入难度面板并开始入门局") { _ in
            let start = app.buttons["home_new_game"]
            XCTAssertTrue(start.waitForExistence(timeout: 5))
            XCTAssertEqual(start.label, "新游戏")
            XCTAssertLessThan(start.frame.width, app.frame.width * 0.75)
            capture("Light · Home", in: app)
            start.tap()
            XCTAssertTrue(app.buttons["start_EASY"].waitForExistence(timeout: 5))
            for level in ["MEDIUM", "HARD", "EXPERT", "EXTREME"] {
                XCTAssertTrue(app.buttons["start_\(level)"].exists)
            }
            capture("Light · Difficulty", in: app)
            app.buttons["start_EASY"].tap()
            let more = app.buttons["game_more"]
            XCTAssertTrue(more.waitForExistence(timeout: 8))
            capture("Light · Game", in: app)
        }
        XCTContext.runActivity(named: "局内切换高亮样式并关闭错误次数限制") { _ in
            app.buttons["game_more"].tap()
            let styles = app.segmentedControls["game_digit_highlight"]
            XCTAssertTrue(styles.buttons["底色"].waitForExistence(timeout: 5))
            XCTAssertTrue(styles.buttons["底色"].isSelected)
            let disc = styles.buttons["圆底"]
            disc.tap()
            guard disc.wait(for: \.isSelected, toEqual: true, timeout: 5) else {
                capture("Light · Highlight selection failed", in: app)
                XCTFail("点击后 5 秒内“圆底”未选中：\(styles.debugDescription)")
                return
            }
            let limit = app.switches["game_mistake_limit"].firstMatch
            XCTAssertTrue(limit.waitForExistence(timeout: 5))
            XCTAssertEqual(limit.value as? String, "1")
            limit.tap()
            XCTAssertEqual(limit.value as? String, "0")
            capture("Light · Settings", in: app)
            app.buttons["game_settings_close"].tap()
        }
        XCTContext.runActivity(named: "选中给定格检查高亮，返回首页查看继续卡") { _ in
            let given = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'cell_' AND label CONTAINS '给定数字'")).firstMatch
            XCTAssertTrue(given.wait(for: \.isHittable, toEqual: true, timeout: 5))
            given.tap()
            XCTAssertTrue(given.isSelected)
            capture("Light · Highlight", in: app)
            app.buttons["game_back"].tap()
            XCTAssertTrue(app.buttons["home_continue"].waitForExistence(timeout: 5))
            capture("Light · Resume", in: app)
        }
    }

    @MainActor
    func testKeypadLayoutDigitLockAndNotesUnlock() {
        let app = launch(completedToday: true, theme: "DARK")
        startEasy(in: app)
        let one = app.buttons["digit_1"]
        XCTAssertTrue(one.waitForExistence(timeout: 8))
        let nine = app.buttons["digit_9"]
        let notes = app.buttons["tool_notes"]
        XCTAssertTrue(nine.exists)
        XCTAssertFalse(notes.isSelected)
        if UIDevice.current.userInterfaceIdiom == .phone {
            XCTContext.runActivity(named: "记分板、棋盘、工具栏和数字键盘同屏") { _ in
                XCTAssertGreaterThanOrEqual(app.frame.maxY - one.frame.maxY, 90)
                let stats = app.staticTexts["game_difficulty"]
                XCTAssertTrue(stats.label.contains("入门"))
                XCTAssertFalse(stats.label.contains("题库"))
                XCTAssertFalse(stats.label.contains("动态生成"))
                XCTAssertEqual(stats.frame.midY, app.staticTexts["game_timer"].frame.midY, accuracy: 2)
                XCTAssertLessThan(stats.frame.maxY, app.buttons["cell_0"].frame.minY)
                XCTAssertLessThan(app.buttons["cell_80"].frame.maxY, app.buttons["tool_undo"].frame.minY)
                XCTAssertLessThan(app.buttons["tool_hint"].frame.maxY, one.frame.minY)
                XCTAssertEqual(one.frame.midY, nine.frame.midY, accuracy: 1)
            }
        }
        XCTContext.runActivity(named: "长按两端数字键切换锁定，解锁后键盘不移动") { _ in
            XCTAssertFalse(one.isSelected)
            XCTAssertFalse(nine.isSelected)
            let initialFrames = [one.frame, nine.frame]
            one.press(forDuration: 0.8)
            XCTAssertEqual(one.value as? String, "已锁定")
            nine.press(forDuration: 0.8)
            XCTAssertFalse(one.isSelected)
            XCTAssertEqual(nine.value as? String, "已锁定")
            nine.tap()
            XCTAssertFalse(nine.isSelected)
            XCTAssertEqual([one.frame, nine.frame], initialFrames)
        }
        XCTContext.runActivity(named: "数字锁隐藏选格，解锁后恢复选中") { _ in
            XCTAssertFalse(one.isSelected)
            let givenOne = app.buttons.matching(NSPredicate(
                format: "identifier BEGINSWITH 'cell_' AND label ENDSWITH '给定数字 1'"
            )).firstMatch
            XCTAssertTrue(givenOne.exists)
            givenOne.tap()
            XCTAssertTrue(givenOne.isSelected)
            capture("Dark · Selected cell and matching digits", in: app)

            one.press(forDuration: 0.8)
            XCTAssertEqual(one.value as? String, "已锁定")
            givenOne.tap()
            XCTAssertFalse(givenOne.isSelected)
            capture("Dark · Locked digit", in: app)

            one.tap()
            XCTAssertTrue(givenOne.isSelected)
        }
        XCTContext.runActivity(named: "笔记模式下解锁，返回格优先输入无粘滞") { _ in
            XCTAssertFalse(one.isSelected)
            XCTAssertFalse(notes.isSelected)
            one.press(forDuration: 0.8)
            XCTAssertTrue(one.isSelected)
            XCTAssertFalse(app.staticTexts["lock_status"].exists)
            notes.tap()
            XCTAssertTrue(notes.isSelected)
            XCTAssertEqual(one.value as? String, "已锁定")
            one.tap()
            XCTAssertFalse(one.isSelected)
            notes.tap()
            XCTAssertFalse(notes.isSelected)
            for digit in [2, 3] {
                let key = app.buttons["digit_\(digit)"]
                key.tap()
                XCTAssertFalse(key.isSelected)
            }
        }
    }

    @MainActor
    func testLockedNoteSwipeWritesIntermediateCellsAndDoesNotTapOnRelease() throws {
        let app = launch(completedToday: true)
        startEasy(in: app)
        let one = app.buttons["digit_1"]
        XCTAssertTrue(one.waitForExistence(timeout: 8))
        // 从首个空格拖到末个空格，确保中间至少经过一个空格。
        let row = try XCTUnwrap((0..<9).lazy.map { row in
            (0..<9).map { app.buttons["cell_\(row * 9 + $0)"] }.filter { $0.label.hasSuffix("，空") }
        }.first(where: { $0.count >= 3 }))
        let first = try XCTUnwrap(row.first)
        let last = try XCTUnwrap(row.last)
        app.buttons["tool_notes"].tap()
        one.press(forDuration: 0.8)
        XCTAssertEqual(one.value as? String, "已锁定")

        let start = first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let finish = last.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: finish, withVelocity: .fast, thenHoldForDuration: 0)
        for cell in row { XCTAssertTrue(cell.label.hasSuffix("，笔记 1"), cell.label) }
        finish.press(forDuration: 0.05, thenDragTo: start, withVelocity: .fast, thenHoldForDuration: 0)
        for cell in row { XCTAssertTrue(cell.label.hasSuffix("，空"), cell.label) }

        first.tap()
        XCTAssertTrue(first.label.hasSuffix("，笔记 1"))
        first.tap()
        XCTAssertTrue(first.label.hasSuffix("，空"))
    }

    @MainActor
    func testBackgroundTerminateAndRestoreNotes() {
        let app = XCUIApplication()
        app.launchEnvironment = ["SUDOKU_UITEST": "1", "SUDOKU_TEST_RELAUNCH": "reset", "SUDOKU_TEST_DAILY_COMPLETED": "1"]
        app.launch()
        startEasy(in: app)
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
        let app = launch(completedToday: true, theme: "DARK")
        func review(_ name: String, keypad: Bool = true) {
            capture("Dark · \(name)", in: app)
            XCTAssertTrue(app.buttons["cell_0"].isHittable)
            XCTAssertTrue(app.buttons["cell_80"].isHittable)
            if keypad {
                XCTAssertTrue(app.buttons["digit_1"].isHittable)
                XCTAssertTrue(app.buttons["digit_9"].isHittable)
                XCTAssertTrue(app.buttons["tool_notes"].isHittable)
            }
        }
        startEasy(in: app)
        let cell = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'cell_' AND label CONTAINS '空'" )).firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 6))
        let target = app.buttons[cell.identifier]
        target.tap()
        XCTAssertTrue(target.isSelected)
        app.buttons["digit_1"].tap()
        XCTAssertTrue(target.label.contains("已填数字 1"))
        review("Input")
        app.buttons["tool_undo"].tap()
        app.buttons["tool_notes"].tap()
        app.buttons["digit_1"].tap()
        XCTAssertTrue(target.label.contains("笔记 1"))
        app.buttons["tool_undo"].tap()
        XCTAssertTrue(target.label.contains("空"))
        app.buttons["tool_redo"].tap()
        XCTAssertTrue(target.label.contains("笔记 1"))
        review("Notes")
        app.buttons["tool_erase"].tap()
        XCTAssertTrue(target.label.contains("空"))
        app.buttons["tool_notes"].tap()
        app.buttons["tool_autonotes"].tap()
        XCTAssertTrue(target.label.contains("笔记"))
        let candidate = try XCTUnwrap(target.label.split(separator: " ").last.flatMap { Int($0) })
        let givenMatch = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'cell_' AND label ENDSWITH %@", "给定数字 \(candidate)"
        )).firstMatch
        XCTAssertTrue(givenMatch.exists)
        givenMatch.tap()
        review("Auto notes")
        app.buttons["tool_undo"].tap()
        XCTAssertTrue(target.label.contains("空"))
        app.buttons["tool_hint"].tap()
        XCTAssertTrue(app.buttons["hint_close"].waitForExistence(timeout: 5))
        let corners = [app.buttons["cell_0"], app.buttons["cell_80"]]
        let frames = corners.map(\.frame)
        let next = app.buttons["hint_next"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        for _ in 0..<20 where next.exists {
            XCTAssertTrue(next.isHittable)
            next.tap()
            XCTAssertEqual(corners.map(\.frame), frames)
        }
        let apply = app.buttons["hint_apply"]
        XCTAssertTrue(apply.isHittable)
        if UIDevice.current.userInterfaceIdiom == .phone {
            XCTAssertLessThan(app.frame.maxY - apply.frame.maxY, 72, "提示不应保留数字键盘下方的空白")
        }
        let body = app.scrollViews["hint_body"]
        let detail = app.buttons["文字详解"]
        if !detail.isHittable { body.swipeUp() }
        XCTAssertTrue(detail.wait(for: \.isHittable, toEqual: true, timeout: 5))
        detail.tap()
        body.swipeUp()
        XCTAssertEqual(corners.map(\.frame), frames)
        XCTAssertTrue(apply.isHittable)
        review("Hint", keypad: false)
        let close = app.buttons["hint_close"]
        close.tap()
        let hint = app.buttons["tool_hint"]
        XCTAssertEqual(hint.label, "提示，不限次数")
        for count in 2...4 {
            XCTAssertTrue(hint.wait(for: \.isHittable, toEqual: true, timeout: 5))
            XCTAssertTrue(hint.isEnabled)
            hint.tap()
            XCTAssertTrue(close.waitForExistence(timeout: 5), "第 \(count) 次提示应显示提示卡")
            close.tap()
        }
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
        capture("Completed day", in: app)
    }

    #if os(iOS)
    @MainActor
    private func switchToDarkMode(in app: XCUIApplication) {
        tab("设置", in: app).tap()
        let picker = app.buttons["settings_theme_mode"]
        XCTAssertTrue(picker.wait(for: \.isHittable, toEqual: true, timeout: 5))
        func expectMode(_ mode: String) {
            // SwiftUI 菜单可能把当前选项合并进按钮标签。
            let selected = NSPredicate(format: "value == %@ OR label CONTAINS %@", mode, mode)
            wait(for: [XCTNSPredicateExpectation(predicate: selected, object: picker)], timeout: 5)
        }
        expectMode("浅色")
        picker.tap()
        let dark = app.buttons["深色"]
        XCTAssertTrue(dark.wait(for: \.isHittable, toEqual: true, timeout: 5))
        dark.tap()
        expectMode("深色")
    }

    @MainActor
    func testContinueCardStylesAndDailyCompletion() {
        let app = launch(lastCell: true, theme: "LIGHT")
        let card = app.buttons["home_continue"]
        XCTContext.runActivity(named: "浅色：首页从经典卡片切换到统一样式") { _ in
            XCTAssertTrue(card.waitForExistence(timeout: 6))
            XCTAssertTrue(card.label.contains("继续每日挑战"))
            capture("Light · Classic", in: app)
            tab("设置", in: app).tap()
            let style = app.buttons["settings_continue_card"]
            XCTAssertTrue(style.wait(for: \.isHittable, toEqual: true, timeout: 5))
            style.tap()
            app.buttons["统一样式"].tap()
            tab("首页", in: app).tap()
            XCTAssertTrue(card.waitForExistence(timeout: 5))
            XCTAssertTrue(card.label.contains("继续游戏"))
            XCTAssertTrue(card.label.contains("入门"))
            capture("Light · Unified", in: app)
        }
        XCTContext.runActivity(named: "切到深色后从统一卡片继续同一局") { _ in
            switchToDarkMode(in: app)
            tab("首页", in: app).tap()
            XCTAssertTrue(card.wait(for: \.isHittable, toEqual: true, timeout: 5))
            XCTAssertTrue(card.label.contains("继续游戏"))
            capture("Dark · Resume", in: app)
            card.tap()
            let difficulty = app.staticTexts["game_difficulty"]
            XCTAssertTrue(difficulty.waitForExistence(timeout: 5))
            XCTAssertTrue(difficulty.label.contains("入门"))
            XCTAssertFalse(difficulty.label.contains("题库"))
        }
        let home = app.buttons["completion_home"]
        XCTContext.runActivity(named: "只剩一个空格和一个数字键，填入后显示每日结算") { _ in
            let empty = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'cell_' AND label CONTAINS '空'"))
            XCTAssertTrue(empty.firstMatch.waitForExistence(timeout: 5))
            XCTAssertEqual(empty.count, 1)
            empty.firstMatch.tap()
            let keys = app.buttons.matching(NSPredicate(format: "identifier MATCHES 'digit_[1-9]'"))
            XCTAssertEqual(keys.count, 1)
            capture("Dark · Last cell", in: app)
            keys.firstMatch.tap()
            XCTAssertTrue(home.waitForExistence(timeout: 6))
            XCTAssertTrue(app.staticTexts["每日挑战完成"].exists)
            capture("Dark · Completion", in: app)
        }
        XCTContext.runActivity(named: "返回首页已打卡，继续卡片消失") { _ in
            home.tap()
            let today = app.buttons["home_daily"]
            XCTAssertTrue(today.waitForExistence(timeout: 5))
            XCTAssertTrue(today.label.contains("已完成"))
            XCTAssertFalse(card.exists)
            capture("Dark · Completed day", in: app)
        }
    }
    #endif

    @MainActor
    func testDailyStartResumeAndPastReplacementPrompt() {
        let app = launch()
        let today = app.buttons["home_daily"]
        let start = app.buttons["start_EASY"]
        XCTContext.runActivity(named: "取消当日挑战，不创建对局") { _ in
            XCTAssertTrue(today.waitForExistence(timeout: 10))
            XCTAssertTrue(today.label.contains("2026-12-16"))
            today.selectControl(in: app)
            XCTAssertTrue(start.waitForExistence(timeout: 6))
            XCTAssertFalse(app.buttons["daily_ordinary"].exists)
            app.buttons["difficulty_cancel"].selectControl(in: app)
            XCTAssertTrue(today.waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["home_continue"].exists)
        }
        XCTContext.runActivity(named: "未开局的统计总览与入门空状态") { _ in
            tab("统计", in: app).selectControl(in: app)
            XCTAssertTrue(app.buttons["stats_tab_ALL"].waitForExistence(timeout: 6))
            #if os(iOS)
            app.buttons["stats_tab_EASY"].tap()
            XCTAssertTrue(app.navigationBars["入门统计"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["stats_empty"].waitForExistence(timeout: 5))
            #endif
            tab("首页", in: app).selectControl(in: app)
        }
        #if os(iOS)
        let target = app.buttons["cell_1"] // easy_001_001 的 R1C2 为空。
        XCTContext.runActivity(named: "从页脚开始当日挑战，记笔记后回首页") { _ in
            let footer = app.buttons["home_today_action"]
            XCTAssertTrue(footer.wait(for: \.isHittable, toEqual: true, timeout: 5))
            footer.tap()
            XCTAssertTrue(start.waitForExistence(timeout: 5))
            capture("Start challenge", in: app)
            start.tap()
            XCTAssertTrue(target.waitForExistence(timeout: 8))
            XCTAssertTrue(target.label.hasSuffix("，空"))
            target.tap()
            app.buttons["tool_notes"].tap()
            app.buttons["digit_1"].tap()
            XCTAssertTrue(target.label.contains("笔记 1"))
            app.buttons["game_back"].tap()
            XCTAssertTrue(today.waitForExistence(timeout: 5))
            XCTAssertTrue(today.label.contains("进行中"))
        }
        XCTContext.runActivity(named: "取消新游戏后从日历继续，笔记仍在") { _ in
            app.buttons["home_new_game"].tap()
            XCTAssertTrue(start.waitForExistence(timeout: 5))
            app.buttons["difficulty_cancel"].tap()
            XCTAssertTrue(today.wait(for: \.isHittable, toEqual: true, timeout: 5))
            today.tap()
            XCTAssertTrue(target.waitForExistence(timeout: 5))
            XCTAssertTrue(target.label.contains("笔记 1"))
            app.buttons["game_back"].tap()
        }
        XCTContext.runActivity(named: "选择过去日期后取消替换，保留原局") { _ in
            XCTAssertTrue(app.buttons["home_continue"].waitForExistence(timeout: 5))
            app.buttons["上个月"].tap()
            let past = app.buttons["calendar_2026-11-16"]
            XCTAssertTrue(past.wait(for: \.isHittable, toEqual: true, timeout: 5))
            XCTAssertTrue(past.label.contains("未玩"))
            past.tap()
            let hard = app.buttons["start_HARD"]
            XCTAssertTrue(hard.waitForExistence(timeout: 5))
            capture("Past · Difficulty", in: app)
            hard.tap()
            XCTAssertTrue(app.buttons["replace_confirm"].waitForExistence(timeout: 5))
            app.buttons["取消"].tap()
            XCTAssertTrue(app.buttons["home_continue"].waitForExistence(timeout: 5))
            app.buttons["home_continue"].tap()
            XCTAssertTrue(target.waitForExistence(timeout: 5))
            XCTAssertTrue(target.label.contains("笔记 1"))
        }
        #endif
    }

    #if os(iOS)
    @MainActor
    func testStatsOverviewAndHistoryInBothAppearances() {
        let app = launch(theme: "LIGHT", stats: true)
        let statsTab = tab("统计", in: app)
        XCTContext.runActivity(named: "浅色：统计总览绑定预置数据") { _ in
            XCTAssertTrue(statsTab.waitForExistence(timeout: 10))
            statsTab.tap()
            XCTAssertTrue(app.buttons["stats_history"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.staticTexts["stats_completed"].label, "128")
            XCTAssertEqual(app.staticTexts["stats_last"].label, "04:44")
            XCTAssertTrue(app.buttons["stats_tab_EXTREME"].isHittable)
            capture("Stats-Overview-LIGHT", in: app)
        }
        XCTContext.runActivity(named: "全部、进阶、入门的趋势显隐与用时比较") { _ in
            app.buttons["stats_tab_ALL"].tap()
            XCTAssertTrue(app.navigationBars["全部统计"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.staticTexts["stats_trend_title"].exists)
            app.segmentedControls.buttons["进阶"].tap()
            XCTAssertTrue(app.navigationBars["进阶统计"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.staticTexts["stats_average"].label, "06:04")
            XCTAssertEqual(app.staticTexts["stats_trend_title"].label, "近 10 局用时")
            XCTAssertTrue(app.staticTexts["stats_trend_comparison"].label.contains("01:20"))
            capture("Stats-Detail-LIGHT", in: app)

            app.segmentedControls.buttons["入门"].tap()
            XCTAssertTrue(app.navigationBars["入门统计"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.staticTexts["stats_trend_title"].exists)
            app.segmentedControls.buttons["进阶"].tap()
            XCTAssertTrue(app.staticTexts["stats_trend_title"].waitForExistence(timeout: 5))
        }
        XCTContext.runActivity(named: "历史继承进阶筛选，切换全部后首条记录更新") { _ in
            XCTAssertTrue(app.segmentedControls.buttons["进阶"].isSelected)
            let more = app.buttons["stats_more_history"]
            if !more.isHittable { app.swipeUp() }
            more.tap()
            XCTAssertTrue(app.navigationBars["最近完成"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.segmentedControls.buttons["进阶"].isSelected)
            XCTAssertTrue(app.descendants(matching: .any)["stats_result_1"].label.contains("05:27"))
            app.segmentedControls.buttons["全部"].tap()
            XCTAssertTrue(app.descendants(matching: .any)["stats_result_1"].label.contains("08:27"))
            capture("Stats-History-LIGHT", in: app)
        }
        XCTContext.runActivity(named: "设置切换深色，沿原导航栈复查历史、详情和总览") { _ in
            switchToDarkMode(in: app)
            statsTab.tap()
            let history = app.navigationBars["最近完成"]
            XCTAssertTrue(history.waitForExistence(timeout: 5))
            XCTAssertTrue(app.segmentedControls.buttons["全部"].isSelected)
            capture("Stats-History-DARK", in: app)

            history.buttons.firstMatch.tap()
            let detail = app.navigationBars["进阶统计"]
            XCTAssertTrue(detail.waitForExistence(timeout: 5))
            app.swipeDown()
            XCTAssertTrue(app.staticTexts["stats_trend_title"].wait(for: \.isHittable, toEqual: true, timeout: 5))
            capture("Stats-Detail-DARK", in: app)

            detail.buttons.firstMatch.tap()
            XCTAssertTrue(app.buttons["stats_history"].wait(for: \.isHittable, toEqual: true, timeout: 5))
            capture("Stats-Overview-DARK", in: app)
        }
    }
    #endif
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
