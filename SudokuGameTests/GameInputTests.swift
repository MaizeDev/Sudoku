import Combine
import XCTest
import SwiftUI
@testable import SudokuGame

final class GameInputTests: StateTestCase {
    func testConflictCellsIncludeAllDuplicatesAndClearAfterEdits() {
        var session = GameSession(puzzle: samplePuzzle())
        XCTAssertTrue(session.conflictCells.isEmpty)
        session.board = .empty
        // 9 同行三次、同列和同宫重叠；1 仅同宫；80 的 9 不在任何冲突区域。
        for cell in [0, 3, 6, 18, 80] { session.board[cell] = 9 }
        for cell in [31, 41] { session.board[cell] = 1 }
        XCTAssertEqual(session.conflictCells, [0, 3, 6, 18, 31, 41])
        session.board[0] = 0
        session.board[41] = 0
        XCTAssertEqual(session.conflictCells, [3, 6])
        session.board[3] = 0
        XCTAssertTrue(session.conflictCells.isEmpty)
    }

    // MARK: - completedDigits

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

    @MainActor
    func testLiveBoardStateTracksChangesUndoRestoreAndScoreOnlyUpdates() throws {
        let model = makeModel()
        model.startNewGame(difficulty: .easy)
        let live = model.liveSession
        let solution = try XCTUnwrap(model.session?.solution)
        let fours = Set((0..<81).filter { solution[$0] == 4 })
        for cell in 1..<81 where cell < 9 || fours.contains(cell) {
            model.selectCell(cell)
            model.selectDigit(Int(solution[cell]))
        }
        model.selectCell(0)
        model.selectDigit(9)
        XCTAssertEqual(live.conflicts, [0, 1])
        XCTAssertEqual(live.score, 13 * 10 - 20)
        model.selectDigit(4)
        XCTAssertTrue(live.conflicts.isEmpty)
        XCTAssertEqual(live.completedDigits, [4])
        XCTAssertEqual(live.score, 14 * 10 + 50 - 20)
        let wave = try XCTUnwrap(model.celebration)
        XCTAssertEqual(Set(wave.wave.keys), fours.union(0..<9))
        model.undo()
        XCTAssertEqual(live.conflicts, [0, 1])
        XCTAssertTrue(live.completedDigits.isEmpty)
        model.redo()
        let restored = makeModel(repository: model.repository)
        XCTAssertEqual(restored.liveSession.completedDigits, [4])
        XCTAssertEqual(restored.liveSession.score, 170)
        model.requestAutoNotes()
        model.session?.elapsedSeconds += 10
        XCTAssertEqual(live.score, 170)
        model.session?.hintsUsed += 1
        XCTAssertEqual(live.score, 130)
        model.session?.puzzle.difficulty = .hard
        XCTAssertEqual(live.score, 260)
        model.session = nil
        XCTAssertEqual(live.score, 0)
        XCTAssertTrue(live.completedDigits.isEmpty)
        XCTAssertTrue(live.conflicts.isEmpty)
    }

    // MARK: - 数字锁状态机

