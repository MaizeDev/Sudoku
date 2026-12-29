//
//  Techniques.swift
//  SudokuGame / Core
//
//  人类逻辑技巧：数据结构、技巧权重、全部 20 种技巧的识别器。
//  所有识别器只依赖候选数位掩码，不修改盘面；由 HumanSolver 决定应用顺序。
//

import Foundation

// MARK: - 对外步骤结构（PRD 04 / Swift + TS 通用协议）

public enum LinkKind: String, Codable, Sendable {
    case strong = "STRONG"
    case weak = "WEAK"
}

public struct ChainNode: Codable, Equatable, Sendable {
    public var cell: Int
    public var digit: Int
    public var linkToNext: LinkKind?

    public init(cell: Int, digit: Int, linkToNext: LinkKind? = nil) {
        self.cell = cell
        self.digit = digit
        self.linkToNext = linkToNext
    }
}

public struct Elimination: Codable, Equatable, Sendable {
    public var cell: Int
    public var digits: [Int]

    public init(cell: Int, digits: [Int]) {
        self.cell = cell
        self.digits = digits
    }
}

public struct Placement: Codable, Equatable, Sendable {
    public var cell: Int
    public var digit: Int

    public init(cell: Int, digit: Int) {
        self.cell = cell
        self.digit = digit
    }
}

public struct SolvePattern: Codable, Equatable, Sendable {
    public var cells: [Int]
    public var units: [String]

    public init(cells: [Int], units: [String] = []) {
        self.cells = cells.sorted()
        self.units = units
    }
}

public struct SolveStep: Codable, Equatable, Sendable {
    public var technique: Technique
    public var digit: Int?
    public var pattern: SolvePattern
    public var eliminations: [Elimination]
    public var placements: [Placement]
    public var chain: [ChainNode]?
    public var chainClosed: Bool?
    public var chainType: String?
    public var score: Int

    enum CodingKeys: String, CodingKey {
        case technique, digit, pattern, eliminations, placements, chain, chainClosed, chainType, score
    }

    public init(technique: Technique, digit: Int?, pattern: SolvePattern,
                eliminations: [Elimination], placements: [Placement],
                chain: [ChainNode]?, chainClosed: Bool?, chainType: String?, score: Int) {
        self.technique = technique
        self.digit = digit
        self.pattern = pattern
        self.eliminations = eliminations
        self.placements = placements
        self.chain = chain
        self.chainClosed = chainClosed
        self.chainType = chainType
        self.score = score
    }
}

// MARK: - 候选数网格（技巧识别器的输入）

public struct CandidateGrid: Equatable, Sendable {
    public var values: [UInt8]
    /// 未填格：候选位掩码；已填格：0（不使用）。
    public var cand: [CellMask]

    public init(board: Board) {
        guard board.values.count == SudokuConstants.cells else {
            self.values = [UInt8](repeating: 0, count: SudokuConstants.cells)
            self.cand = [CellMask](repeating: 0, count: SudokuConstants.cells)
            return
        }
        self.values = board.values
        let all = board.candidates()
        var c = [CellMask](repeating: 0, count: SudokuConstants.cells)
        for i in 0..<SudokuConstants.cells where values[i] == 0 { c[i] = all[i] }
        self.cand = c
    }

    public init(values: [UInt8], cand: [CellMask]) {
        self.values = values
        self.cand = cand
    }

    private var hasValidStorage: Bool {
        values.count == SudokuConstants.cells && cand.count == SudokuConstants.cells
    }

    public func isUnsolved(_ cell: Int) -> Bool {
        hasValidStorage && (0..<SudokuConstants.cells).contains(cell) && values[cell] == 0
    }

    public func unsolvedCells() -> [Int] {
        guard hasValidStorage else { return [] }
        return (0..<SudokuConstants.cells).filter { values[$0] == 0 }
    }

    /// 单元内某数字的候选位置。
    public func positions(of digit: Int, in unit: Int) -> [Int] {
        guard hasValidStorage, (1...9).contains(digit), (0..<SudokuConstants.units.count).contains(unit) else { return [] }
        let m = SudokuConstants.bit(digit)
        return SudokuConstants.units[unit].filter { values[$0] == 0 && cand[$0] & m != 0 }
    }

    /// 放置数字：返回是否成功。会清除同伴的对应候选数。
    @discardableResult
    public mutating func place(_ digit: Int, at cell: Int) -> Bool {
        guard hasValidStorage, (0..<SudokuConstants.cells).contains(cell), (1...9).contains(digit), values[cell] == 0 else { return false }
        let m = SudokuConstants.bit(digit)
        guard cand[cell] & m != 0 else { return false }
        values[cell] = UInt8(digit)
        cand[cell] = 0
        for p in SudokuConstants.peers[cell] where values[p] == 0 {
            cand[p] &= ~m
        }
        return true
    }

    /// 删除一个候选数：返回是否真的删除了。
    @discardableResult
    public mutating func eliminate(_ digit: Int, at cell: Int) -> Bool {
        guard hasValidStorage, (0..<SudokuConstants.cells).contains(cell), (1...9).contains(digit), values[cell] == 0 else { return false }
        let m = SudokuConstants.bit(digit)
        guard cand[cell] & m != 0 else { return false }
        cand[cell] &= ~m
        return true
    }

    /// 某格是否只剩一个候选数（可直接填）。
    public func singleCandidate(of cell: Int) throws -> Int? {
        guard hasValidStorage, (0..<SudokuConstants.cells).contains(cell), values[cell] == 0 else { return nil }
        let m = cand[cell]
        if m == 0 { throw SudokuError.contradiction }
        if m.nonzeroBitCount == 1 { return SudokuConstants.digit(m) }
        return nil
    }
}

public enum SudokuError: Error, Equatable {
    case contradiction
    case invalidBoard
    case timeout
}

// MARK: - 技巧枚举

