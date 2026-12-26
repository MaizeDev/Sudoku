//
//  BruteSolver.swift
//  SudokuGame / Core
//
//  穷举计数求解器（MRV + 位掩码），用于唯一性校验、题库生成与测试向量生成。
//  注意：它不参与「人类逻辑求解」，只用于生成与验证。
//

import Foundation

public struct SolveResult: Sendable {
    public var solution: Board?
    public var solutionCount: Int   // 最多统计到 limit
    public var nodes: Int
}

public enum BruteSolver {

    /// 统计解的个数（最多到 limit）。values 非法或矛盾时返回 0 解。
    public static func countSolutions(_ board: Board, limit: Int = 2, nodeLimit: Int = 5_000_000,
                                      deadline: ContinuousClock.Instant? = nil) -> SolveResult {
        guard board.isValid else { return SolveResult(solution: nil, solutionCount: 0, nodes: 0) }
        var grid = board.values
        var rowUsed = [CellMask](repeating: 0, count: 9)
        var colUsed = [CellMask](repeating: 0, count: 9)
        var boxUsed = [CellMask](repeating: 0, count: 9)
        for cell in 0..<81 {
            let d = Int(grid[cell])
            if d != 0 {
                let m = SudokuConstants.bit(d)
                rowUsed[cell / 9] |= m
                colUsed[cell % 9] |= m
                boxUsed[SudokuConstants.boxIndex(cell)] |= m
            }
        }
        var solutions: [[UInt8]] = []
        var nodes = 0
        var aborted = false

        func dfs() {
            if aborted || solutions.count >= limit { return }
            nodes += 1
            if nodes > nodeLimit || (nodes.isMultiple(of: 128) && (Task.isCancelled || deadline.map { .now >= $0 } == true)) {
                aborted = true
                return
            }
            // MRV：选择候选最少的空格
            var bestCell = -1
            var bestMask: CellMask = 0
            var bestCount = 10
            for cell in 0..<81 where grid[cell] == 0 {
                let used = rowUsed[cell / 9] | colUsed[cell % 9] | boxUsed[SudokuConstants.boxIndex(cell)]
                let m = SudokuConstants.allDigits & ~used
                let n = m.nonzeroBitCount
                if n == 0 { return }
                if n < bestCount {
                    bestCount = n
                    bestCell = cell
                    bestMask = m
                    if n == 1 { break }
                }
            }
            if bestCell == -1 {
                solutions.append(grid)
                return
            }
            let r = bestCell / 9
            let c = bestCell % 9
            let b = SudokuConstants.boxIndex(bestCell)
            var m = bestMask
            while m != 0 {
                let bit = m & (~m &+ 1)
                m &= m - 1
                let d = SudokuConstants.digit(bit)
                grid[bestCell] = UInt8(d)
                rowUsed[r] |= bit; colUsed[c] |= bit; boxUsed[b] |= bit
                dfs()
                rowUsed[r] &= ~bit; colUsed[c] &= ~bit; boxUsed[b] &= ~bit
                grid[bestCell] = 0
                if aborted || solutions.count >= limit { return }
            }
        }
        dfs()
        // 未穷尽搜索时，即使已找到一个解，也不能认定唯一。
        if aborted { return SolveResult(solution: nil, solutionCount: 0, nodes: nodes) }
        let sol = solutions.first.map { Board(values: $0) }
        return SolveResult(solution: sol, solutionCount: solutions.count, nodes: nodes)
    }

    public static func solve(_ board: Board) -> Board? {
        // limit 1 时会提前停止，直接把首个找到的解返回即可。
        let r = countSolutions(board, limit: 1)
        guard let sol = r.solution, sol.isComplete else { return nil }
        return sol
    }

    public static func hasUniqueSolution(_ board: Board, deadline: ContinuousClock.Instant? = nil) -> Bool {
        let r = countSolutions(board, limit: 2, deadline: deadline)
        return r.solutionCount == 1 && !(r.solution?.values.contains(0) ?? true)
    }

    public static func isValidSolution(_ board: Board) -> Bool {
        board.isComplete
    }
}

// MARK: - 生成器

public enum SudokuGenerator {

    /// 确定性伪随机数发生器（SplitMix64），让生成可复现（同一种子同题）。
    public struct RNG: Sendable {
        private var state: UInt64
        public init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
        public mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
        public mutating func int(_ upperBound: Int) -> Int {
            upperBound <= 0 ? 0 : Int(next() % UInt64(upperBound))
        }
        public mutating func shuffle<T>(_ array: inout [T]) {
            guard array.count > 1 else { return }
            for i in stride(from: array.count - 1, through: 1, by: -1) {
                let j = int(i + 1)
                if i != j { array.swapAt(i, j) }
            }
        }
    }

    /// 生成一个完整合法终盘。
    public static func generateSolved(seed: UInt64) -> Board {
        var rng = RNG(seed: seed)
        var g = [UInt8](repeating: 0, count: 81)
        var rowUsed = [CellMask](repeating: 0, count: 9)
        var colUsed = [CellMask](repeating: 0, count: 9)
        var boxUsed = [CellMask](repeating: 0, count: 9)

        func fill() -> Bool {
            var best = -1
            var bestMask: CellMask = 0
            var bestCount = 10
            for cell in 0..<81 where g[cell] == 0 {
                let used = rowUsed[cell / 9] | colUsed[cell % 9] | boxUsed[SudokuConstants.boxIndex(cell)]
                let m = SudokuConstants.allDigits & ~used
                let n = m.nonzeroBitCount
                if n == 0 { return false }
                if n < bestCount { bestCount = n; best = cell; bestMask = m }
            }
            if best == -1 { return true }
            var ds = SudokuConstants.digits(bestMask)
            rng.shuffle(&ds)
            let r = best / 9, c = best % 9, b = SudokuConstants.boxIndex(best)
            for d in ds {
                let bit = SudokuConstants.bit(d)
                g[best] = UInt8(d)
                rowUsed[r] |= bit; colUsed[c] |= bit; boxUsed[b] |= bit
                if fill() { return true }
                rowUsed[r] &= ~bit; colUsed[c] &= ~bit; boxUsed[b] &= ~bit
                g[best] = 0
            }
            return false
        }
        _ = fill()
        return Board(values: g)
    }

    /// 从终盘挖洞，保证唯一解；`holes` 为目标空格数。
    public static func dig(from solution: Board, holes: Int, seed: UInt64) -> Board {
        var rng = RNG(seed: seed ^ 0xA5A5_5A5A)
        var order = Array(0..<81)
        rng.shuffle(&order)
        var puzzle = solution
        var removed = 0
        for cell in order {
            if removed >= holes { break }
            let backup = puzzle.values[cell]
            if backup == 0 { continue }
            puzzle.values[cell] = 0
            if BruteSolver.hasUniqueSolution(puzzle) {
                removed += 1
            } else {
                puzzle.values[cell] = backup
            }
        }
        return puzzle
    }

    /// 简单生成候选（唯一解），供直出题库 / 测试使用。
    public static func generatePuzzle(targetHoles: Int, seed: UInt64) -> (puzzle: Board, solution: Board) {
        let solved = generateSolved(seed: seed)
        let puzzle = dig(from: solved, holes: targetHoles, seed: seed)
        return (puzzle, solved)
    }
}
