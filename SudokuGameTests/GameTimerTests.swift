import XCTest
import SwiftUI
@testable import SudokuGame

final class GameTimerTests: StateTestCase {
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
}
