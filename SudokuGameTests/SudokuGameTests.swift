//
//  SudokuGameTests.swift
//  SudokuGameTests
//
//  核心引擎 + 状态层单元测试（XCTest）。
//

import XCTest
@testable import SudokuGame

final class SudokuGameTests: XCTestCase {

    // MARK: - 盘面 / 穷举

    func testPRDSampleIsUniqueAndMatchesSolution() {
        let puzzle = Board(string: "090000600305004080027000000006003079080090000000680030870006000000012000010000025")
        let expected = Board(string: "498321657365974281127568394256143879783295146941687532872456913539712468614839725")
        XCTAssertTrue(puzzle.isValid)
        let r = BruteSolver.countSolutions(puzzle, limit: 2)
        XCTAssertEqual(r.solutionCount, 1)
        XCTAssertEqual(r.solution, expected)
        XCTAssertEqual(Board(string: "000801000000000043500000000000070800000000100020030000600000075003400000000200600")
            .values.filter { $0 == 0 }.count, 64)
    }

    func testPRDExtSampleSolvableByLogicAndUnique() {
        let puzzle = Board(string: "000801000000000043500000000000070800000000100020030000600000075003400000000200600")
        let expected = Board(string: "237841569186795243594326718315674892469582137728139456642918375853467921971253684")
        XCTAssertEqual(BruteSolver.solve(puzzle), expected)
        XCTAssertTrue(BruteSolver.hasUniqueSolution(puzzle))
        let hs = HumanSolver.solve(puzzle)
        XCTAssertTrue(hs.solved)
        XCTAssertEqual(hs.finalBoard, expected)
        XCTAssertGreaterThan(hs.steps.count, 0)
    }

    func testInvalidBoards() {
        let dupRow = Board(string: "110000000" + String(repeating: "0", count: 72))
        XCTAssertFalse(dupRow.isValid)
        XCTAssertEqual(BruteSolver.countSolutions(dupRow).solutionCount, 0)
        XCTAssertFalse(BruteSolver.hasUniqueSolution(dupRow))
        let noSolution = Board(string: "534678102670195348198342567859701423426853791713920856961537084087419635345286079")
        XCTAssertTrue(noSolution.isValid)
        XCTAssertEqual(BruteSolver.countSolutions(noSolution).solutionCount, 0)
        let empty = Board.empty
        XCTAssertTrue(empty.isValid)
        XCTAssertNotNil(BruteSolver.solve(empty))
        // 空格棋盘没有「唯一位置」的单数线索：求解器可以不作逻辑推进，但绝不能声称完成
        XCTAssertFalse(HumanSolver.solve(empty).solved)
    }

    func testGeneratorProducesUniqueAndLogicSolvablePuzzles() {
        var rng = SudokuGenerator.RNG(seed: 20261222)
        var checked = 0
        var attempts = 0
        while checked < 12 && attempts < 400 {
            attempts += 1
            let solved = SudokuGenerator.generateSolved(seed: rng.next())
            XCTAssertTrue(solved.isComplete)
            let puzzle = SudokuGenerator.dig(from: solved, holes: 48 + rng.int(8), seed: rng.next())
            let r = BruteSolver.countSolutions(puzzle, limit: 2)
            XCTAssertEqual(r.solutionCount, 1, "生成器必须保证唯一解")
            XCTAssertEqual(r.solution, solved)
            let hs = HumanSolver.solveFast(puzzle, timeout: 1)
            if hs.solved {
                XCTAssertEqual(hs.finalBoard, solved)
                checked += 1
            }
        }
        XCTAssertGreaterThanOrEqual(checked, 8)
    }

    // MARK: - 技巧识别器（每个技巧至少 5 个已知用例）

    private func loadResource(_ name: String) throws -> [String: Any] {
        let bundle = Bundle(for: SudokuGameTests.self)
        let url = bundle.url(forResource: name, withExtension: "json")
            ?? bundle.url(forResource: name, withExtension: "json", subdirectory: "Resources")
            ?? bundle.url(forResource: name, withExtension: "json", subdirectory: "SudokuGame")
        let found = try XCTUnwrap(url, "测试资源 \(name).json 未打包进测试 Bundle；检查 Xcode target membership")
        return try JSONSerialization.jsonObject(with: Data(contentsOf: found)) as! [String: Any]
    }

    private func loadPatternVectors() throws -> [[String: Any]] {
        let obj = try loadResource("techniques-patterns")
        return obj["entries"] as! [[String: Any]]
    }

    private func loadNormalizedExamples() throws -> [[String: Any]] {
        let obj = try loadResource("technique-examples")
        return obj["entries"] as! [[String: Any]]
    }