public enum Technique: String, Codable, CaseIterable, Sendable {
    case nakedSingle = "NAKED_SINGLE"
    case hiddenSingle = "HIDDEN_SINGLE"
    case pointing = "POINTING"
    case claiming = "CLAIMING"
    case nakedPair = "NAKED_PAIR"
    case hiddenPair = "HIDDEN_PAIR"
    case nakedTriple = "NAKED_TRIPLE"
    case hiddenTriple = "HIDDEN_TRIPLE"
    case xWing = "X_WING"
    case skyscraper = "SKYSCRAPER"
    case xyWing = "XY_WING"
    case bugPlusOne = "BUG_PLUS_ONE"
    case swordfish = "SWORDFISH"
    case xyzWing = "XYZ_WING"
    case wWing = "W_WING"
    case simpleColoring = "SIMPLE_COLORING"
    case jellyfish = "JELLYFISH"
    case xChain = "X_CHAIN"
    case aic = "AIC"
    case alsXZ = "ALS_XZ"

    /// 初始权重（PRD 01：上线前按题库分布校准）。score = Σ step.weight + maxWeight。
    public var weight: Int {
        switch self {
        case .nakedSingle: return 10
        case .hiddenSingle: return 20
        case .pointing: return 30
        case .claiming: return 35
        case .nakedPair: return 40
        case .hiddenPair: return 45
        case .nakedTriple: return 55
        case .hiddenTriple: return 70
        case .xWing: return 80
        case .skyscraper: return 90
        case .xyWing: return 100
        case .bugPlusOne: return 120
        case .swordfish: return 180
        case .xyzWing: return 190
        case .wWing: return 200
        case .simpleColoring: return 220
        case .jellyfish: return 350
        case .xChain: return 360
        case .aic: return 400
        case .alsXZ: return 450
        }
    }

    public var displayName: String {
        switch self {
        case .nakedSingle: return "唯一余数"
        case .hiddenSingle: return "隐性唯一"
        case .pointing: return "区块摒除·宫对线"
        case .claiming: return "区块摒除·线对宫"
        case .nakedPair: return "显性数对"
        case .hiddenPair: return "隐性数对"
        case .nakedTriple: return "显性三链数"
        case .hiddenTriple: return "隐性三链数"
        case .xWing: return "X-Wing"
        case .skyscraper: return "摩天楼"
        case .xyWing: return "XY-Wing"
        case .bugPlusOne: return "BUG+1"
        case .swordfish: return "Swordfish 三阶鱼"
        case .xyzWing: return "XYZ-Wing"
        case .wWing: return "W-Wing"
        case .simpleColoring: return "单数链染色"
        case .jellyfish: return "Jellyfish 四阶鱼"
        case .xChain: return "X-Chain 强链交替"
        case .aic: return "AIC 交替推理链"
        case .alsXZ: return "ALS-XZ 锁定集"
        }
    }
}

// MARK: - 内部动作

struct RawMove {
    var technique: Technique
    var digit: Int?
    var placements: [Placement] = []
    var eliminations: [(cell: Int, mask: CellMask)] = []
    var patternCells: [Int] = []
    var patternUnits: [Int] = []
    var chain: [ChainNode]?
    var chainClosed: Bool = false
    var chainType: String?

    func toStep() -> SolveStep {
        let elims: [Elimination] = eliminations.map {
            Elimination(cell: $0.cell, digits: SudokuConstants.digits($0.mask))
        }
        let units = patternUnits.map { UnitLabel.label($0) }
        return SolveStep(technique: technique, digit: digit,
                         pattern: SolvePattern(cells: patternCells, units: units),
                         eliminations: elims, placements: placements,
                         chain: chain, chainClosed: chainClosed, chainType: chainType,
                         score: technique.weight)
    }
}

// MARK: - 技巧识别器

enum TechniqueFinder {

    static func find(_ technique: Technique, in grid: CandidateGrid) -> RawMove? {
        switch technique {
        case .nakedSingle: return nakedSingle(grid)
        case .hiddenSingle: return hiddenSingle(grid)
        case .pointing: return pointing(grid)
        case .claiming: return claiming(grid)
        case .nakedPair: return nakedSubset(grid, size: 2, technique: .nakedPair)
        case .hiddenPair: return hiddenSubset(grid, size: 2, technique: .hiddenPair)
        case .nakedTriple: return nakedSubset(grid, size: 3, technique: .nakedTriple)
        case .hiddenTriple: return hiddenSubset(grid, size: 3, technique: .hiddenTriple)
        case .xWing: return fish(grid, size: 2, technique: .xWing)
        case .skyscraper: return skyscraper(grid)
        case .xyWing: return xyWing(grid)
        case .bugPlusOne: return bugPlusOne(grid)
        case .swordfish: return fish(grid, size: 3, technique: .swordfish)
        case .xyzWing: return xyzWing(grid)
        case .wWing: return wWing(grid)
        case .simpleColoring: return simpleColoring(grid)
        case .jellyfish: return fish(grid, size: 4, technique: .jellyfish)
        case .xChain: return xChain(grid)
        case .aic: return aic(grid)
        case .alsXZ: return alsXZ(grid)
        }
    }

    // MARK: 基础技巧

    static func nakedSingle(_ g: CandidateGrid) -> RawMove? {
        for cell in 0..<81 where g.values[cell] == 0 {
            let m = g.cand[cell]
            if m.nonzeroBitCount == 1 {
                return RawMove(technique: .nakedSingle, digit: SudokuConstants.digit(m),
                               placements: [Placement(cell: cell, digit: SudokuConstants.digit(m))],
                               patternCells: [cell],
                               patternUnits: SudokuConstants.unitsOfCell[cell])
            }
            if m == 0 { return nil }
        }
        return nil
    }

    static func hiddenSingle(_ g: CandidateGrid, unitOrder: [Int] = Array(0..<27)) -> RawMove? {
        for u in unitOrder {
            for d in 1...9 {
                let pos = g.positions(of: d, in: u)
                guard pos.count == 1 else { continue }
                let cell = pos[0]
                // 裸单已在 nakedSingle 处理；这里只保留真正的隐性唯一（该格有多个候选）
                if g.cand[cell].nonzeroBitCount >= 2 {
                    return RawMove(technique: .hiddenSingle, digit: d,
                                   placements: [Placement(cell: cell, digit: d)],
                                   patternCells: [cell], patternUnits: [u])
                }
            }
        }
        return nil
    }

