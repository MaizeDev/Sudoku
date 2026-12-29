//
//  SolverSoundnessTests.swift
//  SudokuGameTests
//
//  求解器逻辑健全性回归：
//  - 所有 SolveStep 的落子必须等于唯一解，删减不得删掉唯一解所在候选；
//  - 每一步实际应用后必须产生进展，且最终 CandidateGrid 不得丢掉真解候选；
//  - 覆盖全部内置题、截图盘面、构造样例以及确定性 fuzz 的 20 种技巧。
//

import XCTest
@testable import SudokuGame

final class SolverSoundnessTests: XCTestCase {

    // MARK: - Helpers

    private func loadPuzzles() throws -> [Puzzle] {
        let bundle = Bundle(for: SolverSoundnessTests.self)
        let url = bundle.url(forResource: "puzzles", withExtension: "json")
            ?? bundle.url(forResource: "puzzles", withExtension: "json", subdirectory: "Resources")
            ?? bundle.url(forResource: "puzzles", withExtension: "json", subdirectory: "SudokuGame")
        let found = try XCTUnwrap(url, "puzzles.json 未打包进测试 Bundle")
        let file = try JSONDecoder().decode(PuzzleBankFile.self, from: Data(contentsOf: found))
        return file.entries
    }

    /// 在给定候选网格上应用一个 SolveStep，并逐项核对唯一解。
    /// 返回是否有实际进展。
    @discardableResult
    private func apply(_ step: SolveStep, to grid: inout CandidateGrid,
                       solution: Board, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        var progressed = false
        for p in step.placements {
            XCTAssertEqual(grid.values[p.cell], 0,
                           "落子格已有数字 R\(p.cell / 9 + 1)C\(p.cell % 9 + 1)", file: file, line: line)
            XCTAssertNotEqual(grid.cand[p.cell] & SudokuConstants.bit(p.digit), 0,
                              "落子数字不是当前候选 R\(p.cell / 9 + 1)C\(p.cell % 9 + 1)=\(p.digit)", file: file, line: line)
            XCTAssertEqual(Int(solution.values[p.cell]), p.digit,
                           "落子与唯一解不符 R\(p.cell / 9 + 1)C\(p.cell % 9 + 1)=\(p.digit)，解为 \(solution.values[p.cell])",
                           file: file, line: line)
            if grid.place(p.digit, at: p.cell) { progressed = true }
        }
        for e in step.eliminations {
            let coord = "R\(e.cell / 9 + 1)C\(e.cell % 9 + 1)"
            XCTAssertEqual(grid.values[e.cell], 0, "删减目标是已填格 \(coord)", file: file, line: line)
            for d in e.digits {
                XCTAssertNotEqual(grid.cand[e.cell] & SudokuConstants.bit(d), 0,
                                  "删减的候选当前并不存在 \(coord) x\(d)", file: file, line: line)
                XCTAssertNotEqual(Int(solution.values[e.cell]), d,
                                  "\(step.technique.rawValue) 删除了唯一解候选 \(coord) x\(d)", file: file, line: line)
                if grid.eliminate(d, at: e.cell) { progressed = true }
            }
        }
        XCTAssertFalse(step.placements.isEmpty && step.eliminations.isEmpty,
                       "\(step.technique.rawValue) 返回了空步骤", file: file, line: line)
        return progressed
    }