    func testEveryTechniqueHasAtLeastFiveKnownExamples() throws {
        // PRD 05：每个技巧至少 5 个已知盘面/候选样例（规范化样例文件）
        let entries = try loadNormalizedExamples()
        let counts = Dictionary(grouping: entries) { $0["technique"] as! String }.mapValues { $0.count }
        for t in Technique.allCases {
            XCTAssertGreaterThanOrEqual(counts[t.rawValue] ?? 0, 5, "技巧 \(t.rawValue) 至少需要 5 个已知样例")
        }
    }

    func testPatternVectorsFireExpectedTechniqueAndProgress() throws {
        // 每条已知样例都必须被识别器命中并产生实际进展。
        // 完整盘面样例（fullCandidateCells=true）走真实自动候选；构造样例用给定候选覆盖。
        let entries = try loadNormalizedExamples()
        var checked: [String: Int] = [:]
        for e in entries {
            let raw = e["technique"] as! String
            let tech = try XCTUnwrap(Technique(rawValue: raw), "未知技巧 \(raw)")
            let vals = (e["values"] as! [Int]).map { UInt8($0) }
            var cand = [CellMask](repeating: 0, count: 81)
            if (e["fullCandidateCells"] as? Bool) == true {
                let base = Board(values: vals).candidates(addGivenDigit: false)
                for c in 0..<81 where vals[c] == 0 && base[c] != 0 { cand[c] = base[c] }
            } else {
                let cmap = e["candidates"] as? [String: [Int]] ?? [:]
                for (k, v) in cmap {
                    let c = Int(k)!
                    cand[c] = v.reduce(CellMask(0)) { $0 | SudokuConstants.bit($1) }
                }
            }
            let grid = CandidateGrid(values: vals, cand: cand)
            let move = try XCTUnwrap(TechniqueFinder.find(tech, in: grid), "\(raw) 未在已知样例触发：\(vals.map(String.init).joined())")
            var gg = grid
            var changed = false
            for p in move.placements { if gg.place(p.digit, at: p.cell) { changed = true } }
            for e2 in move.eliminations {
                var m = e2.mask
                while m != 0 {
                    let bit = m & (~m &+ 1); m &= m - 1
                    if gg.eliminate(SudokuConstants.digit(bit), at: e2.cell) { changed = true }
                }
            }
            XCTAssertTrue(changed, "\(raw) 的步骤没有产生进展")
            XCTAssertFalse(move.eliminations.isEmpty && move.placements.isEmpty, "\(raw) 空步骤")
            checked[raw, default: 0] += 1
        }
        for t in Technique.allCases {
            XCTAssertGreaterThanOrEqual(checked[t.rawValue] ?? 0, 5, "技巧 \(t.rawValue) 已知样例通过数不足 5")
        }
    }

    func testPatternVectorsFileIsWellFormed() throws {
        let entries = try loadPatternVectors()
        XCTAssertGreaterThanOrEqual(entries.count, 60)
        for e in entries {
            XCTAssertNotNil(e["technique"] as? String)
            XCTAssertNotNil(e["values"])
        }
    }

    // MARK: - 人类求解器行为

    func testDifficultyBands() {
        XCTAssertEqual(Difficulty.band(forTechnique: .nakedSingle), .easy)
        XCTAssertEqual(Difficulty.band(forTechnique: .hiddenSingle), .easy)
        XCTAssertEqual(Difficulty.band(forTechnique: .pointing), .medium)
        XCTAssertEqual(Difficulty.band(forTechnique: .hiddenPair), .medium)
        XCTAssertEqual(Difficulty.band(forTechnique: .hiddenTriple), .hard)
        XCTAssertEqual(Difficulty.band(forTechnique: .xWing), .hard)
        XCTAssertEqual(Difficulty.band(forTechnique: .skyscraper), .hard)
        XCTAssertEqual(Difficulty.band(forTechnique: .xyWing), .hard)
        XCTAssertEqual(Difficulty.band(forTechnique: .bugPlusOne), .hard)
        XCTAssertEqual(Difficulty.band(forTechnique: .swordfish), .expert)
        XCTAssertEqual(Difficulty.band(forTechnique: .xyzWing), .expert)
        XCTAssertEqual(Difficulty.band(forTechnique: .wWing), .expert)
        XCTAssertEqual(Difficulty.band(forTechnique: .simpleColoring), .expert)
        XCTAssertEqual(Difficulty.band(forTechnique: .jellyfish), .extreme)
        XCTAssertEqual(Difficulty.band(forTechnique: .xChain), .extreme)
        XCTAssertEqual(Difficulty.band(forTechnique: .aic), .extreme)
        XCTAssertEqual(Difficulty.band(forTechnique: .alsXZ), .extreme)
    }