    static func pointing(_ g: CandidateGrid) -> RawMove? {
        // 宫 → 线：宫中某数字的所有候选都在同一行/列 → 从该行/列宫外删除
        for b in 0..<9 {
            let boxUnit = 18 + b
            for d in 1...9 {
                let bm = SudokuConstants.bit(d)
                let cells = g.positions(of: d, in: boxUnit)
                guard cells.count >= 2, cells.count <= 3 else { continue }
                var elims: [(cell: Int, mask: CellMask)] = []
                var lineUnit = -1
                let firstRow = cells[0] / 9
                let firstCol = cells[0] % 9
                let sameRow = cells.allSatisfy { $0 / 9 == firstRow }
                let sameCol = cells.allSatisfy { $0 % 9 == firstCol }
                if sameRow {
                    lineUnit = firstRow
                    elims = SudokuConstants.units[firstRow]
                        .filter { SudokuConstants.boxIndex($0) != b && g.values[$0] == 0 && g.cand[$0] & bm != 0 }
                        .map { (cell: $0, mask: bm) }
                }
                if sameCol {
                    let e = SudokuConstants.units[9 + firstCol]
                        .filter { SudokuConstants.boxIndex($0) != b && g.values[$0] == 0 && g.cand[$0] & bm != 0 }
                        .map { (cell: $0, mask: bm) }
                    if !e.isEmpty { elims = e; lineUnit = 9 + firstCol }
                }
                if !elims.isEmpty, lineUnit >= 0 {
                    return RawMove(technique: .pointing, digit: d, eliminations: elims,
                                   patternCells: cells, patternUnits: [boxUnit, lineUnit],
                                   chainType: sameRow ? "POINTING_ROW" : "POINTING_COL")
                }
            }
        }
        return nil
    }

    static func claiming(_ g: CandidateGrid) -> RawMove? {
        // 线 → 宫：一行/列中某数字的所有候选都在同一个宫里 → 从该宫线外删除
        for line in 0..<18 {
            let isRow = line < 9
            for d in 1...9 {
                let bm = SudokuConstants.bit(d)
                let cells = g.positions(of: d, in: line)
                guard cells.count >= 2, cells.count <= 3 else { continue }
                let firstBox = SudokuConstants.boxIndex(cells[0])
                guard cells.allSatisfy({ SudokuConstants.boxIndex($0) == firstBox }) else { continue }
                let boxUnit = 18 + firstBox
                let elims = SudokuConstants.units[boxUnit]
                    .filter { c in
                        let inLine = isRow ? (c / 9 == line) : (c % 9 == line - 9)
                        return !inLine && g.values[c] == 0 && g.cand[c] & bm != 0
                    }
                    .map { (cell: $0, mask: bm) }
                if !elims.isEmpty {
                    return RawMove(technique: .claiming, digit: d, eliminations: elims,
                                   patternCells: cells, patternUnits: [line, boxUnit],
                                   chainType: isRow ? "CLAIMING_ROW" : "CLAIMING_COL")
                }
            }
        }
        return nil
    }

    // MARK: 显性 / 隐性 子集

    static func nakedSubset(_ g: CandidateGrid, size: Int, technique: Technique) -> RawMove? {
        for u in 0..<27 {
            let cells = SudokuConstants.units[u].filter {
                g.values[$0] == 0 && (2...size).contains(g.cand[$0].nonzeroBitCount)
            }
            guard cells.count >= size else { continue }
            for combo in combinations(cells, size) {
                let union = combo.reduce(CellMask(0)) { $0 | g.cand[$1] }
                guard union.nonzeroBitCount == size else { continue }
                var elims: [(cell: Int, mask: CellMask)] = []
                for c in SudokuConstants.units[u] where g.values[c] == 0 && !combo.contains(c) {
                    let m = g.cand[c] & union
                    if m != 0 { elims.append((cell: c, mask: m)) }
                }
                if !elims.isEmpty {
                    return RawMove(technique: technique, digit: nil, eliminations: elims,
                                   patternCells: combo, patternUnits: [u],
                                   chainType: "NAKED_SUBSET")
                }
            }
        }
        return nil
    }

    static func hiddenSubset(_ g: CandidateGrid, size: Int, technique: Technique) -> RawMove? {
        let allDigits = Array(1...9)
        for u in 0..<27 {
            for dcombo in combinations(allDigits, size) {
                var chosen: CellMask = 0
                for d in dcombo { chosen |= SudokuConstants.bit(d) }
                // 每个被选数字都必须在该单元中确实还有 >= 2 个候选位置；
                // 若某数字已落定（0 个位置），并集数量会误导为“隐性数对”。
                var validDigits = true
                for d in dcombo {
                    let posCount = SudokuConstants.units[u].filter { g.values[$0] == 0 && g.cand[$0] & SudokuConstants.bit(d) != 0 }.count
                    if posCount < 2 { validDigits = false; break }
                }
                guard validDigits else { continue }
                let cells = SudokuConstants.units[u].filter { g.values[$0] == 0 && g.cand[$0] & chosen != 0 }
                guard cells.count == size else { continue }
                // 并集必须正好覆盖：每格至少含一个被选数字（上面已由 filter 保证）
                // 且每个被选数字不可能是单元里落定的

                // 若当前单元内没有任何可删候选，跳过（避免“空步”死循环）
                var elims: [(cell: Int, mask: CellMask)] = []
                for c in cells {
                    let extra = g.cand[c] & ~chosen
                    if extra != 0 { elims.append((cell: c, mask: extra)) }
                }
                if !elims.isEmpty {
                    return RawMove(technique: technique, digit: nil, eliminations: elims,
                                   patternCells: cells, patternUnits: [u],
                                   chainType: "HIDDEN_SUBSET")
                }
            }
        }
        return nil
    }

    // MARK: 鱼类（X-Wing / Swordfish / Jellyfish）