    /// 对求解器完整输出做逐步核对，并在每一步后检查是否丢失真解候选。
    private func assertSolutionPreserved(_ puzzle: Board, solution: Board, fast: Bool,
                                         file: StaticString = #filePath, line: UInt = #line) -> HumanSolution {
        let hs = fast ? HumanSolver.solveFast(puzzle, timeout: 5)
                      : HumanSolver.solve(puzzle, timeout: 5)
        var grid = CandidateGrid(board: puzzle)
        for (i, step) in hs.steps.enumerated() {
            let progressed = apply(step, to: &grid, solution: solution, file: file, line: line)
            XCTAssertTrue(progressed, "第 \(i) 步 \(step.technique.rawValue) 没有实际进展", file: file, line: line)
            for c in 0..<81 where grid.values[c] == 0 {
                XCTAssertNotEqual(grid.cand[c], 0,
                                  "第 \(i) 步 \(step.technique.rawValue) 后 R\(c / 9 + 1)C\(c % 9 + 1) 候选为空",
                                  file: file, line: line)
                XCTAssertNotEqual(grid.cand[c] & SudokuConstants.bit(Int(solution.values[c])), 0,
                                  "第 \(i) 步 \(step.technique.rawValue) 后真解候选丢失 R\(c / 9 + 1)C\(c % 9 + 1)",
                                  file: file, line: line)
            }
        }
        if hs.solved {
            XCTAssertEqual(hs.finalBoard, solution, "声称完成但盘面与唯一解不同", file: file, line: line)
        } else {
            // 未解出时也必须保持初始给定数字不被改写。
            for c in 0..<81 where puzzle.values[c] != 0 {
                XCTAssertEqual(hs.finalBoard.values[c], puzzle.values[c],
                               "未完成但改写了给定格 R\(c / 9 + 1)C\(c % 9 + 1)", file: file, line: line)
            }
        }
        return hs
    }

    // MARK: - 棋盘输入边界

    func testBoardRejectsValuesOutsideSudokuDigitRange() {
        var values = Board.empty.values
        values[0] = 10
        let invalid = Board(values: values)

        XCTAssertFalse(invalid.isValid)
        XCTAssertFalse(invalid.isComplete)
        XCTAssertEqual(BruteSolver.countSolutions(invalid).solutionCount, 0)
        XCTAssertEqual(invalid.candidates(), Array(repeating: 0, count: 81))
        XCTAssertEqual(invalid.string.first, "?")

        values[0] = .max
        XCTAssertEqual(Board(values: values).string, "?" + String(repeating: "0", count: 80))
    }

    func testBoardRejectsResizedCellStorage() {
        for count in [80, 82] {
            var board = Board.empty
            board.values = Array(repeating: 0, count: count)
            XCTAssertFalse(board.isValid)
            XCTAssertFalse(HumanSolver.solveSinglesOnly(board))
            XCTAssertEqual(CandidateGrid(board: board).values.count, 81)
            XCTAssertEqual(CandidateGrid(board: board).cand, Array(repeating: 0, count: 81))
            XCTAssertFalse(HumanSolver.solve(board).solved)
            XCTAssertFalse(HumanSolver.solveFast(board).solved)
            XCTAssertEqual(board.candidates(addGivenDigit: false), Array(repeating: 0, count: 81))
            XCTAssertEqual(BruteSolver.countSolutions(board).solutionCount, 0)
        }
    }

    // MARK: - 截图盘面