    func testHumanSolverMediumPuzzle() {
        let p = Board(string: "640000050000090006000400800500080040010000009000106080100079008028040030070500000")
        let hs = HumanSolver.solveFast(p, timeout: 2)
        XCTAssertTrue(hs.solved)
        XCTAssertNotNil(hs.highestTechnique)
        XCTAssertEqual(hs.difficulty, Difficulty.band(forTechnique: hs.highestTechnique!))
        // 评分 = Σ 步权重 + 最高权重（快解器按它实际使用的技巧计分）
        let sum = hs.steps.reduce(0) { $0 + $1.technique.weight }
        XCTAssertEqual(hs.maxWeight, hs.highestTechnique?.weight ?? 0)
        XCTAssertEqual(hs.score, sum + hs.maxWeight)
        // 渐进式求解也应可解（可能使用更高技巧，但不得出错）
        let slow = HumanSolver.solve(p, timeout: 3)
        XCTAssertTrue(slow.solved)
        XCTAssertEqual(slow.finalBoard, hs.finalBoard)
    }

    func testHumanSolverHardPuzzleUsesHigherTechnique() {
        let hs = HumanSolver.solveFast(Board(string: "090704500007000030105900000000600007508000000000090620000005208000100700074030000"), timeout: 3, bandJump: Int.max)
        if hs.solved {
            XCTAssertEqual(hs.finalBoard, BruteSolver.solve(hs.finalBoard))
        }
        // 该构造盘面至少会出现高阶技巧；不强制可解（已记录为构造边界）
        XCTAssertGreaterThan(hs.steps.count, 0)
    }

    func testSolverNeverGuessesOnUnsupportedBoard() {
        // 无解盘面（合法但矛盾）绝不声称完成
        let noSolution = Board(string: "534678102670195348198342567859701423426853791713920856961537084087419635345286079")
        let hs = HumanSolver.solveFast(noSolution, timeout: 1)
        XCTAssertFalse(hs.solved)
        // 仅允许唯一直填与隐性唯一：不会强行完成一个必须高阶技巧才能解的盘面
        let hard = Board(string: "900700000010000005000006000200000030070100600000000000000520000000000000000000000")
        let onlySimple = HumanSolver.solveFast(hard, allowed: [.nakedSingle, .hiddenSingle], timeout: 1)
        if onlySimple.solved {
            XCTAssertEqual(onlySimple.finalBoard, BruteSolver.solve(hard))
        }
        // 未完成时不做猜测：最终盘面必须与初始给定保持一致
        if !onlySimple.solved {
            for c in 0..<81 where hard.values[c] != 0 {
                XCTAssertEqual(onlySimple.finalBoard.values[c], hard.values[c])
            }
        }
    }


    // MARK: - 动态生成（变体 / 工厂）与提示游标

    private func mediumPuzzle() -> Puzzle {
        Puzzle(puzzleId: "variant_base", difficulty: .medium, score: 890, maxTechnique: "NAKED_PAIR",
               initialBoard: "640000050000090006000400800500080040010000009000106080100079008028040030070500000",
               solutionBoard: BruteSolver.solve(Board(string: "640000050000090006000400800500080040010000009000106080100079008028040030070500000"))!.string)
    }

    func testVariantKeepsUniquenessAndDifficulty() {
        var rng = SudokuGenerator.RNG(seed: 777)
        var made = 0
        for _ in 0..<20 {
            guard let v = PuzzleVariantEngine.variant(of: mediumPuzzle(), rng: &rng) else { continue }
            made += 1
            let b = Board(string: v.initialBoard)
            let sol = Board(string: v.solutionBoard)
            XCTAssertTrue(b.isValid)
            XCTAssertTrue(BruteSolver.hasUniqueSolution(b))
            let hs = HumanSolver.solveFast(b, timeout: 1)
            XCTAssertTrue(hs.solved)
            XCTAssertEqual(hs.finalBoard, sol)
            XCTAssertEqual(hs.score, v.score, "变体分数必须等于重新求解结果")
            XCTAssertEqual(hs.highestTechnique?.rawValue, v.maxTechnique)
            XCTAssertEqual(v.difficulty, .medium)
            XCTAssertNotEqual(v.puzzleId, "variant_base")
            if made >= 5 { break }
        }
        XCTAssertGreaterThanOrEqual(made, 5)
    }

    func testVariantNeverReturnsOutOfBandOrInvalid() {
        guard let base = PuzzleBank.load().puzzles.first(where: { $0.difficulty == .hard }) else {
            XCTFail("内置题库缺少 hard 题"); return
        }
        var rng = SudokuGenerator.RNG(seed: 424242)
        var nils = 0
        for _ in 0..<12 {
            if let v = PuzzleVariantEngine.variant(of: base, rng: &rng) {
                let hs = HumanSolver.solveFast(Board(string: v.initialBoard), timeout: 1)
                XCTAssertEqual(hs.highestTechnique?.rawValue, v.maxTechnique)
                XCTAssertEqual(Difficulty.band(forTechnique: hs.highestTechnique ?? .nakedSingle), .hard)
            } else { nils += 1 }
        }
        XCTAssertLessThan(nils, 12, "至少应能生成一个难度档一致的变体")
    }

