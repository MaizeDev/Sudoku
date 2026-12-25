//
//  StateAndPolicyTests.swift
//  SudokuGameTests
//
//  状态层与提示策略测试：
//  - HintPolicy 发布阶段策略（测试期不限 / 正式版每局 3 次）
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

    // MARK: - 1. HintPolicy 阶段策略

    func testHintPolicyCurrentStageIsTestingUnlimited() {
        XCTAssertEqual(HintPolicy.stage, .testing)
        XCTAssertEqual(HintPolicy.releaseLimit, 3)
        XCTAssertNil(HintPolicy.perGameLimit)
        XCTAssertTrue(HintPolicy.isUnlimited)
        XCTAssertNil(HintPolicy.limit(for: .testing))
    }

    func testHintPolicyReleaseStageAllowsThreePerGame() {
        XCTAssertEqual(HintPolicy.limit(for: .release), 3)
        XCTAssertEqual(HintPolicy.limit(for: .testing), nil)
        // 纯函数门禁：used 0,1,2 允许，3 开始拒绝。
        XCTAssertTrue(HintPolicy.allowsRequest(used: 0, for: .release))
        XCTAssertTrue(HintPolicy.allowsRequest(used: 2, for: .release))
        XCTAssertFalse(HintPolicy.allowsRequest(used: 3, for: .release))
        XCTAssertFalse(HintPolicy.allowsRequest(used: 99, for: .release))
        // 测试阶段：即使旧存档 hintsUsed 很大也照常允许。
        XCTAssertTrue(HintPolicy.allowsRequest(used: 0, for: .testing))
        XCTAssertTrue(HintPolicy.allowsRequest(used: 99, for: .testing))
        XCTAssertTrue(HintPolicy.allowsRequest(used: 1_000, for: .testing))
        // 剩余次数：测试期 nil（不限），正式期 max(0, 3 - used)。
        XCTAssertNil(HintPolicy.remaining(used: 2, for: .testing))
        XCTAssertEqual(HintPolicy.remaining(used: 1, for: .release), 2)
        XCTAssertEqual(HintPolicy.remaining(used: 3, for: .release), 0)
    }

    func testTestingStageSessionNeverBlocksHintEvenWithLegacyHighUsage() {
        var s = GameSession(puzzle: samplePuzzle(), hintLimit: 2)
        XCTAssertTrue(s.prepareSolutionSteps())
        var got = 0
        for _ in 0..<8 where s.requestHint(level: .technique) != nil { got += 1 }
        XCTAssertEqual(got, 8, "测试阶段应不限次数（受 steps 数量限制但不应被 hintLimit=2 拦截）")
        XCTAssertEqual(s.hintsUsed, 8)

        // 旧存档 hintsUsed = 7（> 任意旧上限）仍可请求；hintsLimit 字段仅兼容。
        var save = s.toSave()
        save.hintsUsed = 7
        var restored = GameSession(puzzle: samplePuzzle(), save: save, hintLimit: 3)
        XCTAssertTrue(restored.canRequestHint)
        XCTAssertNotNil(restored.requestHint(level: .area))
    }

    func testReleaseStageBlocksFourthHintAndDoesNotCountRejected() {
        var s = GameSession(puzzle: samplePuzzle(), hintLimit: 9)
        XCTAssertTrue(s.prepareSolutionSteps())
        var count = 0
        for _ in 0..<3 {
            guard s.requestHint(level: .technique, stage: .release) != nil else { break }
            count += 1
        }
        XCTAssertEqual(count, 3)
        XCTAssertEqual(s.hintsUsed, 3)
        XCTAssertFalse(s.canRequestHint(for: .release))
        XCTAssertNil(s.requestHint(level: .technique, stage: .release), "正式版第 4 次应被拒绝")
        XCTAssertEqual(s.hintsUsed, 3, "被拒绝的请求不得增加计数")
        XCTAssertEqual(s.remainingHints(for: .release), 0)
        // 测试阶段同一会话仍允许继续（证明两条策略互不污染）。
        XCTAssertNotNil(s.requestHint(level: .area, stage: .testing))
    }

    func testCanRequestHintFalseWhenPausedOrCompleted() {
        var s = GameSession(puzzle: samplePuzzle(), hintLimit: 3)
        XCTAssertTrue(s.canRequestHint)
        s.pause()
        XCTAssertFalse(s.canRequestHint)
        XCTAssertNil(s.requestHint(level: .area))
        s.resume()
        XCTAssertTrue(s.canRequestHint)

        // 完成态：把盘面填成解盘。
        var done = GameSession(puzzle: samplePuzzle(), hintLimit: 3)
        for cell in 0..<81 where done.initialBoard.values[cell] == 0 {
            let d = Int(done.solution.values[cell])
            _ = done.input(digit: d, at: cell, settings: AppSettings())
        }
        XCTAssertTrue(done.isCompleted)
        XCTAssertFalse(done.canRequestHint)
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
    func testHintCardStaysVisibleWithoutAutoClear() async throws {
        let model = makeModel(startTimer: false)
        model.startNewGame(difficulty: .easy)
        model.requestHint(.technique)
        XCTAssertNotNil(model.activeHint, "请求提示后 activeHint 应有值")

        // 旧逻辑 12 秒自动消失；现在绝不自动清空：短暂等待（远小于 12 秒）后再验证仍在。
        try await Task.sleep(nanoseconds: 600_000_000)
        XCTAssertNotNil(model.activeHint, "提示卡不得自动消失，应常驻直到用户关闭或棋盘操作")

        // 用户点击 X（dismissHint）才关闭。
        model.dismissHint()
        XCTAssertNil(model.activeHint)
    }

    @MainActor
    func testHintCardReplacedByNewRequestAndClearedByBoardInput() async throws {
        let model = makeModel(startTimer: false)
        model.startNewGame(difficulty: .easy)
        model.requestHint(.area)
        let first = model.activeHint
        XCTAssertNotNil(first)
        model.requestHint(.technique)
        XCTAssertNotNil(model.activeHint, "再次请求应替换提示卡")
        XCTAssertNotEqual(model.activeHint?.level, first?.level ?? .area)

        // 棋盘输入改变盘面后清除提示卡。
        let hint = model.activeHint
        XCTAssertNotNil(hint)
        if let cell = (0..<81).first(where: { model.session?.initialBoard.values[$0] == 0 }) {
            model.selectCell(cell)
            model.selectDigit(Int(model.session!.solution.values[cell]))
        }
        XCTAssertNil(model.activeHint, "棋盘操作改变盘面后应关闭提示卡")
    }

    @MainActor
    func testHintRequestIsUnlimitedInTestingStageThroughModel() {
        let model = makeModel(startTimer: false)
        model.startNewGame(difficulty: .easy)
        // 旧模型在 hintsUsed >= hintsLimit 时用 toast 阻止；测试阶段不再因次数阻止。
        model.settings.hintLimit = 1 // 旧字段，不再影响门禁
        for _ in 0..<5 {
            model.requestHint(.area)
        }
        XCTAssertGreaterThanOrEqual(model.session?.hintsUsed ?? 0, 5, "测试阶段不应被旧 hintLimit=1 拦截")
        XCTAssertFalse(model.toastMessage?.contains("提示次数已用完") ?? false, "测试阶段不得再出现次数用尽提示")
    }

    // MARK: - 6. 旧存档 / 旧设置兼容

    func testLegacySettingsJSONStillDecodesAndHintLimitKeptForCompat() throws {
        // 旧版完整设置 JSON（含 hintLimit）。
        let legacy = """
        {"oneClickNoteBehavior":"FILL_MISSING","autoClearNotes":true,"errorCheck":"REALTIME","hintLimit":9,"soundEnabled":false,"soundVolume":0.3,"hapticsEnabled":false,"animationsEnabled":true,"reduceMotionFollowsSystem":true,"themeMode":"DARK","palette":"MIDNIGHT","showBottomKeypad":false}
        """
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(legacy.utf8))
        XCTAssertEqual(settings.hintLimit, 9, "旧存档 hintLimit 保留兼容")
        XCTAssertEqual(settings.themeMode, .dark)
        XCTAssertEqual(settings.palette, .midnight)
        XCTAssertFalse(settings.soundEnabled)
        XCTAssertFalse(settings.showBottomKeypad)
        // 缺字段的极简 JSON 用默认值。
        let minimal = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(minimal.hintLimit, 3)
        XCTAssertEqual(minimal.errorCheck, .realtime)
        // 回存再读不丢。
        let repo = LocalRepository(store: MemoryStore())
        repo.saveSettings(settings)
        let loaded = repo.loadSettings()
        XCTAssertEqual(loaded, settings)
    }

    func testLegacySaveDataWithHighHintsUsedLoadsAndStillUnlimited() throws {
        var s = GameSession(puzzle: samplePuzzle(), hintLimit: 3)
        var save = s.toSave()
        save.hintsUsed = 9 // 旧存档已超过旧上限
        s.hintsUsed = 0
        _ = s
        // 经过 JSON 编解码（真实旧存档路径）。
        let data = try JSONEncoder().encode(save)
        let decoded = try JSONDecoder().decode(SaveData.self, from: data)
        XCTAssertEqual(decoded.hintsUsed, 9)
        var restored = GameSession(puzzle: samplePuzzle(), save: decoded, hintLimit: 3)
        XCTAssertTrue(restored.canRequestHint, "测试阶段旧存档 hintsUsed 很大也应照常允许")
        XCTAssertNotNil(restored.requestHint(level: .area))
        XCTAssertEqual(restored.hintsUsed, 10, "实际展示次数继续累加")
        // 旧提示游标从存档重开后从头开始（不会漏掉前几步）。
        XCTAssertEqual(restored.hintCursor, 0)
    }

    @MainActor
    func testPersistSettingsDoesNotOverridePolicyAndSetHintLimitOnlyLegacyField() {
        let model = makeModel(startTimer: false)
        model.startNewGame(difficulty: .easy)
        model.setHintLimit(1) // 旧调用仍编译；仅改旧存档字段
        XCTAssertEqual(model.settings.hintLimit, 1)
        XCTAssertEqual(model.session?.hintsLimit, 3, "旧 setHintLimit 不得改会话设计门禁（门禁由 HintPolicy 决定）")
        XCTAssertTrue(HintPolicy.isUnlimited)
        // persistSettings 触发的存档不会用 hintLimit 覆盖会话。
        model.session?.hintsLimit = 7
        model.settings.soundEnabled = false
        XCTAssertEqual(model.session?.hintsLimit, 7, "persistSettings 不应把旧 hintLimit 写回会话")
    }

    // MARK: - 7. v2 两主题模型（默认 / 圣诞节）：编解码兼容与 selectTheme 联动

    func testAppThemeCasesRawValuesAndDisplayNames() {
        XCTAssertEqual(AppTheme.allCases, [.standard, .christmas], "设置里只有两个主题：默认 / 圣诞节")
        XCTAssertEqual(AppTheme.standard.rawValue, "DEFAULT")
        XCTAssertEqual(AppTheme.standard.displayName, "默认")
        XCTAssertEqual(AppTheme.christmas.rawValue, "CHRISTMAS")
        XCTAssertEqual(AppTheme.christmas.displayName, "圣诞节")
        // 旧枚举与旧字段保留，仅作 Codable / 内部兼容，不再作为设置页选项。
        XCTAssertEqual(ThemePalette.allCases, [.ocean, .paper, .midnight, .christmas, .nord, .rose, .mocha, .gruvbox])
        XCTAssertEqual(ThemeMode.allCases, [.system, .light, .dark, .christmas])
        XCTAssertEqual(ThemePalette.christmas.rawValue, "CHRISTMAS")
        let fresh = AppSettings()
        XCTAssertEqual(fresh.theme, .standard, "默认主题 = 现有液态玻璃 UI")
        XCTAssertEqual(fresh.palette, .ocean)
        XCTAssertEqual(fresh.themeMode, .system)
        XCTAssertEqual(fresh.activePalette, .ocean)
    }

    func testChristmasThemeSettingsRoundTrip() throws {
        var settings = AppSettings()
        settings.selectTheme(.christmas)
        XCTAssertEqual(settings.theme, .christmas)
        XCTAssertEqual(settings.palette, .christmas, "选圣诞节时同步 palette 供 Palette.resolved 使用")
        XCTAssertEqual(settings.activePalette, .christmas)
        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: data)
        XCTAssertEqual(decoded, settings, "v2 主题与全部设置往返无损")
        XCTAssertEqual(decoded.theme, .christmas)
        XCTAssertEqual(decoded.palette, .christmas)
        // 仓库持久化往返（真实存档路径）。
        let repo = LocalRepository(store: MemoryStore())
        repo.saveSettings(settings)
        let loaded = repo.loadSettings()
        XCTAssertEqual(loaded.theme, .christmas)
        XCTAssertEqual(loaded.palette, .christmas)
        // 切换回默认后持久化为 DEFAULT。
        var back = loaded
        back.selectTheme(.standard)
        XCTAssertEqual(back.theme, .standard)
        XCTAssertEqual(back.palette, .ocean)
        repo.saveSettings(back)
        XCTAssertEqual(repo.loadSettings().theme, .standard)
        XCTAssertEqual(repo.loadSettings().palette, .ocean)
    }

    func testLegacySettingsWithoutThemeFieldInferFromOldPalette() throws {
        // 基线存档：无 theme 字段，palette OCEAN → 默认。
        let base = try JSONDecoder().decode(AppSettings.self, from: Data("{\"palette\":\"MIDNIGHT\",\"themeMode\":\"DARK\"}".utf8))
        XCTAssertEqual(base.theme, .standard)
        XCTAssertEqual(base.palette, .midnight, "旧字段照常解码，默认主题沿用旧色板")
        XCTAssertEqual(base.themeMode, .dark)
        XCTAssertEqual(base.lastStandardPalette, .midnight)
        XCTAssertEqual(base.activePalette, .midnight)
        // v1 圣诞存档（palette CHRISTMAS，无 theme）→ 推断为圣诞节。
        let v1 = try JSONDecoder().decode(AppSettings.self, from: Data("{\"palette\":\"CHRISTMAS\"}".utf8))
        XCTAssertEqual(v1.theme, .christmas)
        XCTAssertEqual(v1.activePalette, .christmas)
        XCTAssertEqual(v1.lastStandardPalette, .ocean)
        // v1 极早期（themeMode CHRISTMAS，palette 仍是旧值）→ 也推断为圣诞节。
        let v1Mode = try JSONDecoder().decode(AppSettings.self, from: Data("{\"themeMode\":\"CHRISTMAS\",\"palette\":\"PAPER\"}".utf8))
        XCTAssertEqual(v1Mode.theme, .christmas)
        XCTAssertEqual(v1Mode.activePalette, .christmas, "圣诞节主题一律使用 .christmas 色板")
        // 空 JSON → 默认主题。
        let minimal = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(minimal.theme, .standard)
    }

    func testUnknownThemeRawValueFallsBackPerFieldWithoutLosingOtherSettings() throws {
        // 模拟旧版本 App 读到新版本写入的未知主题值 / 未来主题。
        let json = """
        {"soundEnabled":false,"animationsEnabled":false,"errorCheck":"OFF","hintLimit":7,"themeMode":"HALLOWEEN","palette":"VALENTINE","theme":"EASTER","showBottomKeypad":false}
        """
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.theme, .standard, "未知主题回落默认主题")
        XCTAssertEqual(decoded.themeMode, .system, "未知模式回落默认")
        XCTAssertEqual(decoded.palette, .ocean, "未知色板回落默认")
        XCTAssertFalse(decoded.soundEnabled, "其余字段不得因主题未知而丢失")
        XCTAssertFalse(decoded.animationsEnabled)
        XCTAssertEqual(decoded.errorCheck, .off)
        XCTAssertEqual(decoded.hintLimit, 7)
        XCTAssertFalse(decoded.showBottomKeypad)
    }

    func testSelectThemeLinkageRemembersStandardPalette() {
        var s = AppSettings()
        // 默认 → 圣诞节：同时切到 .christmas 色板。
        s.selectTheme(.christmas)
        XCTAssertEqual(s.theme, .christmas)
        XCTAssertEqual(s.palette, .christmas)
        // 重复选圣诞节幂等，不会把 .christmas 记成 lastStandardPalette。
        s.selectTheme(.christmas)
        XCTAssertEqual(s.lastStandardPalette, .ocean)
        // 回到默认：恢复进入前色板 ocean。
        s.selectTheme(.standard)
        XCTAssertEqual(s.theme, .standard)
        XCTAssertEqual(s.palette, .ocean)
        XCTAssertEqual(s.activePalette, .ocean)
        // 旧色板为 PAPER 时进入圣诞节再返回 → 恢复到 PAPER（不改写旧字段语义）。
        var p = AppSettings()
        p.palette = .paper
        p.themeMode = .dark
        p.selectTheme(.christmas)
        XCTAssertEqual(p.palette, .christmas)
        p.selectTheme(.standard)
        XCTAssertEqual(p.palette, .paper)
        XCTAssertEqual(p.themeMode, .dark, "默认主题的明暗设置保持不变")
        // 旧 v1 存档已是 christmas 但没有 lastStandardPalette 记录：切回默认回落 ocean。
        var legacy = AppSettings()
        legacy.theme = .christmas
        legacy.palette = .christmas
        legacy.selectTheme(.standard)
        XCTAssertEqual(legacy.palette, .ocean)
        // 极端：lastStandardPalette 异常为 .christmas 时也回落 ocean。
        var odd = AppSettings()
        odd.palette = .christmas
        odd.lastStandardPalette = .christmas
        odd.theme = .christmas
        odd.selectTheme(.standard)
        XCTAssertEqual(odd.palette, .ocean)
    }

    @MainActor
    func testSelectingChristmasPersistsThroughModelAndResetReturnsToDefault() {
        let model = makeModel(startTimer: false)
        model.settings.selectTheme(.christmas)
        XCTAssertEqual(model.repository.loadSettings().theme, .christmas)
        XCTAssertEqual(model.repository.loadSettings().palette, .christmas)
        XCTAssertTrue(model.settings.activePalette == .christmas)
        model.settings.selectTheme(.standard)
        XCTAssertEqual(model.repository.loadSettings().theme, .standard)
        XCTAssertEqual(model.repository.loadSettings().palette, .ocean)
        // 重置全部数据 → 回到默认主题。
        model.settings.selectTheme(.christmas)
        XCTAssertEqual(model.repository.loadSettings().theme, .christmas)
        model.repository.store.removeObject(forKey: StoreKeys.settings)
        XCTAssertEqual(model.repository.loadSettings().theme, .standard)
        model.resetRuntimeState()
        XCTAssertEqual(model.settings.theme, .standard)
        XCTAssertEqual(model.settings.palette, .ocean)
    }

    @MainActor
    func testChristmasPaletteFlagsAndTokens() {
        let light = Palette.resolved(palette: .christmas, scheme: .light)
        let dark = Palette.resolved(palette: .christmas, scheme: .dark)
        XCTAssertTrue(light.isChristmas)
        XCTAssertTrue(dark.isChristmas, "圣诞主题只有一套外观：dark 也解析为同一套糖果黏土色板")
        XCTAssertEqual(Self.hexList(light), Self.hexList(dark))
        XCTAssertEqual(Self.hexList(light), "D6294A|1262BF|586691|C91F40|955800|3A4CB8|FFFBF2|EAF2FF|C7D3F0|6280D8|D6294A|FFF1D6|FFEBC4|FFE0E6|27325E|586691|FFFFFF|A05E00")
        // 默认主题色板不带圣诞标志（抽查 ocean 浅/深色值）。
        XCTAssertFalse(Palette.resolved(palette: .ocean, scheme: .light).isChristmas)
        XCTAssertEqual(Self.hexList(Palette.resolved(palette: .ocean, scheme: .light)), "2563EB|2563EB|646B78|CC2F3C|B7791F|F3F4F7|FFFFFF|ECEEF3|E1E1E2|8B8C90|2563EB|EEF3FD|BED0F9|F7DEE0|171A21|646B78|FFFFFF|C05A10")
        XCTAssertEqual(Self.hexList(Palette.resolved(palette: .ocean, scheme: .dark)), "6EA8FF|6EA8FF|9AA1AE|FF7A85|F2C14E|0F1115|191C22|23272F|31343A|676A6F|6EA8FF|222B3A|3D577F|50333A|F2F4F8|9AA1AE|0F1115|F2A65A")
        XCTAssertFalse(Palette.resolved(palette: .paper, scheme: .dark).isChristmas)
        XCTAssertFalse(Palette.resolved(palette: .midnight, scheme: .dark).isChristmas)
    }

    /// 把 Palette 的 18 个入参色按固定顺序导出为 RRGGBB，用于核对色值（sRGB，不透明度=1）。
    @MainActor
    private static func hexList(_ p: Palette) -> String {
        let colors: [Color] = [p.accent, p.user, p.note, p.wrong, p.hint, p.background, p.surface, p.surfaceAlt,
                               p.gridLine, p.gridStrong, p.selectedFill, p.peerFill, p.sameDigitFill, p.wrongFill,
                               p.given, p.textSecondary, p.onAccent, p.chainWeak]
        return colors.map { c in
            let r = c.resolve(in: EnvironmentValues())
            func byte(_ v: Float) -> Int { max(0, min(255, Int((v * 255).rounded()))) }
            return String(format: "%02X%02X%02X", byte(r.red), byte(r.green), byte(r.blue))
        }.joined(separator: "|")
    }
}