    /// 从截图原题的新局开始。候选参照盘只执行提示明确列出的动作，不按答案补数。
    func testExtremeGameUsingOnlyHints() throws {
        let puzzle = try XCTUnwrap(loadPuzzles().first { $0.puzzleId == "ext_001_001" })
        var game = GameSession(puzzle: puzzle)
        let proof = BruteSolver.countSolutions(game.board, limit: 2)
        XCTAssertEqual(proof.solutionCount, 1)
        let solution = try XCTUnwrap(proof.solution)
        XCTAssertTrue(game.prepareSolutionSteps())
        var reference = CandidateGrid(board: game.board)
        var counts: [String: Int] = [:]
        var removed = 0
        for index in 1...150 where !game.isCompleted {
            let hint = try XCTUnwrap(game.requestHint(level: .technique, stage: .testing), "第 \(index) 步停滞")
            let step = hint.step
            let label = "第 \(index) 步 \(step.technique.rawValue)"
            counts[step.technique.rawValue, default: 0] += 1
            let walk = try XCTUnwrap(HintWalkthrough(hint: hint, notes: game.notes), label)
            XCTAssertEqual(walk.grid, reference, label)
            let last = try XCTUnwrap(walk.frames.last)
            XCTAssertTrue(last.reveals, label)
            for frame in walk.frames {
                XCTAssertFalse(frame.caption.isEmpty, label)
                for (cell, marks) in frame.marks {
                    for digit in marks.keys { XCTAssertTrue(walk.has(cell, digit), label) }
                }
            }
            let red = last.marks.flatMap { cell, marks in
                marks.compactMap { digit, tone in tone == .out ? cell * 9 + digit : nil }
            }
            let deletions = step.eliminations.flatMap { e in e.digits.map { e.cell * 9 + $0 } }
            XCTAssertEqual(red.sorted(), deletions.sorted(), label)
            if step.technique == .aic {
                let chain = try XCTUnwrap(step.chain)
                let links = walk.frames.compactMap(\.currentLink)
                XCTAssertEqual(links.count, chain.count - 1, label)
                for (offset, link) in links.enumerated() {
                    let a = chain[offset], b = chain[offset + 1]
                    XCTAssertEqual(link, HintWalkthrough.Link(from: a.cell, fromDigit: a.digit,
                                                             to: b.cell, toDigit: b.digit,
                                                             strong: offset.isMultiple(of: 2)), label)
                }
                let ends = [try XCTUnwrap(chain.first), try XCTUnwrap(chain.last)]
                for end in ends { XCTAssertEqual(last.marks[end.cell]?[end.digit], .endpoint, label) }
                XCTAssertTrue(last.marks.values.allSatisfy { marks in
                    marks.values.allSatisfy { $0 == .out || $0 == .endpoint }
                }, label)
                XCTAssertEqual(last.links.count, 2 * deletions.count, label)
                for link in last.links {
                    XCTAssertFalse(link.strong, label)
                    XCTAssertEqual(last.marks[link.from]?[link.fromDigit], .out, label)
                    XCTAssertEqual(last.marks[link.to]?[link.toDigit], .endpoint, label)
                    XCTAssertTrue(link.from == link.to ? link.fromDigit != link.toDigit
                                  : link.fromDigit == link.toDigit && walk.sees(link.from, link.to), label)
                }
            }
            removed += deletions.count
            XCTAssertTrue(apply(step, to: &reference, solution: solution), label)
            XCTAssertTrue(game.applyRevealedHint(hint), label)
            XCTAssertEqual(game.board.values, reference.values, label)
            for e in step.eliminations { XCTAssertEqual(game.notes[e.cell], reference.cand[e.cell], label) }
            XCTAssertEqual(game.hintsUsed, index)
        }
        print("全提示通关：\(game.hintsUsed) 步，删除 \(removed) 个候选，\(counts)")
        XCTAssertNotNil(counts[Technique.aic.rawValue])
        XCTAssertTrue(game.isCompleted)
        XCTAssertEqual(game.board, solution)
        XCTAssertEqual(game.mistakes, 0)
        XCTAssertNil(game.requestHint(level: .technique, stage: .testing))
    }

    func testScreenshotPuzzleStepsNeverContradictUniqueSolution() throws {
        let board = Board(string: "000080001009700040408600300140008200000000084200070105001800030600001000050000002")
        let expected = Board(string: "362984571519732648478615329147598263935126784286473195721859436693241857854367912")
        let count = BruteSolver.countSolutions(board, limit: 2)
        XCTAssertEqual(count.solutionCount, 1)
        XCTAssertEqual(count.solution, expected)

        let fast = assertSolutionPreserved(board, solution: expected, fast: true)
        let progressive = assertSolutionPreserved(board, solution: expected, fast: false)
        XCTAssertEqual(fast.finalBoard, progressive.finalBoard)
        XCTAssertGreaterThan(fast.steps.count, 0)
        // 该截图盘面当前合法推理会先推进到 16 步；若未来扩展技巧后能解出，
        // 上面的逐项断言已确保结果仍必须等于唯一解。这里只禁止输出坏步骤。
        XCTAssertFalse(fast.steps.contains { $0.technique == .skyscraper },
                       "截图盘面此前的错误 SKYSCRAPER 不应再出现")
    }

    // MARK: - 内置题库