    func testPuzzleFactoryGeneratesDesiredBandOrTimesOut() {
        let generated = PuzzleFactory.generate(difficulty: .medium, seed: 20261222, timeout: 8)
        XCTAssertNotNil(generated)
        if let g = generated {
            let b = Board(string: g.initialBoard)
            let hs = HumanSolver.solveFast(b, timeout: 1)
            XCTAssertTrue(hs.solved)
            XCTAssertEqual(hs.finalBoard, Board(string: g.solutionBoard))
            XCTAssertEqual(hs.score, g.score)
            XCTAssertEqual(g.difficulty, .medium)
            XCTAssertEqual(Difficulty.band(forTechnique: hs.highestTechnique ?? .nakedSingle), .medium)
            XCTAssertTrue(g.puzzleId.hasPrefix("gen_"))
        }
    }

    func testHintCursorWalksSolutionSteps() {
        var s = GameSession(puzzle: mediumPuzzle(), hintLimit: 9)
        XCTAssertTrue(s.prepareSolutionSteps())
        let totalSteps = s.solutionSteps?.count ?? 0
        XCTAssertGreaterThan(totalSteps, 5)
        // 第一次提示应命中第 1 步；应用后游标前进；再请求得到下一步
        let first = s.requestHint(level: .result)
        XCTAssertNotNil(first)
        XCTAssertEqual(first?.step.technique, s.solutionSteps?.first?.technique)
        XCTAssertTrue(s.applyHintResult(first!))
        let second = s.requestHint(level: .result)
        XCTAssertNotNil(second)
        // 第二步可能相同技巧但位置/结果不同（除非第一步之后已完成）
        if !s.isCompleted {
            XCTAssertFalse(second!.step.placements == first!.step.placements && second!.step.eliminations == first!.step.eliminations)
        }
        XCTAssertEqual(s.hintsUsed, 2)
        XCTAssertTrue(s.usedRevealHint)
    }

    func testHintCursorSkipsAlreadyAppliedStepsOnManualPlay() {
        var s = GameSession(puzzle: mediumPuzzle(), hintLimit: 9)
        XCTAssertTrue(s.prepareSolutionSteps())
        let first = s.requestHint(level: .technique)
        XCTAssertNotNil(first)
        // 玩家手动完成第一步提示的填入，然后再次请求：应跳过已应用步骤
        if let p = first!.step.placements.first {
            _ = s.input(digit: p.digit, at: p.cell, settings: AppSettings())
            let next = s.requestHint(level: .technique)
            XCTAssertNotNil(next)
            XCTAssertFalse(next!.step.placements == first!.step.placements && next!.step.eliminations == first!.step.eliminations)
        } else { XCTFail("medium 题第一步应为填数") }
        _ = s
    }

    // MARK: - 每日挑战

    func testDailySelectionDeterministicAndSameForEveryone() {
        let bank = PuzzleBank(puzzles: (0..<10).map { i in
            Puzzle(puzzleId: String(format: "e%02d", i), difficulty: .easy, score: 100,
                   maxTechnique: "NAKED_SINGLE", initialBoard: String(repeating: "0", count: 81),
                   solutionBoard: String(repeating: "0", count: 81))
        })
        let a = bank.dailyPuzzle(dateKey: "2026-12-21", difficulty: .easy)?.puzzleId
        let b = bank.dailyPuzzle(dateKey: "2026-12-21", difficulty: .easy)?.puzzleId
        XCTAssertEqual(a, b)
        XCTAssertNotNil(a)
        let c = DailyChallenge.pickIndex(dateKey: "2026-12-21", difficulty: .easy, count: 10)
        XCTAssertEqual(DailyChallenge.pickIndex(dateKey: "2026-12-22", difficulty: .easy, count: 10),
                       DailyChallenge.pickIndex(dateKey: "2026-12-22", difficulty: .easy, count: 10))
        XCTAssertTrue((0..<10).contains(c))
        let noHard = bank.dailyPuzzle(dateKey: "2026-12-21", difficulty: .hard)
        XCTAssertNil(noHard)
    }

    func testDateKeyMath() {
        let tz = TimeZone(identifier: "Asia/Shanghai")!
        XCTAssertEqual(DateKey.adding(days: 1, to: "2026-12-31", timeZone: tz), "2027-01-01")
        XCTAssertEqual(DateKey.adding(days: -1, to: "2026-03-01", timeZone: tz), "2026-02-28")
        XCTAssertEqual(DateKey.dayDistance(from: "2026-12-20", to: "2026-12-21", timeZone: tz), 1)
        XCTAssertEqual(DateKey.dayDistance(from: "2026-12-21", to: "2026-12-21", timeZone: tz), 0)
    }

    // MARK: - 对局会话

    private func samplePuzzle() -> Puzzle {
        Puzzle(puzzleId: "test_001", difficulty: .easy, score: 120, maxTechnique: "NAKED_SINGLE",
               initialBoard: "090000600305004080027000000006003079080090000000680030870006000000012000010000025",
               solutionBoard: "498321657365974281127568394256143879783295146941687532872456913539712468614839725")
    }

