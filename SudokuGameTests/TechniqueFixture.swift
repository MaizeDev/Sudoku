import Foundation
@testable import SudokuGame

/// 缓存不可变输入和 finder 证据，不缓存任何测试的可变走盘状态。
struct TechniqueFixture: Sendable {
    let index: Int
    let technique: Technique
    let grid: CandidateGrid
    let step: SolveStep
    var id: String { "technique-examples[\(index)] \(technique.rawValue)" }

    private struct Entry: Decodable {
        let technique: String
        let values: [Int]
        let fullCandidateCells: Bool
        let candidates: [String: [Int]]
    }

    private struct Invalid: Error, CustomStringConvertible {
        let description: String
        init(_ reason: String) { description = reason }
    }

    private struct File<Entry: Decodable>: Decodable {
        let schemaVersion: Int
        let entries: [Entry]
    }

    /// 两份夹具的封装相同，记录结构不同。只在单元测试包内查找。
    static func entries<Record: Decodable>(in name: String, as type: Record.Type) throws -> [Record] {
        let bundle = Bundle(for: SudokuGameTests.self)
        guard let url = bundle.url(forResource: name, withExtension: "json")
            ?? bundle.url(forResource: name, withExtension: "json", subdirectory: "Resources") else {
            throw Invalid("测试 Bundle 缺少 \(name).json")
        }
        let file = try JSONDecoder().decode(File<Record>.self, from: Data(contentsOf: url))
        guard file.schemaVersion == 1, !file.entries.isEmpty else {
            throw Invalid("\(name).json 版本不支持或 entries 为空")
        }
        return file.entries
    }

    private static let cached = Result<[TechniqueFixture], Error> {
        let name = "technique-examples"
        return try entries(in: name, as: Entry.self).enumerated().map { index, entry in
            let label = "\(name)[\(index)] \(entry.technique)"
            guard let technique = Technique(rawValue: entry.technique) else {
                throw Invalid("\(label) 未知技巧")
            }
            guard entry.values.count == 81, entry.values.allSatisfy({ (0...9).contains($0) }) else {
                throw Invalid("\(label) 需要 81 个 0–9 的格值")
            }
            let values = entry.values.map(UInt8.init)
            var masks = [CellMask](repeating: 0, count: 81)
            for (key, digits) in entry.candidates {
                guard let cell = Int(key), String(cell) == key, values.indices.contains(cell), values[cell] == 0,
                      !digits.isEmpty, digits.allSatisfy({ (1...9).contains($0) }), Set(digits).count == digits.count else {
                    throw Invalid("\(label) 格 \(key) 的索引或候选非法：\(digits)")
                }
                masks[cell] = digits.reduce(0) { $0 | SudokuConstants.bit($1) }
            }
            let grid = entry.fullCandidateCells ? CandidateGrid(board: Board(values: values))
                                                : CandidateGrid(values: values, cand: masks)
            guard let move = TechniqueFinder.find(technique, in: grid), move.technique == technique else {
                throw Invalid("\(label) finder 未命中指定技巧")
            }
            return TechniqueFixture(index: index, technique: technique, grid: grid, step: move.toStep())
        }
    }

    static func all() throws -> [TechniqueFixture] { try cached.get() }
}
