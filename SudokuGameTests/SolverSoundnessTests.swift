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
        // 直接核对宿主 App 的生产题库，不在测试包复制另一份。
        let found = try XCTUnwrap(Bundle.main.url(forResource: "puzzles", withExtension: "json"),
                                  "宿主 App 缺少 puzzles.json")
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

    private struct GridState: Hashable {
        let values: [UInt8]
        let masks: [CellMask]

        init(_ grid: CandidateGrid) {
            values = grid.values
            masks = grid.cand
        }
    }

    /// 重放现成轨迹，绝不从填数重新推导已删减的候选。停步时也返回实际终态供 finder 核对。
    @discardableResult
    private func replay(_ trace: HumanSolution, from puzzle: Board, solution: Board,
                        context: String, checkHints: Bool = false) -> CandidateGrid {
        var grid = CandidateGrid(board: puzzle)
        var seen: Set<GridState> = [GridState(grid)]
        for (i, step) in trace.steps.enumerated() {
            let label = "\(context) 第 \(i + 1) 步 \(step.technique.rawValue)"
            if checkHints {
                for level in HintLevel.allCases {
                    let hint = HintEngine.present(step: step, level: level, grid: grid)
                    XCTAssertEqual(hint.evidenceGrid, grid, "\(label) L\(level.rawValue) 候选不一致")
                    XCTAssertFalse(hint.reasoning.isEmpty, "\(label) L\(level.rawValue) 缺推理")
                    XCTAssertFalse(hint.text.isEmpty, "\(label) L\(level.rawValue) 缺正文")
                }
            }
            let before = grid
            let progressed = apply(step, to: &grid, solution: solution)
            guard progressed, seen.insert(GridState(grid)).inserted else {
                XCTFail("\(label) 没有进展或重复了已有盘面和候选")
                break
            }
            if step.placements.isEmpty {
                XCTAssertEqual(grid.values, before.values, label)
                XCTAssertNotEqual(grid.cand, before.cand, "\(label) 纯删候选未改变掩码")
            }
            for c in 0..<81 where grid.values[c] == 0 {
                XCTAssertNotEqual(grid.cand[c], 0, "\(label) 格 \(c) 候选为空")
                XCTAssertNotEqual(grid.cand[c] & SudokuConstants.bit(Int(solution.values[c])), 0,
                                  "\(label) 格 \(c) 真解候选丢失")
            }
        }
        XCTAssertEqual(trace.finalBoard.values, grid.values, "\(context) 终盘与逐步重放不符")
        XCTAssertEqual(trace.solved, grid.unsolvedCells().isEmpty, context)
        if trace.solved {
            XCTAssertEqual(trace.finalBoard, solution, "\(context) 声称完成但不同于唯一解")
        } else {
            for c in 0..<81 where puzzle.values[c] != 0 {
                XCTAssertEqual(trace.finalBoard.values[c], puzzle.values[c], "\(context) 改写了给定格 \(c)")
            }
        }
        return grid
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
        var visited: Set<GridState> = []
        var counts: [String: Int] = [:]
        var pureEliminations = 0
        var removed = 0
        for index in 1...150 where !game.isCompleted {
            let hint = try XCTUnwrap(game.requestHint(level: .technique), "第 \(index) 步停滞")
            let step = hint.step
            let label = "第 \(index) 步 \(step.technique.rawValue)"
            counts[step.technique.rawValue, default: 0] += 1
            let walk = try XCTUnwrap(HintWalkthrough(hint: hint, notes: game.notes), label)
            XCTAssertEqual(walk.grid, reference, label)
            for cell in reference.values.indices {
                let expected = reference.values[cell] == 0 ? reference.cand[cell] : 0
                XCTAssertEqual(walk.candidateMask(cell), expected, label)
            }
            guard visited.insert(GridState(walk.grid)).inserted else {
                return XCTFail("ext_001_001 \(label) 重复同一盘面与候选")
            }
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
            if step.placements.isEmpty {
                pureEliminations += 1
                XCTAssertEqual(reference.values, walk.grid.values, label)
                XCTAssertNotEqual(reference.cand, walk.grid.cand, label)
            }
            XCTAssertTrue(game.applyRevealedHint(hint), label)
            XCTAssertEqual(game.board.values, reference.values, label)
            for e in step.eliminations { XCTAssertEqual(game.notes[e.cell], reference.cand[e.cell], label) }
            XCTAssertEqual(game.hintsUsed, index)
        }
        print("全提示通关：\(game.hintsUsed) 步，删除 \(removed) 个候选，\(counts)")
        XCTAssertGreaterThan(pureEliminations, 0, "ext_001_001 必须经历纯删候选步骤")
        XCTAssertNotNil(counts[Technique.aic.rawValue])
        XCTAssertTrue(game.isCompleted)
        XCTAssertEqual(game.board, solution)
        XCTAssertEqual(game.mistakes, 0)
        XCTAssertNil(game.requestHint(level: .technique))
    }

    func testScreenshotPuzzleStepsNeverContradictUniqueSolution() throws {
        let board = Board(string: "000080001009700040408600300140008200000000084200070105001800030600001000050000002")
        let expected = Board(string: "362984571519732648478615329147598263935126784286473195721859436693241857854367912")
        let count = BruteSolver.countSolutions(board, limit: 2)
        XCTAssertEqual(count.solutionCount, 1)
        XCTAssertEqual(count.solution, expected)

        let fast = HumanSolver.solveFast(board, timeout: 5)
        let progressive = HumanSolver.solve(board, timeout: 5)
        replay(fast, from: board, solution: expected, context: "截图 fast")
        replay(progressive, from: board, solution: expected, context: "截图 progressive")
        XCTAssertEqual(fast.finalBoard, progressive.finalBoard)
        XCTAssertGreaterThan(fast.steps.count, 0)
        // 该截图盘面当前合法推理会先推进到 16 步；若未来扩展技巧后能解出，
        // 上面的逐项断言已确保结果仍必须等于唯一解。这里只禁止输出坏步骤。
        XCTAssertFalse(fast.steps.contains { $0.technique == .skyscraper },
                       "截图盘面此前的错误 SKYSCRAPER 不应再出现")
    }

    // MARK: - 日常单样本；与回归中的全库和多样本挖洞使用不同的输入。

    func testSingleGeneratedPuzzleHasUniqueSolutionAndSoundHints() {
        let (puzzle, solution) = SudokuGenerator.generatePuzzle(targetHoles: 12, seed: 20261230)
        XCTAssertTrue(solution.isComplete)
        XCTAssertEqual(puzzle.values.filter { $0 == 0 }.count, 12)
        let proof = BruteSolver.countSolutions(puzzle, limit: 2)
        XCTAssertEqual(proof.solutionCount, 1)
        XCTAssertEqual(proof.solution, solution)
        let fast = HumanSolver.solveFast(puzzle, timeout: 1)
        XCTAssertFalse(fast.timedOut)
        XCTAssertTrue(fast.solved)
        replay(fast, from: puzzle, solution: solution, context: "seed=20261230 fast", checkHints: true)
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
        var solvedProgressive = 0
        var techniques: Set<Technique> = []
        for puzzle in puzzles {
            let id = puzzle.puzzleId
            XCTAssertEqual(puzzle.initialBoard.count, 81, id)
            XCTAssertEqual(puzzle.solutionBoard.count, 81, id)
            let board = Board(string: puzzle.initialBoard)
            let solution = Board(string: puzzle.solutionBoard)
            XCTAssertTrue(board.isValid, "\(id) 初始盘面非法")
            let proof = BruteSolver.countSolutions(board, limit: 2)
            XCTAssertEqual(proof.solutionCount, 1, id)
            XCTAssertEqual(proof.solution, solution, id)
            XCTAssertTrue(solution.isComplete, "\(id) 答案盘面不完整")

            // fast：元数据合同要求全部解出，不能使用 progressive 的两题容差。
            let fast = HumanSolver.solveFast(board, timeout: 5)
            replay(fast, from: board, solution: solution, context: "\(id) fast", checkHints: true)
            XCTAssertFalse(fast.timedOut, "\(id) fast 超时")
            XCTAssertTrue(fast.solved, "\(id) fast 必须完整解出")
            XCTAssertEqual(puzzle.difficulty, fast.difficulty, id)
            XCTAssertEqual(puzzle.maxTechnique, fast.highestTechnique?.rawValue, id)
            XCTAssertEqual(puzzle.score, fast.score, id)
            let recorded = try XCTUnwrap(puzzle.techniques, "\(id) 缺少 techniques 元数据")
            XCTAssertEqual(Set(recorded), Set(fast.techniqueCounts.keys), id)
            techniques.formUnion(fast.steps.map(\.technique))

            // progressive：独立求解和重放，最多两题确无可走步骤，不把超时当停步。
            let progressive = HumanSolver.solve(board, timeout: 5)
            let final = replay(progressive, from: board, solution: solution, context: "\(id) progressive")
            XCTAssertFalse(progressive.timedOut, "\(id) progressive 超时")
            if progressive.solved {
                solvedProgressive += 1
            } else {
                for technique in Technique.allCases {
                    XCTAssertNil(TechniqueFinder.find(technique, in: final), "\(id) 仍有 \(technique.rawValue)")
                }
            }
        }
        XCTAssertGreaterThanOrEqual(solvedProgressive, puzzles.count - 2)
        XCTAssertGreaterThanOrEqual(techniques.count, 4, "真实题盘应覆盖多种提示技巧")
    }

    func testCancelledChainAndALSFindersStopWithoutReturningEvidence() async throws {
        let fixtures = try TechniqueFixture.all()
        for technique in [Technique.xChain, .aic, .alsXZ] {
            let entry = try XCTUnwrap(fixtures.first { $0.technique == technique })
            let cancelled = await Task.detached {
                withUnsafeCurrentTask { $0?.cancel() }
                return TechniqueFinder.find(technique, in: entry.grid)?.toStep()
            }.value
            XCTAssertNil(cancelled)
            let step = try XCTUnwrap(TechniqueFinder.find(technique, in: entry.grid)?.toStep())
            XCTAssertEqual(step, entry.step)
            let cells = step.eliminations.map(\.cell)
            XCTAssertEqual(cells, Set(cells).sorted())
        }
    }

    func testFastSolverWideningAndDifficultyCeilingPreserveTrace() throws {
        let puzzle = try XCTUnwrap(loadPuzzles().first { $0.puzzleId == "hard_002_005" })
        let board = Board(string: puzzle.initialBoard)
        let full = HumanSolver.solveFast(board, timeout: 5, useBands: false)
        XCTAssertTrue(full.solved)
        XCTAssertEqual(full.difficulty, .hard)
        let order = HumanSolver.techniqueOrder
        XCTAssertEqual(order.map(\.weight), order.map(\.weight).sorted())
        let bands = order.map { Difficulty.band(forTechnique: $0) }
        XCTAssertEqual(bands, bands.sorted())
        let allowed = Set(order.filter { Difficulty.band(forTechnique: $0) <= .hard })
        for jump in [1, 3, Int.max] {
            let trace = HumanSolver.solveFast(board, allowed: allowed, timeout: 5, bandJump: jump)
            XCTAssertEqual(trace.steps, full.steps)
            XCTAssertEqual(trace.score, full.score)
            XCTAssertEqual(trace.finalBoard, full.finalBoard)
        }
        XCTAssertEqual(CandidateGrid(board: board).cand, board.candidates(addGivenDigit: false))
    }

    func testSinglesStopAtSkyscraperOnHard002005() throws {
        let puzzle = try XCTUnwrap(loadPuzzles().first { $0.puzzleId == "hard_002_005" })
        XCTAssertEqual(puzzle.maxTechnique, Technique.skyscraper.rawValue)
        let board = Board(string: puzzle.initialBoard)
        let proof = BruteSolver.countSolutions(board, limit: 2)
        XCTAssertEqual(proof.solutionCount, 1)
        let solution = try XCTUnwrap(proof.solution)
        XCTAssertEqual(solution, Board(string: puzzle.solutionBoard))
        let singles: Set<Technique> = [.nakedSingle, .hiddenSingle]
        let trace = HumanSolver.solveFast(board, allowed: singles, timeout: 5)
        XCTAssertFalse(trace.timedOut)
        XCTAssertFalse(trace.solved, "只允许两种单数技巧必须停步")
        XCTAssertFalse(trace.steps.isEmpty)
        XCTAssertTrue(trace.steps.allSatisfy { singles.contains($0.technique) })
        let final = replay(trace, from: board, solution: solution, context: puzzle.puzzleId)
        XCTAssertFalse(final.unsolvedCells().isEmpty)
        for technique in singles {
            XCTAssertNil(TechniqueFinder.find(technique, in: final), "停步时仍可执行 \(technique.rawValue)")
        }
        XCTAssertNotNil(TechniqueFinder.find(.skyscraper, in: final), "应由未开放的摩天楼继续推进")
    }

    // MARK: - 构造候选盘面的 fuzz

    func testAllFindersNeverRemoveSolutionOnRandomValidCandidateStates() {
        var rng = SudokuGenerator.RNG(seed: 0x5EED_2026)
        var checked = 0
        var fired: [Technique: Int] = [:]
        // 120 个终盘；随机挖洞并在保留“当前盘面自动候选”的前提下删去部分候选，
        // 但始终保留真解数字，因此任何合法逻辑步骤都不得删除真解候选。
        for index in 1...120 {
            let context = "seed=0x5EED_2026 #\(index)"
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
                XCTAssertNotEqual(base[c] & solutionBit, 0, context)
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
                                   "\(context) \(t.rawValue) 错误落子 R\(p.cell / 9 + 1)C\(p.cell % 9 + 1)=\(p.digit)")
                }
                for e in move.eliminations {
                    for d in SudokuConstants.digits(e.mask) {
                        XCTAssertNotEqual(Int(solved.values[e.cell]), d,
                                          "\(context) \(t.rawValue) 删除了真解候选 R\(e.cell / 9 + 1)C\(e.cell % 9 + 1) x\(d)")
                    }
                    XCTAssertEqual(grid.cand[e.cell] & e.mask, e.mask,
                                   "\(context) \(t.rawValue) 删除了不存在的候选")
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
            let context = "seed=0x51C7_2026 #\(iterations)"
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
            XCTAssertEqual(move.patternCells.count, 4, context)
            let chain = move.chain ?? []
            XCTAssertEqual(chain.count, 4, context)
            guard chain.count == 4 else { continue }
            let pincerA = chain[0].cell
            let pincerB = chain[3].cell
            for e in move.eliminations {
                // 修正后的 SKYSCRAPER 只允许删同时看见两个塔尖的格子。
                XCTAssertTrue(TechniqueFinder.sees(e.cell, pincerA) && TechniqueFinder.sees(e.cell, pincerB),
                              "\(context) SKYSCRAPER 删除格未同时看见两塔尖")
                for d in SudokuConstants.digits(e.mask) {
                    XCTAssertNotEqual(Int(solved.values[e.cell]), d,
                                      "\(context) SKYSCRAPER 删除了唯一解候选")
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
