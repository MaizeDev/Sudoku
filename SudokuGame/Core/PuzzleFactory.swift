import Foundation

public enum PuzzleVariantEngine {
    public struct Transform: Sendable {
        public var digitMap: [UInt8]
        public var rowOrder: [Int]
        public var colOrder: [Int]
        public var transpose: Bool
    }

    public static func randomTransform(rng: inout SudokuGenerator.RNG) -> Transform {
        var digits: [UInt8] = Array(1...9).map { UInt8($0) }
        rng.shuffle(&digits)
        var digitMap = [UInt8](repeating: 0, count: 10)
        for (i, d) in digits.enumerated() { digitMap[i + 1] = d }
        var rowOrder: [Int] = []
        var bands = [0, 1, 2]; rng.shuffle(&bands)
        for b in bands {
            var rows = [b * 3, b * 3 + 1, b * 3 + 2]; rng.shuffle(&rows)
            rowOrder.append(contentsOf: rows)
        }
        var colOrder: [Int] = []
        var stacks = [0, 1, 2]; rng.shuffle(&stacks)
        for s in stacks {
            var cols = [s * 3, s * 3 + 1, s * 3 + 2]; rng.shuffle(&cols)
            colOrder.append(contentsOf: cols)
        }
        return Transform(digitMap: digitMap, rowOrder: rowOrder, colOrder: colOrder, transpose: rng.int(2) == 0)
    }

    public static func apply(_ t: Transform, to board: Board) -> Board {
        var out = [UInt8](repeating: 0, count: 81)
        for r in 0..<9 {
            for c in 0..<9 {
                var srcRow = t.rowOrder[r]
                var srcCol = t.colOrder[c]
                if t.transpose { swap(&srcRow, &srcCol) }
                let v = board.values[srcRow * 9 + srcCol]
                out[r * 9 + c] = v == 0 ? 0 : t.digitMap[Int(v)]
            }
        }
        return Board(values: out)
    }

    /// 生成同构变体并**重新评分**：唯一解不变；难度档 / 技巧分 / 最高技巧以当前求解器的实际结果为准。
    /// 若变体后的难度档与源题不同（求解器优先顺序对对称变换不敏感，可能出现），返回 nil 让调用方换一个变换重试。
    public static func variant(of puzzle: Puzzle, rng: inout SudokuGenerator.RNG, newId: String? = nil) -> Puzzle? {
        for _ in 0..<6 {
            let t = randomTransform(rng: &rng)
            let initial = apply(t, to: Board(string: puzzle.initialBoard))
            let solution = apply(t, to: Board(string: puzzle.solutionBoard))
            let hs = HumanSolver.solveFast(initial, timeout: 0.5)
            guard hs.solved, hs.finalBoard == solution, let h = hs.highestTechnique else { continue }
            guard Difficulty.band(forTechnique: h) == puzzle.difficulty else { continue }
            let techs = Array(Set(hs.steps.map { $0.technique.rawValue })).sorted()
            let id = newId ?? ("var_" + String(rng.next() & 0xFFFF_FFFF, radix: 16) + "_" + UUID().uuidString.prefix(6).lowercased())
            return Puzzle(puzzleId: id, difficulty: puzzle.difficulty, score: hs.score,
                          maxTechnique: h.rawValue, initialBoard: initial.string,
                          solutionBoard: solution.string, techniques: techs)
        }
        return nil
    }
}

/// 后台离线真·生成一道新题（唯一解 + 纯逻辑可解 + 最高技巧落在目标档）。
public enum PuzzleFactory {
    /// 同步生成入口（耗时从毫秒到数十秒不等，请放到后台任务调用）。
    /// 思路：在随机终盘上贪心挖洞得到「逻辑上最难」的最小盘，再用不同的「线索恢复顺序」批量试探，
    /// 一次终盘就能覆盖多档难度（比纯随机挖洞命中高一个数量级）。
    nonisolated public static func generate(difficulty: Difficulty, seed: UInt64, timeout: TimeInterval) -> Puzzle? {
        let start = Date()
        var rng = SudokuGenerator.RNG(seed: seed)
        while Date().timeIntervalSince(start) < timeout {
            let solved = SudokuGenerator.generateSolved(seed: rng.next())
            var order = Array(0..<81); rng.shuffle(&order)
            var minimal = solved
            for c in order {
                let backup = minimal.values[c]; minimal.values[c] = 0
                if !BruteSolver.hasUniqueSolution(minimal) { minimal.values[c] = backup }
            }
            // 恢复线索的候选顺序：先评最小盘，再按多个随机顺序加回 1..10 个线索
            func evaluate(_ q: Board) -> Puzzle? {
                let hs = HumanSolver.solveFast(q, timeout: 0.2)
                guard hs.solved, let h = hs.highestTechnique, hs.finalBoard == solved else { return nil }
                guard Difficulty.band(forTechnique: h) == difficulty else { return nil }
                let techs = Array(Set(hs.steps.map { $0.technique.rawValue })).sorted()
                let id = "gen_" + difficulty.rawValue.lowercased() + "_" + String(rng.next() & 0xFFFF_FFFF, radix: 16)
                return Puzzle(puzzleId: id, difficulty: difficulty, score: hs.score,
                              maxTechnique: h.rawValue, initialBoard: q.string,
                              solutionBoard: solved.string, techniques: techs)
            }
            if let p = evaluate(minimal) { return p }
            // 对高难度：用「在最小盘上再挖掉 1 个线索再检查唯一」制造更难的盘面
            if difficulty == .expert || difficulty == .extreme {
                let clues = (0..<81).filter { minimal.values[$0] != 0 }
                for _ in 0..<8 {
                    let c = clues[rng.int(clues.count)]
                    var q = minimal
                    q.values[c] = 0
                    guard BruteSolver.hasUniqueSolution(q) else { continue }
                    if let p = evaluate(q) { return p }
                }
            }
            let empties = order.filter { minimal.values[$0] == 0 }
            let restores = max(2, min(10, empties.count))
            for _ in 0..<3 {
                var seq = empties
                rng.shuffle(&seq)
                var q = minimal
                for add in 1...restores {
                    let c = seq[add - 1]; q.values[c] = solved.values[c]
                    if let p = evaluate(q) { return p }
                }
            }
        }
        return nil
    }
}