    func testDailyCycleUsesEveryPuzzleBeforeRepeating() throws {
        let bank = PuzzleBank(puzzles: try loadPuzzles())
        for d in Difficulty.allCases {
            let legacy = bank.pool(for: d).filter { !$0.puzzleId.hasPrefix("expert_") && !$0.puzzleId.hasPrefix("extreme_") }
            let oldDate = "2026-12-26"
            let index = DailyChallenge.pickIndex(dateKey: oldDate, difficulty: d, count: legacy.count)
            XCTAssertEqual(bank.dailyPuzzle(dateKey: oldDate, difficulty: d), legacy[index])
            let count = bank.pool(for: d).count
            let ids = (0..<count).compactMap { day in
                bank.dailyPuzzle(dateKey: DateKey.adding(days: day, to: "2026-12-27", timeZone: .gmt), difficulty: d)?.puzzleId
            }
            XCTAssertEqual(Set(ids).count, count)
        }
    }

    func testBundledBankEveryMoveIsSound() throws {
        let puzzles = try loadPuzzles()
        XCTAssertEqual(puzzles.count, 175)
        XCTAssertEqual(Set(puzzles.map(\.puzzleId)).count, puzzles.count)
        XCTAssertEqual(Set(puzzles.map(\.initialBoard)).count, puzzles.count)
        var solvedFast = 0
        var solvedProgressive = 0
        for p in puzzles {
            let board = Board(string: p.initialBoard)
            let solution = Board(string: p.solutionBoard)
            XCTAssertTrue(board.isValid, "\(p.puzzleId) 初始盘面非法")
            let proof = BruteSolver.countSolutions(board)
            XCTAssertEqual(proof.solutionCount, 1)
            XCTAssertEqual(proof.solution, solution)
            XCTAssertTrue(solution.isComplete, "\(p.puzzleId) 答案盘面不完整")
            let fast = assertSolutionPreserved(board, solution: solution, fast: true)
            let slow = assertSolutionPreserved(board, solution: solution, fast: false)
            if fast.solved { solvedFast += 1 }
            if slow.solved { solvedProgressive += 1 }
        }
        // 修复后的题库应可由已实现纯逻辑解完；若个别题诚实停在无可用步骤，
        // 也不允许以猜测或删真解的方式假装完成。
        XCTAssertGreaterThanOrEqual(solvedFast, puzzles.count - 2)
        XCTAssertGreaterThanOrEqual(solvedProgressive, puzzles.count - 2)
    }

    func testBundledPuzzleMetadataMatchesHumanSolver() throws {
        let puzzles = try loadPuzzles()
        XCTAssertFalse(puzzles.isEmpty, "内置题库不能为空")

        for puzzle in puzzles {
            let result = HumanSolver.solveFast(Board(string: puzzle.initialBoard), timeout: 5)
            let context = "\(puzzle.puzzleId)"

            XCTAssertFalse(result.timedOut, "\(context) 元数据校验时求解超时")
            XCTAssertTrue(result.solved, "\(context) 应能由 HumanSolver 完整解出")
            XCTAssertEqual(puzzle.difficulty, result.difficulty,
                           "\(context) difficulty 与 HumanSolver 评级不一致")
            XCTAssertEqual(puzzle.maxTechnique, result.highestTechnique?.rawValue,
                           "\(context) maxTechnique 与 HumanSolver 实际最高技巧不一致")

            XCTAssertEqual(puzzle.score, result.score,
                           "\(context) score 与 HumanSolver 实际评分不一致")

            let recordedTechniques = try XCTUnwrap(puzzle.techniques,
                                                   "\(context) 缺少 techniques 元数据")
            XCTAssertEqual(Set(recordedTechniques), Set(result.techniqueCounts.keys),
                           "\(context) techniques 与 HumanSolver 实际使用技巧不一致")
        }
    }

    func testKnownFormerBadSkyscraperBankBoardIsSound() throws {
        // 用户截图同源的 extreme 题（与截图盘面不同初始盘面，历史上由错误 SKYSCRAPER 触发坏步）
        let puzzles = try loadPuzzles()
        let matching = puzzles.filter {
            $0.maxTechnique == "SKYSCRAPER" || $0.initialBoard.hasPrefix("000080001")
        }
        XCTAssertFalse(matching.isEmpty)
        for p in matching {
            let board = Board(string: p.initialBoard)
            let solution = Board(string: p.solutionBoard)
            _ = assertSolutionPreserved(board, solution: solution, fast: true)
            _ = assertSolutionPreserved(board, solution: solution, fast: false)
        }
    }