    static func fish(_ g: CandidateGrid, size: Int, technique: Technique) -> RawMove? {
        for d in 1...9 {
            let bm = SudokuConstants.bit(d)
            // 基准：行；覆盖：列
            for base in combinations(Array(0..<9), size) {
                var cover = Set<Int>()
                var pattern: [Int] = []
                var ok = true
                for r in base {
                    var count = 0
                    for c in 0..<9 {
                        let cell = r * 9 + c
                        if g.values[cell] == 0 && g.cand[cell] & bm != 0 {
                            count += 1
                            cover.insert(c)
                            pattern.append(cell)
                        }
                    }
                    if count < 2 || count > size { ok = false; break }
                }
                guard ok, cover.count == size else { continue }
                var elims: [(cell: Int, mask: CellMask)] = []
                for c in cover {
                    for r in 0..<9 where !base.contains(r) {
                        let cell = r * 9 + c
                        if g.values[cell] == 0 && g.cand[cell] & bm != 0 {
                            elims.append((cell: cell, mask: bm))
                        }
                    }
                }
                if !elims.isEmpty {
                    return RawMove(technique: technique, digit: d, eliminations: elims,
                                   patternCells: pattern, patternUnits: base,
                                   chainType: "FISH_ROWS")
                }
            }
            // 基准：列；覆盖：行
            for base in combinations(Array(0..<9), size) {
                var cover = Set<Int>()
                var pattern: [Int] = []
                var ok = true
                for c in base {
                    var count = 0
                    for r in 0..<9 {
                        let cell = r * 9 + c
                        if g.values[cell] == 0 && g.cand[cell] & bm != 0 {
                            count += 1
                            cover.insert(r)
                            pattern.append(cell)
                        }
                    }
                    if count < 2 || count > size { ok = false; break }
                }
                guard ok, cover.count == size else { continue }
                var elims: [(cell: Int, mask: CellMask)] = []
                for r in cover {
                    for c in 0..<9 where !base.contains(c) {
                        let cell = r * 9 + c
                        if g.values[cell] == 0 && g.cand[cell] & bm != 0 {
                            elims.append((cell: cell, mask: bm))
                        }
                    }
                }
                if !elims.isEmpty {
                    return RawMove(technique: technique, digit: d, eliminations: elims,
                                   patternCells: pattern, patternUnits: base.map { 9 + $0 },
                                   chainType: "FISH_COLS")
                }
            }
        }
        return nil
    }

    // MARK: 摩天楼

    static func skyscraper(_ g: CandidateGrid) -> RawMove? {
        for d in 1...9 {
            let bm = SudokuConstants.bit(d)
            for isRowBase in [true, false] {
                // 每条基准线中该数字恰有 2 个候选位置
                var lines: [(line: Int, cells: [Int])] = []
                for l in 0..<9 {
                    let unit = isRowBase ? l : 9 + l
                    let pos = g.positions(of: d, in: unit)
                    if pos.count == 2 { lines.append((line: l, cells: pos)) }
                }
                guard lines.count >= 2 else { continue }
                for i in 0..<lines.count {
                    for j in (i + 1)..<lines.count {
                        let a = lines[i]
                        let b = lines[j]
                        let aCross = a.cells.map { isRowBase ? $0 % 9 : $0 / 9 }
                        let bCross = b.cells.map { isRowBase ? $0 % 9 : $0 / 9 }
                        let common = Set(aCross).intersection(bCross)
                        guard common.count == 1 else { continue }
                        let shared = common.first!
                        guard let pincerA = a.cells.first(where: { (isRowBase ? $0 % 9 : $0 / 9) != shared }),
                              let pincerB = b.cells.first(where: { (isRowBase ? $0 % 9 : $0 / 9) != shared }),
                              let baseA = a.cells.first(where: { (isRowBase ? $0 % 9 : $0 / 9) == shared }),
                              let baseB = b.cells.first(where: { (isRowBase ? $0 % 9 : $0 / 9) == shared })
                        else { continue }
                        let crossA = isRowBase ? pincerA % 9 : pincerA / 9
                        let crossB = isRowBase ? pincerB % 9 : pincerB / 9
                        guard crossA != crossB else { continue } // X-Wing
                        // 结论只在「同时看见两个塔尖」的格子里成立；不能删除塔尖所在整条线
                        // 的其他候选（那里可能正是唯一解所在，也不被另一个塔尖约束）。
                        var elims: [(cell: Int, mask: CellMask)] = []
                        for cell in 0..<81 where g.values[cell] == 0 && g.cand[cell] & bm != 0 {
                            guard cell != pincerA, cell != pincerB,
                                  cell != baseA, cell != baseB,
                                  sees(cell, pincerA), sees(cell, pincerB) else { continue }
                            elims.append((cell: cell, mask: bm))
                        }
                        if !elims.isEmpty {
                            let baseUnitA = isRowBase ? a.line : 9 + a.line
                            let baseUnitB = isRowBase ? b.line : 9 + b.line
                            let chain = [
                                ChainNode(cell: pincerA, digit: d, linkToNext: .strong),
                                ChainNode(cell: baseA, digit: d, linkToNext: .weak),
                                ChainNode(cell: baseB, digit: d, linkToNext: .strong),
                                ChainNode(cell: pincerB, digit: d, linkToNext: nil),
                            ]
                            return RawMove(technique: .skyscraper, digit: d, eliminations: elims,
                                           patternCells: [pincerA, baseA, baseB, pincerB],
                                           patternUnits: [baseUnitA, baseUnitB], chain: chain,
                                           chainType: "SKYSCRAPER")
                        }
                    }
                }
            }
        }
        return nil
    }

    // MARK: XY-Wing / XYZ-Wing