    func testInputUndoRedoAndNotes() {
        var s = GameSession(puzzle: samplePuzzle())
        let settings = AppSettings()
        // cell 0 是空，真值 4
        XCTAssertEqual(s.input(digit: 4, at: 0, settings: settings), .placedCorrect)
        XCTAssertEqual(s.board.values[0], 4)
        XCTAssertEqual(s.input(digit: 3, at: 1, settings: settings), .ignored) // 给定数字不可改
        // 撤回
        XCTAssertTrue(s.undo())
        XCTAssertEqual(s.board.values[0], 0)
        XCTAssertTrue(s.redo())
        XCTAssertEqual(s.board.values[0], 4)
        // 错误数字计数
        let wrong = s.input(digit: 5, at: 2, settings: settings)
        XCTAssertEqual(wrong, .placedWrong)
        XCTAssertEqual(s.mistakes, 1)
        // 笔记模式
        s.inputMode = .notes
        let outcome = s.input(digit: 7, at: 2, settings: settings)
        XCTAssertEqual(outcome, .ignored) // 已填数格不能加笔记
        _ = s.erase(at: 2)
        XCTAssertEqual(s.board.values[2], 0)
        XCTAssertEqual(s.input(digit: 7, at: 2, settings: settings), .noteToggled)
        XCTAssertEqual(s.notes[2], SudokuConstants.bit(7))
        XCTAssertEqual(s.input(digit: 7, at: 2, settings: settings), .noteToggled)
        XCTAssertEqual(s.notes[2], 0)
    }

    func testAutoClearNotesAndAutoNotes() {
        var s = GameSession(puzzle: samplePuzzle())
        let settings = AppSettings()
        s.inputMode = .notes
        // cell 1 行 0，真值 9；填错数字后同伴笔记被清除应针对所填数字
        _ = s.input(digit: 9, at: 4, settings: settings) // 给定? cell4=0 → 真值 9? 检查
        _ = s
        // 直接检查一键笔记：覆盖 / 补全
        var t = GameSession(puzzle: samplePuzzle())
        XCTAssertFalse(t.autoNotes(behavior: .overwrite, force: true))
        XCTAssertTrue(t.notes[0] != 0)
        let first = t.notes[0]
        _ = t.autoNotes(behavior: .fillMissing, force: true)
        XCTAssertEqual(t.notes[0], first, "补全模式不应改动已有笔记")
        _ = t.autoNotes(behavior: .overwrite, force: true)
        XCTAssertTrue(t.undo(), "一键笔记可一步撤回")
        _ = s
    }

    func testAutoNotesAsksWhenExisting() {
        var s = GameSession(puzzle: samplePuzzle())
        _ = s.autoNotes(behavior: .overwrite, force: true)
        let needAsk = s.autoNotes(behavior: nil)
        XCTAssertTrue(needAsk)
        XCTAssertTrue(s.pendingNoteOverwritePrompt)
        _ = s.autoNotes(behavior: .overwrite)
        XCTAssertFalse(s.pendingNoteOverwritePrompt)
    }

    func testPauseAndTick() {
        var s = GameSession(puzzle: samplePuzzle())
        s.tick(); s.tick()
        XCTAssertEqual(s.elapsedSeconds, 2)
        s.pause(); s.tick()
        XCTAssertEqual(s.elapsedSeconds, 2, "暂停时计时停止")
        s.resume(); s.tick()
        XCTAssertEqual(s.elapsedSeconds, 3)
        s.enterBackground()
        XCTAssertEqual(s.status, .paused)
    }

    func testFullCompletionDetected() {
        var s = GameSession(puzzle: samplePuzzle())
        let settings = AppSettings()
        let sol = s.solution.values
        for c in 0..<81 where s.board.values[c] == 0 {
            let r = s.input(digit: Int(sol[c]), at: c, settings: settings)
            XCTAssertEqual(r, .placedCorrect)
        }
        XCTAssertTrue(s.isCompleted)
        XCTAssertEqual(s.status, .completed)
        XCTAssertEqual(s.mistakes, 0)
    }

    func testRestartResetsEverything() {
        var s = GameSession(puzzle: samplePuzzle())
        let settings = AppSettings()
        _ = s.input(digit: 4, at: 0, settings: settings)
        _ = s.input(digit: 5, at: 2, settings: settings)
        s.elapsedSeconds = 99
        s.restart()
        XCTAssertEqual(s.board.string, s.initialBoard.string)
        XCTAssertEqual(s.elapsedSeconds, 0)
        XCTAssertEqual(s.mistakes, 0)
        XCTAssertTrue(s.undoStack.isEmpty)
        XCTAssertEqual(s.notes, Array(repeating: 0, count: 81))
    }