    func testDeadlockedBankPuzzlesStopHonestlyWithNoAvailableFinder() throws {
        let puzzles = try loadPuzzles()
        let hardPuzzle = try XCTUnwrap(puzzles.first { $0.difficulty == .hard && $0.maxTechnique == "SKYSCRAPER" } ?? puzzles.first)
        let board = Board(string: hardPuzzle.initialBoard)
        let solution = Board(string: hardPuzzle.solutionBoard)
        let hs = assertSolutionPreserved(board, solution: solution, fast: true)
        if !hs.solved {
            // 未完成时：以模拟后的候选网格检查确实不存在任一已实现技巧（诚实停步）。
            var grid = CandidateGrid(board: board)
            for step in hs.steps {
                for p in step.placements { grid.place(p.digit, at: p.cell) }
                for e in step.eliminations { for d in e.digits { grid.eliminate(d, at: e.cell) } }
            }
            for t in Technique.allCases {
                XCTAssertNil(TechniqueFinder.find(t, in: grid),
                             "求解器称无可用步骤，但 \(t.rawValue) 仍有动作")
            }
            // 每一步都保留真解候选，因此“无步骤”不能是删掉解导致的假死锁。
            for c in 0..<81 where grid.values[c] == 0 {
                XCTAssertNotEqual(grid.cand[c] & SudokuConstants.bit(Int(solution.values[c])), 0,
                                  "R\(c / 9 + 1)C\(c % 9 + 1) 的真解候选被删掉了")
            }
        }
    }

    // MARK: - 构造候选盘面的 fuzz

    func testAllFindersNeverRemoveSolutionOnRandomValidCandidateStates() {
        var rng = SudokuGenerator.RNG(seed: 0x5EED_2026)
        var checked = 0
        var fired: [Technique: Int] = [:]
        // 120 个终盘；随机挖洞并在保留“当前盘面自动候选”的前提下删去部分候选，
        // 但始终保留真解数字，因此任何合法逻辑步骤都不得删除真解候选。
        for _ in 0..<120 {
            let solved = SudokuGenerator.generateSolved(seed: rng.next())
            var values = solved.values
            var cells = Array(0..<81)
            rng.shuffle(&cells)
            let holes = 12 + rng.int(36)
            for c in cells.prefix(holes) { values[c] = 0 }
            let base = Board(values: values).candidates(addGivenDigit: false)
            var cand = [CellMask](repeating: 0, count: 81)
            for c in 0..<81 where values[c] == 0 {
                var m = base[c]
                let solutionBit = SudokuConstants.bit(Int(solved.values[c]))
                XCTAssertNotEqual(base[c] & solutionBit, 0)
                for d in 1...9 where SudokuConstants.bit(d) != solutionBit {
                    if rng.int(5) == 0 { m &= ~SudokuConstants.bit(d) }
                }
                cand[c] = m
            }
            let grid = CandidateGrid(values: values, cand: cand)
            checked += 1
            for t in Technique.allCases {
                guard let move = TechniqueFinder.find(t, in: grid) else { continue }
                fired[t, default: 0] += 1
                for p in move.placements {
                    XCTAssertEqual(Int(solved.values[p.cell]), p.digit,
                                   "\(t.rawValue) 错误落子 R\(p.cell / 9 + 1)C\(p.cell % 9 + 1)=\(p.digit)")
                }
                for e in move.eliminations {
                    for d in SudokuConstants.digits(e.mask) {
                        XCTAssertNotEqual(Int(solved.values[e.cell]), d,
                                          "\(t.rawValue) 删除了真解候选 R\(e.cell / 9 + 1)C\(e.cell % 9 + 1) x\(d)")
                    }
                    XCTAssertEqual(grid.cand[e.cell] & e.mask, e.mask,
                                   "\(t.rawValue) 删除了不存在的候选")
                }
            }
        }
        XCTAssertEqual(checked, 120)
        // 这批 fuzz 中必须覆盖到核心高阶技巧，避免测试退化成只测 singles。
        XCTAssertGreaterThan(fired[.skyscraper] ?? 0, 0, "fuzz 未覆盖 SKYSCRAPER")
        XCTAssertGreaterThan(fired[.alsXZ] ?? 0, 0, "fuzz 未覆盖 ALS_XZ")
        XCTAssertGreaterThan(fired[.aic] ?? 0, 0, "fuzz 未覆盖 AIC")
        XCTAssertGreaterThan(fired[.xChain] ?? 0, 0, "fuzz 未覆盖 X_CHAIN")
        XCTAssertGreaterThan(fired[.simpleColoring] ?? 0, 0, "fuzz 未覆盖 SIMPLE_COLORING")
    }