    static func xyWing(_ g: CandidateGrid) -> RawMove? {
        for pivot in 0..<81 where g.values[pivot] == 0 && g.cand[pivot].nonzeroBitCount == 2 {
            let pm = g.cand[pivot]
            let bivaluePeers = SudokuConstants.peers[pivot].filter {
                g.values[$0] == 0 && g.cand[$0].nonzeroBitCount == 2 && (g.cand[$0] & pm).nonzeroBitCount == 1
            }
            guard bivaluePeers.count >= 2 else { continue }
            for i in 0..<bivaluePeers.count {
                for j in (i + 1)..<bivaluePeers.count {
                    let p1 = bivaluePeers[i]
                    let p2 = bivaluePeers[j]
                    let shared1 = g.cand[p1] & pm
                    let shared2 = g.cand[p2] & pm
                    guard shared1 != shared2 else { continue } // 必须分别与枢纽共享不同的数字
                    let z1 = g.cand[p1] & ~pm
                    let z2 = g.cand[p2] & ~pm
                    guard z1 == z2, z1.nonzeroBitCount == 1 else { continue }
                    let z = z1
                    var elims: [(cell: Int, mask: CellMask)] = []
                    for c in 0..<81 where g.values[c] == 0 && c != pivot && c != p1 && c != p2 {
                        if g.cand[c] & z != 0 && sees(c, p1) && sees(c, p2) {
                            elims.append((cell: c, mask: z))
                        }
                    }
                    if !elims.isEmpty {
                        return RawMove(technique: .xyWing, digit: SudokuConstants.digit(z),
                                       eliminations: elims, patternCells: [pivot, p1, p2],
                                       patternUnits: [], chainType: "XY_WING")
                    }
                }
            }
        }
        return nil
    }

    static func xyzWing(_ g: CandidateGrid) -> RawMove? {
        for pivot in 0..<81 where g.values[pivot] == 0 && g.cand[pivot].nonzeroBitCount == 3 {
            let pm = g.cand[pivot]
            let bivaluePeers = SudokuConstants.peers[pivot].filter {
                g.values[$0] == 0 && g.cand[$0].nonzeroBitCount == 2 && (g.cand[$0] & pm) == g.cand[$0]
            }
            guard bivaluePeers.count >= 2 else { continue }
            for i in 0..<bivaluePeers.count {
                for j in (i + 1)..<bivaluePeers.count {
                    let p1 = bivaluePeers[i]
                    let p2 = bivaluePeers[j]
                    guard (g.cand[p1] | g.cand[p2]) == pm else { continue }
                    let z = g.cand[p1] & g.cand[p2]
                    guard z.nonzeroBitCount == 1 else { continue }
                    var elims: [(cell: Int, mask: CellMask)] = []
                    for c in 0..<81 where g.values[c] == 0 && c != pivot && c != p1 && c != p2 {
                        if g.cand[c] & z != 0 && sees(c, pivot) && sees(c, p1) && sees(c, p2) {
                            elims.append((cell: c, mask: z))
                        }
                    }
                    if !elims.isEmpty {
                        return RawMove(technique: .xyzWing, digit: SudokuConstants.digit(z),
                                       eliminations: elims, patternCells: [pivot, p1, p2],
                                       patternUnits: [], chainType: "XYZ_WING")
                    }
                }
            }
        }
        return nil
    }

    static func sees(_ a: Int, _ b: Int) -> Bool {
        if a == b { return false }
        return a / 9 == b / 9 || a % 9 == b % 9 || SudokuConstants.boxIndex(a) == SudokuConstants.boxIndex(b)
    }

    // MARK: BUG+1

    static func bugPlusOne(_ g: CandidateGrid) -> RawMove? {
        var triCell = -1
        var unsolved = 0
        for c in 0..<81 where g.values[c] == 0 {
            unsolved += 1
            let n = g.cand[c].nonzeroBitCount
            if n == 2 { continue }
            if n == 3 && triCell == -1 { triCell = c } else { return nil }
        }
        guard triCell >= 0, unsolved >= 2 else { return nil }
        let tm = g.cand[triCell]
        // 对 trivalue 格的三个单元：其中一个数字出现 3 次（额外数），其余数字出现 2 次
        // 其他所有单元：每个出现的数字恰好出现 2 次
        var extra: CellMask = 0
        let triUnits = SudokuConstants.unitsOfCell[triCell]
        for u in 0..<27 {
            let triHere = triUnits.contains(u)
            for d in 1...9 {
                let bm = SudokuConstants.bit(d)
                let belongs = triHere && tm & bm != 0
                let count = SudokuConstants.units[u].filter { g.values[$0] == 0 && g.cand[$0] & bm != 0 }.count
                if count == 0 { continue }
                if belongs {
                    // 三值格所在单元里，它的三个数字各出现 2 次，额外数出现 3 次
                    if count == 3 { extra |= bm } else if count != 2 { return nil }
                } else if count != 2 {
                    return nil
                }
            }
        }
        guard extra.nonzeroBitCount == 1 else { return nil }
        let d = SudokuConstants.digit(extra)
        return RawMove(technique: .bugPlusOne, digit: d,
                       placements: [Placement(cell: triCell, digit: d)],
                       patternCells: [triCell], patternUnits: SudokuConstants.unitsOfCell[triCell],
                       chainType: "BUG_PLUS_ONE")
    }

    // MARK: W-Wing