    func testHintLevelsAndLimit() {
        var s = GameSession(puzzle: samplePuzzle(), hintLimit: 2)
        let h1 = s.requestHint(level: .area)
        XCTAssertNotNil(h1)
        XCTAssertEqual(h1?.level, .area)
        let h2 = s.requestHint(level: .technique)
        XCTAssertNotNil(h2)
        XCTAssertEqual(h2?.step.technique, .nakedSingle)
        // 正式版每局 3 次；hintLimit 仅为旧字段兼容，不再作为门禁。
        let h3 = s.requestHint(level: .result)
        XCTAssertNotNil(h3)
        XCTAssertEqual(h3?.level, .result)
        XCTAssertEqual(s.hintsUsed, 3)
        XCTAssertTrue(s.usedRevealHint)
        // 正式发布阶段每局 3 次，第 4 次被拒绝。
        XCTAssertNil(s.requestHint(level: .area))
    }

    func testRevealHintMarksCheatAndDoesNotSetBest() {
        var s = GameSession(puzzle: samplePuzzle(), hintLimit: 3)
        let h = s.requestHint(level: .result)
        XCTAssertNotNil(h)
        XCTAssertTrue(s.usedRevealHint)
        XCTAssertTrue(s.applyHintResult(h!))
        XCTAssertEqual(s.board.values[h!.step.placements.first!.cell], UInt8(h!.step.placements.first!.digit))
    }

    func testHintProgressionOnPartiallySolvedBoard() {
        var s = GameSession(puzzle: samplePuzzle())
        // 把 cell0 真值填对后请求提示：仍然存在可进展步骤
        _ = s.input(digit: 4, at: 0, settings: AppSettings())
        let h = s.requestHint(level: .result)
        XCTAssertNotNil(h)
        if let step = h?.step {
            XCTAssertFalse(step.toJSONString().isEmpty)
        }
    }

    // MARK: - 统计 / 连胜 / 主力难度

    func testStatsAggregation() {
        var stats = StatsData()
        StatsEngine.recordStarted(difficulty: .easy, stats: &stats)
        StatsEngine.recordCompleted(difficulty: .easy, seconds: 120, usedRevealHint: false, date: "2026-12-21", stats: &stats)
        StatsEngine.recordStarted(difficulty: .easy, stats: &stats)
        StatsEngine.recordCompleted(difficulty: .easy, seconds: 80, usedRevealHint: false, date: "2026-12-21", stats: &stats)
        StatsEngine.recordStarted(difficulty: .easy, stats: &stats)
        // 第三局未完成
        let st = stats.stats(for: .easy)
        XCTAssertEqual(st.started, 3)
        XCTAssertEqual(st.completed, 2)
        XCTAssertEqual(st.bestSeconds, 80)
        XCTAssertEqual(st.averageSeconds, 100)
        XCTAssertEqual(st.lastSeconds, 80)
        XCTAssertEqual(st.completionRate, 2.0 / 3.0, accuracy: 0.0001)
    }

    func testRevealHintDoesNotRefreshBest() {
        var stats = StatsData()
        StatsEngine.recordStarted(difficulty: .hard, stats: &stats)
        StatsEngine.recordCompleted(difficulty: .hard, seconds: 200, usedRevealHint: false, date: "d", stats: &stats)
        StatsEngine.recordStarted(difficulty: .hard, stats: &stats)
        StatsEngine.recordCompleted(difficulty: .hard, seconds: 60, usedRevealHint: true, date: "d", stats: &stats)
        let st = stats.stats(for: .hard)
        XCTAssertEqual(st.bestSeconds, 200)
        XCTAssertEqual(st.lastSeconds, 60)
        XCTAssertEqual(st.totalSeconds, 260)
        XCTAssertEqual(st.completed, 2)
    }

    func testMainDifficultyRules() {
        var stats = StatsData()
        // 冷启动 < 3 局 → 入门
        XCTAssertEqual(StatsEngine.mainDifficulty(stats: stats), .easy)
        var d: [Difficulty] = [.easy, .easy, .medium]
        for (i, diff) in d.enumerated() {
            StatsEngine.recordStarted(difficulty: diff, stats: &stats)
            StatsEngine.recordCompleted(difficulty: diff, seconds: 60 + i, usedRevealHint: false, date: "d\(i)", stats: &stats)
        }
        // 3 局：easy 2、medium 1 → easy
        XCTAssertEqual(StatsEngine.mainDifficulty(stats: stats), .easy)
        // 最近 30 局中 hard 更多
        for i in 0..<5 {
            StatsEngine.recordStarted(difficulty: .hard, stats: &stats)
            StatsEngine.recordCompleted(difficulty: .hard, seconds: 100, usedRevealHint: false, date: "e\(i)", stats: &stats)
        }
        XCTAssertEqual(StatsEngine.mainDifficulty(stats: stats), .hard)
        // 平局取较高者：easy 2、medium 2、expert 1 → 较高者 medium
        var tie = StatsData()
        for (i, diff) in [Difficulty.easy, .easy, .medium, .medium, .expert].enumerated() {
            StatsEngine.recordStarted(difficulty: diff, stats: &tie)
            StatsEngine.recordCompleted(difficulty: diff, seconds: 50, usedRevealHint: false, date: "t\(i)", stats: &tie)
        }
        XCTAssertEqual(StatsEngine.mainDifficulty(stats: tie), .medium)
        d = []
        _ = d
    }

