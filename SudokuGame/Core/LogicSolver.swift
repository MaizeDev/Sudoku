//
//  LogicSolver.swift
//  SudokuGame / Core
//
//  快速人类逻辑求解器（固定优先级 + 降级），用于大批量筛选与升级生成。
//  与 HumanSolver（渐进放开）共享全部技巧识别器与评分。
//

import Foundation

public extension HumanSolver {

    /// 快速逻辑求解：始终从低到高尝试全部已启用技巧。
    /// - Parameter useBands: true 时按「当前档位」放宽，false 时每次从 0 开始。
    static func solveFast(_ board: Board, allowed: Set<Technique> = Set(Technique.allCases),
                          timeout: TimeInterval = 2.0, useBands: Bool = true, bandJump: Int = 1) -> HumanSolution {
        let start = DispatchTime.now().uptimeNanoseconds
        let deadline = Self.deadline(start: start, timeout: timeout)
        var grid = CandidateGrid(board: board)
        var steps: [SolveStep] = []
        var score = 0
        var maxWeight = 0
        var highest: Technique?
        var timedOut = false
        if !board.isValid {
            return HumanSolution(solved: false, steps: [], finalBoard: board, score: 0, maxWeight: 0,
                                 highestTechnique: nil, difficulty: .extreme,
                                 elapsedMilliseconds: 0, timedOut: false)
        }
        let order = techniqueOrder.filter { allowed.contains($0) }
        guard !order.isEmpty else {
            return HumanSolution(solved: false, steps: [], finalBoard: board, score: 0, maxWeight: 0,
                                 highestTechnique: nil, difficulty: .extreme,
                                 elapsedMilliseconds: 0, timedOut: false)
        }
        var band = 0
        var searchFrom = 0
        var loops = 0
        while grid.values.contains(0) {
            if Task.isCancelled || DispatchTime.now().uptimeNanoseconds > deadline { timedOut = true; break }
            loops += 1
            if loops > 3000 { break }
            var move: RawMove?
            var chosen: Technique?
            // 当降低到某个档位时，允许该档及以下的技巧
            let searchUpTo = useBands ? band : order.count - 1

            for i in searchFrom...searchUpTo {
                let t = order[i]
                if let m = TechniqueFinder.find(t, in: grid) {
                    move = m
                    chosen = t
                    break
                }
            }
            if Task.isCancelled { timedOut = true; break }
            if move == nil {
                // 当前档位（或全部）无可用：放宽（默认一档）
                if searchUpTo < order.count - 1 {
                    // 识别器不改变候选。只试新增的一档，不重扫同一盘面上已失败的技巧。
                    searchFrom = searchUpTo + 1
                    let jump = min(max(1, bandJump), order.count)
                    band = min(order.count - 1, band + jump)
                    continue
                }
                break
            }
            guard let m = move, let t = chosen else { break }
            var progressed = false
            for p in m.placements { if grid.place(p.digit, at: p.cell) { progressed = true } }
            var elimList: [Elimination] = []
            for e in m.eliminations {
                var mask = e.mask
                while mask != 0 {
                    let bit = mask & (~mask &+ 1)
                    mask &= mask - 1
                    if grid.eliminate(SudokuConstants.digit(bit), at: e.cell) { progressed = true }
                }
                elimList.append(Elimination(cell: e.cell, digits: SudokuConstants.digits(e.mask)))
            }
            guard progressed else { break }
            searchFrom = 0
            steps.append(SolveStep(technique: t, digit: m.digit,
                                   pattern: SolvePattern(cells: m.patternCells,
                                                         units: m.patternUnits.map { UnitLabel.label($0) }),
                                   eliminations: elimList, placements: m.placements,
                                   chain: m.chain, chainClosed: m.chainClosed,
                                   chainType: m.chainType, score: t.weight))
            score += t.weight
            if t.weight > maxWeight { maxWeight = t.weight; highest = t }
        }
        let solved = !grid.values.contains(0)
        let diff: Difficulty = highest.map { Difficulty.band(forTechnique: $0) } ?? .easy
        return HumanSolution(solved: solved, steps: steps, finalBoard: Board(values: grid.values),
                             score: score + maxWeight, maxWeight: maxWeight, highestTechnique: highest,
                             difficulty: diff,
                             elapsedMilliseconds: Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0,
                             timedOut: timedOut)
    }
}