    static func wWing(_ g: CandidateGrid) -> RawMove? {
        for d in 1...9 {
            let bm = SudokuConstants.bit(d)
            // 数字 d 的所有共轭强链
            var links: [(Int, Int)] = []
            for u in 0..<27 {
                let pos = g.positions(of: d, in: u)
                if pos.count == 2 { links.append((pos[0], pos[1])) }
            }
            guard !links.isEmpty else { continue }
            for (s1, s2) in links {
                for swap in [false, true] {
                    let a = swap ? s2 : s1
                    let b = swap ? s1 : s2
                    let as_ = SudokuConstants.peers[a].filter {
                        $0 != b && g.values[$0] == 0 && g.cand[$0].nonzeroBitCount == 2 && g.cand[$0] & bm != 0
                    }
                    let bs = SudokuConstants.peers[b].filter {
                        $0 != a && g.values[$0] == 0 && g.cand[$0].nonzeroBitCount == 2 && g.cand[$0] & bm != 0
                    }
                    for A in as_ {
                        let other = g.cand[A] & ~bm
                        guard other.nonzeroBitCount == 1 else { continue }
                        for B in bs where B != A && g.cand[B] == g.cand[A] && !sees(A, B) && A != a && B != b && A != b && B != a {
                            var elims: [(cell: Int, mask: CellMask)] = []
                            for c in 0..<81 where g.values[c] == 0 && c != A && c != B {
                                if g.cand[c] & other != 0 && sees(c, A) && sees(c, B) {
                                    elims.append((cell: c, mask: other))
                                }
                            }
                            if !elims.isEmpty {
                                let chain = [
                                    ChainNode(cell: A, digit: d, linkToNext: .weak),
                                    ChainNode(cell: a, digit: d, linkToNext: .strong),
                                    ChainNode(cell: b, digit: d, linkToNext: .weak),
                                    ChainNode(cell: B, digit: d, linkToNext: nil),
                                ]
                                return RawMove(technique: .wWing, digit: SudokuConstants.digit(other),
                                               eliminations: elims, patternCells: [A, a, b, B],
                                               patternUnits: [], chain: chain, chainType: "W_WING")
                            }
                        }
                    }
                }
            }
        }
        return nil
    }

    // MARK: 单数链染色

    static func simpleColoring(_ g: CandidateGrid) -> RawMove? {
        for d in 1...9 {
            let bm = SudokuConstants.bit(d)
            let nodes = (0..<81).filter { g.values[$0] == 0 && g.cand[$0] & bm != 0 }
            guard nodes.count > 3 else { continue }
            var adj: [Int: [Int]] = [:]
            for u in 0..<27 {
                let pos = g.positions(of: d, in: u)
                if pos.count == 2 {
                    adj[pos[0], default: []].append(pos[1])
                    adj[pos[1], default: []].append(pos[0])
                }
            }
            guard adj.count >= 2 else { continue }
            var color: [Int: Int] = [:]
            let nodeSet = Set(nodes)
            for start in nodes where color[start] == nil && adj[start] != nil {
                var queue = [start]
                color[start] = 0
                var component: [Int] = []
                var conflict = false
                var head = 0
                while head < queue.count {
                    let cur = queue[head]
                    head += 1
                    component.append(cur)
                    for nb in adj[cur] ?? [] {
                        if let c = color[nb] {
                            if c == color[cur]! { conflict = true }
                        } else {
                            color[nb] = 1 - color[cur]!
                            queue.append(nb)
                        }
                    }
                }
                if conflict || component.count < 3 { continue }
                let color0 = component.filter { color[$0] == 0 }
                let color1 = component.filter { color[$0] == 1 }
                guard !color0.isEmpty, !color1.isEmpty else { continue }
                let compSet = Set(component)
                // Rule 2：同色两格互相看见 → 该颜色全部为假
                var varyColor: [Int] = []
                for (ci, cells) in [color0, color1].enumerated() {
                    outer: for i in 0..<cells.count {
                        for j in (i + 1)..<cells.count where sees(cells[i], cells[j]) {
                            varyColor = ci == 0 ? color0 : color1
                            break outer
                        }
                    }
                    if !varyColor.isEmpty { break }
                }
                var elims: [(cell: Int, mask: CellMask)] = []
                if !varyColor.isEmpty {
                    elims = varyColor.map { (cell: $0, mask: bm) }
                } else {
                    // Rule 5：未染色格同时看见两种颜色 → 删除该候选
                    for c in nodes where !compSet.contains(c) && g.cand[c] & bm != 0 {
                        let sees0 = color0.contains { sees(c, $0) }
                        let sees1 = color1.contains { sees(c, $0) }
                        if sees0 && sees1 { elims.append((cell: c, mask: bm)) }
                    }
                    // Rule 4：未染色格与两种颜色的格子分别构成共轭（强链）→ 删除该候选
                    if elims.isEmpty {
                        for c in nodes where !compSet.contains(c) {
                            let strong0 = color0.contains { (adj[c] ?? []).contains($0) }
                            let strong1 = color1.contains { (adj[c] ?? []).contains($0) }
                            if strong0 && strong1 { elims.append((cell: c, mask: bm)) }
                        }
                    }
                }
                if !elims.isEmpty {
                    // 可视化：按颜色顺序列出路径（强链实线）
                    var chainNodes: [ChainNode] = []
                    let ordered = color0 + color1
                    for (idx, c) in ordered.enumerated() {
                        chainNodes.append(ChainNode(cell: c, digit: d,
                                                    linkToNext: idx == ordered.count - 1 ? nil : .strong))
                    }
                    return RawMove(technique: .simpleColoring, digit: d, eliminations: elims,
                                   patternCells: component, patternUnits: [], chain: chainNodes,
                                   chainType: "SIMPLE_COLORING")
                }
                // 清掉该连通分量的染色，避免影响其他分量
                for c in component { color[c] = nil }
                _ = nodeSet
            }
        }
        return nil
    }

    // MARK: 链式技巧：X-Chain / AIC

    /// 候选节点编号：cell * 9 + (digit - 1)
    @inline(__always)
    static func node(_ cell: Int, _ digit: Int) -> Int { cell * 9 + digit - 1 }
    @inline(__always)
    static func nodeCell(_ n: Int) -> Int { n / 9 }
    @inline(__always)
    static func nodeDigit(_ n: Int) -> Int { n % 9 + 1 }

    private struct ChainGraph {
        var strong: [[Int]] = Array(repeating: [], count: 729)
        var weak: [[Int]] = Array(repeating: [], count: 729)
        var exists = [Bool](repeating: false, count: 729)
        var cells: [Int] = []
        var nodeCount = 0