    func testSkyscraperEliminationsSeeBothPincersAndPreserveSolution() {
        var rng = SudokuGenerator.RNG(seed: 0x51C7_2026)
        var skyscrapers = 0
        var iterations = 0
        while skyscrapers < 20 && iterations < 600 {
            iterations += 1
            let solved = SudokuGenerator.generateSolved(seed: rng.next())
            var values = solved.values
            var cells = Array(0..<81)
            rng.shuffle(&cells)
            let holes = 10 + rng.int(30)
            for c in cells.prefix(holes) { values[c] = 0 }
            let base = Board(values: values).candidates(addGivenDigit: false)
            var cand = [CellMask](repeating: 0, count: 81)
            for c in 0..<81 where values[c] == 0 {
                var m = base[c]
                let solutionBit = SudokuConstants.bit(Int(solved.values[c]))
                for d in 1...9 where SudokuConstants.bit(d) != solutionBit {
                    if rng.int(4) == 0 { m &= ~SudokuConstants.bit(d) }
                }
                cand[c] = m
            }
            let grid = CandidateGrid(values: values, cand: cand)
            guard let move = TechniqueFinder.find(.skyscraper, in: grid) else { continue }
            skyscrapers += 1
            XCTAssertEqual(move.patternCells.count, 4)
            let chain = move.chain ?? []
            XCTAssertEqual(chain.count, 4)
            guard chain.count == 4 else { continue }
            let pincerA = chain[0].cell
            let pincerB = chain[3].cell
            for e in move.eliminations {
                // 修正后的 SKYSCRAPER 只允许删同时看见两个塔尖的格子。
                XCTAssertTrue(TechniqueFinder.sees(e.cell, pincerA) && TechniqueFinder.sees(e.cell, pincerB),
                              "SKYSCRAPER 删除格未同时看见两塔尖")
                for d in SudokuConstants.digits(e.mask) {
                    XCTAssertNotEqual(Int(solved.values[e.cell]), d,
                                      "SKYSCRAPER 删除了唯一解候选")
                }
            }
        }
        XCTAssertEqual(skyscrapers, 20, "fuzz 样本不足，未覆盖到 20 次 SKYSCRAPER")
    }

    func testHumanSolverTreatsInvalidTimeoutsAsImmediatelyExpired() {
        let board = Board(values: [UInt8](repeating: 0, count: SudokuConstants.cells))
        for timeout in [-1.0, .nan, .infinity] {
            let gradual = HumanSolver.solve(board, timeout: timeout)
            XCTAssertFalse(gradual.solved)
            XCTAssertTrue(gradual.timedOut)

            let fast = HumanSolver.solveFast(board, timeout: timeout)
            XCTAssertFalse(fast.solved)
            XCTAssertTrue(fast.timedOut)
        }
    }

