//
//  HumanSolver.swift
//  SudokuGame / Core
//
//  人类逻辑求解器：只用已实现的逻辑技巧逐步推进，绝不猜测。
//  难度 = Σ(每步技巧权重) + 最高技巧权重；按所用最高技巧判定难度档。
//

import Foundation

public struct HumanSolution: Sendable {
    public var solved: Bool
    public var steps: [SolveStep]
    public var finalBoard: Board
    public var score: Int
    public var maxWeight: Int
    public var highestTechnique: Technique?
    public var difficulty: Difficulty
    public var elapsedMilliseconds: Double
    public var timedOut: Bool

    /// 紧凑统计：每项技巧使用次数。
    public var techniqueCounts: [String: Int] {
        var c: [String: Int] = [:]
        for s in steps { c[s.technique.rawValue, default: 0] += 1 }
        return c
    }
}

public enum HumanSolver {

    /// 将调用方的秒数安全转换为单调时钟截止时间；非正数或非有限值立即到期。
    static func deadline(start: UInt64, timeout: TimeInterval) -> UInt64 {
        guard timeout.isFinite, timeout > 0 else { return start }
        let remaining = UInt64.max - start
        let requested = timeout * 1_000_000_000
        guard requested.isFinite, requested < Double(remaining) else { return UInt64.max }
        return start + UInt64(requested)
    }

    /// 求解过程中允许使用的技巧清单（按尝试顺序，先易后难）。
    public static let techniqueOrder: [Technique] = [
        .nakedSingle, .hiddenSingle,
        .pointing, .claiming, .nakedPair, .hiddenPair, .nakedTriple, .hiddenTriple,
        .xWing, .skyscraper, .xyWing, .bugPlusOne,
        .swordfish, .xyzWing, .wWing, .simpleColoring,
        .jellyfish, .xChain, .aic, .alsXZ,
    ]

    /// 只用基础技巧（Naked/Hidden Single）求解——用于快速裁剪。
    public static func solveSinglesOnly(_ board: Board) -> Bool {
        guard board.isValid else { return false }
        var g = CandidateGrid(board: board)
        while true {
            if let m = TechniqueFinder.find(.nakedSingle, in: g) {
                for p in m.placements { g.place(p.digit, at: p.cell) }
                continue
            }
            if let m = TechniqueFinder.find(.hiddenSingle, in: g) {
                for p in m.placements { g.place(p.digit, at: p.cell) }
                continue
            }
            return g.unsolvedCells().isEmpty
        }
    }

    /// 完整人类逻辑求解。
    /// - Parameters:
    ///   - allowed: 允许使用的技巧；默认全部。
    ///   - timeout: 秒，超过后放弃（结果 timedOut = true）。
    public static func solve(_ board: Board, allowed: Set<Technique> = Set(Technique.allCases),
                             timeout: TimeInterval = 5.0, bandJump: Int = 1) -> HumanSolution {
        let start = DispatchTime.now().uptimeNanoseconds
        let deadline = Self.deadline(start: start, timeout: timeout)
        var grid = CandidateGrid(board: board)
        var steps: [SolveStep] = []
        var score = 0
        var maxWeight = 0
        var highest: Technique?
        var timedOut = false

        // 初始：如果盘面有空格候选为 0 或已填格冲突则立即失败
        if !board.isValid {
            return HumanSolution(solved: false, steps: [], finalBoard: board, score: 0, maxWeight: 0,
                                 highestTechnique: nil, difficulty: .extreme,
                                 elapsedMilliseconds: msSince(start), timedOut: false)
        }

        func finish() -> HumanSolution {
            let solved = grid.unsolvedCells().isEmpty
            let resultBoard = Board(values: grid.values)
            let diff: Difficulty
            if let h = highest {
                diff = Difficulty.band(forTechnique: h)
            } else {
                diff = .easy
            }
            return HumanSolution(solved: solved, steps: steps, finalBoard: resultBoard,
                                 score: score + maxWeight, maxWeight: maxWeight, highestTechnique: highest,
                                 difficulty: diff, elapsedMilliseconds: msSince(start), timedOut: timedOut)
        }

        // 渐进放开：从最基础的 Naked Single 开始，当前已放开范围内无任何可进展步骤时，
        // 才把「下一种」技巧加入允许范围。这样同一题不会被高阶技巧“抢先解决”，
        // 评分与难度档能反映题目真正需要的最难技巧。
        var maxIndex = -1
        var guardCount = 0
        while !grid.unsolvedCells().isEmpty {
            if DispatchTime.now().uptimeNanoseconds > deadline { timedOut = true; break }
            guardCount += 1
            if guardCount > 2000 { break }
            // 在已放开范围内寻找第一个可应用的技巧（从最简单开始）
            var applied: (index: Int, move: RawMove)?
            for i in stride(from: 0, through: maxIndex, by: 1) {
                let t = techniqueOrder[i]
                guard allowed.contains(t) else { continue }
                if let m = TechniqueFinder.find(t, in: grid) {
                    applied = (i, m)
                    break
                }
            }
            if applied == nil {
                // 放开下一种技巧（可跳过若干级：rank 越高，跳级越激进，用于生成高阶题）
                let jump = max(1, bandJump)
                var next = maxIndex + 1
                while next < techniqueOrder.count && !allowed.contains(techniqueOrder[next]) { next += 1 }
                if jump > 1 {
                    // 选择：从 maxIndex 之后第 jump 个可用技巧开始；若越界则取最后一个
                    var candidates: [Int] = []
                    for i in (maxIndex + 1)..<techniqueOrder.count where allowed.contains(techniqueOrder[i]) { candidates.append(i) }
                    if candidates.isEmpty { break }
                    next = candidates[min(candidates.count - 1, max(0, jump - 1))]
                }
                if next >= techniqueOrder.count { break }
                maxIndex = next
                continue
            }
            let idx = applied!.index
            let move = applied!.move
            // 应用 placements
            var progressed = false
            for p in move.placements {
                if grid.place(p.digit, at: p.cell) { progressed = true }
            }
            // 应用 eliminations
            var elimList: [Elimination] = []
            for e in move.eliminations {
                var mask = e.mask
                while mask != 0 {
                    let bit = mask & (~mask &+ 1)
                    mask &= mask - 1
                    if grid.eliminate(SudokuConstants.digit(bit), at: e.cell) { progressed = true }
                }
                elimList.append(Elimination(cell: e.cell, digits: SudokuConstants.digits(e.mask)))
            }
            guard progressed else { break }
            let technique = techniqueOrder[idx]
            steps.append(SolveStep(technique: technique, digit: move.digit,
                                   pattern: SolvePattern(cells: move.patternCells,
                                                         units: move.patternUnits.map { UnitLabel.label($0) }),
                                   eliminations: elimList, placements: move.placements,
                                   chain: move.chain, chainClosed: move.chainClosed,
                                   chainType: move.chainType, score: technique.weight))
            score += technique.weight
            if technique.weight > maxWeight {
                maxWeight = technique.weight
                highest = technique
            }
        }
        return finish()
    }

    private static func msSince(_ start: UInt64) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
    }
}