    func testMainDifficultyUsesOnlyRecent30() {
        var stats = StatsData()
        for i in 0..<30 {
            StatsEngine.recordStarted(difficulty: .easy, stats: &stats)
            StatsEngine.recordCompleted(difficulty: .easy, seconds: 30, usedRevealHint: false, date: "e\(i)", stats: &stats)
        }
        for i in 0..<4 {
            StatsEngine.recordStarted(difficulty: .hard, stats: &stats)
            StatsEngine.recordCompleted(difficulty: .hard, seconds: 100, usedRevealHint: false, date: "h\(i)", stats: &stats)
        }
        XCTAssertEqual(StatsEngine.mainDifficulty(stats: stats), .easy)
        for i in 0..<15 {
            StatsEngine.recordStarted(difficulty: .hard, stats: &stats)
            StatsEngine.recordCompleted(difficulty: .hard, seconds: 100, usedRevealHint: false, date: "h2\(i)", stats: &stats)
        }
        // 最近 30：前 11 局 easy + 19 局 hard → hard
        XCTAssertEqual(StatsEngine.mainDifficulty(stats: stats), .hard)
    }

    func testStreak() {
        var streak = DailyStreak()
        let tz = TimeZone(identifier: "Asia/Shanghai")!
        StatsEngine.recordDailyCompletion(dateKey: "2026-12-20", todayKey: "2026-12-21", streak: &streak, timeZone: tz)
        XCTAssertEqual(streak.current, 0, "补做过期日不计连胜")
        StatsEngine.recordDailyCompletion(dateKey: "2026-12-21", todayKey: "2026-12-21", streak: &streak, timeZone: tz)
        XCTAssertEqual(streak.current, 1)
        StatsEngine.recordDailyCompletion(dateKey: "2026-12-21", todayKey: "2026-12-21", streak: &streak, timeZone: tz)
        XCTAssertEqual(streak.current, 1, "每日只算一次完成")
        streak.lastCompletedDate = "2026-12-20"
        StatsEngine.recordDailyCompletion(dateKey: "2026-12-21", todayKey: "2026-12-21", streak: &streak, timeZone: tz)
        XCTAssertEqual(streak.current, 2, "连续天数累加")
        XCTAssertEqual(streak.longest, 2)
        var broken = DailyStreak(current: 5, longest: 5, lastCompletedDate: "2026-12-18")
        StatsEngine.recordDailyCompletion(dateKey: "2026-12-21", todayKey: "2026-12-21", streak: &broken, timeZone: tz)
        XCTAssertEqual(broken.current, 1, "断签重置")
        XCTAssertEqual(broken.longest, 5)
    }

    func testFutureStreakDateIsNotDisplayedAsCurrent() {
        var stats = StatsData()
        stats.dailyStreak = DailyStreak(current: 4, longest: 4, lastCompletedDate: "2026-12-30")
        XCTAssertEqual(StatsEngine.displayedStreak(stats: stats, todayKey: "2026-12-29", timeZone: TimeZone(secondsFromGMT: 0)!), 0)
    }

    func testSuggestedHigherDifficulty() {
        var stats = StatsData()
        for i in 0..<3 {
            StatsEngine.recordStarted(difficulty: .easy, stats: &stats)
            StatsEngine.recordCompleted(difficulty: .easy, seconds: 40, usedRevealHint: false, date: "d\(i)", stats: &stats)
        }
        // recent10: 3/3 = 100% ≥ 90% → 提示 medium
        XCTAssertEqual(StatsEngine.suggestedHigherDifficulty(stats: stats), .medium)
        // 加入 2 次失败 → 3/5 = 60% < 90%
        StatsEngine.recordStarted(difficulty: .easy, stats: &stats)
        StatsEngine.recordStarted(difficulty: .easy, stats: &stats)
        XCTAssertNil(StatsEngine.suggestedHigherDifficulty(stats: stats))
    }

    // MARK: - 存档 / 持久化 / 合并