    @MainActor
    func testLockDigitEntersDigitFirstAndContinuousFillingKeepsLock() {
        let model = makeModel()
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
        let model = makeModel()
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

    func testStrokeTraceBoundsJitterAndReplaysCrossingsOnlyOnceDraggingStarts() {
        let origin = CGPoint(x: 9, y: 5), neighbor = CGPoint(x: 11, y: 5)
        var trace = BoardStrokeTrace(origin: origin, side: 90)
        for _ in 0..<500 {
            XCTAssertTrue(trace.advance(through: [neighbor, origin], side: 90).isEmpty)
        }
        XCTAssertFalse(trace.dragging)
        XCTAssertEqual(trace.pending, [0, 1])
        XCTAssertEqual(trace.advance(through: [CGPoint(x: 25, y: 5)], side: 90), [0, 1, 2])
        XCTAssertTrue(trace.dragging)
        XCTAssertTrue(trace.pending.isEmpty)
        XCTAssertTrue(trace.advance(through: [CGPoint(x: 28, y: 5)], side: 90).isEmpty)
        XCTAssertEqual(trace.advance(through: [CGPoint(x: 50, y: 5)], side: 90), [3, 4, 5])

        var wide = BoardStrokeTrace(origin: origin, side: 360)
        XCTAssertEqual(wide.advance(through: [CGPoint(x: 17, y: 5)], side: 360), [0])
        XCTAssertEqual(wide.advance(through: [CGPoint(x: -5, y: 5), CGPoint(x: 365, y: 5)], side: 360), Array(0...8))
    }

    @MainActor
    func testNoteStrokeSavesOneSnapshotPerChangedBatchWithPerCellUndo() throws {
        let store = SaveSpy()
        let model = makeModel(repository: LocalRepository(store: store))
        model.startNewGame(difficulty: .easy)
        model.toggleNotesMode()
        model.lockDigit(4)
        let id = try XCTUnwrap(model.beginLockedStroke())
        var changes = 0
        let observation = model.liveSession.$value.dropFirst().sink { _ in changes += 1 }
        defer { observation.cancel() }
        model.continueLockedStroke(id, through: [1, 0, 2, 0, 3])
        model.continueLockedStroke(id, through: [3, 1, 2])
        XCTAssertEqual(changes, 1)
        XCTAssertEqual(try store.savedSeconds().count, 2) // 开局和首批笔记
        XCTAssertEqual(model.repository.loadSave()?.operationStack.count, 3)
        model.continueLockedStroke(id, through: [4, 5])
        model.endLockedStroke(id)
        XCTAssertEqual(try store.savedSeconds().count, 3)
        let restored = makeModel(repository: model.repository)
        restored.resume()
        XCTAssertEqual(restored.session?.undoStack.count, 5)
        restored.undo()
        XCTAssertEqual(restored.session?.notes[5], 0)
        XCTAssertEqual(restored.session?.notes[4], SudokuConstants.bit(4))
        restored.redo()
        XCTAssertEqual(restored.session?.notes, model.session?.notes)
    }

    @MainActor
    func testNumberStrokePersistsFirstMistakeOrCompletionOnceBeforeLift() throws {
        for finish in [false, true] {
            let store = SaveSpy()
            var puzzle = samplePuzzle()
            if finish { puzzle.initialBoard = "0" + puzzle.solutionBoard.dropFirst() }
            let model = makeModel(repository: LocalRepository(store: store), bank: PuzzleBank(puzzles: [puzzle]))
            model.startNewGame(difficulty: .easy)
            model.lockDigit(4)
            let id = try XCTUnwrap(model.beginLockedStroke())
            model.continueLockedStroke(id, through: [0, 26, 2, 31])
            let save = try XCTUnwrap(model.repository.loadSave())
            XCTAssertEqual(try store.savedSeconds().count, 2)
            XCTAssertEqual(save, model.activeSave)
            XCTAssertEqual(save.operationStack.count, finish ? 1 : 3)
            XCTAssertEqual(save.status, finish ? "COMPLETED" : "PLAYING")
            XCTAssertEqual(save.mistakes, finish ? 0 : 1)
            if !finish { XCTAssertEqual(save.board[31], 0) }
        }
    }

    @MainActor
    func testLockedNumberStrokeSkipsFilledCellsAndStopsAtFirstMistake() throws {
        let model = makeModel()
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
        let model = makeModel()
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
        let model = makeModel()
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
        let model = makeModel()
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
        let model = makeModel()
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
    func testRepeatedSelectionsAndIgnoredInputsDoNotPublishButStillGiveFeedback() {
        let model = makeModel()
        var events: [HapticEvent] = []
        model.hapticHandler = { events.append($0) }
        model.startNewGame(difficulty: .easy)
        var changes = 0
        let observation = model.objectWillChange.sink { changes += 1 }
        defer { observation.cancel() }

        model.tapCell(1) // 给定格
        model.tapCell(1)
        model.selectDigit(9)
        model.inputKeyboardDigit(3, asNote: true)
        XCTAssertEqual(events, [.cellTap, .cellTap])
        XCTAssertEqual(changes, 1)
        model.tapCell(0)
        model.selectDigit(4)
        let afterPlacement = changes
        model.tapCell(0)
        model.selectDigit(4)
        XCTAssertEqual(changes, afterPlacement)
        XCTAssertEqual(model.session?.undoStack.count, 1)

        model.toggleNotesMode()
        model.lockDigit(3)
        model.tapCell(2)
        XCTAssertEqual(model.session?.notes[2], SudokuConstants.bit(3))
        model.tapCell(2)
        XCTAssertEqual(model.session?.notes[2], 0)
    }

    @MainActor
    func testHapticsOnlyForTapsMistakesAndNewLocks() {
        let model = makeModel()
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
        let model = makeModel()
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
        let model = makeModel()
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
        let model = makeModel()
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
        let model = makeModel()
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
        let model = makeModel()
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
        let model = makeModel()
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
        let model = makeModel()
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
    func testLockClearedByNotesModeRestartAbandonNewGameCompletion() {
        // toggleNotesMode 保留锁（笔记模式可连续记同一数字），toggleDigitFirstMode 清锁。
        let model = makeModel()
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
        let model2 = makeModel()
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
        let model = makeModel()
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

    // MARK: - 填数与笔记

    func testUndoRedoAfterNoteEraseAndNumberErasePreserveSnapshots() {
        var game = GameSession(puzzle: samplePuzzle())
        let start = game
        game.toggleNote(digit: 4, at: 0)
        let noted = game
        game.erase(at: 0)
        let cleared = game
        game.input(digit: 4, at: 0, settings: AppSettings())
        let filled = game
        game.erase(at: 0)
        let erased = game
        for expected in [filled, cleared, noted, start] {
            XCTAssertTrue(game.undo())
            XCTAssertEqual(game.board, expected.board)
            XCTAssertEqual(game.notes, expected.notes)
        }
        for expected in [noted, cleared, filled, erased] {
            XCTAssertTrue(game.redo())
            XCTAssertEqual(game.board, expected.board)
            XCTAssertEqual(game.notes, expected.notes)
        }
        XCTAssertEqual(game.undoStack, erased.undoStack)
        XCTAssertFalse(game.canRedo)
    }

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
}
