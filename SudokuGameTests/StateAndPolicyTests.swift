//
//  StateAndPolicyTests.swift
//  SudokuGameTests
//
//  状态层与提示策略测试：
//  - 普通对局和每日挑战不限提示次数
//  - 单调时钟计时（实际递增、暂停停止、恢复继续、重开清零）
//  - completedDigits（9 个正确位置全部填入才算填完）
//  - 数字锁状态机（连续填数、自动解锁、模式切换清锁）
//  - 提示卡常驻（不再 12 秒自动消失）
//  - 旧设置 / 旧存档 Codable 兼容
//

import XCTest
import SwiftUI
@testable import SudokuGame

final class StateAndPolicyTests: XCTestCase {

    // MARK: - 测试夹具

    // 标准 PRD 示例题：唯一解，初始盘面有大量空格。
    private static let initialBoard = "090000600305004080027000000006003079080090000000680030870006000000012000010000025"
    private static let solutionBoard = "498321657365974281127568394256143879783295146941687532872456913539712468614839725"

    private func samplePuzzle() -> Puzzle {
        Puzzle(puzzleId: "test_policy_001", difficulty: .easy, score: 120, maxTechnique: "NAKED_SINGLE",
               initialBoard: Self.initialBoard, solutionBoard: Self.solutionBoard)
    }

    @MainActor
    private func makeModel(startTimer: Bool = true, suiteName: String? = nil) -> AppModel {
        let store: KeyValueStore
        if let suiteName, let d = UserDefaults(suiteName: suiteName) {
            d.removePersistentDomain(forName: suiteName)
            store = UserDefaultsStore(suiteName: suiteName)
        } else {
            store = MemoryStore()
        }
        let repo = LocalRepository(store: store)
        let bank = PuzzleBank(puzzles: [samplePuzzle()])
        return AppModel(repository: repo, bank: bank, startTimer: startTimer)
    }

