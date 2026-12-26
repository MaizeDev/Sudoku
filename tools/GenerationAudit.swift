import Foundation

/// 用固定种子复现生产生成预算；计时不包含独立的唯一性和逻辑复验。
@main
struct GenerationAudit {
    static func main() throws {
        let count = CommandLine.arguments.dropFirst().first.flatMap(Int.init) ?? 200
        precondition(count > 0)
        var verified: [Puzzle] = []
        for (index, difficulty) in Difficulty.allCases.enumerated() {
            var samples: [Double] = []
            let before = verified.count
            for i in 0..<count {
                let start = ContinuousClock.now
                let puzzle = PuzzleFactory.generate(difficulty: difficulty, seed: UInt64(20261226 + 5 * i + index),
                                                    timeout: PuzzleFactory.generationBudget)
                let elapsed = start.duration(to: .now).components
                samples.append(Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15)
                guard let puzzle else { continue }
                let board = Board(string: puzzle.initialBoard)
                let proof = BruteSolver.countSolutions(board)
                let logic = HumanSolver.solveFast(board)
                precondition(proof.solutionCount == 1 && proof.solution?.string == puzzle.solutionBoard)
                precondition(logic.solved && logic.finalBoard == proof.solution && logic.difficulty == difficulty)
                verified.append(puzzle)
            }
            samples.sort()
            func percentile(_ q: Double) -> String { String(format: "%.2f", samples[Int(ceil(Double(count) * q)) - 1]) }
            print("\(difficulty.rawValue): \(verified.count - before)/\(count) verified, fallback \(count - (verified.count - before)), P95 \(percentile(0.95)) ms, P99 \(percentile(0.99)) ms, max \(percentile(1)) ms")
        }
        if CommandLine.arguments.count > 2 {
            try JSONEncoder().encode(verified).write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
        }
    }
}