        init(grid g: CandidateGrid, digit fixedDigit: Int?, allowBivalueStrong: Bool) {
            for c in 0..<81 where g.values[c] == 0 {
                let m = fixedDigit != nil ? g.cand[c] & SudokuConstants.bit(fixedDigit!) : g.cand[c]
                guard m != 0 else { continue }
                for d in 1...9 where m & SudokuConstants.bit(d) != 0 {
                    exists[node(c, d)] = true
                    nodeCount += 1
                }
            }
            // 为平滑局部性，仅记录有候选的格
            cells = (0..<81).filter { g.values[$0] == 0 && g.cand[$0] != 0 }
            for c in cells {
                let m = fixedDigit != nil ? g.cand[c] & SudokuConstants.bit(fixedDigit!) : g.cand[c]
                let ds = SudokuConstants.digits(m)
                for i in 0..<ds.count {
                    for j in 0..<ds.count where i != j {
                        weak[node(c, ds[i])].append(node(c, ds[j]))
                    }
                }
            }
            for u in 0..<27 {
                for d in 1...9 {
                    if let fd = fixedDigit, fd != d { continue }
                    let bm = SudokuConstants.bit(d)
                    var pos: [Int] = []
                    for c in SudokuConstants.units[u] where g.values[c] == 0 && g.cand[c] & bm != 0 {
                        pos.append(c)
                    }
                    guard pos.count >= 2 else { continue }
                    for p in pos {
                        let a = node(p, d)
                        for q in pos where q != p { weak[a].append(node(q, d)) }
                    }
                    if pos.count == 2 {
                        let a = node(pos[0], d), b = node(pos[1], d)
                        strong[a].append(b)
                        strong[b].append(a)
                    }
                }
            }
            if allowBivalueStrong {
                for c in cells {
                    let m = g.cand[c]
                    if m.nonzeroBitCount == 2 {
                        let ds = SudokuConstants.digits(m)
                        let a = node(c, ds[0]), b = node(c, ds[1])
                        strong[a].append(b)
                        strong[b].append(a)
                    }
                }
            }
        }

        /// 两个候选节点之间是否存在弱链（同格异数，或同单元同数）。
        func weakLinked(_ a: Int, _ b: Int) -> Bool {
            if a == b || !exists[a] || !exists[b] { return false }
            let ca = nodeCell(a), cb = nodeCell(b)
            if ca == cb { return true }
            if nodeDigit(a) != nodeDigit(b) { return false }
            return sees(ca, cb)
        }
    }

    static func xChain(_ g: CandidateGrid) -> RawMove? {
        for d in 1...9 {
            let graph = ChainGraph(grid: g, digit: d, allowBivalueStrong: false)
            guard graph.nodeCount >= 4 else { continue }
            if let out = searchAlternatingChains(graph: graph, pureDigit: d, maxLinks: 9, requireDistinctDigits: false) {
                return RawMove(technique: .xChain, digit: d, eliminations: out.eliminations,
                               patternCells: out.chain.map { $0.cell },
                               patternUnits: [], chain: out.chain, chainType: "X_CHAIN")
            }
        }
        return nil
    }

    static func aic(_ g: CandidateGrid) -> RawMove? {
        let graph = ChainGraph(grid: g, digit: nil, allowBivalueStrong: true)
        guard graph.nodeCount >= 4 else { return nil }
        if let out = searchAlternatingChains(graph: graph, pureDigit: nil, maxLinks: 11, requireDistinctDigits: true) {
            let first = out.chain.first!
            let last = out.chain.last!
            let type: String
            if first.cell == last.cell {
                type = "AIC_TYPE_1"
            } else if first.digit == last.digit {
                type = "AIC_TYPE_2"
            } else {
                type = "AIC"
            }
            return RawMove(technique: .aic, digit: first.digit, eliminations: out.eliminations,
                           patternCells: out.chain.map { $0.cell }, patternUnits: [],
                           chain: out.chain, chainType: type)
        }
        return nil
    }

    private struct ChainSearchOutcome {
        var chain: [ChainNode]
        var eliminations: [(cell: Int, mask: CellMask)]
    }

    private struct PathState: Hashable {
        var node: Int
        var parity: Int // 已使用链数奇偶（0 偶 → 下一步应为强链）
    }

    /// 交替链搜索：强 → 弱 → 强 → … → 强（奇数条链）。
    /// 对弱链使用“按节点集合的广搜”（Gattai 风格）以避免指数爆炸：
    /// 状态记录 (节点, 层奇偶)，每层只保留到达该节点的最短路径。
    private static func searchAlternatingChains(
        graph: ChainGraph,
        pureDigit: Int?,
        maxLinks: Int,
        requireDistinctDigits: Bool
    ) -> ChainSearchOutcome? {
        // 预处理：把弱链做成集合视图，便于在 BFS 中做“弱链一步可达集合”
        let maxDepth = maxLinks
        for s in 0..<729 where graph.exists[s] && !graph.strong[s].isEmpty {
            // 状态节点编码：node * 2 + parity；parity=1 表示刚走完强链（奇数条链），parity=0 偶
            var parent = [Int](repeating: -1, count: 729 * 2)
            var depth = [Int](repeating: -1, count: 729 * 2)
            var queue: [Int] = []
            // 起点：0 条链（parity 0）
            parent[s * 2] = -2
            depth[s * 2] = 0
            queue.append(s * 2)
            var head = 0
            while head < queue.count {
                let state = queue[head]
                head += 1
                let u = state / 2
                let parity = state % 2
                let links = depth[state]
                // 延伸一条链
                guard links < maxDepth else { continue }
                let neighbors: [Int]
                if parity == 0 {
                    // 下一步必须强
                    neighbors = graph.strong[u]
                } else {
                    neighbors = graph.weak[u]
                }
                for v in neighbors {
                    let nextState = v * 2 + (1 - parity)
                    if parent[nextState] != -1 { continue }
                    // 不能立即回到路径上的上一个节点
                    parent[nextState] = state
                    depth[nextState] = links + 1
                    queue.append(nextState)
                }
            }
            // 从所有奇数深度（parity=1，即最后一条为强链）的终点检查删减
            for end in 0..<729 where graph.exists[end] {
                let state = end * 2 + 1
                guard parent[state] != -1 else { continue }
                let links = depth[state]
                guard links >= 3, links % 2 == 1 else { continue }
                if end == s { continue }
                if let fd = pureDigit, nodeDigit(end) != fd { continue }
                // 重建路径节点序列
                var nodes: [Int] = []
                var cur = state
                while cur != -2 && cur >= 0 {
                    let n = cur / 2
                    nodes.append(n)
                    let p = parent[cur]
                    if p == -2 { break }
                    cur = p
                }
                nodes.reverse()
                // 简单路径检查（重复节点会破坏推理；BFS 最短路径一般不会重复，这里防御）
                if Set(nodes).count != nodes.count { continue }
                if requireDistinctDigits {
                    var ds = Set<Int>()
                    for n in nodes { ds.insert(nodeDigit(n)) }
                    if ds.count <= 1 { continue }
                }
                let chainSet = Set(nodes)
                var elims: [(cell: Int, mask: CellMask)] = []
                for z in 0..<729 where graph.exists[z] && !chainSet.contains(z) {
                    if !graph.weakLinked(z, s) || !graph.weakLinked(z, end) { continue }
                    let cell = nodeCell(z)
                    let bm = SudokuConstants.bit(nodeDigit(z))
                    if let idx = elims.firstIndex(where: { $0.cell == cell }) {
                        elims[idx].mask |= bm
                    } else {
                        elims.append((cell: cell, mask: bm))
                    }
                }
                if elims.isEmpty { continue }
                var chain: [ChainNode] = []
                for idx in 0..<nodes.count {
                    let n = nodes[idx]
                    let link: LinkKind? = idx == nodes.count - 1 ? nil : (idx % 2 == 0 ? .strong : .weak)
                    chain.append(ChainNode(cell: nodeCell(n), digit: nodeDigit(n), linkToNext: link))
                }
                return ChainSearchOutcome(chain: chain, eliminations: elims)
            }
        }
        return nil
    }