    func testSettingsDefaultsAndNonDefaultCodableRoundTrip() throws {
        var settings = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(settings.continueCardStyle, .classic)
        XCTAssertEqual(settings.hintLimit, 3)
        XCTAssertTrue(settings.mistakeLimitEnabled)
        settings.continueCardStyle = .unified
        settings.mistakeLimitEnabled = false
        settings.hintLimit = 7
        settings.themeMode = .dark
        let data = try JSONEncoder().encode(settings)
        XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: data), settings)
    }

    func testDigitHighlightPersistsAndUnknownStylesPreserveOtherSettings() throws {
        let decoder = JSONDecoder()
        for json in [#"{"soundEnabled":false}"#, #"{"digitHighlight":"future","soundEnabled":false}"#] {
            let settings = try decoder.decode(AppSettings.self, from: Data(json.utf8))
            XCTAssertEqual(settings.digitHighlight, .fill)
            XCTAssertFalse(settings.soundEnabled)
        }
        var settings = AppSettings()
        for style in DigitHighlight.allCases {
            settings.digitHighlight = style
            let data = try JSONEncoder().encode(settings)
            XCTAssertEqual(try decoder.decode(AppSettings.self, from: data), settings)
        }
    }

    // MARK: - 1. 不限次提示

    func testHintRequestsRemainAvailableInBothModes() {
        for mode in [GameMode.normal, .daily] {
            var session = GameSession(puzzle: samplePuzzle(), mode: mode)
            XCTAssertTrue(session.prepareSolutionSteps())
            for count in 1...8 {
                XCTAssertTrue(session.canRequestHint)
                XCTAssertNotNil(session.requestHint(level: .technique), "\(mode) 第 \(count) 次提示应可用")
                XCTAssertEqual(session.hintsUsed, count)
            }
            XCTAssertEqual(session.board, session.initialBoard)
            XCTAssertFalse(session.usedRevealHint)
        }
    }

    func testCanRequestHintFalseWhenPausedOrCompleted() {
        var s = GameSession(puzzle: samplePuzzle())
        XCTAssertTrue(s.canRequestHint)
        s.pause()
        XCTAssertFalse(s.canRequestHint)
        XCTAssertNil(s.requestHint(level: .area))
        XCTAssertEqual(s.hintsUsed, 0)
        s.resume()
        XCTAssertTrue(s.canRequestHint)

        // 完成态：把盘面填成解盘。
        var done = GameSession(puzzle: samplePuzzle())
        for cell in 0..<81 where done.initialBoard.values[cell] == 0 {
            let d = Int(done.solution.values[cell])
            _ = done.input(digit: d, at: cell, settings: AppSettings())
        }
        XCTAssertTrue(done.isCompleted)
        XCTAssertFalse(done.canRequestHint)
        XCTAssertNil(done.requestHint(level: .area))
        XCTAssertEqual(done.hintsUsed, 0)
    }

    // MARK: - 2. 计时（单调时钟 anchor + base，真实等待）

    @MainActor
    func testTimerActuallyCountsUpWhilePlaying() async throws {
        let model = makeModel(startTimer: true)
        model.startNewGame(difficulty: .easy)
        XCTAssertEqual(model.session?.status, .playing)
        XCTAssertTrue(model.isTimerRunning)
        let start = model.session?.elapsedSeconds ?? -1
        XCTAssertEqual(start, 0)

        // 真实等待约 1.4s：单调时钟至少跨过 1 个整秒。
        try await Task.sleep(nanoseconds: 1_400_000_000)
        let afterWait = model.session?.elapsedSeconds ?? 0
        XCTAssertGreaterThanOrEqual(afterWait, 1, "计时器应每秒真实递增，而不是永远 00:00")
        XCTAssertLessThanOrEqual(afterWait, 3)
    }

    @MainActor
    func testTimerStopsOnPauseAndResumesWithoutLosingSeconds() async throws {
        let model = makeModel(startTimer: true)
        model.startNewGame(difficulty: .easy)
        try await Task.sleep(nanoseconds: 1_300_000_000)
        let beforePause = model.session?.elapsedSeconds ?? 0
        XCTAssertGreaterThanOrEqual(beforePause, 1)

        model.pause()
        XCTAssertFalse(model.isTimerRunning)
        let pausedAt = model.session?.elapsedSeconds ?? -1
        XCTAssertGreaterThanOrEqual(pausedAt, beforePause, "暂停时应结算已走过的整秒，不得回退")
        XCTAssertEqual(model.session?.status, .paused)

        // 暂停期间等待：不得增加。
        try await Task.sleep(nanoseconds: 1_500_000_000)
        XCTAssertEqual(model.session?.elapsedSeconds, pausedAt, "暂停后计时必须停止")

        // 恢复：从暂停点继续累计。
        model.resume()
        XCTAssertTrue(model.isTimerRunning)
        try await Task.sleep(nanoseconds: 1_300_000_000)
        let afterResume = model.session?.elapsedSeconds ?? 0
        XCTAssertGreaterThan(afterResume, pausedAt, "恢复后应继续累计")
        XCTAssertLessThanOrEqual(afterResume, pausedAt + 3)
    }

    @MainActor
    func testTimerPersistsEveryFiveSecondsAndNotEveryTick() async throws {
        let model = makeModel(startTimer: false)
        // startTimer:false 不创建真实 Timer，但 session 变更仍会走 scheduleTimer 幂等空转；
        // 这里直接验证模型构造与计时相关持久化不崩溃，并通过真实模型验证每 5 秒落盘节奏。
        XCTAssertFalse(model.isTimerRunning)
        let running = makeModel(startTimer: true)
        running.startNewGame(difficulty: .easy)
        let initialSave = running.activeSave?.elapsedSeconds ?? -1
        XCTAssertEqual(initialSave, 0)
        // 4 秒内不应因每秒 tick 而反复持久化（仍应为 0；到第 5 秒才落盘）。
        try await Task.sleep(nanoseconds: 2_000_000_000)
        let earlySave = running.activeSave?.elapsedSeconds ?? -1
        XCTAssertEqual(earlySave, 0, "每 5 秒才持久化一次，前几秒不应写盘")
        // 等过 5 秒阈值，存档应出现 >= 5 的累计秒。
        try await Task.sleep(nanoseconds: 4_200_000_000)
        let persisted = running.activeSave?.elapsedSeconds ?? 0
        XCTAssertGreaterThanOrEqual(persisted, 5, "累计到 5 秒后应持久化一次")
        XCTAssertGreaterThanOrEqual(running.session?.elapsedSeconds ?? 0, 5)
    }

    @MainActor
    func testTimerResetsOnRestartAndStopsAtCompletion() async throws {
        let model = makeModel(startTimer: true)
        model.startNewGame(difficulty: .easy)
        try await Task.sleep(nanoseconds: 1_300_000_000)
        XCTAssertGreaterThanOrEqual(model.session?.elapsedSeconds ?? 0, 1)

        model.restartCurrentGame()
        XCTAssertEqual(model.session?.elapsedSeconds, 0, "重开应清零")
        XCTAssertTrue(model.isTimerRunning)
        try await Task.sleep(nanoseconds: 1_300_000_000)
        let afterRestart = model.session?.elapsedSeconds ?? 0
        XCTAssertGreaterThanOrEqual(afterRestart, 1, "重开后应重新累计")
        XCTAssertLessThanOrEqual(afterRestart, 3)

        // 完成：通过模型连续填入正确数字触发 handleCompletion。
        for cell in 0..<81 where model.session?.initialBoard.values[cell] == 0 {
            let d = Int(model.session!.solution.values[cell])
            model.selectCell(cell)
            model.selectDigit(d)
        }
        XCTAssertTrue(model.session?.isCompleted ?? false)
        XCTAssertFalse(model.isTimerRunning, "完成结算后计时必须停止")
        let completedAt = model.session?.elapsedSeconds ?? -1
        XCTAssertEqual(model.completionSummary?.seconds, completedAt, "结算用时必须等于计时器值")
        try await Task.sleep(nanoseconds: 1_300_000_000)
        XCTAssertEqual(model.session?.elapsedSeconds, completedAt, "完成结算后不得继续累计")
    }

    @MainActor
    func testFinalSecondBetweenTicksIsSharedByAllCompletionRecords() {
        for reveal in [false, true] {
            var now = 100.0
            var puzzle = samplePuzzle()
            puzzle.initialBoard = "0" + puzzle.solutionBoard.dropFirst()
            let model = AppModel(repository: LocalRepository(store: MemoryStore()),
                                 bank: PuzzleBank(puzzles: [puzzle]), monotonicNow: { now })
            model.startDailyGame(dateKey: model.todayKey, difficulty: .easy)
            now += 7.05
            if reveal { model.requestHint(.result) }
            else { model.selectCell(0); model.selectDigit(4) }
            XCTAssertEqual(model.session?.elapsedSeconds, 7)
            XCTAssertEqual(model.completionSummary?.seconds, 7)
            XCTAssertEqual(model.completionSummary?.hintsUsed, reveal ? 1 : 0)
            XCTAssertEqual(model.completionSummary?.isNewBest, !reveal)
            XCTAssertEqual(model.dailyRecords[model.todayKey]?.seconds, 7)
            XCTAssertEqual(model.stats.all.totalSeconds, 7)
            XCTAssertEqual(model.stats.all.bestSeconds, reveal ? nil : 7)
            XCTAssertEqual(model.activeSave?.elapsedSeconds, 7)
        }
    }

    @MainActor
    func testLastMoveSavesBeforeWaveAndWaitsForMatchingAnimation() throws {
        for input in ["manual", "hint", "result", "noMotion"] {
            var puzzle = samplePuzzle()
            puzzle.initialBoard = "0" + puzzle.solutionBoard.dropFirst()
            let model = AppModel(repository: LocalRepository(store: MemoryStore()),
                                 bank: PuzzleBank(puzzles: [puzzle]), startTimer: false)
            model.settings.reduceMotionFollowsSystem = false
            model.settings.animationsEnabled = input != "noMotion"
            model.hapticHandler = { _ in XCTFail("结算、正确填数和提示均不应振动") }
            model.startNewGame(difficulty: .easy)
            switch input {
            case "hint": model.requestHint(.technique); model.applyActiveHint()
            case "result": model.requestHint(.result)
            default: model.selectCell(0); model.selectDigit(4)
            }
            XCTAssertEqual(model.stats.all.completed, 1)
            XCTAssertNotNil(model.completionSummary)
            XCTAssertNil(model.activeHint)
            if input == "noMotion" {
                XCTAssertNil(model.celebration)
                XCTAssertTrue(model.showCompletionSheet)
                continue
            }
            let wave = try XCTUnwrap(model.celebration)
            XCTAssertEqual(Set(wave.wave.keys), Set(0..<81))
            XCTAssertEqual(wave.wave[0], 0)
            XCTAssertEqual(wave.wave[80], wave.wave.values.max())
            XCTAssertFalse(model.showCompletionSheet)
            model.finishBoardAnimation(id: UUID())
            XCTAssertFalse(model.showCompletionSheet)
            model.finishBoardAnimation(id: wave.id)
            XCTAssertTrue(model.showCompletionSheet)
            XCTAssertNil(model.celebration)
            model.dismissCompletion()
            model.finishBoardAnimation(id: wave.id)
            XCTAssertFalse(model.showCompletionSheet)
        }
    }

    // MARK: - 3. completedDigits

    func testCompletedDigitsOnlyWhenAllNineCorrectPositionsFilled() {
        var s = GameSession(puzzle: samplePuzzle())
        XCTAssertTrue(s.completedDigits.isEmpty, "初始盘面没有任何数字填完 9 个位置")

        // 数字 1 的空位（解盘中的 1）：5, 17, 18, 30, 42, 47, 61（其余正确位置为初始给定）。
        let onesEmpty = [5, 17, 18, 30, 42, 47, 61]
        for (i, cell) in onesEmpty.enumerated() {
            XCTAssertEqual(s.input(digit: 1, at: cell, settings: AppSettings()), .placedCorrect)
            if i < onesEmpty.count - 1 {
                XCTAssertFalse(s.completedDigits.contains(1), "还有 \(onesEmpty.count - 1 - i) 个空位未填，不能算完成")
            }
        }
        XCTAssertTrue(s.completedDigits.contains(1), "7 个空位全部填入后，数字 1 的 9 个正确位置齐了")
        XCTAssertFalse(s.completedDigits.contains(2))

        // 错填不计：数字 2 的空位填错一个，不算完成，也不影响已完成的 1。
        XCTAssertTrue(s.input(digit: 1, at: 2, settings: AppSettings()) == .placedWrong) // cell 2 的真值是 8
        XCTAssertTrue(s.completedDigits.contains(1), "错填其他格不影响 1 的 9 个正确位置均已填入")
        XCTAssertFalse(s.completedDigits.contains(8), "2 号格真值是 8，但只填了 1 格，不算 8 填完")

        // 擦除后自动反映：擦掉 1 的任一格，1 不再 completed。
        XCTAssertTrue(s.erase(at: 5))
        XCTAssertFalse(s.completedDigits.contains(1), "擦除后应自动反映")
        XCTAssertTrue(s.input(digit: 1, at: 5, settings: AppSettings()) == .placedCorrect)
        XCTAssertTrue(s.completedDigits.contains(1))

        // 撤销后自动反映。
        XCTAssertTrue(s.undo()) // 撤销刚才在 5 填 1
        XCTAssertFalse(s.completedDigits.contains(1), "撤销后应自动反映")
        XCTAssertTrue(s.redo())
        XCTAssertTrue(s.completedDigits.contains(1), "重做后恢复完成")

        // 重开后清空。
        s.restart()
        XCTAssertTrue(s.completedDigits.isEmpty, "重开后 completedDigits 应清空")
    }

    func testCompletedDigitsNotCountDuplicatesOrWrongFillsAtPositions() {
        var s = GameSession(puzzle: samplePuzzle())
        // 数字 6 的空位：10, 22, 44, 70, 72。
        let sixEmpty = [10, 22, 44, 70, 72]
        for cell in sixEmpty {
            XCTAssertEqual(s.input(digit: 6, at: cell, settings: AppSettings()), .placedCorrect)
        }
        XCTAssertTrue(s.completedDigits.contains(6))
        // 在非 6 的正确位置填入 6（错误值），不会让 6 的重复计数变成“填完”。
        // cell 0 真值 4，填 6 是错填。
        XCTAssertEqual(s.input(digit: 6, at: 0, settings: AppSettings()), .placedWrong)
        XCTAssertTrue(s.completedDigits.contains(6), "错填的 6 不影响已填完的 6（9 个正确位置仍正确）")
        // 但擦掉一个正确的 6 之后，即使盘面还有错填的 6，也不算填完。
        XCTAssertTrue(s.erase(at: 10))
        XCTAssertFalse(s.completedDigits.contains(6), "正确位置缺一个即不算填完（错填/重复不算）")
    }

    // MARK: - 4. 数字锁状态机

    @MainActor
    func testLockDigitEntersDigitFirstAndContinuousFillingKeepsLock() {
        let model = makeModel(startTimer: false)
        model.startNewGame(difficulty: .easy)
        // 先选一个单元格（cellFirst）。
        model.selectCell(0)
        XCTAssertEqual(model.inputMode, .cellFirst)
        XCTAssertNil(model.lockedDigit)

        // 锁定数字 4：切到 digitFirst。
        model.lockDigit(4)
        XCTAssertEqual(model.lockedDigit, 4)
        XCTAssertEqual(model.selectedDigit, 4)
        XCTAssertEqual(model.inputMode, .digitFirst)
        XCTAssertEqual(model.session?.inputMode, .digitFirst)

        // 连续点多个空格的正确位置：全部填 4，锁保持，inputMode 保持。
        // 解盘中 4 的空位：0, 26, 31, 43, 46, 57, 69, 74。
        let fourEmpty = [0, 26, 31]
        for cell in fourEmpty {
            model.selectCell(cell)
            XCTAssertEqual(Int(model.session?.board.values[cell] ?? 0), 4, "锁定数字后点空格应直接填入 4")
            XCTAssertEqual(model.lockedDigit, 4, "填完一个格仍保持锁定，可连续填数")
            XCTAssertEqual(model.selectedDigit, 4)
            XCTAssertEqual(model.inputMode, .digitFirst)
            XCTAssertEqual(model.selectedCell, cell)
        }
    }

    @MainActor
    func testLockDigitAutoUnlocksWhenDigitCompleted() {
        let model = makeModel(startTimer: false)
        model.startNewGame(difficulty: .easy)
        // 数字 4 共 8 个空位，全部填入后 completedDigits 含 4，应自动解锁。
        let fourEmpty = [0, 26, 31, 43, 46, 57, 69, 74]
        model.lockDigit(4)
        for (i, cell) in fourEmpty.enumerated() {
            model.selectCell(cell)
            if i < fourEmpty.count - 1 {
                // 中途（已填 1...7 个）：锁应保留，除非牌面已完成
                XCTAssertEqual(model.lockedDigit, 4, "尚未填完全部 9 个正确位置时锁应保留")
            }
        }
        XCTAssertTrue(model.session?.completedDigits.contains(4) ?? false, "8 个空位+1 个给定=9 个正确位置全填满")
        // 最后一个数填入后自动解锁，避免键隐藏后卡死。
        XCTAssertNil(model.lockedDigit, "锁定数字已在 completedDigits 中，应自动解除锁定")
        XCTAssertNil(model.selectedDigit, "解锁后清 selectedDigit")
        XCTAssertEqual(model.inputMode, .cellFirst)
        XCTAssertEqual(model.session?.inputMode, .cellFirst)
        // 仍保留 selectedCell
        XCTAssertEqual(model.selectedCell, fourEmpty.last)
        // 其余数字仍可正常锁定。
        model.lockDigit(6)
        XCTAssertEqual(model.lockedDigit, 6)
    }

    // MARK: - 锁号滑动

    func testBoardStrokePathVisitsFastSweepsInOrder() {
        let side: CGFloat = 90
        func cells(_ x: CGFloat, _ y: CGFloat, _ endX: CGFloat, _ endY: CGFloat) -> [Int] {
            BoardStrokePath.cells(from: CGPoint(x: x, y: y), to: CGPoint(x: endX, y: endY), side: side)
        }
        XCTAssertEqual(cells(5, 5, 85, 5), Array(0...8))
        XCTAssertEqual(cells(85, 5, 5, 5), Array((0...8).reversed()))
        XCTAssertEqual(cells(5, 5, 85, 85), [0, 10, 20, 30, 40, 50, 60, 70, 80])
        XCTAssertEqual(cells(5, 5, 25, 14), [0, 1, 10, 11])
        XCTAssertEqual(cells(5, 15, 10, 15), [9, 10]) // 抬手正好进入下一格
        XCTAssertEqual(cells(-5, 25, 95, 25), Array(18...26)) // 出界到出界仍经过棋盘
        XCTAssertEqual(cells(95, 35, 85, 35), [35]) // 从棋盘外回来
        XCTAssertEqual(cells(-5, 90, 95, 90), [])
    }

    @MainActor
    func testLockedNumberStrokeSkipsFilledCellsAndStopsAtFirstMistake() throws {
        let model = makeModel(startTimer: false)
        model.startNewGame(difficulty: .easy)
        model.selectCell(26)
        model.selectDigit(8) // 预先留一个错数；滑过不能改，单点仍可以。
        model.lockDigit(4)
        let id = try XCTUnwrap(model.beginLockedStroke())
        XCTAssertEqual(model.session?.board.values[0], 0, "按住尚未移动，不应填数")
        model.continueLockedStroke(id, through: [1, 26, 0, 0, 31, 2, 43])
        model.continueLockedStroke(id, through: [46])
        model.endLockedStroke(id)
        XCTAssertEqual(model.session?.board.values[1], 9)
        XCTAssertEqual(model.session?.board.values[26], 8)
        XCTAssertEqual(model.session?.board.values[0], 4)
        XCTAssertEqual(model.session?.board.values[31], 4)
        XCTAssertEqual(model.session?.board.values[2], 4)
        XCTAssertEqual(model.session?.board.values[43], 0)
        XCTAssertEqual(model.session?.board.values[46], 0)
        XCTAssertEqual(model.session?.mistakes, 2)
        XCTAssertEqual(model.lockedDigit, 4)

        let tap = try XCTUnwrap(model.beginLockedStroke())
        model.endLockedStroke(tap, tapping: 26)
        XCTAssertEqual(model.session?.board.values[26], 4)
    }

    @MainActor
    func testLockedNoteStrokeUsesFirstEditableCellAndPreservesOtherNotes() throws {
        let model = makeModel(startTimer: false)
        model.startNewGame(difficulty: .easy)
        model.toggleNotesMode()
        model.selectCell(0)
        model.selectDigit(5)
        model.selectCell(2)
        model.selectDigit(4)
        model.lockDigit(4)
        let four = SudokuConstants.bit(4), five = SudokuConstants.bit(5)

        let add = try XCTUnwrap(model.beginLockedStroke())
        model.continueLockedStroke(add, through: [1, 0, 2, 3])
        model.continueLockedStroke(add, through: [2, 0])
        model.endLockedStroke(add)
        XCTAssertEqual(model.session?.notes[0], four | five)
        XCTAssertEqual(model.session?.notes[1], 0)
        XCTAssertEqual(model.session?.notes[2], four)
        XCTAssertEqual(model.session?.notes[3], four)
        XCTAssertEqual(model.session?.undoStack.count, 4, "只记录实际改动的格子")

        let erase = try XCTUnwrap(model.beginLockedStroke())
        model.continueLockedStroke(erase, through: [1, 3, 4, 2, 0, 2, 3])
        model.endLockedStroke(erase)
        XCTAssertEqual(model.session?.notes[0], five)
        for cell in [1, 2, 3, 4] { XCTAssertEqual(model.session?.notes[cell], 0) }
        XCTAssertEqual(model.session?.undoStack.count, 7)
        XCTAssertEqual(model.session?.mistakes, 0)
    }

    @MainActor
    func testLockedStrokeInvalidationDoesNotResumeOnSameTouch() throws {
        let model = makeModel(startTimer: false)
        model.startNewGame(difficulty: .easy)
        XCTAssertNil(model.beginLockedStroke())
        model.lockDigit(4)
        let cancelled = try XCTUnwrap(model.beginLockedStroke())
        model.endLockedStroke(cancelled)
        model.continueLockedStroke(cancelled, through: [0])

        let changedMode = try XCTUnwrap(model.beginLockedStroke())
        model.toggleNotesMode()
        model.toggleNotesMode()
        model.continueLockedStroke(changedMode, through: [0])
        model.endLockedStroke(changedMode, tapping: 0)

        let changedLock = try XCTUnwrap(model.beginLockedStroke())
        model.lockDigit(5)
        model.lockDigit(4)
        model.continueLockedStroke(changedLock, through: [0])

        let paused = try XCTUnwrap(model.beginLockedStroke())
        model.pause()
        XCTAssertNil(model.beginLockedStroke())
        model.resume()
        model.continueLockedStroke(paused, through: [0])
        XCTAssertEqual(model.session?.board.values[0], 0)
        XCTAssertEqual(model.session?.notes[0], 0)
    }

    @MainActor
    func testLockedStrokeKeepsGoingThroughTimerUpdatesButStopsOnAutoUnlock() throws {
        let model = makeModel(startTimer: false)
        model.startNewGame(difficulty: .easy)
        model.lockDigit(4)
        for cell in [0, 26, 31, 43, 46, 57] { model.selectCell(cell) }
        let id = try XCTUnwrap(model.beginLockedStroke())
        model.continueLockedStroke(id, through: [69])
        model.session?.elapsedSeconds += 1
        model.continueLockedStroke(id, through: [74, 2])
        model.endLockedStroke(id)
        XCTAssertEqual(model.session?.board.values[69], 4)
        XCTAssertEqual(model.session?.board.values[74], 4)
        XCTAssertNil(model.lockedDigit)
        XCTAssertEqual(model.selectedCell, 74)
        XCTAssertEqual(model.session?.board.values[2], 0)
    }

    @MainActor
    func testSelectDigitSameKeyUnlocksDifferentKeySwitchesLock() {
        let model = makeModel(startTimer: false)
        model.startNewGame(difficulty: .easy)
        model.lockDigit(4)
        let boardBefore = model.session?.board.string
        // 同一个数字再点：解锁（不写盘）。
        model.selectDigit(4)
        XCTAssertNil(model.lockedDigit)
        XCTAssertNil(model.selectedDigit)
        XCTAssertEqual(model.inputMode, .cellFirst)
        XCTAssertEqual(model.session?.inputMode, .cellFirst)
        XCTAssertEqual(model.session?.board.string, boardBefore, "同键解锁不得写盘")

        // 重新锁定 4，再点另一数字 6：切换锁定（不直接写盘）。
        model.selectCell(0)
        model.lockDigit(4)
        let boardBeforeSwitch = model.session?.board.string
        model.selectDigit(6)
        XCTAssertEqual(model.lockedDigit, 6)
        XCTAssertEqual(model.selectedDigit, 6)
        XCTAssertEqual(model.inputMode, .digitFirst)
        XCTAssertEqual(model.session?.board.string, boardBeforeSwitch, "异键切换锁定不得写盘")

        // 长按已锁定同一数字：保持锁定无操作。
        model.lockDigit(6)
        XCTAssertEqual(model.lockedDigit, 6)

        // 长按另一数字：切换。
        model.lockDigit(3)
        XCTAssertEqual(model.lockedDigit, 3)
    }

    @MainActor
    func testHapticsOnlyForTapsMistakesAndNewLocks() {
        let model = makeModel(startTimer: false)
        var events: [HapticEvent] = []
        model.hapticHandler = { events.append($0) }
        model.startNewGame(difficulty: .easy)
        model.selectCell(0) // 键盘移动光标不震
        model.selectDigit(4)
        model.eraseSelected()
        model.toggleNotesMode()
        model.selectDigit(2)
        model.toggleNotesMode()
        model.requestAutoNotes()
        model.undo()
        model.redo()
        model.requestHint(.technique)
        model.dismissHint()
        XCTAssertTrue(events.isEmpty)

        model.tapCell(1) // 给定格
        model.tapCell(0)
        model.selectDigit(1) // 填错
        model.lockDigit(2)
        model.lockDigit(2) // 重复锁定不震
        model.tapCell(0) // 锁定填错不能叠加选格震动
        model.selectDigit(2) // 解锁
        XCTAssertEqual(events, [.cellTap, .cellTap, .mistake, .digitLock, .mistake])
        model.settings.hapticsEnabled = false
        model.tapCell(0)
        model.lockDigit(3)
        model.tapCell(0)
        XCTAssertEqual(model.session?.mistakes, 3)
        XCTAssertEqual(events.count, 5)
    }

    @MainActor
    func testMistakeLimitOnlyControlsBlockingNotFeedbackOrCounting() {
        let model = makeModel(startTimer: false)
        model.startNewGame(difficulty: .easy)
        XCTAssertEqual(model.mistakeLimit, 3)
        model.selectCell(0)
        for digit in [1, 2, 3] { model.selectDigit(digit) }
        XCTAssertTrue(model.isOutOfMistakes)
        model.selectDigit(4)
        XCTAssertEqual(model.session?.board.values[0], 3)
        model.settings.mistakeLimitEnabled = false
        XCTAssertFalse(model.repository.loadSettings().mistakeLimitEnabled)
        XCTAssertNil(model.mistakeLimit)
        XCTAssertFalse(model.isOutOfMistakes)
        model.selectDigit(5)
        XCTAssertEqual(model.session?.mistakes, 4)
        XCTAssertTrue(model.session?.isWrong(0) == true)
        XCTAssertEqual(model.celebration?.wrongCell, 0)
        model.lockDigit(4)
        model.selectCell(0)
        XCTAssertEqual(model.session?.board.values[0], 4)
        XCTAssertTrue(model.session?.isWrong(0) == false)
        model.settings.mistakeLimitEnabled = true
        XCTAssertTrue(model.isOutOfMistakes)
    }

    @MainActor
    func testAutoNotesRespectsPreferenceAndUndoesAsOneStep() throws {
        let model = makeModel(startTimer: false)
        model.startNewGame(difficulty: .easy)
        model.selectCell(0)
        model.toggleNotesMode()
        model.selectDigit(9) // 同行已有 9，只有覆盖模式应删去这条手写笔记。
        let manual = try XCTUnwrap(model.session?.notes)
        let candidates = try XCTUnwrap(model.session?.board.candidates(addGivenDigit: false))
        model.requestAutoNotes()
        XCTAssertEqual(model.session?.notes[0], manual[0] | candidates[0])
        model.requestAutoNotes()
        model.undo()
        XCTAssertEqual(model.session?.notes, manual)
        model.settings.oneClickNoteBehavior = .overwrite
        model.requestAutoNotes()
        XCTAssertEqual(model.session?.notes[0], candidates[0])
        XCTAssertEqual(model.session?.notes[1], 0)
        XCTAssertEqual(model.session?.hintsUsed, 0)
        model.undo()
        XCTAssertEqual(model.session?.notes, manual)
        model.redo()
        XCTAssertEqual(model.session?.notes[0], candidates[0])
    }

    @MainActor
    func testUnlockWhileTakingNotesRestoresCellFirstWithoutStickyKeys() {
        let model = makeModel(startTimer: false)
        model.startNewGame(difficulty: .easy)
        model.lockDigit(1)
        model.toggleNotesMode()
        model.selectDigit(1)
        XCTAssertEqual(model.inputMode, .notes)
        model.toggleNotesMode()
        XCTAssertEqual(model.inputMode, .cellFirst)
        XCTAssertEqual(model.session?.inputMode, .cellFirst)
        model.selectDigit(2)
        model.selectDigit(3)
        XCTAssertNil(model.lockedDigit)
        XCTAssertNil(model.selectedDigit)
        model.selectCell(0)
        XCTAssertEqual(model.session?.board.values[0], 0)
        model.selectDigit(4)
        model.selectCell(26)
        XCTAssertEqual(model.session?.board.values[0], 4)
        XCTAssertEqual(model.session?.board.values[26], 0)
    }

    @MainActor
    func testKeyboardDigitUsesCurrentModeUnlessShiftIsHeld() {
        let model = makeModel(startTimer: false)
        model.startNewGame(difficulty: .easy)
        model.selectCell(0)
        model.inputKeyboardDigit(5, asNote: true)
        XCTAssertEqual(model.session?.notes[0], SudokuConstants.bit(5))
        XCTAssertEqual(model.inputMode, .cellFirst)
        model.inputKeyboardDigit(4, asNote: false)
        XCTAssertEqual(model.session?.board.values[0], 4)
        model.selectCell(2)
        model.toggleNotesMode()
        model.inputKeyboardDigit(8, asNote: false)
        model.inputKeyboardDigit(8, asNote: true)
        XCTAssertEqual(model.session?.notes[2], 0)
        XCTAssertEqual(model.inputMode, .notes)
        XCTAssertEqual(model.session?.board.values[2], 0)
    }

    @MainActor
    func testKeyboardNotesPreserveDigitSelectionAndLock() {
        let model = makeModel(startTimer: false)
        model.startNewGame(difficulty: .easy)
        model.toggleDigitFirstMode()
        model.inputKeyboardDigit(4, asNote: false)
        XCTAssertEqual(model.selectedDigit, 4)
        model.inputKeyboardDigit(5, asNote: true)
        XCTAssertNil(model.selectedCell)
        XCTAssertEqual(model.session?.undoStack.count, 0)
        model.lockDigit(4)
        model.selectedCell = 0 // 方向键移动选框，不触发锁定填数。
        for digit in [4, 5] {
            model.inputKeyboardDigit(digit, asNote: true)
            XCTAssertEqual(model.session?.notes[0], SudokuConstants.bit(digit))
            XCTAssertEqual(model.session?.board.values[0], 0)
            XCTAssertEqual(model.lockedDigit, 4)
            XCTAssertEqual(model.selectedDigit, 4)
            XCTAssertEqual(model.inputMode, .digitFirst)
            XCTAssertEqual(model.session?.inputMode, .digitFirst)
            XCTAssertEqual(model.session?.undoStack.count, 1)
            model.undo()
            XCTAssertEqual(model.session?.notes[0], 0)
        }
    }

    @MainActor
    func testKeyboardNotesRespectPauseAndMistakeLimit() {
        let model = makeModel(startTimer: false)
        model.startNewGame(difficulty: .easy)
        model.selectCell(0)
        model.pause()
        model.inputKeyboardDigit(4, asNote: true)
        XCTAssertEqual(model.session?.notes[0], 0)
        model.resume()
        for digit in [1, 2, 3] { model.selectDigit(digit) }
        XCTAssertTrue(model.isOutOfMistakes)
        model.selectedCell = 2
        model.inputKeyboardDigit(8, asNote: true)
        XCTAssertEqual(model.session?.notes[2], 0)
    }

    #if os(iOS)
    @MainActor
    func testHardwareKeyboardRegistersPlainAndShiftSpace() {
        let commands = KeyCaptureView.KeyView().keyCommands ?? []
        let spaces = commands.filter { $0.input == " " }
        XCTAssertTrue(spaces.contains { $0.modifierFlags.isEmpty })
        XCTAssertTrue(spaces.contains { $0.modifierFlags == .shift })
    }
    #endif

    @MainActor
    func testNotesPreserveExplicitDigitFirstAndStillActiveLock() {
        let model = makeModel(startTimer: false)
        model.startNewGame(difficulty: .easy)
        model.toggleDigitFirstMode()
        model.toggleNotesMode()
        model.toggleDigitFirstMode()
        XCTAssertEqual(model.inputMode, .notes)
        model.toggleNotesMode()
        XCTAssertEqual(model.inputMode, .digitFirst)
        model.lockDigit(4)
        model.toggleNotesMode()
        model.toggleDigitFirstMode()
        XCTAssertEqual(model.inputMode, .notes)
        model.toggleNotesMode()
        XCTAssertEqual(model.inputMode, .digitFirst)
        XCTAssertEqual(model.lockedDigit, 4)
    }

    @MainActor
    func testLockClearedByNotesModeRestartAbandonNewGameCompletion() async {
        // toggleNotesMode 保留锁（笔记模式可连续记同一数字），toggleDigitFirstMode 清锁。
        let model = makeModel(startTimer: false)
        model.startNewGame(difficulty: .easy)
        model.lockDigit(4)
        model.toggleNotesMode()
        XCTAssertEqual(model.lockedDigit, 4, "切换笔记模式保留数字锁")
        XCTAssertEqual(model.selectedDigit, 4)
        XCTAssertEqual(model.inputMode, .notes)

        // 清掉笔记模式，重新锁。
        model.toggleNotesMode()
        model.lockDigit(4)
        XCTAssertEqual(model.lockedDigit, 4)
        model.toggleDigitFirstMode()
        XCTAssertNil(model.lockedDigit)
        XCTAssertEqual(model.inputMode, .cellFirst)

        // 重开清锁；暂停/继续不清锁。
        model.lockDigit(4)
        model.pause()
        XCTAssertEqual(model.lockedDigit, 4, "暂停不清锁")
        model.resume()
        XCTAssertEqual(model.lockedDigit, 4, "继续不清锁")
        model.restartCurrentGame()
        XCTAssertNil(model.lockedDigit, "重开清锁")
        XCTAssertEqual(model.inputMode, .cellFirst)

        // 新局清锁。
        model.lockDigit(4)
        model.startNewGame(difficulty: .easy)
        XCTAssertNil(model.lockedDigit, "新局清锁")

        // 放弃清锁。
        model.lockDigit(4)
        model.abandonCurrentGame()
        XCTAssertNil(model.lockedDigit, "放弃清锁")
        XCTAssertNil(model.session)

        // 笔记模式下锁定数字：仍留在 notes。
        let model2 = makeModel(startTimer: false)
        model2.startNewGame(difficulty: .easy)
        model2.toggleNotesMode()
        XCTAssertEqual(model2.inputMode, .notes)
        model2.lockDigit(4)
        XCTAssertEqual(model2.lockedDigit, 4)
        XCTAssertEqual(model2.inputMode, .notes)
        XCTAssertEqual(model2.session?.inputMode, .notes)
    }

    @MainActor
    func testLockAutoUnlocksAfterUndoWhenDigitNoLongerComplete() {
        let model = makeModel(startTimer: false)
        model.startNewGame(difficulty: .easy)
        // 填完数字 1 的 7 个空位：5, 17, 18, 30, 42, 47, 61。
        let onesEmpty = [5, 17, 18, 30, 42, 47, 61]
        model.lockDigit(1)
        for (i, cell) in onesEmpty.enumerated() {
            model.selectCell(cell)
            if i < onesEmpty.count - 1 { XCTAssertEqual(model.lockedDigit, 1) }
        }
        XCTAssertNil(model.lockedDigit, "1 填完后自动解锁")
        // 此时撤销一步：1 不再 completedDigits；锁应保持解锁（不自动回到锁定）。
        let beforeUndo = model.session?.completedDigits.contains(1) ?? false
        model.undo()
        XCTAssertTrue(beforeUndo)
        XCTAssertFalse(model.session?.completedDigits.contains(1) ?? true)
        XCTAssertNil(model.lockedDigit, "撤销后不应凭空恢复锁定")
    }

    // MARK: - 5. 提示卡常驻 + 提示不限次数

    @MainActor
    func testHintCardNeverSchedulesAutoDismissal() throws {
        let model = makeModel(startTimer: false)
        model.session = GameSession(puzzle: samplePuzzle())
        var scheduled: [(delay: Duration, dismiss: @MainActor () -> Void)] = []
        model.scheduleBannerDismissal = { delay, dismiss in
            scheduled.append((delay, dismiss))
            return nil
        }
        // 正对照：同一入口的短消息确实会安排关闭，且回调不能清空提示卡。
        model.flashToast("短消息")
        XCTAssertEqual(model.toastMessage, "短消息")
        XCTAssertEqual(scheduled.map(\.delay), [.milliseconds(1800)])
        let toast = try XCTUnwrap(scheduled.first)
        scheduled.removeAll()
        for level in HintLevel.allCases {
            model.requestHint(level)
            let hint = try XCTUnwrap(model.activeHint)
            XCTAssertEqual(hint.level, level)
            XCTAssertTrue(scheduled.isEmpty, "L\(level.rawValue) 不应安排自动关闭（包括旧 12 秒）")
            if level == .area {
                toast.dismiss()
                XCTAssertNil(model.toastMessage)
                XCTAssertEqual(model.activeHint, hint)
            }
            model.dismissHint()
            XCTAssertNil(model.activeHint)
        }
    }

    @MainActor
    func testHintCardReplacedByNewRequestAndClearedByBoardInput() throws {
        let model = makeModel(startTimer: false)
        model.session = GameSession(puzzle: samplePuzzle())
        model.requestHint(.area)
        let first = try XCTUnwrap(model.activeHint)
        XCTAssertEqual(first.level, .area)
        model.requestHint(.technique)
        let second = try XCTUnwrap(model.activeHint)
        XCTAssertEqual(second.level, .technique)
        XCTAssertEqual(second.step, first.step)
        let p = try XCTUnwrap(second.step.placements.first)
        XCTAssertEqual(model.session?.board.values[p.cell], 0)
        model.selectCell(p.cell)
        XCTAssertEqual(model.activeHint, second, "仅选格还没有填数")
        model.selectDigit(p.digit)
        XCTAssertEqual(model.session?.board.values[p.cell], UInt8(p.digit))
        XCTAssertNil(model.activeHint, "棋盘操作改变盘面后应关闭提示卡")
    }

    @MainActor
    func testApplyingStaleRevealHintOnlyDismissesCard() {
        let model = makeModel(startTimer: false)
        model.startNewGame(difficulty: .easy)
        guard let session = model.session else {
            return XCTFail("应创建对局")
        }
        guard let targetCell = (0..<81).first(where: { session.initialBoard.values[$0] != 0 }) else {
            return XCTFail("题目应至少包含一个给定格")
        }
        let givenDigit = Int(session.initialBoard.values[targetCell])
        let step = SolveStep(technique: .nakedSingle, digit: givenDigit,
                             pattern: SolvePattern(cells: [targetCell]),
                             eliminations: [],
                             placements: [Placement(cell: targetCell, digit: givenDigit)],
                             chain: nil, chainClosed: nil, chainType: nil, score: 0)
        let hint = HintResult(level: .result, step: step, text: "", highlightUnits: [], highlightCells: [targetCell])
        model.selectCell(2)
        model.activeHint = hint
        let beforeSession = model.session
        let beforeSave = model.activeSave
        let beforeSelection = model.selectedCell
        let beforeToast = model.toastMessage
        let beforeStats = model.stats

        model.applyActiveHint()

        XCTAssertNil(model.activeHint, "失效提示应关闭提示卡")
        XCTAssertEqual(model.session, beforeSession, "失效提示不得改变棋盘或提示统计")
        XCTAssertEqual(model.activeSave, beforeSave, "失效提示不得写入存档")
        XCTAssertEqual(model.selectedCell, beforeSelection, "失效提示不得改变选中格")
        XCTAssertEqual(model.toastMessage, beforeToast, "失效提示不得产生提示")
        XCTAssertEqual(model.stats, beforeStats, "失效提示不得改变统计")
    }

    @MainActor
    func testHintsContinueAfterRelaunchAndCountTowardCompletionInBothModes() throws {
        for mode in [GameMode.normal, .daily] {
            var puzzle = samplePuzzle()
            puzzle.initialBoard = "0" + puzzle.solutionBoard.dropFirst()
            let repository = LocalRepository(store: MemoryStore())
            let bank = PuzzleBank(puzzles: [puzzle])
            let model = AppModel(repository: repository, bank: bank, startTimer: false)
            model.settings.hintLimit = 3 // 模拟保留旧版的每局 3 次设置。
            if mode == .daily {
                model.startDailyGame(dateKey: DateKey.adding(days: -1, to: model.todayKey), difficulty: .easy)
            } else {
                model.startNewGame(difficulty: .easy)
            }
            for _ in 0..<3 {
                model.requestHint(.technique)
                model.dismissHint()
            }
            model.handleBackground()
            XCTAssertEqual(model.activeSave?.hintsUsed, 3)

            let restored = AppModel(repository: repository, bank: bank, startTimer: false)
            restored.resume()
            let before = try XCTUnwrap(restored.session)
            XCTAssertEqual(before.mode, mode)
            XCTAssertEqual(before.hintsUsed, 3)
            XCTAssertTrue(before.canRequestHint)

            restored.requestHint(.technique)
            XCTAssertEqual(restored.activeHint?.level, .technique)
            XCTAssertEqual(restored.activeSave?.hintsUsed, 4)
            XCTAssertEqual(restored.session?.board, before.board)
            XCTAssertEqual(restored.session?.usedRevealHint, false)

            restored.applyActiveHint()
            XCTAssertEqual(restored.session?.board, before.solution)
            XCTAssertEqual(restored.completionSummary?.hintsUsed, 4)
            XCTAssertEqual(restored.completionSummary?.usedRevealHint, true)
            XCTAssertEqual(restored.completionSummary?.isNewBest, false)
            XCTAssertEqual(restored.activeSave?.hintsUsed, 4)
            XCTAssertEqual(restored.activeSave?.usedRevealHint, true)
        }
    }

    @MainActor
    func testFirstWinCreditsFinishDateAndKeepsFirstResult() throws {
        var puzzle = samplePuzzle()
        puzzle.initialBoard = "0" + puzzle.solutionBoard.dropFirst()
        let model = AppModel(repository: LocalRepository(store: MemoryStore()),
                             bank: PuzzleBank(puzzles: [puzzle]), startTimer: false)
        model.startNewGame(difficulty: .easy)
        let game = try XCTUnwrap(model.session)
        let today = model.todayKey
        let tomorrow = DateKey.adding(days: 1, to: today)
        XCTAssertEqual(model.challengeDate(for: game, on: tomorrow), tomorrow)
        XCTAssertTrue(model.dailyRecords.isEmpty)
        model.selectCell(0)
        model.selectDigit(4)
        let first = try XCTUnwrap(model.dailyRecords[today])
        XCTAssertEqual(model.completionSummary?.dailyDate, today)
        XCTAssertEqual(model.currentStreak, 1)
        model.playAgain()
        model.selectCell(0)
        model.selectDigit(4)
        XCTAssertNil(model.completionSummary?.dailyDate)
        XCTAssertEqual(model.dailyRecords, [today: first])
        XCTAssertEqual(model.stats.all.completed, 2)
        XCTAssertEqual(model.currentStreak, 1)
    }

    @MainActor
    func testDailyCompletionReturnsToItsMonthAndCannotBeReplayed() {
        var puzzle = samplePuzzle()
        puzzle.initialBoard = "0" + puzzle.solutionBoard.dropFirst()
        let model = AppModel(repository: LocalRepository(store: MemoryStore()),
                             bank: PuzzleBank(puzzles: [puzzle]), startTimer: false)
        let past = DateKey.adding(days: -32, to: model.todayKey)
        model.startDailyGame(dateKey: DateKey.adding(days: 1, to: model.todayKey), difficulty: .easy)
        XCTAssertNil(model.session)
        model.startDailyGame(dateKey: past, difficulty: .easy)
        model.selectCell(0)
        model.selectDigit(4)
        model.dismissCompletion()
        XCTAssertEqual(model.route, .home)
        XCTAssertEqual(DateKey.key(for: model.dailyCalendarMonth), past)
        XCTAssertEqual(model.dailyStatus(for: past), .completed)
        XCTAssertEqual(model.currentStreak, 0)
        XCTAssertNil(model.dailyRecords[model.todayKey])
        let restored = AppModel(repository: model.repository, bank: model.bank, startTimer: false)
        XCTAssertEqual(restored.dailyStatus(for: past), .completed)
        restored.startDailyGame(dateKey: past, difficulty: .easy)
        XCTAssertNil(restored.session)
        XCTAssertEqual(restored.route, .home)
    }

    @MainActor
    func testDailyProgressSurvivesNotesHistoryRelaunchAndReplacement() throws {
        var hard = samplePuzzle()
        hard.difficulty = .hard
        hard.puzzleId = "daily_hard"
        let bank = PuzzleBank(puzzles: [samplePuzzle(), hard])
        let repo = LocalRepository(store: MemoryStore())
        let model = AppModel(repository: repo, bank: bank, startTimer: false)
        let date = DateKey.adding(days: -1, to: model.todayKey)
        model.startDailyGame(dateKey: date, difficulty: .hard)
        XCTAssertNil(model.dailyLockedDifficulty(dateKey: date))
        model.toggleNotesMode()
        model.selectCell(0)
        model.selectDigit(4)
        model.handleBackground()
        XCTAssertEqual(model.dailyStatus(for: date), .inProgress)
        XCTAssertEqual(model.dailyLockedDifficulty(dateKey: date), .hard)
        let restored = AppModel(repository: repo, bank: bank, startTimer: false)
        XCTAssertEqual(restored.dailyLockedDifficulty(dateKey: date), .hard)
        restored.startDailyGame(dateKey: date, difficulty: .easy)
        XCTAssertEqual(restored.session?.notes[0], SudokuConstants.bit(4))
        XCTAssertEqual(restored.session?.puzzle.difficulty, .hard)
        XCTAssertNil(restored.pendingDaily)
        restored.selectCell(0)
        restored.selectDigit(4)
        XCTAssertEqual(restored.session?.notes[0], 0)
        XCTAssertEqual(restored.dailyStatus(for: date), .inProgress)
        restored.undo()
        restored.undo()
        XCTAssertTrue(try XCTUnwrap(restored.session).undoStack.isEmpty)
        XCTAssertEqual(restored.dailyLockedDifficulty(dateKey: date), .hard)
        restored.returnHome()
        restored.startDailyGame(dateKey: restored.todayKey, difficulty: restored.mainDifficulty)
        XCTAssertNotNil(restored.pendingDaily)
        restored.pendingDaily = nil
        XCTAssertEqual(restored.session?.dailyDate, date)
        restored.startDailyGame(dateKey: restored.todayKey, difficulty: restored.mainDifficulty)
        restored.confirmDailyReplace()
        XCTAssertNil(restored.session?.dailyDate)
        XCTAssertEqual(restored.dailyStatus(for: date), .notStarted)
    }

    func testGenerationBudgetBoundsAndExpiredWorker() {
        let start = ContinuousClock.now
        for timeout in [0, -1, Double.nan, .infinity, -.infinity] {
            XCTAssertEqual(PuzzleFactory.deadline(from: start, timeout: timeout), start)
            XCTAssertNil(PuzzleFactory.generate(difficulty: .easy, seed: 1, timeout: timeout))
        }
        XCTAssertEqual(PuzzleFactory.deadline(from: start, timeout: 0.25), start + .milliseconds(250))
        XCTAssertEqual(PuzzleFactory.deadline(from: start, timeout: 8), start + .seconds(8))
        XCTAssertEqual(PuzzleFactory.deadline(from: start, timeout: .greatestFiniteMagnitude),
                       start + .seconds(Int64.max / 1_000_000_000))
        XCTAssertNil(PuzzleFactory.generate(difficulty: .easy, seed: 1, deadline: start))
    }

    @MainActor
    func testGenerationDeadlineAndResetDiscardLateResults() async {
        let generation = PuzzleGeneration()
        let expired = expectation(description: "Deadline returns no puzzle")
        generation.start(.expert, opensGame: true, budget: .nan) { puzzle in
            XCTAssertNil(puzzle)
            expired.fulfill()
        }
        await fulfillment(of: [expired], timeout: 1)
        XCTAssertFalse(generation.isRunning)
        XCTAssertEqual(generation.samples.count, 1)
        XCTAssertTrue(generation.samples[0].usedFallback)
        let model = makeModel(startTimer: false)
        model.beginGeneratedGame(difficulty: .easy)
        model.resetRuntimeState()
        await Task.yield()
        XCTAssertFalse(model.isGeneratingPuzzle)
        XCTAssertNil(model.session)
        XCTAssertTrue(model.generatedPuzzles.isEmpty)
    }

    @MainActor
    func testGenerationTimeoutOpensMatchingInventoryAndBackgroundCancelsReplacement() async throws {
        var hard = samplePuzzle()
        hard.puzzleId = "fallback_hard"
        hard.difficulty = .hard
        let model = AppModel(repository: LocalRepository(store: MemoryStore()),
                             bank: PuzzleBank(puzzles: [samplePuzzle(), hard]), startTimer: false)
        model.generate(.hard, opensGame: true, budget: 0)
        for _ in 0..<100 where model.isGeneratingPuzzle { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(model.route, .game)
        XCTAssertEqual(model.session?.puzzle, hard)
        XCTAssertEqual(model.stats.stats(for: .hard).started, 1)
        model.selectCell(0)
        model.selectDigit(4)
        for _ in 0..<100 where model.session?.solutionSteps == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNotNil(model.session?.solutionSteps)
        XCTAssertEqual(model.session?.board[0], 4)
        model.beginGeneratedGame(difficulty: .easy)
        model.handleBackground()
        await Task.yield()
        XCTAssertFalse(model.generation.isRunning)
        XCTAssertEqual(model.session?.status, .paused)
        XCTAssertEqual(model.session?.puzzle, hard)
        XCTAssertEqual(model.repository.loadSave()?.board[0], 4)
    }

    @MainActor
    func testInvalidSavesAreQuarantinedWithoutLosingOtherData() throws {
        var session = GameSession(puzzle: samplePuzzle())
        session.toggleNote(digit: 4, at: 0)
        let mutations: [(inout SaveData) -> Void] = [
            { $0.notes = [] }, { $0.notes[0] = 512 }, { $0.filled.removeLast() },
            { $0.operationStack[0].changes[0].cell = -1 },
            { $0.redoStack = $0.operationStack; $0.redoStack[0].changes[0].cell = 81 },
            { $0.operationStack[0].changes[0].newValue = 10 },
            { $0.status = "INVALID" }, { $0.status = "COMPLETED" }, { $0.mode = "DAILY" },
            { $0.mode = "DAILY"; $0.dailyDate = "2026-02-30" }, { $0.dailyDate = "2026-12-26" },
            { $0.elapsedSeconds = -1 }, { $0.hintsUsed = -1 }, { $0.mistakes = Int.max },
            { $0.puzzle?.solutionBoard = $0.filled }, { $0.schemaVersion = 0 }
        ]
        for mutate in mutations {
            let store = MemoryStore()
            let repo = LocalRepository(store: store)
            var data = session.toSave()
            mutate(&data)
            let bytes = try JSONEncoder().encode(data)
            store.set(bytes, forKey: StoreKeys.save)
            repo.saveRecentPuzzleIds(["test"])
            let model = AppModel(repository: repo, bank: .empty, startTimer: false)
            XCTAssertNil(model.session)
            XCTAssertNil(model.activeSave)
            XCTAssertNotNil(model.recoveryNotice)
            XCTAssertEqual(store.data(forKey: StoreKeys.save + ".damaged"), bytes)
            XCTAssertEqual(model.recentPuzzleIds, ["test"])
            model.resetRuntimeState()
            XCTAssertNil(store.data(forKey: StoreKeys.save + ".damaged"))
        }
    }

    func testLegacyBankRestoreFutureSchemaProtectionAndMalformedJSON() throws {
        let store = MemoryStore()
        let repo = LocalRepository(store: store)
        let puzzle = samplePuzzle()
        let old = Data("{\"puzzleId\":\"\(puzzle.puzzleId)\",\"filled\":\"\(puzzle.initialBoard)\"}".utf8)
        store.set(old, forKey: StoreKeys.save)
        XCTAssertEqual(repo.loadSave(bank: PuzzleBank(puzzles: [puzzle]))?.notes.count, 81)
        let future = Data(#"{"schemaVersion":99,"puzzle":"new-format"}"#.utf8)
        for key in [StoreKeys.save, StoreKeys.dailyRecords, StoreKeys.settings, StoreKeys.recentPuzzleIds] {
            store.set(future, forKey: key)
        }
        XCTAssertNil(repo.loadSave())
        repo.saveGame(nil)
        repo.saveGame(GameSession(puzzle: puzzle).toSave())
        repo.saveSettings(AppSettings())
        repo.saveDailyRecords([:])
        repo.saveRecentPuzzleIds([])
        for key in [StoreKeys.save, StoreKeys.dailyRecords, StoreKeys.settings, StoreKeys.recentPuzzleIds] {
            XCTAssertEqual(store.data(forKey: key), future)
        }
        store.set(Data("{".utf8), forKey: StoreKeys.seenVariantKeys)
        XCTAssertEqual(repo.loadSeenVariantKeys(), [])
        XCTAssertEqual(repo.recoveryMessages.count, 5)
    }

    func testUnversionedDailyFileAndInconsistentStatistics() throws {
        let store = MemoryStore()
        let repo = LocalRepository(store: store)
        let legacy = #"{"dailyRecords":{"2026-12-25":{"status":"COMPLETED","difficulty":"EASY","seconds":45,"mistakes":0}}}"#
        store.set(Data(legacy.utf8), forKey: StoreKeys.dailyRecords)
        XCTAssertEqual(repo.loadDailyRecords()["2026-12-25"]?.seconds, 45)
        XCTAssertTrue(repo.recoveryMessages.isEmpty)
        let invalid = StatsData(byDifficulty: ["EASY": DifficultyStats(started: 1, completed: Int.max / 16)])
        repo.saveStats(invalid)
        var stats = repo.loadStats()
        XCTAssertEqual(stats, StatsData())
        XCTAssertNotNil(store.data(forKey: StoreKeys.stats + ".damaged"))
        StatsEngine.recordCompleted(difficulty: .easy, seconds: 50, usedRevealHint: false, date: "2026-12-26", stats: &stats)
        repo.saveStats(stats)
        XCTAssertEqual(repo.loadStats().all.completionRate, 1)
    }

    // MARK: - 填数与笔记

    func testManualPlacementClearsOnlyMatchingPeerNotesEvenWithLegacyOptOut() throws {
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"autoClearNotes":false}"#.utf8))
        var session = GameSession(puzzle: samplePuzzle())
        let other = SudokuConstants.bit(5)
        let both = SudokuConstants.bit(4) | other
        // 以 0 为目标，3、27、10 分别只同行、同列、同宫，31 不相关。
        for cell in [0, 3, 27, 10, 31] { session.notes[cell] = both }
        let before = session.notes
        XCTAssertEqual(session.input(digit: 4, at: 0, settings: settings), .placedCorrect)
        XCTAssertEqual(session.notes[0], 0)
        for peer in [3, 27, 10] { XCTAssertEqual(session.notes[peer], other) }
        XCTAssertEqual(session.notes[31], both)
        XCTAssertTrue(session.undo())
        XCTAssertEqual(session.board, session.initialBoard)
        XCTAssertEqual(session.notes, before)
    }

    func testHintPlacementsClearPeerNotesAndUndoAndRedoAsOneStep() {
        let step = SolveStep(technique: .nakedSingle, digit: nil, pattern: SolvePattern(cells: [0, 3]),
                             eliminations: [], placements: [Placement(cell: 0, digit: 4), Placement(cell: 3, digit: 3)],
                             chain: nil, chainClosed: nil, chainType: nil, score: 0)
        let hint = HintResult(level: .result, step: step, text: "", highlightUnits: [], highlightCells: [0, 3])
        for reveal in [false, true] {
            var session = GameSession(puzzle: samplePuzzle())
            let other = SudokuConstants.bit(5)
            let both = SudokuConstants.bit(4) | other
            for cell in [0, 3, 27, 10, 31] { session.notes[cell] = both }
            session.notes[4] = both | SudokuConstants.bit(3) // 两次填数都影响这一格。
            let before = session.notes
            let applied = reveal ? session.applyRevealedHint(hint) : session.applyHintResult(hint)
            XCTAssertTrue(applied)
            XCTAssertEqual(session.board.values[0], 4)
            XCTAssertEqual(session.board.values[3], 3)
            XCTAssertEqual(session.notes[0], 0)
            XCTAssertEqual(session.notes[3], 0)
            for peer in [4, 27, 10] { XCTAssertEqual(session.notes[peer], other) }
            XCTAssertEqual(session.notes[31], both)
            let after = session.notes
            let filled = session.board
            XCTAssertTrue(session.undo())
            XCTAssertEqual(session.board, session.initialBoard)
            XCTAssertEqual(session.notes, before)
            XCTAssertTrue(session.redo())
            XCTAssertEqual(session.board, filled)
            XCTAssertEqual(session.notes, after)
        }
    }

    func testMixedHintDoesNotRestorePeerCandidatesOnApplyOrRedo() {
        var session = GameSession(puzzle: samplePuzzle())
        let before = SudokuConstants.bit(1) | SudokuConstants.bit(4) | SudokuConstants.bit(8)
        session.notes[2] = before
        let step = SolveStep(technique: .nakedSingle, digit: 4, pattern: SolvePattern(cells: [0]),
                             eliminations: [Elimination(cell: 2, digits: [1])], placements: [Placement(cell: 0, digit: 4)],
                             chain: nil, chainClosed: nil, chainType: nil, score: 0)
        let hint = HintResult(level: .result, step: step, text: "", highlightUnits: [], highlightCells: [0, 2])
        XCTAssertTrue(session.applyHintResult(hint))
        XCTAssertEqual(session.board.values[0], 4)
        XCTAssertEqual(session.notes[2], SudokuConstants.bit(8))
        XCTAssertTrue(session.undo())
        XCTAssertEqual(session.board, session.initialBoard)
        XCTAssertEqual(session.notes[2], before)
        XCTAssertTrue(session.redo())
        XCTAssertEqual(session.board.values[0], 4)
        XCTAssertEqual(session.notes[2], SudokuConstants.bit(8))
    }

    func testMalformedHintStepsAreRejectedWithoutChangingSession() {
        let invalidSteps = [
            SolveStep(technique: .nakedSingle, digit: 4, pattern: SolvePattern(cells: [0]),
                      eliminations: [], placements: [Placement(cell: 81, digit: 4)],
                      chain: nil, chainClosed: nil, chainType: nil, score: 0),
            SolveStep(technique: .nakedSingle, digit: 0, pattern: SolvePattern(cells: [0]),
                      eliminations: [], placements: [Placement(cell: 0, digit: 0)],
                      chain: nil, chainClosed: nil, chainType: nil, score: 0),
            SolveStep(technique: .nakedSingle, digit: 5, pattern: SolvePattern(cells: [0]),
                      eliminations: [], placements: [Placement(cell: 0, digit: 5)],
                      chain: nil, chainClosed: nil, chainType: nil, score: 0),
            SolveStep(technique: .nakedSingle, digit: 4, pattern: SolvePattern(cells: [0]),
                      eliminations: [Elimination(cell: 0, digits: [4])], placements: [],
                      chain: nil, chainClosed: nil, chainType: nil, score: 0),
            SolveStep(technique: .nakedSingle, digit: 4, pattern: SolvePattern(cells: [0]),
                      eliminations: [], placements: [Placement(cell: 0, digit: 4), Placement(cell: 0, digit: 4)],
                      chain: nil, chainClosed: nil, chainType: nil, score: 0),
            SolveStep(technique: .nakedSingle, digit: 4, pattern: SolvePattern(cells: [0]),
                      eliminations: [Elimination(cell: 0, digits: [5])], placements: [Placement(cell: 0, digit: 4)],
                      chain: nil, chainClosed: nil, chainType: nil, score: 0)
        ]

        for step in invalidSteps {
            var session = GameSession(puzzle: samplePuzzle())
            session.notes[0] = SudokuConstants.bit(4) | SudokuConstants.bit(5)
            let before = session
            let hint = HintResult(level: .result, step: step, text: "", highlightUnits: [], highlightCells: [])

            XCTAssertFalse(session.applyHintResult(hint))
            XCTAssertEqual(session, before)
        }
    }

    // MARK: - 6. 旧存档 / 旧设置兼容

    func testLegacySettingsJSONStillDecodesAndHintLimitKeptForCompat() throws {
        // 旧版完整设置 JSON（含 hintLimit）。
        let legacy = """
        {"oneClickNoteBehavior":"FILL_MISSING","autoClearNotes":false,"soundVolume":0.3,"showBottomKeypad":false,"errorCheck":"REALTIME","hintLimit":9,"soundEnabled":false,"hapticsEnabled":false,"animationsEnabled":true,"reduceMotionFollowsSystem":true,"themeMode":"DARK","palette":"PAPER"}
        """
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(legacy.utf8))
        XCTAssertEqual(settings.hintLimit, 9, "旧存档 hintLimit 保留兼容")
        XCTAssertEqual(settings.themeMode, .dark)
        XCTAssertEqual(settings.palette, .ocean)
        XCTAssertFalse(settings.soundEnabled)
        let data = try JSONEncoder().encode(settings)
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNil(saved["errorCheck"])
        XCTAssertNil(saved["autoClearNotes"])
        XCTAssertNil(saved["soundVolume"])
        XCTAssertNil(saved["showBottomKeypad"])
        // 回存再读不丢。
        let repo = LocalRepository(store: MemoryStore())
        repo.saveSettings(settings)
        let loaded = repo.loadSettings()
        XCTAssertEqual(loaded, settings)
    }

    func testLegacySaveDataWithHighHintsUsedStillAllowsRequests() throws {
        var save = GameSession(puzzle: samplePuzzle()).toSave()
        save.hintsUsed = 9 // 旧存档已超过旧上限。
        let data = try JSONEncoder().encode(save)
        let decoded = try JSONDecoder().decode(SaveData.self, from: data)
        var restored = GameSession(puzzle: samplePuzzle(), save: decoded)
        XCTAssertEqual(restored.hintsUsed, 9)
        XCTAssertEqual(restored.hintCursor, 0)
        XCTAssertTrue(restored.canRequestHint)
        XCTAssertNotNil(restored.requestHint(level: .area))
        XCTAssertEqual(restored.hintsUsed, 10)
    }

    // MARK: - 7. 外观设置与旧存档兼容

    func testAppearanceOptionsAndDefaults() {
        XCTAssertEqual(ThemePalette.allCases, [.ocean])
        XCTAssertEqual(ThemePalette.ocean.displayName, "默认配色")
        XCTAssertEqual(ThemeMode.allCases, [.system, .light, .dark])
        let fresh = AppSettings()
        XCTAssertEqual(fresh.palette, .ocean)
        XCTAssertEqual(fresh.themeMode, .system)
    }

    func testRetiredPaletteRestoresLastValidPaletteWithoutReencodingLegacyKeys() throws {
        let json = """
        {"theme":"RETIRED","palette":"RETIRED","lastStandardPalette":"PAPER","themeMode":"DARK","soundEnabled":false}
        """
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        XCTAssertEqual(settings.palette, .ocean)
        XCTAssertEqual(settings.themeMode, .dark)
        XCTAssertFalse(settings.soundEnabled)
        let data = try JSONEncoder().encode(settings)
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNil(saved["theme"])
        XCTAssertNil(saved["lastStandardPalette"])
        XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: data), settings)
    }

    func testUnknownThemeRawValueFallsBackPerFieldWithoutLosingOtherSettings() throws {
        // 模拟旧版本 App 读到新版本写入的未知主题值 / 未来主题。
        let json = """
        {"soundEnabled":false,"animationsEnabled":false,"errorCheck":"OFF","hintLimit":7,"themeMode":"HALLOWEEN","palette":"VALENTINE","theme":"EASTER","showBottomKeypad":false}
        """
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.themeMode, .system, "未知模式回落默认")
        XCTAssertEqual(decoded.palette, .ocean, "未知色板回落默认")
        XCTAssertFalse(decoded.soundEnabled, "其余字段不得因主题未知而丢失")
        XCTAssertFalse(decoded.animationsEnabled)
        XCTAssertTrue(decoded.mistakeLimitEnabled)
        XCTAssertEqual(decoded.hintLimit, 7)
    }

    @MainActor
    func testAppearanceChangesPersistAndResetRestoresDefaults() throws {
        let store = MemoryStore()
        let repo = LocalRepository(store: store)
        let model = AppModel(repository: repo, bank: .empty, startTimer: false)
        let defaults = AppSettings()
        XCTAssertEqual(model.settings, defaults)
        model.settings.themeMode = .dark
        model.settings.continueCardStyle = .unified
        let saved = LocalRepository(store: store).loadSettings()
        XCTAssertEqual(saved.themeMode, .dark)
        XCTAssertEqual(saved.continueCardStyle, .unified)
        XCTAssertNotEqual(saved, defaults)
        model.resetRuntimeState()
        XCTAssertEqual(model.settings, defaults)
        // 直接解码，避免把缺失或损坏后的回落值当成成功写回。
        let data = try XCTUnwrap(store.data(forKey: StoreKeys.settings))
        XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: data), defaults)
    }

    @MainActor
    func testBoardFocusAndTextContrast() {
        func luminance(_ color: Color) -> Float {
            let c = color.resolve(in: EnvironmentValues())
            XCTAssertEqual(c.opacity, 1, "半透明颜色需先与底色合成")
            return 0.2126 * c.linearRed + 0.7152 * c.linearGreen + 0.0722 * c.linearBlue
        }
        func contrast(_ a: Color, _ b: Color) -> Float {
            let x = luminance(a), y = luminance(b)
            return (max(x, y) + 0.05) / (min(x, y) + 0.05)
        }

        let light = Palette.resolved(palette: .ocean, scheme: .light)
        let p = Palette.resolved(palette: .ocean, scheme: .dark)
        XCTAssertGreaterThan(luminance(light.surface), luminance(p.surface))
        XCTAssertGreaterThanOrEqual(contrast(light.given, light.surface), 4.5)
        XCTAssertGreaterThanOrEqual(contrast(light.onSelected, light.selectedFill), 4.5)
        XCTAssertGreaterThanOrEqual(contrast(light.onSameDigit, light.sameDigitFill), 4.5)

        // 即使不分辨色相，当前格也应比同数格和同行列宫更醒目。
        XCTAssertGreaterThan(luminance(p.selectedFill), luminance(p.sameDigitFill))
        XCTAssertGreaterThanOrEqual(contrast(p.selectedFill, p.sameDigitFill), 3)
        XCTAssertGreaterThan(luminance(p.sameDigitFill), luminance(p.peerFill))
        XCTAssertGreaterThan(luminance(p.peerFill), luminance(p.surface))
        XCTAssertGreaterThanOrEqual(contrast(p.peerFill, p.surface), 1.4)
        XCTAssertGreaterThanOrEqual(contrast(p.onSelected, p.selectedFill), 7)
        XCTAssertGreaterThanOrEqual(contrast(p.selectedBorder, p.selectedFill), 3)
        XCTAssertGreaterThanOrEqual(contrast(p.onSameDigit, p.sameDigitFill), 4.5)
        XCTAssertGreaterThanOrEqual(contrast(p.wrong, p.wrongFill), 4.5)
        for background in [p.surface, p.peerFill, p.hintUnitFill] {
            for foreground in [p.given, p.entry, p.note] {
                XCTAssertGreaterThanOrEqual(contrast(foreground, background), 4.5)
            }
        }
        for selected in [true, false] {
            let match = p.noteMatchColors(selected: selected)
            XCTAssertGreaterThanOrEqual(contrast(match.text, match.fill), 4.5)
            XCTAssertGreaterThanOrEqual(contrast(match.fill, selected ? p.selectedFill : p.peerFill), 3)
        }
    }
}
