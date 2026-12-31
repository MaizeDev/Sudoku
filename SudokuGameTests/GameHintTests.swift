import XCTest
@testable import SudokuGame

final class GameHintTests: StateTestCase {
    // MARK: - 不限次提示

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

    func testHintFallbackReusesProbeWithoutChangingPriorityOrSafety() throws {
        var game = GameSession(puzzle: samplePuzzle())
        let actual = try XCTUnwrap(game.requestHint(level: .technique)?.step)
        var stale = actual
        stale.score += 1
        game.solutionSteps = [stale]
        XCTAssertEqual(game.requestHint(level: .technique)?.step, actual)

        var calls: [Technique] = []
        let found = game.nextHintStep(cached: stale) { technique in
            calls.append(technique)
            return technique == actual.technique ? actual : nil
        }
        XCTAssertEqual(found, actual)
        XCTAssertEqual(calls.filter { $0 == actual.technique }.count, 1)

        var advanced = stale
        advanced.technique = .alsXZ
        var alternative = advanced
        alternative.score += 1
        XCTAssertEqual(game.nextHintStep(cached: advanced) { technique in
            if technique == .alsXZ { return alternative }
            return technique == actual.technique ? actual : nil
        }, actual, "失配时仍优先选简单技巧")

        var unsafe = actual
        unsafe.placements = [Placement(cell: 0, digit: 9)]
        calls = []
        XCTAssertNil(game.nextHintStep(cached: advanced) { technique in
            calls.append(technique)
            return technique == actual.technique ? unsafe : nil
        })
        XCTAssertEqual(calls.count, HumanSolver.techniqueOrder.count)
        XCTAssertEqual(Set(calls), Set(HumanSolver.techniqueOrder))
    }

    // MARK: - 提示卡常驻 + 提示不限次数

    @MainActor
    func testHintPlaybackPlanSharesFramesAndInvalidatesOnNotesExitAndDismissal() throws {
        let model = makeModel()
        model.startNewGame(difficulty: .easy)
        model.requestHint(.technique)
        let hint = try XCTUnwrap(model.activeHint)
        func presentation() -> HintPlaybackPlan {
            model.presentation(for: hint, notes: model.session?.notes)
        }
        let initial = presentation()
        let walk = try XCTUnwrap(initial.walk)
        XCTAssertEqual(initial.beats.map(\.caption), walk.frames.map(\.caption))
        XCTAssertEqual(initial.beats.map(\.links), Array(walk.frames.indices))
        XCTAssertEqual(initial.beats.map(\.stage), walk.frames.map { $0.reveals ? 2 : 1 })
        model.hintLinks = 1
        model.selectCell(0)
        XCTAssertTrue(presentation() === initial)
        model.session?.notes[0] = SudokuConstants.bit(4)
        let updated = presentation()
        XCTAssertFalse(updated === initial)
        XCTAssertTrue(presentation() === updated)
        model.returnHome()
        model.continueGame()
        XCTAssertEqual(model.activeHint, hint)
        XCTAssertFalse(presentation() === updated)
        let retained = { [weak cached = presentation()] in cached != nil }
        XCTAssertTrue(retained())
        model.dismissHint()
        XCTAssertFalse(retained())
    }

    @MainActor
    func testMissingHintEvidenceReusesTextFallback() throws {
        let model = makeModel()
        model.startNewGame(difficulty: .easy)
        model.requestHint(.area)
        var hint = try XCTUnwrap(model.activeHint)
        hint.evidenceGrid = nil
        model.activeHint = hint
        let fallback = model.presentation(for: hint, notes: model.session?.notes)
        XCTAssertNil(fallback.walk)
        XCTAssertEqual(fallback.beats.map(\.stage), [0, 1, 2])
        XCTAssertTrue(fallback === model.presentation(for: hint, notes: model.session?.notes))
    }

    @MainActor
    func testHintCardNeverSchedulesAutoDismissal() throws {
        let model = makeModel()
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
        let model = makeModel()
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
        let model = makeModel()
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
            let model = makeModel(repository: repository, bank: bank)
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

            let restored = makeModel(repository: repository, bank: bank)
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
}