    // MARK: ALS-XZ

    struct ALS {
        var cells: [Int]
        var digits: CellMask
    }

    static func alsXZ(_ g: CandidateGrid) -> RawMove? {
        // 枚举所有「单元内 n 格恰好含 n+1 种候选」的 ALS（n ≤ 4）。
        // 只收入真正的 ALS：空格、非空候选；同一格组可同时出现在多个单元，按格组去重。
        var alses: [ALS] = []
        var seen = Set<String>()
        for u in 0..<27 {
            let cells = SudokuConstants.units[u].filter { g.values[$0] == 0 && g.cand[$0] != 0 }
            guard cells.count >= 1 else { continue }
            let maxSize = min(4, cells.count)
            for size in 1...maxSize {
                for combo in combinations(cells, size) {
                    var union: CellMask = 0
                    for c in combo { union |= g.cand[c] }
                    guard union.nonzeroBitCount == size + 1 else { continue }
                    let key = combo.sorted().map(String.init).joined(separator: ",")
                    if seen.insert(key).inserted {
                        alses.append(ALS(cells: combo.sorted(), digits: union))
                    }
                }
            }
        }
        guard alses.count >= 2 else { return nil }
        // 全量比较：此前截断前 140 个会漏掉真实 ALS-XZ 并给出假“无解”。
        for i in 0..<alses.count {
            let A = alses[i]
            for j in (i + 1)..<alses.count {
                let B = alses[j]
                if !Set(A.cells).isDisjoint(with: B.cells) { continue }
                let common = A.digits & B.digits
                if common.nonzeroBitCount < 2 { continue }
                // 受限公共数字：该数字在 A 与 B 中的每个位置互相看见（全部跨组两两互见）。
                // 这等价于“在 A 中所有位置都看见 B 中所有位置”，不可放宽为只看单侧。
                var restricted: [CellMask] = []
                for bit in SudokuConstants.digits(common) {
                    let bm = SudokuConstants.bit(bit)
                    let aCells = A.cells.filter { g.cand[$0] & bm != 0 }
                    let bCells = B.cells.filter { g.cand[$0] & bm != 0 }
                    guard !aCells.isEmpty, !bCells.isEmpty else { continue }
                    var allSee = true
                    for a in aCells {
                        for b in bCells where !sees(a, b) { allSee = false }
                    }
                    if allSee { restricted.append(bm) }
                }
                guard !restricted.isEmpty else { continue }
                let rMask = restricted.reduce(0) { $0 | $1 }
                // 被排除的 Z：A、B 的公共候选数字，且不是受限数字。
                // 对每个 Z，同时看见“A 中所有 Z 位置”和“B 中所有 Z 位置”的格子可删 Z。
                for d in 1...9 {
                    let zm = SudokuConstants.bit(d)
                    if common & zm == 0 || rMask & zm != 0 { continue }
                    let aZ = A.cells.filter { g.cand[$0] & zm != 0 }
                    let bZ = B.cells.filter { g.cand[$0] & zm != 0 }
                    guard !aZ.isEmpty, !bZ.isEmpty else { continue }
                    let unionSet = Set(A.cells + B.cells)
                    var elims: [(cell: Int, mask: CellMask)] = []
                    for c in 0..<81 where g.values[c] == 0 && !unionSet.contains(c) && g.cand[c] & zm != 0 {
                        if aZ.allSatisfy({ sees(c, $0) }) && bZ.allSatisfy({ sees(c, $0) }) {
                            elims.append((cell: c, mask: zm))
                        }
                    }
                    if !elims.isEmpty {
                        return RawMove(technique: .alsXZ, digit: d, eliminations: elims,
                                       patternCells: A.cells + B.cells, patternUnits: [],
                                       chainType: "ALS_XZ")
                    }
                }
            }
        }
        return nil
    }
}

// MARK: - 组合

func combinations<T>(_ items: [T], _ k: Int) -> [[T]] {
    guard k > 0, k <= items.count else { return [] }
    if k == items.count { return [items] }
    var result: [[T]] = []
    var combo = [T]()
    combo.reserveCapacity(k)
    func dfs(_ start: Int) {
        if combo.count == k {
            result.append(combo)
            return
        }
        let need = k - combo.count
        var i = start
        while i <= items.count - need {
            combo.append(items[i])
            dfs(i + 1)
            combo.removeLast()
            i += 1
        }
    }
    dfs(0)
    return result
}