    func testCandidateGridRejectsMalformedStorageAndOutOfRangeInputs() throws {
        var short = CandidateGrid(values: [0], cand: [SudokuConstants.bit(1)])
        XCTAssertFalse(short.isUnsolved(0))
        XCTAssertTrue(short.unsolvedCells().isEmpty)
        XCTAssertTrue(short.positions(of: 1, in: 0).isEmpty)
        XCTAssertFalse(short.place(1, at: 0))
        XCTAssertFalse(short.eliminate(1, at: 0))
        XCTAssertNil(try short.singleCandidate(of: 0))

        let long = CandidateGrid(
            values: [UInt8](repeating: 0, count: SudokuConstants.cells + 1),
            cand: [CellMask](repeating: SudokuConstants.bit(1), count: SudokuConstants.cells + 1)
        )
        XCTAssertFalse(long.isUnsolved(0))
        XCTAssertTrue(long.unsolvedCells().isEmpty)
        XCTAssertTrue(long.positions(of: 1, in: 0).isEmpty)
        var mutableLong = long
        XCTAssertFalse(mutableLong.place(1, at: 0))
        XCTAssertFalse(mutableLong.eliminate(1, at: 0))
        XCTAssertNil(try long.singleCandidate(of: 0))

        var valid = CandidateGrid(
            values: [UInt8](repeating: 0, count: SudokuConstants.cells),
            cand: [CellMask](repeating: SudokuConstants.bit(1), count: SudokuConstants.cells)
        )
        XCTAssertFalse(valid.isUnsolved(-1))
        XCTAssertFalse(valid.isUnsolved(SudokuConstants.cells))
        XCTAssertTrue(valid.positions(of: 0, in: 0).isEmpty)
        XCTAssertTrue(valid.positions(of: 10, in: 0).isEmpty)
        XCTAssertTrue(valid.positions(of: 1, in: -1).isEmpty)
        XCTAssertTrue(valid.positions(of: 1, in: SudokuConstants.units.count).isEmpty)
        XCTAssertFalse(valid.place(0, at: 0))
        XCTAssertFalse(valid.place(10, at: 0))
        XCTAssertFalse(valid.place(1, at: -1))
        XCTAssertFalse(valid.place(1, at: SudokuConstants.cells))
        XCTAssertFalse(valid.eliminate(0, at: 0))
        XCTAssertFalse(valid.eliminate(10, at: 0))
        XCTAssertFalse(valid.eliminate(1, at: -1))
        XCTAssertFalse(valid.eliminate(1, at: SudokuConstants.cells))
        XCTAssertNil(try valid.singleCandidate(of: -1))
        XCTAssertNil(try valid.singleCandidate(of: SudokuConstants.cells))
    }

    func testSkyscraperRegressionOnlyEliminatesCellsSeeingBothPincers() {
        // 已知合法构造：d=9，R6C9/R6C5 与 R7C5/R7C7 两行共轭，
        // 塔尖为 R6C9(53) 与 R7C7(60)，只有同时看见两塔尖的 R9C9(80) 可删 9；
        // 旧实现会按整行删候选（包括基底格），此处固定回归。
        let values: [UInt8] = "428915067961370548573846012812563479359427180647108250795604021186259734234781690"
            .map { UInt8(String($0))! }
        let masks: [(Int, [Int])] = [
            (6, [1, 2, 3, 5]), (14, [3, 5, 8]), (24, [1, 4]), (44, [3, 5]),
            (49, [3, 4, 6, 9]), (53, [3, 9]), (58, [1, 3, 6, 9]),
            (60, [1, 6, 7, 9]), (80, [1, 8, 9]),
        ]
        var cand = [CellMask](repeating: 0, count: 81)
        for (cell, digits) in masks {
            for d in digits { cand[cell] |= SudokuConstants.bit(d) }
        }
        let grid = CandidateGrid(values: values, cand: cand)
        let move = TechniqueFinder.find(.skyscraper, in: grid)
        XCTAssertEqual(move?.digit, 9)
        XCTAssertEqual(move?.patternCells, [53, 49, 58, 60])
        XCTAssertEqual(move?.chain?.map { $0.cell }, [53, 49, 58, 60])
        XCTAssertEqual(move?.chain?.map { $0.linkToNext }, [.strong, .weak, .strong, nil])
        XCTAssertEqual(move?.eliminations.map { $0.cell }, [80])
        XCTAssertEqual(move?.eliminations.first?.mask, SudokuConstants.bit(9))
        // 基底格 49/58/53/60 都不应被本次步骤删除。
        for c in [49, 53, 58, 60] {
            XCTAssertFalse(move?.eliminations.contains { $0.cell == c } ?? true)
        }
    }
}
