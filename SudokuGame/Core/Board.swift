//
//  Board.swift
//  SudokuGame / Core
//
//  棋盘表示与位运算基础。零依赖、纯值类型。
//  坐标：cell = row * 9 + col；数字 d ∈ 1...9，对应位 mask = 1 << (d - 1)。
//

import Foundation

public typealias CellMask = UInt16

public enum SudokuConstants {
    public static let side = 9
    public static let cells = 81
    public static let allDigits: CellMask = 0x1FF
    public static let boxRows = 3
    public static let boxCols = 3

    /// 27 个单元：行 0...8、列 9...17、宫 18...26。
    public static let units: [[Int]] = {
        var result: [[Int]] = []
        for r in 0..<9 {
            result.append((0..<9).map { r * 9 + $0 })
        }
        for c in 0..<9 {
            result.append((0..<9).map { $0 * 9 + c })
        }
        for b in 0..<9 {
            let br = (b / 3) * 3
            let bc = (b % 3) * 3
            result.append((0..<9).map { (br + $0 / 3) * 9 + bc + $0 % 3 })
        }
        return result
    }()

    /// 每格所属的三个单元下标（行、列、宫）。
    public static let unitsOfCell: [[Int]] = (0..<81).map { cell in
        let r = cell / 9
        let c = cell % 9
        let b = (r / 3) * 3 + c / 3
        return [r, 9 + c, 18 + b]
    }

    /// 每格的 20 个同伴（同行、同列、同宫，去重且不含自己）。
    public static let peers: [[Int]] = (0..<81).map { cell in
        var set = Set<Int>()
        for u in unitsOfCell[cell] {
            for other in units[u] { set.insert(other) }
        }
        set.remove(cell)
        return set.sorted()
    }

    /// 每格的三类同伴：行、列、宫。
    public static let rowPeers: [[Int]] = peersOfKind(0)
    public static let colPeers: [[Int]] = peersOfKind(1)
    public static let boxPeers: [[Int]] = peersOfKind(2)

    private static func peersOfKind(_ kind: Int) -> [[Int]] {
        (0..<81).map { cell in
            units[unitsOfCell[cell][kind]].filter { $0 != cell }
        }
    }

    /// 两个格子是否互相「看见」（同行 / 同列 / 同宫）。
    @inline(__always)
    public static func sees(_ a: Int, _ b: Int, kind: Int) -> Bool {
        if a == b { return false }
        switch kind {
        case 0: return a / 9 == b / 9
        case 1: return a % 9 == b % 9
        default: return boxIndex(a) == boxIndex(b)
        }
    }

    @inline(__always)
    public static func boxIndex(_ cell: Int) -> Int {
        (cell / 9 / 3) * 3 + (cell % 9) / 3
    }

    @inline(__always)
    public static func row(_ cell: Int) -> Int { cell / 9 }
    @inline(__always)
    public static func col(_ cell: Int) -> Int { cell % 9 }
    @inline(__always)
    public static func bit(_ digit: Int) -> CellMask { CellMask(1) << CellMask(digit - 1) }
    @inline(__always)
    public static func digit(_ bit: CellMask) -> Int { bit.trailingZeroBitCount + 1 }
    @inline(__always)
    public static func countBits(_ mask: CellMask) -> Int { mask.nonzeroBitCount }
    @inline(__always)
    public static func digits(_ mask: CellMask) -> [Int] {
        var m = mask
        var out: [Int] = []
        while m != 0 {
            out.append(digit(m))
            m &= m - 1
        }
        return out
    }
    @inline(__always)
    public static func firstDigit(_ mask: CellMask) -> Int? {
        mask == 0 ? nil : digit(mask)
    }
}

/// 81 格盘面。0 表示空格。
public struct Board: Equatable, Hashable, Sendable {
    public var values: [UInt8]

    public init(values: [UInt8]) {
        precondition(values.count == 81)
        self.values = values
    }

    public init(string: String) {
        var v = [UInt8](repeating: 0, count: 81)
        var i = 0
        for ch in string.unicodeScalars {
            guard i < 81 else { break }
            if ch.value >= 48 && ch.value <= 57 {
                v[i] = UInt8(ch.value - 48)
                i += 1
            } else if ch.value >= 46 && ch.value <= 46 {
                // '.' 视为空格，不推进下标时也无妨——这里直接推进
                v[i] = 0
                i += 1
            }
        }
        self.values = v
    }

    public static let empty = Board(values: [UInt8](repeating: 0, count: 81))

    // values 可由调用方直接修改，构造后的长度与数字范围也需要校验。
    private var hasValidCells: Bool {
        values.count == SudokuConstants.cells && values.allSatisfy { $0 <= 9 }
    }

    /// 非法字节保留格位，用非数字标记，避免被当作有效存档。
    public var string: String {
        String(decoding: values.map { $0 <= 9 ? UInt8(ascii: "0") + $0 : UInt8(ascii: "?") }, as: UTF8.self)
    }

    public subscript(cell: Int) -> UInt8 {
        get { values[cell] }
        set { values[cell] = newValue }
    }

    /// 每格的候选数位掩码：空格为 1...9 减去同伴中已填数字；已填格为其数字本身。
    /// 长度或数字越界时所有格均无候选。
    public func candidates(addGivenDigit: Bool = true) -> [CellMask] {
        guard hasValidCells else {
            return [CellMask](repeating: 0, count: SudokuConstants.cells)
        }
        var cand = [CellMask](repeating: SudokuConstants.allDigits, count: 81)
        var rowUsed = [CellMask](repeating: 0, count: 9)
        var colUsed = [CellMask](repeating: 0, count: 9)
        var boxUsed = [CellMask](repeating: 0, count: 9)
        for cell in 0..<81 {
            let d = Int(values[cell])
            if d != 0 {
                let m = SudokuConstants.bit(d)
                rowUsed[cell / 9] |= m
                colUsed[cell % 9] |= m
                boxUsed[SudokuConstants.boxIndex(cell)] |= m
            }
        }
        for cell in 0..<81 {
            let d = Int(values[cell])
            if d != 0 {
                cand[cell] = addGivenDigit ? SudokuConstants.bit(d) : 0
            } else {
                let used = rowUsed[cell / 9] | colUsed[cell % 9] | boxUsed[SudokuConstants.boxIndex(cell)]
                cand[cell] = SudokuConstants.allDigits & ~used
            }
        }
        return cand
    }

    /// 是否无冲突（已填数字在每行/列/宫不重复）。
    public var isValid: Bool {
        guard hasValidCells else { return false }
        for u in SudokuConstants.units {
            var seen: CellMask = 0
            for cell in u {
                let d = Int(values[cell])
                if d == 0 { continue }
                let m = SudokuConstants.bit(d)
                if seen & m != 0 { return false }
                seen |= m
            }
        }
        return true
    }

    public var isComplete: Bool { values.allSatisfy { $0 != 0 } && isValid }

    public func isSolved(against solution: Board) -> Bool {
        values == solution.values
    }

    /// 盘面规范化字符串（81 位）用于去重 / 哈希。
    public var canonicalString: String { string }
}

/// 棋盘坐标辅助：把单元下标转成可读标签（R1 / C2 / B3），与 PRD 中 `pattern.units` 对应。
public enum UnitLabel {
    public static func label(_ unit: Int) -> String {
        if unit < 9 { return "R\(unit + 1)" }
        if unit < 18 { return "C\(unit - 8)" }
        return "B\(unit - 17)"
    }
}
