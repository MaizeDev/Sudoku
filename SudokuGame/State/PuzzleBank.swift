//
//  PuzzleBank.swift
//  SudokuGame / State
//
//  内置题库加载与选择（按难度分桶、稳定排序、每日题确定性选取）。
//

import Foundation

public struct PuzzleBank: Sendable {
    public let puzzles: [Puzzle]
    public let byDifficulty: [Difficulty: [Puzzle]]
    public let dayIndexByDate: [String: DailyIndex]

    public struct DailyIndex: Codable, Equatable, Sendable {
        public var puzzleIds: [String: String] // difficulty.rawValue -> puzzleId
    }

    public static let empty = PuzzleBank(puzzles: [], dailyIndex: [:])

    public init(puzzles: [Puzzle], dailyIndex: [String: DailyIndex] = [:]) {
        let sorted = puzzles.sorted { $0.puzzleId < $1.puzzleId }
        self.puzzles = sorted
        var buckets: [Difficulty: [Puzzle]] = [:]
        for p in sorted { buckets[p.difficulty, default: []].append(p) }
        self.byDifficulty = buckets
        self.dayIndexByDate = dailyIndex
    }

    public static func load(from bundle: Bundle = .main) -> PuzzleBank {
        guard let url = bundle.url(forResource: "puzzles", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(PuzzleBankFile.self, from: data) else {
            return .empty
        }
        return PuzzleBank(puzzles: file.entries)
    }

    public var isEmpty: Bool { puzzles.isEmpty }

    public func puzzle(id: String) -> Puzzle? {
        puzzles.first { $0.puzzleId == id }
    }

    public func pool(for difficulty: Difficulty) -> [Puzzle] {
        byDifficulty[difficulty] ?? []
    }

    /// 题库按 ID 稳定排序，每个难度分别从 001 编号，不受抽题顺序影响。
    func sourceLabel(for puzzle: Puzzle) -> String {
        let pool = pool(for: puzzle.difficulty)
        guard let index = pool.firstIndex(where: { $0.puzzleId == puzzle.puzzleId }) else {
            return "动态生成"
        }
        return String(format: "题库 #%03d", index + 1)
    }

    /// 每日挑战：优先用预生成的日程表（若有），否则用固定算法从该难度题库抽取。
    public func dailyPuzzle(dateKey: String, difficulty: Difficulty) -> Puzzle? {
        if let idx = dayIndexByDate[dateKey], let id = idx.puzzleIds[difficulty.rawValue],
           let p = puzzle(id: id) {
            return p
        }
        guard let p = DailyChallenge.puzzle(for: dateKey, difficulty: difficulty, in: puzzles) else { return nil }
        return p
    }

    /// 普通模式随机取题：同难度内按确定性种子选取，尽量避免与最近做过的重复。
    public func randomPuzzle(difficulty: Difficulty, excluding: Set<String> = [], seed: UInt64 = UInt64.random(in: 0...UInt64.max)) -> Puzzle? {
        let all = pool(for: difficulty)
        guard !all.isEmpty else { return nil }
        let fresh = all.filter { !excluding.contains($0.puzzleId) }
        let candidates = fresh.isEmpty ? all : fresh
        var rng = SudokuGenerator.RNG(seed: seed &+ 0xD1B54A32D192ED03)
        return candidates[rng.int(candidates.count)]
    }
}