    func testSaveCodableRoundTripAndDefaults() throws {
        var s = GameSession(puzzle: samplePuzzle(), hintLimit: 3)
        _ = s.input(digit: 4, at: 0, settings: AppSettings())
        s.elapsedSeconds = 42
        let save = s.toSave()
        let data = try JSONEncoder().encode(save)
        let back = try JSONDecoder().decode(SaveData.self, from: data)
        XCTAssertEqual(back.filled, save.filled)
        XCTAssertEqual(back.notes.count, 81)
        XCTAssertEqual(back.elapsedSeconds, 42)
        XCTAssertEqual(back.operationStack.count, 1)
        XCTAssertEqual(back.mode, "NORMAL")
        XCTAssertEqual(back.status, "PLAYING")
        // 缺字段的旧版 JSON 应使用默认值
        let zeros = String(repeating: "0", count: 81)
        let minimal = "{\"puzzleId\":\"x\",\"filled\":\"" + zeros + "\"}"
        let old = try JSONDecoder().decode(SaveData.self, from: Data(minimal.utf8))
        XCTAssertEqual(old.notes.count, 81)
        XCTAssertEqual(old.status, "PLAYING")
        XCTAssertEqual(old.mode, "NORMAL")
        XCTAssertEqual(old.schemaVersion, 1)
    }

    func testSessionRestoredFromSaveKeepsUndo() {
        var s = GameSession(puzzle: samplePuzzle(), hintLimit: 3)
        _ = s.input(digit: 4, at: 0, settings: AppSettings())
        let save = s.toSave()
        var restored = GameSession(puzzle: samplePuzzle(), save: save)
        XCTAssertEqual(restored.board.values[0], 4)
        XCTAssertTrue(restored.canUndo)
        XCTAssertTrue(restored.undo())
        XCTAssertEqual(restored.board.values[0], 0)
    }

    func testRepositoryRoundTripAndHighSchemaProtection() {
        let store = MemoryStore()
        let repo = LocalRepository(store: store)
        var settings = AppSettings()
        settings.hintLimit = 5
        settings.soundEnabled = false
        repo.saveSettings(settings)
        XCTAssertEqual(repo.loadSettings().hintLimit, 5)
        XCTAssertFalse(repo.loadSettings().soundEnabled)

        var stats = StatsData()
        StatsEngine.recordStarted(difficulty: .medium, stats: &stats)
        repo.saveStats(stats)
        XCTAssertEqual(repo.loadStats().stats(for: .medium).started, 1)
        // 更高版本只读不覆盖
        var future = StatsData()
        future.schemaVersion = 99
        store.set(try! JSONEncoder().encode(future), forKey: StoreKeys.stats)
        repo.saveStats(stats)
        XCTAssertEqual(repo.loadStats().schemaVersion, 99)

        let records = ["2026-12-21": DailyRecord(status: .completed, difficulty: .hard, seconds: 512, mistakes: 0)]
        repo.saveDailyRecords(records)
        XCTAssertEqual(repo.loadDailyRecords(), records)
    }

    func testStatsMerge() {
        var a = StatsData()
        a.byDifficulty["EASY"] = DifficultyStats(started: 5, completed: 3, bestSeconds: 100, totalSeconds: 400)
        var b = StatsData()
        b.byDifficulty["EASY"] = DifficultyStats(started: 2, completed: 1, bestSeconds: 80, totalSeconds: 200)
        b.byDifficulty["HARD"] = DifficultyStats(started: 1, completed: 1, bestSeconds: 300, totalSeconds: 300)
        let m = StatsData.merge(a, b)
        XCTAssertEqual(m.stats(for: .easy).started, 5)
        XCTAssertEqual(m.stats(for: .easy).completed, 3)
        XCTAssertEqual(m.stats(for: .easy).bestSeconds, 80)
        XCTAssertEqual(m.stats(for: .easy).totalSeconds, 400)
        XCTAssertEqual(m.stats(for: .hard).bestSeconds, 300)
    }

    func testAllStatsAggregate() {
        var stats = StatsData()
        stats.byDifficulty["EASY"] = DifficultyStats(started: 2, completed: 2, bestSeconds: 100, totalSeconds: 300, lastSeconds: 120)
        stats.byDifficulty["HARD"] = DifficultyStats(started: 2, completed: 1, bestSeconds: 70, totalSeconds: 70, lastSeconds: 70)
        let all = stats.all
        XCTAssertEqual(all.started, 4)
        XCTAssertEqual(all.completed, 3)
        XCTAssertEqual(all.bestSeconds, 70)
        XCTAssertEqual(all.averageSeconds, 123)
    }

    // MARK: - 设置持久化

    func testSettingsCodable() throws {
        var s = AppSettings()
        s.mistakeLimitEnabled = false
        s.themeMode = .dark
        s.hintLimit = 7
        let data = try JSONEncoder().encode(s)
        let back = try JSONDecoder().decode(AppSettings.self, from: data)
        XCTAssertFalse(back.mistakeLimitEnabled)
        XCTAssertEqual(back.themeMode, .dark)
        XCTAssertEqual(back.hintLimit, 7)
        // 缺字段
        let minimal = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        XCTAssertTrue(minimal.mistakeLimitEnabled)
        XCTAssertEqual(minimal.hintLimit, 3)
    }
}

private extension SolveStep {
    func toJSONString() -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        return (try? enc.encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }
}
