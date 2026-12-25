//
//  HintExplanation.swift
//  SudokuGame / Core
//
//  把 SolveStep 的真实证据翻译成可核验的中文推理。
//  设计原则：
//  - 每个技巧各自建模，不使用泛泛模板；所有数字/坐标/角色都来自本步 step；
//  - 候选数只在「盘面自动候选与 step 完全一致」或「step 本身或盘面直接可验」时点名，
//    拿不到候选就改用结构事实（共轭对、共同可见、候选并集等）陈述，不猜测；
//  - 三级共享同一套证据，但揭示程度不同：area 指观察方向与理由；technique 讲完整前提与推理；result 说清动作。
//

import Foundation

// MARK: - 公共表示

struct HintPresentation: Equatable {
    var title: String
    var lead: String
    var reasoning: [String]
    var conclusion: String
    var highlightUnits: [Int]
    var highlightCells: [Int]
}

/// 一套已核实的本步事实。
struct HintFacts {
    let step: SolveStep
    let grid: CandidateGrid?
    let technique: Technique
    let digit: Int?
    let pattern: [Int]
    let units: [Int]
    let chain: [ChainNode]

    init(step: SolveStep, grid: CandidateGrid?) {
        self.step = step
        self.grid = grid
        self.technique = step.technique
        self.digit = step.digit
        self.pattern = step.pattern.cells
        self.units = step.pattern.units.compactMap { HintFacts.unitIndex($0) }
        self.chain = step.chain ?? []
    }

    static func unitIndex(_ label: String) -> Int? {
        guard let first = label.first, let n = Int(label.dropFirst()), (1...9).contains(n) else { return nil }
        switch first {
        case "R": return n - 1
        case "C": return n + 8
        case "B": return n + 17
        default: return nil
        }
    }

    func cand(_ cell: Int) -> [Int]? {
        guard let g = grid, cell >= 0, cell < 81, g.values[cell] == 0 else { return nil }
        let m = g.cand[cell]
        return m == 0 ? nil : SudokuConstants.digits(m)
    }

    func elims(_ cell: Int) -> [Int] {
        step.eliminations.first(where: { $0.cell == cell })?.digits ?? []
    }

    func sees(_ a: Int, _ b: Int) -> Bool {
        if a == b { return false }
        return a / 9 == b / 9 || a % 9 == b % 9 || SudokuConstants.boxIndex(a) == SudokuConstants.boxIndex(b)
    }

    func relationship(_ a: Int, _ b: Int) -> String {
        if a == b { return "同一格" }
        let parts: [String] = [
            a / 9 == b / 9 ? "同行" : nil,
            a % 9 == b % 9 ? "同列" : nil,
            SudokuConstants.boxIndex(a) == SudokuConstants.boxIndex(b) ? "同宫" : nil,
        ].compactMap { $0 }
        return parts.isEmpty ? "互不可见" : parts.joined(separator: "、")
    }

    func positions(of digit: Int, in unit: Int) -> [Int]? {
        guard let g = grid, unit >= 0, unit < 27 else { return nil }
        let m = SudokuConstants.bit(digit)
        return SudokuConstants.units[unit].filter { g.values[$0] == 0 && g.cand[$0] & m != 0 }
    }

    func units(of cell: Int) -> [Int] { SudokuConstants.unitsOfCell[cell] }

    var commonPeers: [Int] {
        guard pattern.count >= 2 else { return [] }
        return (0..<81).filter { c in
            !pattern.contains(c) && pattern.allSatisfy { sees(c, $0) }
        }
    }

    // MARK: 显示文本

    static func coord(_ cell: Int) -> String { "R\(cell / 9 + 1)C\(cell % 9 + 1)" }
    static func coords(_ cells: [Int]) -> String {
        cells.map { coord($0) }.joined(separator: "、")
    }
    static func unit(_ u: Int) -> String {
        switch u {
        case 0..<9: return "第\(u + 1)行"
        case 9..<18: return "第\(u - 8)列"
        default: return "第\(u - 17)宫"
        }
    }
    static func unitLabel(_ u: Int) -> String { UnitLabel.label(u) }
    static func box(_ cell: Int) -> Int { 18 + SudokuConstants.boxIndex(cell) }
    static func digits(_ ds: [Int]) -> String { ds.map(String.init).joined(separator: "、") }
    static func digitsSet(_ ds: [Int]) -> String { ds.isEmpty ? "空集" : "{\(digits(ds))}" }
    static func sorted(_ ds: [Int]?) -> [Int] { Array(Set(ds ?? [])).sorted() }
    static func cellDigits(_ cells: [Int], _ ds: [Int]) -> String {
        cells.map { "\(coord($0)) 的 \(digits(ds))" }.joined(separator: "、")
    }

    /// 形态角色：按候选数区分（真实候选网格优先，step-only 时只做可验证的结构判断）。
    func byCandidateCount(_ count: Int) -> [Int] { pattern.filter { cand($0)?.count == count } }
    func withDigit(_ d: Int) -> [Int] { pattern.filter { cand($0)?.contains(d) == true } }

    func eliminationText() -> String {
        step.eliminations.map { e in
            "\(HintFacts.coord(e.cell)) 删除候选 \(HintFacts.digits(e.digits))"
        }.joined(separator: "；")
    }

    func placementText() -> String {
        step.placements.map { p in
            "\(HintFacts.coord(p.cell)) 填 \(p.digit)"
        }.joined(separator: "；")
    }

    func resultText() -> String {
        var parts: [String] = []
        if !step.placements.isEmpty { parts.append(placementText()) }
        if !step.eliminations.isEmpty { parts.append(eliminationText()) }
        return parts.isEmpty ? "本步没有可执行的填数或删除" : parts.joined(separator: "；") + "。"
    }
}

// MARK: - 入口与等级策略

enum HintExplanation {

    static func make(step: SolveStep, level: HintLevel, grid: CandidateGrid?) -> HintPresentation {
        let facts = HintFacts(step: step, grid: grid)
        let draft = reasoning(facts: facts, level: level)
        return compose(draft, facts: facts, level: level)
    }

    private static func compose(_ draft: (title: String, lead: String, reasoning: [String], conclusion: String),
                                facts: HintFacts, level: HintLevel) -> HintPresentation {
        // 自检：空内容不允许成为“看似完整”的提示；退回只陈述已核实的 step 事实，绝不造推理。
        var reasoning = draft.reasoning.filter { !$0.isEmpty }
        let lead = draft.lead.isEmpty ? "本步证据不足，暂不能给出可靠的口头解释。" : draft.lead
        var conclusion = draft.conclusion
        if reasoning.isEmpty {
            conclusion = facts.resultText()
            reasoning = ["本步记录的结构证据：\(structureSummary(facts))。"]
        }
        if conclusion.isEmpty { conclusion = facts.resultText() }
        let units = facts.units
        var cells = facts.pattern
        if level == .result { cells += facts.step.placements.map(\.cell) }
        cells = Array(Set(cells)).sorted()
        return HintPresentation(title: draft.title, lead: lead, reasoning: reasoning,
                                conclusion: conclusion, highlightUnits: units, highlightCells: cells)
    }

    private static func structureSummary(_ f: HintFacts) -> String {
        var parts = [f.technique.displayName]
        if let d = f.digit { parts.append("关注数字 \(d)") }
        if !f.pattern.isEmpty { parts.append("涉及 \(HintFacts.coords(f.pattern))") }
        if !f.units.isEmpty { parts.append("单元 \(f.units.map(HintFacts.unitLabel).joined(separator: "、"))") }
        return parts.joined(separator: "，")
    }

    // MARK: 标题与区域线索

    static func subsetSize(_ t: Technique) -> Int? {
        switch t {
        case .nakedPair, .hiddenPair: return 2
        case .nakedTriple, .hiddenTriple: return 3
        default: return nil
        }
    }

    static func focusUnit(_ f: HintFacts) -> Int? {
        // 基础技巧：实际能推进的单元优先。
        switch f.technique {
        case .hiddenSingle: return f.units.first ?? f.pattern.first.map { $0 / 9 }
        case .pointing: return f.units.first ?? f.pattern.first.map(HintFacts.box)
        case .claiming: return f.units.first ?? f.pattern.first.map { $0 / 9 }
        default:
            if !f.units.isEmpty { return f.units[0] }
            if let first = f.pattern.first { return f.pattern.count == 1 ? first / 9 : HintFacts.box(first) }
            return nil
        }
    }

    static func title(level: HintLevel, f: HintFacts) -> String {
        switch level {
        case .area:
            guard let u = focusUnit(f) else { return "观察线索" }
            return "观察线索 · \(HintFacts.unit(u))"
        case .technique:
            var suffix = ""
            if let d = f.digit { suffix = " · 数字 \(d)" }
            else if let u = f.units.first ?? focusUnit(f) { suffix = " · \(HintFacts.unit(u))" }
            return "\(f.technique.displayName)\(suffix)"
        case .result:
            if let p = f.step.placements.first {
                return "\(f.technique.displayName) · \(HintFacts.coord(p.cell))"
            }
            if let e = f.step.eliminations.first, let d = e.digits.first {
                let u: Int?
                if f.technique == .pointing { u = f.pattern.first.map(HintFacts.box) }
                else if f.technique == .claiming { u = f.pattern.first.map { f.step.chainType == "CLAIMING_COL" ? 9 + $0 % 9 : $0 / 9 } }
                else { u = f.units.first ?? focusUnit(f) }
                if let u { return "\(f.technique.displayName) · \(HintFacts.unit(u)) · 删 \(d)" }
            }
            return "\(f.technique.displayName) · 结论"
        }
    }

    /// 1 级：只指方向，但必须给出「为什么看这里」的实质事实；不提前说出应填的数字/应删的候选。
    static func areaReasoning(_ f: HintFacts) -> (lead: String, reasoning: [String], conclusion: String) {
        let name = f.technique.displayName
        switch f.technique {
        case .nakedSingle:
            guard let cell = f.pattern.first else { return fallbackArea(name) }
            let unitNames = f.units.isEmpty ? "同行、同列、同宫" : f.units.map(HintFacts.unit).joined(separator: "、")
            let lead = "先盯住 \(HintFacts.coord(cell))：它在周围空格里候选最少，最接近「只剩一个候选」。"
            var rs: [String] = []
            rs.append("看 \(HintFacts.coord(cell)) 的三个单元（\(unitNames)）：把 1–9 逐个与这些单元里已经填好的数字比对。")
            if let c = f.cand(cell), c.count == 1 {
                rs.append("结果是：有 8 个数字已经在它的同行、同列或同宫中出现过，被直接排除；只有 1 个数字在这些同伴里都没出现，也没有被规则排除。")
                rs.append("注意排除来源不止一处：有的数字是在行里已被占用，有的是列、有的是宫；只数某一行的空格会漏掉另外两个方向的排除。")
            } else {
                rs.append("把 1–9 逐个与它同行、同列、同宫的已填数字比对：每出现过一个数字，就划掉一个候选。当只剩 1 个没被划掉时，这一格就定了。")
            }
            return (lead, rs, "下一步：对着 \(HintFacts.coord(cell)) 的候选表独立数一遍 1–9，划掉所有已在同伴中出现的数字，看看最后剩下什么。")
        case .hiddenSingle:
            guard let cell = f.pattern.first else { return fallbackArea(name) }
            let u = f.units.first.map(HintFacts.unit) ?? "所在单元"
            let lead = "把注意力放到\(u)：那里有一个数字只剩一个落脚点，而那一格本身不一定只有它一个候选。"
            var rs: [String] = []
            rs.append("在\(u)里每个尚未落定的数字都必须出现一次。不要先数格子，改成逐个数字问：「它还能放在哪些格？」")
            if let d = f.digit, let u0 = f.units.first, let pos = f.positions(of: d, in: u0), pos.count == 1 {
                rs.append("逐个数下来，有一个数字在\(u)的候选位置只出现在 \(HintFacts.coord(cell)) 这一格；\(u)中其他空格都因为同行、同列或同宫已有这个数字而被排除了它。")
                rs.append("所以即使 \(HintFacts.coord(cell)) 自己还有别的候选，那个数字在\(u)里没有第二处可去——这就是「按数字找位置」和「按格子找数字」的差别。")
            } else {
                rs.append("若某个数字在\(u)的所有未填格里，只在 \(HintFacts.coord(cell)) 还能作为候选出现，其他格都因同区已有这个数字而被排除，那么它的落点就是这里。")
                rs.append("这跟格子自身有几个候选无关：要看的是数字的落点集合，而不是这一格候选最少。")
            }
            return (lead, rs, "下一步：沿\(u)把每个未落定数字的候选位置写出来，找出只出现一次的那个数字。")
        case .pointing:
            guard let box = f.pattern.first.map(HintFacts.box) else { return fallbackArea(name) }
            let isCol = f.step.chainType == "POINTING_COL"
            let line = isCol ? f.pattern.first.map { 9 + $0 % 9 } : f.pattern.first.map { $0 / 9 }
            let dtext = f.digit.map { "数字 \($0)" } ?? "某个数字"
            let lineText = line.map(HintFacts.unit) ?? "同一行或同一列"
            let lead = "先看\(HintFacts.unit(box))里 \(dtext) 的落点，再顺着它们排成的那条线向外看。"
            var rs: [String] = []
            if let d = f.digit, let pos = f.positions(of: d, in: box) {
                rs.append("在\(HintFacts.unit(box))中逐格检查 \(d)：候选只出现在 \(HintFacts.coords(pos)) 这 \(pos.count) 格；宫里其他格都不能放 \(d)。")
                rs.append("这 \(pos.count) 格恰好都位于\(lineText)（\(HintFacts.coords(pos)) 在同一个行/列上），没有一格伸到线外。")
            } else {
                rs.append("在\(HintFacts.unit(box))中逐格检查：某数字的所有候选只集中在 \(HintFacts.coords(f.pattern)) 这几格，而且它们同属\(lineText)。")
            }
            rs.append("宫与线的规则叠加：\(HintFacts.unit(box))必须出现 \(dtext)，它只能从这几格中选一个；由于这几格都在\(lineText)上，\(lineText)在宫内的位置必占掉一个 \(dtext) 名额，宫外的同线位置就值得怀疑。")
            return (lead, rs, "下一步：沿\(lineText)往\(HintFacts.unit(box))之外看，找找还有哪些空格保留着 \(dtext) 这个候选。")
        case .claiming:
            let isCol = f.step.chainType == "CLAIMING_COL"
            guard let line = f.pattern.first.map({ isCol ? 9 + $0 % 9 : $0 / 9 }) ?? f.units.first else { return fallbackArea(name) }
            let box = f.pattern.first.map(HintFacts.box) ?? f.units.dropFirst().first
            let boxText = box.map(HintFacts.unit) ?? "同一宫"
            let dtext = f.digit.map { "数字 \($0)" } ?? "某个数字"
            let lead = "沿\(HintFacts.unit(line))追踪 \(dtext)，把目光收在它在\(boxText)中出现的那几格。"
            var rs: [String] = []
            if let d = f.digit, let pos = f.positions(of: d, in: line) {
                rs.append("在\(HintFacts.unit(line))中逐格检查 \(d)：候选只出现在 \(HintFacts.coords(pos)) 这 \(pos.count) 格；线上其他格都不能放 \(d)。")
                rs.append("这 \(pos.count) 格全部落在\(boxText)内（\(HintFacts.coords(pos))），没有一格在该宫之外。")
            } else {
                rs.append("在\(HintFacts.unit(line))中逐格检查：某数字的候选只出现在 \(HintFacts.coords(f.pattern)) 这几格，而且全部落在\(boxText)内。")
            }
            rs.append("\(HintFacts.unit(line))必须出现 \(dtext)，它的位置全在\(boxText)里，因此\(boxText)里的这个数字已经由这条线“预定”了；宫里线外那些仍留着候选空位的格子值得检查。")
            return (lead, rs, "下一步：在\(boxText)里找出不属于\(HintFacts.unit(line))、却仍保留 \(dtext) 候选的空格。")
        case .nakedPair, .nakedTriple:
            let k = subsetSize(f.technique) ?? 2
            let unit = f.units.first.map(HintFacts.unit) ?? "某个单元"
            let cells = f.pattern
            let lead = "在\(unit)里找 \(k) 格「候选窄、合起来只覆盖 \(k) 个数字」的格子。"
            var rs: [String] = []
            rs.append("看\(unit)里这 \(k) 格：\(HintFacts.coords(cells))。")
            if cells.allSatisfy({ f.cand($0) != nil }) {
                let per = cells.map { "\(HintFacts.coord($0)) 的 \(HintFacts.digits(f.cand($0) ?? []))" }.joined(separator: "；")
                let union = HintFacts.sorted(cells.flatMap { f.cand($0) ?? [] })
                rs.append("逐格数候选：\(per)。把它们并起来：\(HintFacts.digitsSet(union))，共 \(union.count) 个不同数字。")
                if union.count == k {
                    rs.append("关键的数量关系：\(k) 个格子，恰好只覆盖 \(k) 个数字（=格数）。格子要填 \(k) 个数，这几个数字的 \(k) 个名额刚好被这几格用完，\(unit)里的其他格就不能再保留这些数字。")
                }
            } else {
                rs.append("逐格数出它们的候选并求并集：若并集恰好只有 \(k) 个数字，而格子也正好 \(k) 个，那么这几格被这几个数字锁死，\(unit)里其他格不能再含其中任何一个。")
            }
            return (lead, rs, "下一步：核对 \(HintFacts.coords(cells)) 的候选并集是否为 \(k) 个数字；若是，再找\(unit)中其他格还保留哪些这些数字作候选。")
        case .hiddenPair, .hiddenTriple:
            let k = subsetSize(f.technique) ?? 2
            let unit = f.units.first.map(HintFacts.unit) ?? "某个单元"
            let cells = f.pattern
            let lead = "在\(unit)里不要先盯候选最少的格，改盯几个数字的落脚范围。"
            var rs: [String] = []
            rs.append("看\(unit)里的 \(k) 格：\(HintFacts.coords(cells))。关键不在格子候选少，而在某些数字能放的位置少。")
            if let g = f.grid, let u = f.units.first {
                let ds = (1...9).filter { d in
                    let m = SudokuConstants.bit(d)
                    return SudokuConstants.units[u].allSatisfy { g.values[$0] != 0 || g.cand[$0] & m == 0 || cells.contains($0) }
                }
                if ds.count == k {
                    let detail = ds.map { d in "数字 \(d) 只能放在 \(HintFacts.coords(f.positions(of: d, in: u) ?? []))" }.joined(separator: "；")
                    rs.append("在\(unit)里逐个数字查它的候选位：\(detail)。这 \(k) 个数字的落点全部被关在这 \(k) 格内。")
                    rs.append("格子数等于数字数：\(k) 个数字都要在\(unit)出现一次，合计占 \(k) 个位置，正好把这 \(k) 格填满；格子里多带的候选就没有位置可去了。")
                } else {
                    rs.append("在\(unit)里逐个数字查候选位置：若恰好有 \(k) 个数字的落点都只在这 \(k) 格内（取这些数字的候选并集正好是这 \(k) 格），那么这 \(k) 格就被这几个数字独占，格内多余候选可删。")
                }
            } else {
                rs.append("在\(unit)里逐个数字查候选位置：若恰好有 \(k) 个数字的落点都只在这 \(k) 格内（取这些数字的候选并集正好是这 \(k) 格），那么这 \(k) 格就被这几个数字独占，格内多余候选可删。")
            }
            return (lead, rs, "下一步：在\(unit)逐个数字数落点，找出全部落点都被限制在 \(HintFacts.coords(cells)) 的 \(k) 个数字，再看这几格各自还带着哪些别的候选。")
        case .xWing, .swordfish, .jellyfish:
            guard let d = f.digit else { return fallbackArea(name) }
            let k = f.units.count
            let isRow = f.units.first.map { $0 < 9 } ?? true
            let baseText = isRow ? "行" : "列"
            let coverText = isRow ? "列" : "行"
            let base = f.units.map(HintFacts.unit).joined(separator: "、")
            let cover = coverLabels(f, d: d).joined(separator: "、")
            let lead = "只看数字 \(d)：\(k) 条\(baseText)里它的候选都只落在同一组 \(k) 条\(coverText)上，这就是鱼形骨架。"
            var rs: [String] = []
            rs.append("先沿数字 \(d) 的候选扫过盘面。\(base) 这几条\(baseText)很特殊：它们各自仍含 \(d) 的候选空位全部位于 \(cover) 这几条\(coverText)上。")
            if let dpos = perBasePositions(f, d: d) {
                let detail = dpos.map { "\(HintFacts.unit($0.unit))：\(HintFacts.coords($0.cells))（\($0.cells.count) 处）" }.joined(separator: "；")
                rs.append("逐条数：\(detail)。每条\(baseText)至少有 2 个候选位，却没有任何一个伸出 \(cover)。")
            } else if !f.pattern.isEmpty {
                rs.append("本步记录的数字 \(d) 的鱼形候选格：\(HintFacts.coords(f.pattern))。请在盘面核对它们按 \(baseText)分组后，每一条都只跨 \(cover) 这几条\(coverText)。")
            }
            rs.append("数量对等：\(k) 条\(baseText)各要放一个 \(d)（共 \(k) 个），全部被 \(k) 条\(coverText)接住；而每条\(coverText)也只能放一次 \(d)，总容量同为 \(k)。这组交叉线就被这 \(k) 条\(baseText)占满。")
            return (lead, rs, "下一步：在 \(cover) 这几条\(coverText)上往 \(base) 之外的\(baseText)找，看看哪里还留着 \(d) 的候选。")
        case .skyscraper:
            guard let d = f.digit else { return fallbackArea(name) }
            let isRow = f.units.first.map { $0 < 9 } ?? true
            let baseText = isRow ? "行" : "列"
            let crossText = isRow ? "列" : "行"
            let bases = f.units.map(HintFacts.unit).joined(separator: "、")
            let lead = "在 \(bases) 里各找数字 \(d) 恰好只剩两处候选的线；它们共用的那一段会搭起“楼身”。"
            var rs: [String] = []
            if let positions = perBasePositions(f, d: d), positions.count == 2 {
                let a = positions[0], b = positions[1]
                let shared = sharedCrossCells(a.cells, b.cells)
                let tops = a.cells.filter { !shared.contains($0) } + b.cells.filter { !shared.contains($0) }
                rs.append("在 \(bases) 逐条核对 \(d)：\(HintFacts.unit(a.unit)) → \(HintFacts.coords(a.cells))；\(HintFacts.unit(b.unit)) → \(HintFacts.coords(b.cells))。两线都恰好 2 处候选，不能再多也不能再少。")
                if shared.count == 2 {
                    rs.append("两线在交叉\(crossText)上各占一格：\(HintFacts.coord(shared[0])) 与 \(HintFacts.coord(shared[1])) 位于同一条\(crossText)构成楼身（不能同真）；剩下两个位置 \(HintFacts.coords(tops)) 是塔尖。")
                    rs.append("关键观察：楼身那两格位于同一条\(crossText)上，它们不可能同时取 \(d)（一个\(crossText)只能放一个 \(d)）。所以两线里“必须取 \(d)”的位置，只能是各自的另一个候选位——两个塔尖至少一个会取 \(d)。")
                } else {
                    rs.append("请核对两条线在交叉\(crossText)上的楼身与塔尖 \(HintFacts.coords(tops))。")
                }
            } else {
                rs.append("在 \(bases) 逐条核对 \(d)：两线各自恰好只有 2 处候选。本步记录的 4 个候选位是 \(HintFacts.coords(f.pattern))。")
                if f.chain.count == 4 {
                    let c = f.chain
                    rs.append("本步链结构（强弱交替）：\(HintFacts.coord(c[0].cell))(\(c[0].digit)) → 强链 → \(HintFacts.coord(c[1].cell))(\(c[1].digit)) → 弱链 → \(HintFacts.coord(c[2].cell))(\(c[2].digit)) → 强链 → \(HintFacts.coord(c[3].cell))(\(c[3].digit))。两端 \(HintFacts.coord(c[0].cell))、\(HintFacts.coord(c[3].cell)) 是塔尖，\(HintFacts.coord(c[1].cell))、\(HintFacts.coord(c[2].cell)) 是楼身。")
                } else {
                    rs.append("两线各有一个候选位落在同一条\(crossText)上（共用点，只能放一次 \(d)），它们不能同时为真；两线各自的另一个候选位称为塔尖。若共用点都不取 \(d)，两个塔尖都必须取 \(d)。")
                }
            }
            return (lead, rs, "下一步：在 \(bases) 标出 \(d) 各自的两处候选，找落在同一\(crossText)上的共用点和两个塔尖；再想哪些格子同时看见两个塔尖。")
        case .xyWing, .xyzWing:
            let isXYZ = f.technique == .xyzWing
            let lead = isXYZ
                ? "找一个有 3 个候选的「枢纽格」，再找两个双值同伴；两翼必须与枢纽互相看见，候选并集正好覆盖枢纽的三数。"
                : "找一个只有 2 个候选的「枢纽格」，再找两个和它只共享其中一个候选的双值同伴。"
            var rs: [String] = []
            if let r = wingRoles(f) {
                let pm = f.cand(r.pivot) ?? []
                let c1 = f.cand(r.p1) ?? [], c2 = f.cand(r.p2) ?? []
                let z = c1.filter { c2.contains($0) }.first
                rs.append("看这三格：枢纽 \(HintFacts.coord(r.pivot)) 候选 \(HintFacts.digitsSet(pm))；两翼 \(HintFacts.coord(r.p1)) 候选 \(HintFacts.digitsSet(c1))、\(HintFacts.coord(r.p2)) 候选 \(HintFacts.digitsSet(c2))。")
                rs.append("共见关系：枢纽与第一翼\(f.relationship(r.pivot, r.p1))、与第二翼\(f.relationship(r.pivot, r.p2))；两翼各有 2 个候选，并集\(isXYZ ? "恰好等于枢纽的三数" : "只包含枢纽的两数与同一个额外数")。")
                if let z {
                    if isXYZ {
                        rs.append("两翼共有的数字是 \(z)。把枢纽的所有可能取值排开：枢纽取第一翼与枢纽的共享数时，第一翼不能取它、只能取 \(z)；取第二翼的共享数时，第二翼只能取 \(z)；枢纽自己取 \(z) 时，枢纽自身占了 \(z)，两翼都不能再取 \(z)。")
                    } else {
                        rs.append("两翼共有的数字是 \(z)。枢纽只有两个候选，且恰好分别是两翼各自与枢纽共享的那个数；枢纽取第一翼的共享数时，第一翼不能取它、只能取 \(z)；取第二翼的共享数时，第二翼只能取 \(z)。")
                    }
                }
            } else {
                rs.append("看这三个角色 \(HintFacts.coords(f.pattern))：枢纽只含 \(isXYZ ? "3" : "2") 个候选，两个同伴各只有 2 个；先核对它们的候选与互相看见的单元。")
                rs.append("枢纽取值不同，就会分别排除一个同伴里与枢纽相同的候选，使它被迫取两翼共有的那个数字。")
            }
            return (lead, rs, "下一步：核对枢纽与两翼的候选及共见关系，找出两翼共有的“尾部数字”，再看哪些外部格同时看见两翼（XYZ 还要看见枢纽）。")
        case .bugPlusOne:
            let lead = "盘面几乎被「每格 2 候选、每个数字在每个单元成对出现」的对称性占满——唯一的例外值得看。"
            var rs: [String] = []
            rs.append("先看整体：如果每个未填格都恰好 2 个候选，并且每个数字在每个单元中出现次数都是成对的，盘面会陷入“两解互换”的僵局：任意确定一格后，其余格会被强制翻面，留下两个互补解。")
            if let cell = f.pattern.first {
                if let c = f.cand(cell) {
                    let others = f.grid?.unsolvedCells().filter { $0 != cell && f.cand($0)?.count == 2 }.count ?? 0
                    rs.append("逐格数候选：\(HintFacts.coord(cell)) 是唯一的三值格（候选 \(HintFacts.digitsSet(c))）；其余 \(others) 个未填格全部是双值格。")
                    if let g = f.grid, let d = f.digit {
                        let counts = f.units.map { u in
                            "\(HintFacts.unit(u)) 里 \(d) 出现 \(SudokuConstants.units[u].filter { g.values[$0] == 0 && g.cand[$0] & SudokuConstants.bit(d) != 0 }.count) 次"
                        }.joined(separator: "；")
                        rs.append("再数成对性：\(counts)。只有三值格里的某个候选打破了成对；如果它被拿掉，全盘会退回双值成对结构。")
                    }
                } else {
                    rs.append("逐格数候选：\(HintFacts.coord(cell)) 是唯一带 3 个候选的三值格，其余空格都只有 2 个候选。")
                }
            }
            return (lead, rs, "下一步：核对全盘是否只有一个三值格，并数每个候选数字在它所属单元里的出现次数；思考若删掉哪个候选会让全盘变回成对结构。")
        case .wWing:
            let lead = "找两个候选完全相同的双值格，再看能否用某个数字的共轭对像桥一样把它们连起来。"
            var rs: [String] = []
            let wings: [Int]
            if f.chain.count == 4 { wings = [f.chain[0].cell, f.chain[3].cell] }
            else if let r = wingRoles(f) { wings = [r.p1, r.p2] }
            else { wings = f.pattern }
            if wings.count >= 2, let z = f.digit {
                let A = wings[0], B = wings[1]
                let cA = f.cand(A) ?? [], cB = f.cand(B) ?? []
                let bridge = f.chain.first?.digit ?? cA.filter { $0 != z }.first ?? 0
                if !cA.isEmpty && !cB.isEmpty {
                    rs.append("看两个翼格 \(HintFacts.coord(A)) 与 \(HintFacts.coord(B))：候选完全相同，都是 \(HintFacts.digitsSet(cA))（双值），且彼此\(f.relationship(A, B))。")
                    rs.append("它们共同含有两个数字：桥接数 \(bridge) 与被删目标 \(z)。若某翼不取 \(bridge)，就只能取 \(z)。")
                } else {
                    rs.append("看两个翼格 \(HintFacts.coord(A)) 与 \(HintFacts.coord(B))：它们候选完全相同且各只有 2 个候选（双值），且彼此\(f.relationship(A, B))。")
                }
                if f.chain.count == 4 {
                    let a = f.chain[1].cell, b = f.chain[2].cell
                    rs.append("桥接对：\(HintFacts.coord(a)) 与 \(HintFacts.coord(b)) 同在一个单元，数字 \(bridge) 在这条单元里恰好只剩这两处候选（共轭对）。\(HintFacts.coord(A)) 看见 \(HintFacts.coord(a))，\(HintFacts.coord(B)) 看见 \(HintFacts.coord(b))。")
                    rs.append("为何两翼不能同时取 \(bridge)：若 \(HintFacts.coord(A)) 取 \(bridge)，则同区看见的 \(HintFacts.coord(a)) 不取 \(bridge)；桥的两端是共轭对，必有一真，所以 \(HintFacts.coord(b)) 取 \(bridge)；它又和同区看见的 \(HintFacts.coord(B)) 冲突，因此 \(HintFacts.coord(B)) 不取 \(bridge)。")
                } else {
                    rs.append("桥在哪里：找数字 \(bridge) 的一对共轭候选（同一单元里 \(bridge) 只剩两处），这两处分别与两个翼格相看见。共轭两端一真一假，所以两翼不可能同时取 \(bridge)。")
                }
                rs.append("所以 \(z) 必落在 \(HintFacts.coord(A)) 或 \(HintFacts.coord(B)) 中；同时看见这两翼、仍含候选 \(z) 的格子值得检查。")
            } else {
                rs.append("在盘面找双值格（恰好 2 个候选）：若两格的候选集合相同且彼此看不见，它们就是两端的“翼”。")
                rs.append("再找一个数字，它在两端各自与一个桥接格构成共轭的一端。两翼不能同时取这个数字，所以它们共有的另一个候选必落在某一翼里；同时看见两翼的格子值得检查。")
            }
            return (lead, rs, "下一步：圈出两个候选相同的双值翼格，再找某个数字的共轭对分别与两翼相看见，想清楚为何两翼不可能同时取那个数字。")
        case .simpleColoring:
            guard let d = f.digit else { return fallbackArea(name) }
            let nodes = chainDigitCells(f, d: d)
            let lead = "只看数字 \(d)，从它的候选格出发：把每条行/列/宫中恰好两处候选的格子连成共轭链，并交替染成两色。"
            var rs: [String] = []
            if !nodes.isEmpty {
                rs.append("候选位：本步数字 \(d) 的染色节点为 \(HintFacts.coords(nodes))，共 \(nodes.count) 格。")
                if let g = f.grid {
                    let colors = colorGroups(nodes, d: d, f: f, g: g)
                    if !colors.0.isEmpty && !colors.1.isEmpty {
                        rs.append("沿共轭对交替反色得到：色 A = \(HintFacts.coords(colors.0))，色 B = \(HintFacts.coords(colors.1))。")
                        if let pair = firstConflictingPair(colors.0, f: f) {
                            rs.append("冲突在色 A：\(HintFacts.coord(pair.0)) 与 \(HintFacts.coord(pair.1)) \(f.relationship(pair.0, pair.1))且同含 \(d)。若色 A 为真，这两格都会取 \(d)，同一单元出现两次 \(d)，矛盾；所以色 A 全假。")
                        } else if let pair = firstConflictingPair(colors.1, f: f) {
                            rs.append("冲突在色 B：\(HintFacts.coord(pair.0)) 与 \(HintFacts.coord(pair.1)) \(f.relationship(pair.0, pair.1))且同含 \(d)。若色 B 为真，这两格都会取 \(d)，同一单元出现两次 \(d)，矛盾；所以色 B 全假。")
                        } else if let c = f.step.eliminations.first?.cell, !nodes.contains(c) {
                            let seesA = colors.0.filter { f.sees(c, $0) }
                            let seesB = colors.1.filter { f.sees(c, $0) }
                            rs.append("未染色格 \(HintFacts.coord(c)) 还含候选 \(d)：它看见色 A 的 \(seesA.isEmpty ? "无" : HintFacts.coords(seesA))，看见色 B 的 \(seesB.isEmpty ? "无" : HintFacts.coords(seesB))。")
                            rs.append("若 \(HintFacts.coord(c)) 取 \(d)：由于两色必有一色全真，真色中与它同区的格也会取 \(d)，冲突。因此 \(HintFacts.coord(c)) 不能取 \(d)。")
                        }
                    }
                }
                rs.append("共轭链每段都是“一真一假”，所以反色的两组不可能同假；同色之间又不能同时为真。")
            } else {
                rs.append("先只看盘面里某一个数字，把它的所有候选列出来；凡是某条行/列/宫中该数字只剩 2 处候选，就把两格连成强链，并沿链交替染成两色。")
            }
            return (lead, rs, "下一步：只选一个数字，把它的共轭对逐一连线并交替涂两色；核对同色里是否出现能互相看见的一对，或某格是否同时看见两色。")
        case .alsXZ:
            let lead = "找两个几乎锁定集（ALS）：每个都由 n 个格子共享 n+1 个候选；再看它们的公共数字如何互相卡位。"
            var rs: [String] = []
            rs.append("看本步涉及的 \(f.pattern.count) 格：\(HintFacts.coords(f.pattern))。把它们拆成两个互不相交的小组，每组都带“格数比数字数少 1”的特征。")
            if let g = f.grid {
                let groups = alsGroups(in: f.pattern, grid: g)
                if groups.count >= 2 {
                let detail = groups.map { "\(HintFacts.coords($0.cells)) → 候选并集 \(HintFacts.digitsSet($0.digits))（\($0.cells.count) 格、\($0.digits.count) 数）" }.joined(separator: "；")
                rs.append("按候选并集现场枚举可得这些 ALS 候选组：\(detail)。")
                } else {
                    rs.append("逐格写下候选并集：每组必须恰好是「n 格共享 n+1 个数字」。")
                }
            } else {
                rs.append("逐格写下候选并集：每组必须恰好是「n 格共享 n+1 个数字」。")
            }
            rs.append("两组共享至少两个数字：一个作为「锁扣」——它在两组中的位置须互相看见，因而两组不能同时丢掉它；另一个是被挤出的目标。锁扣让两组的占位此消彼长，目标数就会在外部无处可去。")
            return (lead, rs, "下一步：在这 \(f.pattern.count) 格里按候选分组，找两个「n 格 n+1 数」的组并核对共享数字，再看哪些外部格同时看见两组含目标数的位置。")
        case .xChain:
            guard let d = f.digit else { return fallbackArea(name) }
            let lead = "只盯数字 \(d)，从它的一个候选出发，用「强—弱—强……」交替走一条链，看首尾能否同时“拍死”某个候选。"
            var rs: [String] = []
            if f.chain.count >= 3 {
                let nodes = f.chain.map(\.cell)
                rs.append("本步记录的数字 \(d) 候选路径：\(HintFacts.coords(nodes))，共 \(f.chain.count) 个节点、\(f.chain.count - 1) 段链接。")
                var links: [String] = []
                for i in 0..<(f.chain.count - 1) {
                    let a = f.chain[i], b = f.chain[i + 1]
                    guard let kind = a.linkToNext else { continue }
                    if kind == .strong {
                        let why = a.cell == b.cell ? "" : "；两格\(f.relationship(a.cell, b.cell))，且该单元中 \(d) 恰好只剩这两处候选 → 不能同假"
                        links.append("\(HintFacts.coord(a.cell))–\(HintFacts.coord(b.cell)) 是强链（\(why.isEmpty ? "同格异数不能同假" : String(why.dropFirst()))）")
                    } else {
                        links.append("\(HintFacts.coord(a.cell))–\(HintFacts.coord(b.cell)) 是弱链（\(f.relationship(a.cell, b.cell))，同数字不能同时为真）")
                    }
                }
                rs.append("逐段标出强弱链：" + links.joined(separator: "；") + "。")
                rs.append("沿链传播：起点若为假，第一条强链逼邻点为真；真点沿弱链压假下一点；假点再沿强链逼真下一点……奇数段后首尾至少一端为真。")
                if let e = f.step.eliminations.first {
                    let ends = (f.chain[0].cell, f.chain[f.chain.count - 1].cell)
                    let s1 = f.sees(e.cell, ends.0) ? "看见首端 \(HintFacts.coord(ends.0))" : "不直接看见首端 \(HintFacts.coord(ends.0))"
                    let s2 = f.sees(e.cell, ends.1) ? "看见尾端 \(HintFacts.coord(ends.1))" : "不直接看见尾端 \(HintFacts.coord(ends.1))"
                    rs.append("被删格 \(HintFacts.coord(e.cell))：它\(s1)、\(s2)。若它取 \(d)，会与为真的链端同区冲突；两端中必有一端为真，所以它保不住 \(d)。")
                }
            } else {
                rs.append("先找数字 \(d) 在各行/列/宫的候选：恰好两处候选的单元就是一条强链；同单元其他含 \(d) 的候选与它为弱链。")
                rs.append("任取一个候选作为起点，只沿「强→弱→强→…→强」交替延展；奇数段后首尾至少一端为真。再找同时看见首尾、仍含候选 \(d) 的格子，它取 \(d) 就会与必真的端点冲突。")
            }
            return (lead, rs, "下一步：只画数字 \(d) 的强链（单元中仅两处候选）与弱链（同数共见），走一条奇数段的交替链，再看哪个格同时看见两端。")
        case .aic:
            let lead = "沿候选节点的「强链—弱链」交替路径推理：不仅看同一个数字，也在同一格的双值候选之间做传播。"
            var rs: [String] = []
            if f.chain.count >= 3 {
                let detail = f.chain.enumerated().map { i, node -> String in
                    var t = "\(HintFacts.coord(node.cell))(\(node.digit))"
                    if let link = node.linkToNext, i < f.chain.count - 1 { t += link == .strong ? " 〔强〕" : " 〔弱〕" }
                    return t
                }.joined(separator: " → ")
                rs.append("本步 AIC 节点与链接类型：\(detail)。")
                rs.append("逐段核对：强链的端点不能同假（同单元同数字只剩这两处候选、或同格双值候选只能二选一）；弱链的端点不能同真（同格异数、或同单元同数字相看见）。")
                rs.append("把节点当真假变量：沿链交替传播，奇数条链接后首尾至少一端为真。")
                if let first = f.chain.first, let last = f.chain.last {
                    if first.cell == last.cell {
                        rs.append("本链首尾同格 \(HintFacts.coord(first.cell))：\(first.digit) 与 \(last.digit) 这两个不同候选至少一真；同格其余候选都与之冲突。")
                    } else if let e = f.step.eliminations.first {
                        let related = f.sees(e.cell, first.cell) ? "看见首端 \(HintFacts.coord(first.cell))" : (e.cell == first.cell ? "就是首端所在格" : "不直接看见首端")
                        let related2 = f.sees(e.cell, last.cell) ? "看见尾端 \(HintFacts.coord(last.cell))" : (e.cell == last.cell ? "就是尾端所在格" : "不直接看见尾端")
                        rs.append("被删格 \(HintFacts.coord(e.cell))：\(related)、\(related2)。若把被删候选当真，它透过弱链排除首端，链又迫使尾端为真，与另一端冲突。因此候选不成立。")
                    }
                }
            } else {
                rs.append("先把候选写成节点：同单元只剩两处候选的同数字连强链；同格双值候选连强链；同一格异数或同单元同数相看见连弱链。")
                rs.append("只走「强→弱→强…」奇数段的交替链；首尾至少一端为真。再找与两端都构成弱链（不能同真）的候选，它若为真会同时排除两端，矛盾，故可删。")
            }
            if let first = f.chain.first, let last = f.chain.last, first.cell == last.cell {
                return (lead, rs, "下一步：核对链首尾是否落在同一格 \(HintFacts.coord(first.cell))；若是，该格的两个端点候选至少一个为真，检查它其余候选是否都能删除。")
            }
            return (lead, rs, "下一步：把候选画成节点，标出强/弱链接，沿强弱交替走奇数段；再看不在这条链上、却同时与首尾构成弱链的候选。")
        }
    }


    struct WingRole { let pivot: Int; let p1: Int; let p2: Int }

    static func wingRoles(_ f: HintFacts) -> WingRole? {
        guard let g = f.grid, f.pattern.count == 3 else { return nil }
        let isXYZ = f.technique == .xyzWing
        let counts = f.pattern.map { g.cand[$0].nonzeroBitCount }
        let pivot: Int
        if isXYZ {
            let pivots = f.pattern.filter { g.cand[$0].nonzeroBitCount == 3 }
            guard pivots.count == 1 else { return nil }
            pivot = pivots[0]
        } else {
            guard counts.allSatisfy({ $0 == 2 }) else { return nil }
            let zMask = f.digit.map { SudokuConstants.bit($0) } ?? 0
            let candidates = f.pattern.filter { c in
                let others = f.pattern.filter { $0 != c }
                guard others.count == 2 else { return false }
                let shared = g.cand[others[0]] & g.cand[others[1]]
                let masks = g.cand[c]
                let sharedWithPivot = others.allSatisfy { o in (g.cand[o] & masks).nonzeroBitCount == 1 }
                // 两翼共有的 Z 必须在枢纽候选中，且两翼分别只与枢纽共享一个不同候选。
                let shareZ = zMask != 0 ? (shared & zMask) != 0 : shared.nonzeroBitCount == 1
                return sharedWithPivot && shareZ && (g.cand[others[0]] & masks) != (g.cand[others[1]] & masks)
            }
            // 每个候选枢纽格都可行时，优先选候选数与 Z 的归属正确的那个；两翼是「另一候选不共享」的两格。
            guard candidates.count == 1 else {
                // 兜底：任取一个，按翼格共享 Z 判定。
                let fallback = f.pattern.first { c in
                    let others = f.pattern.filter { $0 != c }
                    let shared = g.cand[others[0]] & g.cand[others[1]]
                    return zMask == 0 || (shared & zMask) != 0
                }
                guard let fb = fallback else { return nil }
                pivot = fb
                let others = f.pattern.filter { $0 != fb }
                return WingRole(pivot: fb, p1: others[0], p2: others[1])
            }
            pivot = candidates[0]
        }
        let others = f.pattern.filter { $0 != pivot }
        guard others.count == 2 else { return nil }
        let order: [Int]
        if f.technique == .wWing, let d = f.digit {
            order = others.sorted { a, b in
                let ca = g.cand[a], cb = g.cand[b]
                let ba = ca & SudokuConstants.bit(d) != 0, bb = cb & SudokuConstants.bit(d) != 0
                return ba != bb ? ba : a < b
            }
        } else {
            order = others
        }
        return WingRole(pivot: pivot, p1: order[0], p2: order[1])
    }

    static func colorGroups(_ nodes: [Int], d: Int, f: HintFacts, g: CandidateGrid) -> ([Int], [Int]) {
        var color: [Int: Int] = [:]
        let nodeSet = Set(nodes)
        func neighbors(_ c: Int) -> [Int] {
            var out: [Int] = []
            for u in SudokuConstants.unitsOfCell[c] {
                if let pos = f.positions(of: d, in: u), pos.count == 2, let other = pos.first(where: { $0 != c }), nodeSet.contains(other) { out.append(other) }
            }
            return out
        }
        for s in nodes where color[s] == nil && !neighbors(s).isEmpty {
            var q = [s]; color[s] = 0; var h = 0
            while h < q.count {
                let cur = q[h]; h += 1
                for nb in neighbors(cur) where nodeSet.contains(nb) {
                    if color[nb] == nil { color[nb] = 1 - (color[cur] ?? 0); q.append(nb) }
                }
            }
        }
        let a = nodes.filter { color[$0] == 0 }
        let b = nodes.filter { color[$0] == 1 }
        return (a, b)
    }

    private static func fallbackArea(_ name: String) -> (String, [String], String) {
        ("请把注意力放在盘面中候选结构最受限的区域，那里可能出现「\(name)」所需的结构。",
         ["当前缺少可核验的结构细节，不猜测具体数字。"],
         "下一步：检查尚未落定的数字在各行/列/宫的候选分布。")
    }

    /// 两线各自落在同一条交叉线上的格子（每线各取 1 格，共 2 格）。
    static func sharedCrossCells(_ a: [Int], _ b: [Int]) -> [Int] {
        var out: [Int] = []
        for x in a {
            for y in b where x != y {
                if x % 9 == y % 9 || x / 9 == y / 9 {
                    if !out.contains(x) { out.append(x) }
                    if !out.contains(y) { out.append(y) }
                }
            }
        }
        return out.sorted()
    }

    static func perBasePositions(_ f: HintFacts, d: Int) -> [(unit: Int, cells: [Int])]? {
        guard f.grid != nil, !f.units.isEmpty else { return nil }
        var out: [(Int, [Int])] = []
        for u in f.units {
            guard let p = f.positions(of: d, in: u), !p.isEmpty else { return nil }
            out.append((u, p))
        }
        return out
    }

    static func coverUnits(_ f: HintFacts, d: Int) -> [Int] {
        if let g = f.grid, !f.units.isEmpty {
            let isRow = f.units[0] < 9
            var cov: [Int] = []
            for c in 0..<81 where g.values[c] == 0 && g.cand[c] & SudokuConstants.bit(d) != 0 && f.units.contains { u in isRow ? c / 9 == u : c % 9 == u - 9 } {
                let cross = isRow ? c % 9 : c / 9
                let u = (isRow ? 9 : 0) + cross
                if !cov.contains(u) { cov.append(u) }
            }
            if !cov.isEmpty { cov.sort(); return cov }
        }
        let isRow = f.units.first.map { $0 < 9 } ?? true
        let cov = Set(f.pattern.map { isRow ? 9 + $0 % 9 : $0 / 9 }).sorted()
        return cov
    }

    static func coverLabels(_ f: HintFacts, d: Int) -> [String] {
        coverUnits(f, d: d).map(HintFacts.unit)
    }

    static func commonUnit(_ a: [Int], _ b: [Int]) -> Int? {
        for i in a { for j in b where i != j && a.contains(j) { } }
        return nil
    }

    static func chainDigitCells(_ f: HintFacts, d: Int) -> [Int] {
        f.chain.filter { $0.digit == d }.map(\.cell)
    }

    static func chainCellsText(_ f: HintFacts) -> String {
        guard f.chain.count >= 2 else { return "" }
        var text = ""
        for (i, node) in f.chain.enumerated() {
            text += "\(HintFacts.coord(node.cell))(\(node.digit))"
            if let link = node.linkToNext, i < f.chain.count - 1 {
                text += link == .strong ? " → 强链 → " : " → 弱链 → "
            }
        }
        return text
    }

    // MARK: 2 / 3 级：真实角色 + 前提 → 排除 → 结论

    static func reasoning(facts f: HintFacts, level: HintLevel) -> (title: String, lead: String, reasoning: [String], conclusion: String) {
        let name = f.technique.displayName
        let title = title(level: level, f: f)
        if level == .area {
            let a = areaReasoning(f)
            return (title, a.lead, a.reasoning, a.conclusion)
        }
        let resultLevel = level == .result
        let concrete = resultLevel ? f.resultText() : nil

        func wrap(_ lead: String, _ rs: [String], _ lowConclusion: String) -> (String, String, [String], String) {
            (title, lead, rs, concrete ?? lowConclusion)
        }

        /// step-only 或候选信息不全时，用共性但真实的约束说出可核验前提，避免点名具体值。
        func premiseNote(_ s: String) -> String { s }

        switch f.technique {
        case .nakedSingle:
            guard let p = f.step.placements.first ?? f.pattern.first.map({ Placement(cell: $0, digit: f.digit ?? 0) }) else {
                return wrap("本步未给出落子坐标。", ["step 未记录可用的唯一余数落点。"], "先重新检查盘面；不编造结论。")
            }
            let cell = p.cell, d = p.digit
            let unitsText = f.units.map(HintFacts.unit).joined(separator: "、")
            let lead = resultLevel ? "\(HintFacts.coord(cell)) 的候选被压缩到只剩 \(d)。"
                : "先核对 \(HintFacts.coord(cell)) 的候选，它在\(unitsText.isEmpty ? "所在行、列、宫" : unitsText)里被压得最窄。"
            var rs: [String] = []
            rs.append("看 \(HintFacts.coord(cell))：它与\(unitsText.isEmpty ? "同行、同列、同宫" : unitsText)中已填的数字冲突的数字都会被排除——1 到 9 中每一个已经出现在这些同伴里的数字都不能再放。")
            if let c = f.cand(cell), c == [d] {
                rs.append("逐一核对后，\(HintFacts.coord(cell)) 的候选只剩 \(HintFacts.digits(c))：其余数字 \(HintFacts.digitsSet((1...9).filter { $0 != d })) 都已在它的\(unitsText.isEmpty ? "行/列/宫" : unitsText)中出现，恰好排掉了 8 个。")
                rs.append("格子必须填一个仍为候选的数字；唯一剩下的候选是 \(d)，也就是结论。")
            } else if level == .technique {
                rs.append("把 1–9 每个数字都与 \(HintFacts.coord(cell)) 的同行、同列、同宫已填数字逐项比对，只会剩下 1 个数字没有冲突；这一格的候选数恰好为 1。")
            }
            let low = resultLevel ? "" : "下一步：独立数出 \(HintFacts.coord(cell)) 还剩哪个候选；确认只剩唯一一个后再填。"
            if resultLevel && rs.isEmpty { rs.append("本步的技术结论：\(HintFacts.coord(cell)) 仅剩候选 \(d)。") }
            return wrap(lead, rs, low)
        case .hiddenSingle:
            guard let p = f.step.placements.first else {
                return wrap("本步未给出隐性唯一落点。", ["step 未记录可用的隐性唯一。"], "继续检查各单元的候选分布。")
            }
            let cell = p.cell, d = p.digit
            let u = f.units.first.map(HintFacts.unit) ?? "所在单元"
            let lead = resultLevel ? "在\(u)里，数字 \(d) 的唯一落脚点是 \(HintFacts.coord(cell))。"
                : "在\(u)里，数字 \(d) 的候选位置非常受限，值得沿这个数字往下追踪。"
            var rs: [String] = []
            rs.append("前提：\(u)必须出现 1–9 各一次，所以尚未落定的数字 \(d) 在\(u)中一定有一个落点。")
            if let g = f.grid, let uIdx = f.units.first, let pos = f.positions(of: d, in: uIdx), pos == [cell] {
                let filled = SudokuConstants.units[uIdx].filter { g.values[$0] != 0 }.count
                let others = SudokuConstants.units[uIdx].filter { g.values[$0] == 0 && $0 != cell }.count
                if others > 0 {
                    rs.append("检查 \(d) 在\(u)的所有未填格：\(u)已填 \(filled) 格、另有 \(others) 个空格，其中除 \(HintFacts.coord(cell)) 外的其余空格都不能再放 \(d)——它们各自与已填的 \(d) 同行、同列或同宫。")
                } else {
                    rs.append("\(u)已有 \(filled) 格填入数字，只剩 \(HintFacts.coord(cell)) 这 1 个空格；所有其他位置都已经落定，不再有空位。")
                }
                rs.append("候选 \(d) 在\(u)中恰好只出现于 \(HintFacts.coord(cell)) 这一处；没有第二个空位能承接 \(d)。")
            } else {
                rs.append("沿\(u)的 9 个格子逐一看 \(d) 是否仍是候选：只有一个未填格还与 \(d) 兼容；其他格子都因同伴里已有 \(d) 而被排除。")
            }
            rs.append("即使 \(HintFacts.coord(cell)) 本身还有别的候选，\(u)的「每数一次」要求让 \(d) 没有第二个位置可去，所以 \(d) 只能放这一格。")
            return wrap(lead, rs, resultLevel ? "" : "下一步：沿\(u)检查数字 \(d) 的候选分布；如果只有一格能放它，就无需等待该格其它候选先被删掉。")
        case .pointing:
            guard let d = f.digit else { return wrap("本步未给出区块数字。", ["step 缺少数字证据。"], "继续检查区块。") }
            let isColP = f.step.chainType == "POINTING_COL"
            let box = f.pattern.first.map(HintFacts.box) ?? f.units.first ?? 18
            let line = isColP ? f.pattern.first.map { 9 + $0 % 9 } : f.pattern.first.map { $0 / 9 }
            let boxText = HintFacts.unit(box)
            let lineText = line.map(HintFacts.unit) ?? "同一行或列"
            let cells = f.grid != nil ? (f.positions(of: d, in: box) ?? f.pattern) : f.pattern
            let lead = resultLevel ? "\(boxText)里 \(d) 被锁在\(lineText)上，因此\(lineText)宫外的 \(d) 可以删除。"
                : "\(boxText)里 \(d) 的候选全部挤在\(lineText)上；把宫和线的关系摆出来，就能看出排除范围。"
            var rs: [String] = []
            rs.append("前提一：\(boxText)必须有 \(d)。在 \(boxText) 中逐个检查空格，只有 \(HintFacts.coords(cells)) 还可能是 \(d) 的落点（共 \(cells.count) 格）。")
            if f.grid != nil {
                rs.append("前提二：这 \(cells.count) 格全部位于\(lineText)上（\(cells.map(HintFacts.coord).joined(separator: "、"))），没有一个落在\(lineText)之外。")
            } else {
                rs.append("前提二：这 \(cells.count) 格都同属\(lineText)且都在\(boxText)里，它们构成一个指向线外的“区块”。")
            }
            rs.append("推理：\(boxText)需要 \(d)，而 \(d) 只能从这 \(cells.count) 格中选一个放下；无论选哪一个，都落在\(lineText)上并占掉这条线的一个 \(d) 名额。")
            let outs = f.step.eliminations.filter { !f.sees($0.cell, cells.first ?? 0) || true }
            _ = outs
            if !f.step.eliminations.isEmpty {
                rs.append("结论：\(lineText)宫外的格子不能再放 \(d)——它们不是\(boxText)里这 \(cells.count) 格之一，却想占用\(lineText)的同一个 \(d) 名额，会与该区块对撞。")
            } else {
                rs.append("结论：检查\(lineText)上\(boxText)以外的空格；它们若含候选 \(d)，该候选都可以删。")
            }
            return wrap(lead, rs, resultLevel ? "" : "下一步：在\(boxText)核对 \(d) 的候选位置，再看它们是否全落在同一条\(lineText)上；然后找\(lineText)宫外仍保留 \(d) 的格子。")
        case .claiming:
            guard let d = f.digit else { return wrap("本步未给出区块数字。", ["step 缺少数字证据。"], "继续检查区块。") }
            let isColC = f.step.chainType == "CLAIMING_COL"
            let line = f.pattern.first.map { isColC ? 9 + $0 % 9 : $0 / 9 }
            let box = f.pattern.first.map(HintFacts.box) ?? f.units.dropFirst().first ?? 18
            let lineText = line.map(HintFacts.unit) ?? "同一行或列"
            let boxText = HintFacts.unit(box)
            let cells = f.grid != nil && line != nil ? (f.positions(of: d, in: line!) ?? f.pattern) : f.pattern
            let lead = resultLevel ? "\(lineText)里 \(d) 的候选被收进\(boxText)，于是\(boxText)内线外的 \(d) 都可删。"
                : "\(lineText)里 \(d) 的所有候选都在\(boxText)内；看清「线绑定的宫名额」，就能找到宫内的排除对象。"
            var rs: [String] = []
            rs.append("前提一：\(lineText)必须出现数字 \(d)。在这条线上逐个检查空格，\(d) 的候选只在 \(HintFacts.coords(cells)) 中出现（共 \(cells.count) 格）。")
            rs.append("前提二：这 \(cells.count) 格全部属于\(boxText)（宫 \(HintFacts.unitLabel(box))）。也就是说\(lineText)上的 \(d) 无论落在哪，都一定会落进\(boxText)。")
            rs.append("推理：\(lineText)每行/列只能放一次 \(d)，而\(boxText)承接了这条线的所有 \(d) 候选；因此\(boxText)里的那个 \(d) 已确定由这几格之一满足。")
            rs.append("结论：\(boxText)里的其他格子（不在 \(lineText) 上的空格）不能再保留候选 \(d)，否则一宫会出现两个 \(d) 或抢走这条线唯一的名额。")
            return wrap(lead, rs, resultLevel ? "" : "下一步：核对\(lineText)上 \(d) 的候选是否全在\(boxText)；若是，查看\(boxText)内不在\(lineText)上却仍含 \(d) 的格子。")
        case .nakedPair, .nakedTriple:
            let k = subsetSize(f.technique) ?? 2
            let u = f.units.first
            let uText = u.map(HintFacts.unit) ?? "同一单元"
            let cells = f.pattern
            let dsn = f.grid != nil ? cells.map { HintFacts.sorted(f.cand($0)) } : []
            let union = f.grid != nil ? HintFacts.sorted(cells.flatMap { f.cand($0) ?? [] }) : []
            let lead: String
            if f.grid != nil && union.count == k {
                lead = resultLevel ? "\(uText)的 \(HintFacts.coords(cells)) 只覆盖 \(HintFacts.digits(union)) 这 \(k) 个候选，因此其他格的这些候选可删。"
                    : "在\(uText)里 \(HintFacts.coords(cells)) 这几格的候选有“并集正好等于格数”的锁死结构。"
            } else {
                lead = resultLevel ? "\(uText)的 \(HintFacts.coords(cells)) 共同锁定 \(k) 个数字，其他格可删这些候选。"
                    : "在\(uText)里找 \(k) 个候选并集正好为 \(k) 个数字的格子；它们会锁定这几个数。"
            }
            var rs: [String] = []
            rs.append("前提①：\(uText)中每格恰好填一个数。\(k) 个格子 \(HintFacts.coords(cells)) 一共要填 \(k) 个数。")
            if f.grid != nil && union.count == k {
                rs.append("前提②：逐格看候选：\(dsn.enumerated().map { "\(HintFacts.coord(cells[$0.offset])) \(HintFacts.digitsSet($0.element))" }.joined(separator: "；"))。它们的并集 \(HintFacts.digitsSet(union)) 恰好 \(k) 个数字（= 格数）。")
                if k == 2 {
                    rs.append("前提③：这 \(k) 格中每格都只有这 2 个候选（各为 2 个），且都恰好是 \(HintFacts.digits(union)) 中的数字。")
                }
                rs.append("推理：这 \(k) 格各填一个数，填入的数字只能来自 \(HintFacts.digits(union))，一共正好占满这 \(k) 个数字的名额；因此\(uText)里 \(HintFacts.digits(union)) 不会再留给其他格。")
            } else if f.grid != nil {
                rs.append("前提②：\(k) 格候选的并集为 \(HintFacts.digitsSet(union))，应恰好为 \(k) 个数字才能成立；请当场数一遍并集。")
                rs.append("推理：若并集确实只有 \(k) 个不同数字，这 \(k) 格就刚好把这 \(k) 个数字全部用尽，\(uText)内其他格子不能再含其中任何一个。")
            } else {
                rs.append("前提②：这 \(k) 格的候选并集必须恰好为 \(k) 个数字（本步未附候选表，请数一遍确认；其中每格至少有 2 个候选）。")
                rs.append("推理：格子要填的数被限制在这 \(k) 个数字里；\(k) 格填满 \(k) 个数，名额全部用尽，\(uText)其他格不能再含这些数字。")
            }
            rs.append("结论：\(uText)中除 \(HintFacts.coords(cells)) 外的格子，若候选与 \(HintFacts.digits(union)) 有交集，该交集可以删掉。")
            return wrap(lead, rs, resultLevel ? "" : "下一步：在\(uText)核对这几格的候选并集；若恰好 \(k) 个数字，再找同单元其他格还保留哪些这些数字作候选。")
        case .hiddenPair, .hiddenTriple:
            let k = subsetSize(f.technique) ?? 2
            let u = f.units.first
            let uText = u.map(HintFacts.unit) ?? "同一单元"
            let cells = f.pattern
            let chosen: [Int]
            if let g = f.grid, let uIdx = u {
                chosen = (1...9).filter { d in
                    let m = SudokuConstants.bit(d)
                    return SudokuConstants.units[uIdx].allSatisfy { g.values[$0] != 0 || g.cand[$0] & m == 0 || cells.contains($0) }
                }
            } else { chosen = [] }
            let chosenOK = chosen.count == k
            let dags = chosenOK ? HintFacts.digits(chosen) : "这 \(k) 个数字"
            let lead: String
            if chosenOK {
                lead = resultLevel ? "\(uText)里数字 \(dags) 只能在 \(HintFacts.coords(cells)) 出现；这些格的其他候选都可删。"
                    : "\(uText)里数字 \(dags) 的候选全被限制在 \(HintFacts.coords(cells)) 这 \(k) 格内；找找这些格身上还多带了哪些候选。"
            } else {
                lead = resultLevel ? "\(uText)里 \(k) 个数字只在 \(HintFacts.coords(cells)) 出现，这些格被它们独占，其他候选可删。"
                    : "\(uText)里有 \(k) 个数字仅在 \(HintFacts.coords(cells)) 出现；这些格会被这几个数字占满。"
            }
            var rs: [String] = []
            rs.append("前提①：\(uText)必须把 1–9 每个数字都放一次，所以任何尚未落定的数字都不缺落点。")
            if chosenOK, let uIdx = u {
                let detail = chosen.map { d in
                    "\(d) 的候选位只在 \(HintFacts.coords(f.positions(of: d, in: uIdx) ?? []))"
                }.joined(separator: "；")
                rs.append("前提②：只在\(uText)里逐个数字检查锚点：\(detail)。这 \(k) 个数字的候选集合相同或都被包含于 \(HintFacts.coords(cells))，位置总数恰好 \(k) 格。")
                if f.grid != nil {
                    let extras = cells.map { c -> String in
                        let extra = HintFacts.sorted((f.cand(c) ?? []).filter { !chosen.contains($0) })
                        return "\(HintFacts.coord(c)) 另带 \(HintFacts.digitsSet(extra))"
                    }.joined(separator: "；")
                    rs.append("前提③：逐格看它们的其他候选：\(extras)。")
                }
                rs.append("推理：\(k) 个数字（\(dags)）都要落在\(uText)，却总共只有这 \(k) 个位置；每个位置只能填 1 个数，刚好一个萝卜一个坑，这些格全被 \(dags) 占满。")
                rs.append("结论：这几格里不属于 \(dags) 的其他候选均无位置可去，可以删。")
            } else {
                rs.append("前提②：在\(uText)逐个数字核对候选位置；若恰好有 \(k) 个数字各自的所有候选都落在这 \(k) 格内（每数字至少 2 个候选），把这些数字的候选位置取并集，恰好就是 \(k) 格，这 \(k) 格就被这 \(k) 个数字锁定。")
                rs.append("推理：这 \(k) 个数字不能跑到 \(uText)其他格，至少各要占一席、合计 \(k) 席；\(k) 个位置刚好给它们 \(k) 席，没有空位留给这 \(k) 格身上的其他候选。")
                rs.append("结论：删除 \(HintFacts.coords(cells)) 中不属于被锁定 \(k) 数字的候选。")
            }
            return wrap(lead, rs, resultLevel ? "" : "下一步：在\(uText)数每个数字的候选位置，找出只在 \(HintFacts.coords(cells)) 出现的 \(k) 个数字，再列出这些格的多余候选。")
        case .xWing, .swordfish, .jellyfish:
            guard let d = f.digit else { return wrap("本步缺少鱼的数字。", ["step 未给出要追踪的数字。"], "继续检查鱼形。") }
            let k = f.technique == .xWing ? 2 : (f.technique == .swordfish ? 3 : 4)
            let isRow = f.units.first.map { $0 < 9 } ?? (f.step.pattern.units.first?.hasPrefix("R") ?? true)
            let baseText = isRow ? "行" : "列"
            let coverText = isRow ? "列" : "行"
            let base = f.units.map(HintFacts.unit).joined(separator: "、")
            let cover = coverLabels(f, d: d)
            let lead = resultLevel ? "数字 \(d) 在 \(base) 中只占 \(cover.joined(separator: "、"))；交叉线之外的 \(d) 可删。"
                : "数字 \(d) 在 \(f.units.count) 条\(baseText)中只落在同一组 \(k) 条\(coverText)，这是鱼形骨架。"
            var rs: [String] = []
            rs.append("前提①：每一条\(baseText)都必须出现一次数字 \(d)。先看 \(d) 在整盘的候选空位。")
            if let dpos = perBasePositions(f, d: d) {
                let detail = dpos.map { "\(HintFacts.unit($0.unit))：\(HintFacts.coords($0.cells))（共 \($0.cells.count) 个）" }.joined(separator: "；")
                rs.append("前提②：逐条检查基准\(baseText)：\(detail)。每条\(baseText)至少 2 个候选位，且候选只出现在 \(cover.joined(separator: "、")) 这 \(k) 条\(coverText)。")
            } else {
                rs.append("前提②：逐条检查 \(base)：数字 \(d) 在这 \(f.units.count) 条\(baseText)里的候选落点为 \(HintFacts.coords(f.pattern))，它们只位于同一组 \(k) 条\(coverText)。")
            }
            // 无 board 时 com补一句模式坐标聚合说明，确保所有角色格都被点名（仍不猜每线的具体归属）。
            if f.grid == nil, !f.pattern.isEmpty {
                rs.append("模式格：\(HintFacts.coords(f.pattern))。请按 \(baseText)把它们分组，并核对每条都只跨这 \(k) 条\(coverText)。")
            }
            rs.append("推理：这 \(f.units.count) 条\(baseText)各需 1 个 \(d)，共需 \(f.units.count) 个；它们全部被 \(k) 条\(coverText)接住，而 \(k) 正好等于 \(f.units.count)。\(k) 条\(coverText)也只能各放一次 \(d)，总容量等于需求数。")
            rs.append("结论：这 \(k) 条\(coverText)上的 \(d) 名额已经被基准\(baseText)的候选占满；不在 \(base) 中的\(baseText)里若还有空格含候选 \(d)，都必须删掉。")
            return wrap(lead, rs, resultLevel ? "" : "下一步：只看数字 \(d) 的候选，在 \(f.units.count) 条\(baseText)里是否都只占同一组 \(k) 条\(coverText)；再找这些交叉在基准\(baseText)以外是否还有 \(d)。")
        case .skyscraper:
            guard let d = f.digit else { return wrap("本步缺少摩天楼的数字。", ["缺少数字证据。"], "继续检查。") }
            let isRow = f.units.first.map { $0 < 9 } ?? true
            let baseText = isRow ? "行" : "列"
            let crossText = isRow ? "列" : "行"
            let bases = f.units.map(HintFacts.unit).joined(separator: "、")
            let positions = perBasePositions(f, d: d)
            let lead = resultLevel ? "数字 \(d) 在 \(bases) 的强链把两个“塔尖”绑在一起，同时看见两个塔尖的格子不能再放 \(d)。"
                : "\(bases)里数字 \(d) 各自只有 2 处候选，其中一处共用一条\(crossText)（楼身）；两个塔尖至少一个为真。"
            var rs: [String] = []
            if let positions, positions.count == 2 {
                let a = positions[0], b = positions[1]
                let shared = sharedCrossCells(a.cells, b.cells)
                let tops = a.cells.filter { !shared.contains($0) } + b.cells.filter { !shared.contains($0) }
                rs.append("前提①：逐条检查 \(d) 的候选：\(HintFacts.unit(a.unit)) → \(HintFacts.coords(a.cells))；\(HintFacts.unit(b.unit)) → \(HintFacts.coords(b.cells))。两线都恰好 2 处候选。")
                if shared.count == 2 {
                    rs.append("前提②：两线在交叉\(crossText)上各占一格：\(HintFacts.coord(shared[0])) 与 \(HintFacts.coord(shared[1])) 同\(crossText)相看见、不能同真，构成「楼身」；剩下的 \(HintFacts.coords(tops)) 是塔尖。")
                    rs.append("推理分两支：若楼身中任一格为真，对应线的塔尖不取 \(d)；若两格楼身都不取 \(d)，两线的另一个位置（塔尖）就都必须取 \(d)。两条支路都让塔尖 \(HintFacts.coords(tops)) 至少一个为真。")
                    let topPair = f.chain.count == 4 ? [f.chain[0].cell, f.chain[3].cell] : tops
                    let basePair = f.chain.count == 4 ? [f.chain[1].cell, f.chain[2].cell] : shared
                    if f.chain.count == 4 {
                        let c = f.chain
                        rs.append("实际节点路径：\(HintFacts.coord(c[0].cell))(\(c[0].digit)) → 强链 → \(HintFacts.coord(c[1].cell))(\(c[1].digit)) → 弱链 → \(HintFacts.coord(c[2].cell))(\(c[2].digit)) → 强链 → \(HintFacts.coord(c[3].cell))(\(c[3].digit))。")
                        rs.append("链结构：\(HintFacts.coord(c[0].cell)) 与 \(HintFacts.coord(c[1].cell)) 在同一条\(baseText)构成强链；\(HintFacts.coord(c[1].cell)) 与 \(HintFacts.coord(c[2].cell)) 在共用\(crossText)上构成弱链（不能同真）；\(HintFacts.coord(c[2].cell)) 与 \(HintFacts.coord(c[3].cell)) 再成强链。")
                        rs.append("所以必然成立的“至少一个”是两端 \(HintFacts.coords(topPair))（塔尖）——而不是楼身那一对；楼身 \(HintFacts.coords(basePair)) 之间反而是互斥的弱链。")
                    }
                } else {
                    rs.append("前提②：两线各自的候选为 \(HintFacts.coords(a.cells)) 与 \(HintFacts.coords(b.cells))；请核对共用\(crossText)上的楼身与两个塔尖 \(HintFacts.coords(tops))。")
                    rs.append("推理：若楼身任一格取 \(d)，对应线另一塔尖不取 \(d)；若楼身都不取 \(d)，两线各自只剩塔尖可取，\(d) 必须落在其中。塔尖至少一个为真。")
                }
            } else {
                rs.append("前提①：\(bases)里数字 \(d) 各自恰好只有 2 处候选（去逐格核对）。本步记录的候选位是 \(HintFacts.coords(f.pattern))。")
                if f.chain.count == 4 {
                    let c = f.chain
                    rs.append("本步链结构（按记录顺序）：\(HintFacts.coord(c[0].cell))(\(c[0].digit)) → 强链 → \(HintFacts.coord(c[1].cell))(\(c[1].digit)) → 弱链 → \(HintFacts.coord(c[2].cell))(\(c[2].digit)) → 强链 → \(HintFacts.coord(c[3].cell))(\(c[3].digit))。")
                    rs.append("核对每段关系：\(HintFacts.coord(c[0].cell))–\(HintFacts.coord(c[1].cell)) \(f.relationship(c[0].cell, c[1].cell))；\(HintFacts.coord(c[1].cell))–\(HintFacts.coord(c[2].cell)) \(f.relationship(c[1].cell, c[2].cell))（弱链：共用线不能同真）；\(HintFacts.coord(c[2].cell))–\(HintFacts.coord(c[3].cell)) \(f.relationship(c[2].cell, c[3].cell))。")
                    rs.append("其中 \(HintFacts.coord(c[0].cell)) 与 \(HintFacts.coord(c[3].cell)) 是两个塔尖，\(HintFacts.coord(c[1].cell)) 与 \(HintFacts.coord(c[2].cell)) 是落在同一条\(crossText)上的楼身（弱链，不能同真）。")
                } else {
                    rs.append("前提②：两线各有一个候选位落在同一条\(crossText)上（共用点，只能放一次 \(d)），所以它们不能同时为真。各自剩下的另一个候选位是塔尖。")
                }
                rs.append("推理：若共用点为假，两线都只能取各自的塔尖；若共用点为真，它同时占用两线在\(crossText)的名额，两线都不能再取 \(d)。因此两个塔尖至少一个为真。")
            }
            rs.append("结论：任何同时看见两个塔尖的格子都不能含候选 \(d)——否则两端都真时它会与塔尖同区冲突；而塔尖至少一端为真。")
            return wrap(lead, rs, resultLevel ? "" : "下一步：在 \(bases)核对 \(d) 的两处候选，找到落在同一\(crossText)上的共用点和两个塔尖；再看这两个塔尖共同影响的格子。")
        case .xyWing, .xyzWing:
            let isXYZ = f.technique == .xyzWing
            guard f.pattern.count == 3 else { return wrap("本步角色数据不足。", ["step 未记录三格 wing 结构。"], "请核对盘面。") }
            guard let z = f.digit else { return wrap("本步未给出可删的 wing 数字。", ["step 缺少目标数字。"], "核对盘面。") }
            let cells = f.pattern
            var pivot = -1, p1 = -1, p2 = -1
            var roleExact = false
            if let r = wingRoles(f) {
                pivot = r.pivot; p1 = r.p1; p2 = r.p2; roleExact = true
            } else if let g = f.grid {
                // 当三格候选结构标准但 wingRoles 的额外校验失败时，仍按候选数锁定真实枢纽并如实说明取值分支。
                let want = isXYZ ? 3 : 2
                let pivots = cells.filter { g.cand[$0].nonzeroBitCount == want }
                if pivots.count == 1, cells.allSatisfy({ $0 == pivots[0] || g.cand[$0].nonzeroBitCount == 2 }) {
                    pivot = pivots[0]
                    let others = cells.filter { $0 != pivot }
                    if others.count == 2 {
                        p1 = others[0]; p2 = others[1]
                        roleExact = true
                    }
                }
            }
            let lead: String
            var rs: [String] = []
            if roleExact {
                let pm = f.cand(pivot) ?? []
                let c1 = f.cand(p1) ?? [], c2 = f.cand(p2) ?? []
                let r1 = c1.filter { $0 != z }, r2 = c2.filter { $0 != z }
                let shared1 = pm.filter { c1.contains($0) }.first ?? (r1.first ?? 0)
                let shared2 = pm.filter { c2.contains($0) }.first ?? (r2.first ?? 0)
                lead = resultLevel
                    ? "\(HintFacts.coord(pivot)) 作枢纽、\(HintFacts.coord(p1)) 与 \(HintFacts.coord(p2)) 作两翼；无论枢纽取哪个候选，数字 \(z) 都会被迫落到至少一翼，故共同可见者的 \(z) 可删。"
                    : "枢纽 \(HintFacts.coord(pivot)) 的候选为 \(HintFacts.digits(pm))；两翼各只含 2 个候选，枢纽的每个取值都会把 \(z) 传向某一翼。"
                if isXYZ {
                    rs.append("前提①：枢纽 \(HintFacts.coord(pivot)) 的候选为 \(HintFacts.digitsSet(pm))（X、Y、Z），且每个同伴都是枢纽的同行/同列/同宫。")
                    rs.append("前提②：两翼 \(HintFacts.coord(p1)) 候选 \(HintFacts.digitsSet(c1))、\(HintFacts.coord(p2)) 候选 \(HintFacts.digitsSet(c2))。它们都看见枢纽，两翼并集正好覆盖枢纽三数 \(HintFacts.digitsSet(pm))，并且都含 \(z)；各自非 \(z) 的候选分别为 \(r1.first ?? 0)、\(r2.first ?? 0)。")
                    rs.append("推理：枢纽有 3 种取值。取 \(shared1) 时，\(HintFacts.coord(p1)) 不能取 \(shared1)（同见枢纽），只能取 \(z)；取 \(shared2) 时，\(HintFacts.coord(p2)) 只能取 \(z)；取 \(z) 时，枢纽自己就是 \(z)，两翼不能再取 \(z)。")
                    rs.append("结论：枢纽或两翼中必有一格取 \(z)；任何同时看见枢纽与两翼三格的外部格若还留候选 \(z)，就会与之冲突，因此可以删。")
                } else {
                    rs.append("前提①：枢纽 \(HintFacts.coord(pivot)) 候选恰好为 \(HintFacts.digitsSet(pm))（双值）；两翼 \(HintFacts.coord(p1)) 候选 \(HintFacts.digitsSet(c1))、\(HintFacts.coord(p2)) 候选 \(HintFacts.digitsSet(c2))，都是恰好 2 候选。")
                    rs.append("前提②：两翼与枢纽互相看见；\(HintFacts.coord(p1)) 与枢纽共享 \(shared1) 并另有 \(z)，\(HintFacts.coord(p2)) 与枢纽共享 \(shared2) 并另有 \(z)（\(shared1) ≠ \(shared2)）。")
                    rs.append("推理分两种取值：枢纽取 \(shared1) ⇒ \(HintFacts.coord(p1)) 不能取 \(shared1) ⇒ 只能取 \(z)；枢纽取 \(shared2) ⇒ \(HintFacts.coord(p2)) 不能取 \(shared2) ⇒ 只能取 \(z)。没有第三种取值。")
                    rs.append("结论：\(z) 必在 \(HintFacts.coord(p1)) 或 \(HintFacts.coord(p2)) 中；任何同时看见两翼的外部格若还留候选 \(z)，构成同行/同列/同宫重复，可以删。")
                }
            } else {
                // 角色未知：只陈述 step 自身能验证的结构，不猜哪个格是枢纽。
                lead = "三格构成 wing 结构；一个枢纽与两个双值同伴的候选闭合，目标数字 \(z) 必然落在至少一个同伴里。"
                rs.append("本步的角色格为 \(HintFacts.coords(cells))，目标数字 \(z)。三格通过同行/同列/同宫互相看见。")
                rs.append("前提（\(isXYZ ? "XYZ-Wing" : "XY-Wing")）：\(HintFacts.coord(pivot >= 0 ? pivot : cells[0])) 为枢纽，另外两格为双值同伴；枢纽的候选取遍每个值，都会迫使两个同伴之一甚至枢纽自己占住 \(z)。")
                rs.append("结论：删除同时看见枢纽与两翼的角色格中的候选 \(z)。")
            }
            if !roleExact { /* 已写保守版本 */ }
            let low = "下一步：在三格里找候选数为 \(isXYZ ? "3" : "2") 的枢纽，验证两个同伴各只有 2 个候选并共含某个数字 \(z)；再看同时看见枢纽和两翼的格子是否还有 \(z)。"
            return wrap(lead, rs, resultLevel ? "" : low)
        case .bugPlusOne:
            guard let p = f.step.placements.first else { return wrap("本步未给出 BUG+1 落子。", ["缺少落子证据。"], "核对三值格。") }
            let cell = p.cell, d = p.digit
            let lead = resultLevel ? "\(HintFacts.coord(cell)) 是 BUG+1 的多候选例外格，必须取额外数字 \(d)。"
                : "全盘的“每格双候选、每单元成对”对称性只剩一个缺口：看 \(HintFacts.coord(cell)) 这个三值格，以及它多带出的候选。"
            var rs: [String] = []
            rs.append("前提①：数全盘未填格的候选数。除 \(HintFacts.coord(cell)) 外，每个空格都恰好 2 个候选；\(HintFacts.coord(cell)) 是唯一的三值格（候选 \(f.cand(cell).map(HintFacts.digitsSet) ?? "含额外数 \(d)")）。")
            if let g = f.grid {
                let uniqueUnits = f.units.filter { u in
                    let positions = SudokuConstants.units[u].filter { g.values[$0] == 0 && g.cand[$0] & SudokuConstants.bit(d) != 0 }
                    return positions.count == 3
                }
                rs.append("前提②：在 \(HintFacts.coord(cell)) 所属的\(uniqueUnits.map(HintFacts.unit).joined(separator: "、"))里，候选 \(d) 出现 3 次（\(uniqueUnits.map { HintFacts.unit($0) }.joined(separator: "、"))）；而全盘其他所有候选数字在每个未填单元里都恰好出现 2 次。")
                rs.append("推理（反证法）：如果 \(HintFacts.coord(cell)) 不填 \(d)，删去 \(d) 后它只剩另两个候选——全盘每一格都是双值、每个候选在所属单元都成对出现。这种“完美二元盘面”一旦确定任意一格的取值，其余格子都会被成对地强制翻面，最终产生两个互补解，而不是本题要求的唯一解。")
                rs.append("因此 \(HintFacts.coord(cell)) 不能拿掉 \(d)。三值格的三个候选在成对盘里只能保留一个打破对称的数字：\(d)，所以该格必须填 \(d)。")
            } else {
                rs.append("前提②：\(HintFacts.coord(cell)) 的 3 个候选里，\(d) 在它所在的三个单元中出现 3 次；另外 2 个候选各自只出现 2 次。全盘其余候选都成对。")
                rs.append("推理（反证法）：若三值格取另外两个候选之一，剩下全盘每个格都是双值、每单元每个数字恰好出现 2 次，会构成可互换的双解结构；唯一解不允许如此。")
                rs.append("只有一个候选能打破这个成对结构，那就是额外候选 \(d)；所以 \(HintFacts.coord(cell)) 必须填 \(d)。")
            }
            return wrap(lead, rs, resultLevel ? "" : "下一步：数全盘空格候选个数与各单元候选出现次数：只有 \(HintFacts.coord(cell)) 有 3 个候选、且有 1 个数字在单元中出现 3 次；思考若删掉哪个数字会让全盘恢复“成对双解”。")
        case .wWing:
            // 约定：W-Wing 的 step.digit 是两翼共有、被删的候选 Z；chain 节点数字才是桥接数字 d。
            guard let z0 = f.digit else { return wrap("本步缺少 W-Wing 的目标候选。", ["缺少数字证据。"], "核对盘面。") }
            let wings: [Int]
            let bridges: [Int]
            if f.chain.count == 4 {
                wings = [f.chain[0].cell, f.chain[3].cell]
                bridges = [f.chain[1].cell, f.chain[2].cell]
            } else {
                wings = f.pattern
                bridges = []
            }
            let d = f.chain.first?.digit ?? (f.cand(wings.first ?? -1)?.filter { $0 != z0 }.first ?? 0)
            let z = z0
            let zText = String(z)
            let lead = resultLevel
                ? "两翼 \(HintFacts.coord(wings.first ?? 0)) 与 \(HintFacts.coord(wings.last ?? 0)) 被数字 \(d) 的共轭对桥接；两翼共有的另一候选 \(zText) 必落在某一翼，共同可见格的 \(zText) 可删。"
                : "找两个候选相同的翼格；数字 \(d) 的共轭对（两处只能二选一）架在它们各自的一个候选位上。两翼不能同时取 \(d)，因此两翼共有的另一个候选 \(zText) 必落在某一翼。"
            var rs: [String] = []
            if f.chain.count == 4 {
                let c = f.chain
                func linkWord(_ link: LinkKind?) -> String { link == .strong ? "强链" : "弱链" }
                let path = c.enumerated().map { i, node -> String in
                    var t = "\(HintFacts.coord(node.cell))(\(node.digit))"
                    if let link = node.linkToNext, i < c.count - 1 { t += " → \(linkWord(link)) → " }
                    return t
                }.joined()
                rs.append("链路径（强弱交替）：\(path)。")
                rs.append("链段角色：\(HintFacts.coord(c[0].cell)) → 弱链 → \(HintFacts.coord(c[1].cell))（翼取桥接数字会与桥端冲突，不能同真）；\(HintFacts.coord(c[1].cell)) → 强链 → \(HintFacts.coord(c[2].cell))（共轭对：一真一假，不能同假）；\(HintFacts.coord(c[2].cell)) → 弱链 → \(HintFacts.coord(c[3].cell))（另一翼与桥端冲突，不能同真）。")
            }
            if wings.count >= 2 {
                let A = wings[0], B = wings[1]
                let cA = f.cand(A) ?? []
                let cB = f.cand(B) ?? []
                let wingSame = f.grid != nil && !cA.isEmpty && cA == cB
                let za = cA.filter { $0 != d }.first
                let zb = cB.filter { $0 != d }.first
                rs.append("前提①：\(HintFacts.coord(A)) 与 \(HintFacts.coord(B)) 各只剩 2 个候选\(wingSame ? "且完全相同" : "，且都以 \(d) 为其中一个候选、另一个为共同目标")。两翼彼此\(f.relationship(A, B))。")
                if bridges.count == 2 {
                    let a = bridges[0], b = bridges[1]
                    rs.append("前提②：数字 \(d) 在 \(f.relationship(a, b))（同一单元）中恰好只剩下 \(HintFacts.coord(a))、\(HintFacts.coord(b)) 两处候选，形成共轭对（强链：一真一假）。")
                    rs.append("前提③：翼格 \(HintFacts.coord(A)) 看见桥端 \(HintFacts.coord(a))（\(f.relationship(A, a))）二者同含 \(d)；翼格 \(HintFacts.coord(B)) 看见桥端 \(HintFacts.coord(b))（\(f.relationship(B, b))）。所以任一翼取 \(d) 时，相应桥端不能取 \(d)。")
                    let other: String
                    if let za, let zb, za == zb { other = "\(za)" } else { other = zText }
                    rs.append("推理：两翼只有候选 \(d) 与 \(other)。若翼 \(HintFacts.coord(A)) 取 \(d)，它与\(f.relationship(A, a))的桥端 \(HintFacts.coord(a)) 冲突，迫使 \(HintFacts.coord(a)) 不取 \(d)；桥的两端 \(HintFacts.coord(a)) 与 \(HintFacts.coord(b)) 是共轭对（必有一真），所以 \(HintFacts.coord(b)) 取 \(d)。但 \(HintFacts.coord(b)) 与翼 \(HintFacts.coord(B)) \(f.relationship(B, b))，于是 \(HintFacts.coord(B)) 也不能取 \(d)，只能取 \(other)。")
                    rs.append("反之，若翼 \(HintFacts.coord(A)) 不取 \(d)，它就只能取 \(other)。两种情形合起来：\(other) 必在 \(HintFacts.coord(A)) 或 \(HintFacts.coord(B)) 之中。")
                    rs.append("结论：任何同时看见 \(HintFacts.coord(A)) 与 \(HintFacts.coord(B)) 的外部空格，不能再保留候选 \(other)；否则会与必真的翼格冲突。")
                } else {
                    rs.append("前提②：存在某个数字 \(d) 在一行/列/宫恰好两处候选（共轭对）；这两处分别与两翼看见，使两翼无法同时取 \(d)。")
                    rs.append("推理：翼格只有候选 \(d) 与另一个数字。两翼不能同时取 \(d)，所以至少一翼取另一个数字；它必落在某一翼中。")
                    rs.append("结论：同时看见两翼的外部空格若仍含那个非 \(d) 候选，可以删除。")
                }
            }
            return wrap(lead, rs, resultLevel ? "" : "下一步：找两个候选完全相同的双值格（不能互相看见）；再找数字 \(d) 的一对共轭候选，分别与两翼相看见。核对后找同时看见两翼的格子，思考它能否保留那个非 \(d) 的候选。")
        case .simpleColoring:
            guard let d = f.digit else { return wrap("本步缺少染色数字。", ["缺少数字证据。"], "核对盘面。") }
            let nodes = chainDigitCells(f, d: d)
            let elimCells = Set(f.step.eliminations.map(\.cell))
            let lead = resultLevel ? "数字 \(d) 的共轭链交替染色后出现伪命题，\(f.step.eliminations.isEmpty ? "删去被排除的候选" : "\(f.eliminationText())")。"
                : "只对数字 \(d) 的候选交替染色：找出同色互看或两色夹击的格子。"
            var rs: [String] = []
            if !nodes.isEmpty {
                rs.append("节点：本步数字 \(d) 的共轭链候选格为 \(HintFacts.coords(nodes))。每条行/列/宫里若 \(d) 恰好只剩两处候选，就存在一条强链，全链上的格子会按奇偶交替染成色 A / 色 B。")
            } else {
                rs.append("先只看一个数字的候选，把它在每条行/列/宫俗称强链的“恰好两处候选”连成图，再交替染色。")
            }
            if f.grid != nil && !nodes.isEmpty {
                // 通过同数字共轭邻接恢复颜色分组。
                var color: [Int: Int] = [:]
                let nodeSet = Set(nodes)
                func neighbors(_ c: Int) -> [Int] {
                    var out: [Int] = []
                    for u in SudokuConstants.unitsOfCell[c] {
                        if let pos = f.positions(of: d, in: u), pos.count == 2, let other = pos.first(where: { $0 != c }), nodeSet.contains(other) { out.append(other) }
                    }
                    return out
                }
                let starts = nodes.filter { !neighbors($0).isEmpty }
                for s in starts where color[s] == nil {
                    var q = [s]; color[s] = 0; var h = 0
                    while h < q.count { let cur = q[h]; h += 1
                        for nb in neighbors(cur) where nodeSet.contains(nb) {
                            if color[nb] == nil { color[nb] = 1 - (color[cur] ?? 0); q.append(nb) }
                        }
                    }
                }
                let a = nodes.filter { color[$0] == 0 }
                let b = nodes.filter { color[$0] == 1 }
                if !a.isEmpty && !b.isEmpty {
                    rs.append("染色（按共轭相邻反色）：色 A = \(HintFacts.coords(a))，色 B = \(HintFacts.coords(b))。共轭的两端一真一假，同色两端真假相同。")
                }
                let elimColor = elimCells.first.flatMap { color[$0] }
                let sameColorElims = elimCells.allSatisfy { c in nodes.contains(c) && color[c] == elimColor }
                let elimGroup = elimColor == nil ? [] : nodes.filter { color[$0] == elimColor }
                if sameColorElims, !elimCells.isEmpty, let pair = firstConflictingPair(elimGroup, f: f) {
                    let colorName = elimColor == 0 ? "色 A" : "色 B"
                    rs.append("冲突：\(colorName) 中 \(HintFacts.coord(pair.0)) 与 \(HintFacts.coord(pair.1)) \(f.relationship(pair.0, pair.1))且都含候选 \(d)。同色的它们真假相同，但同单元里 \(d) 只能出现一次——同色不可能两处都真。")
                    rs.append("若 \(colorName) 为真 ⇒ 其中每格都取 \(d) ⇒ 上述两格所在的同一单元出现两个 \(d)，矛盾。因此 \(colorName) 必须是假，整组 \(colorName) 的候选 \(d) 全部删除。")
                } else if let c = f.step.eliminations.first?.cell, !nodes.contains(c) {
                    let z = f.cand(c) ?? []
                    let seesA = a.filter { f.sees(c, $0) }
                    let seesB = b.filter { f.sees(c, $0) }
                    rs.append("未染色格 \(HintFacts.coord(c)) 仍保留候选 \(HintFacts.digits(z))：它\(seesA.isEmpty ? "不看见" : "看见")色 A（\(seesA.isEmpty ? "无" : HintFacts.coords(seesA))），也\(seesB.isEmpty ? "不看见" : "看见")色 B（\(seesB.isEmpty ? "无" : HintFacts.coords(seesB))）。")
                    if !seesA.isEmpty && !seesB.isEmpty {
                        rs.append("染色链保证色 A、色 B 至少一组全真（两组不能同假）。如果 \(HintFacts.coord(c)) 取 \(d)：当 A 真时，它与看见的 A 格冲突；当 B 真时，它与看见的 B 格冲突。两种情形都不成立，所以 \(HintFacts.coord(c)) 的候选 \(d) 必删。")
                    } else {
                        rs.append("染色链的共轭结构保证色 A、色 B 至少一组全真。\(HintFacts.coord(c)) 与两种颜色的格分别构成共轭（强链）：若它取 \(d)，会逼得同色两端中的一端取 \(d)，而那端与它为共轭对——两者不能同时为真，矛盾。因此 \(HintFacts.coord(c)) 的候选 \(d) 必删。")
                    }
                }
            }
            if rs.count <= 2 {
                rs.append("染色链的两种颜色中，全真只会有一组（甚至两组不可能同假）。同色之间不能互相看见；若某组内出现同色互看，该色全假；若某个格同时看见两种颜色，该格无论哪色为真都会冲突，因此它的这个候选必删。")
                rs.append("结论：按盘面的染色冲突，删除相应同色组或被两色夹击的候选 \(d)。")
            }
            return wrap(lead, rs, resultLevel ? "" : "下一步：只取一个数字，把它的共轭对连成链并交替染色；核对同色中是否有两个格子能互相看见，或某个格是否同时看见两色。")
        case .alsXZ:
            guard let g = f.grid else { return alsStepOnly(f, resultLevel: resultLevel, title: title) }
            // 从真实候选网格中还原两个 ALS 组。
            let pattern = f.pattern
            let target = f.step.eliminations.first?.digits.first ?? f.digit
            if let decomposed = decomposeALS(f, g: g, pattern: pattern) {
                let (A, B, sharedPortal, targetD) = decomposed
                let t = targetD ?? target ?? 0
                let aZ = A.cells.filter { g.cand[$0] & SudokuConstants.bit(t) != 0 }
                let bZ = B.cells.filter { g.cand[$0] & SudokuConstants.bit(t) != 0 }
                let lead = resultLevel ? "两个 ALS \(HintFacts.coords(A.cells)) 与 \(HintFacts.coords(B.cells)) 共享数字，其中数字 \(sharedPortal.map(String.init) ?? "锁扣") 的位置互相看见；因此公共数字 \(t) 不能落在同时看见两组的格子。"
                    : "把 \(HintFacts.coords(pattern)) 拆成两个互不相交的「n 格 n+1 数」锁定集；它们的公共数字是锁扣，看看哪个公共数字会被卡掉。"
                var rs: [String] = []
                func describe(_ group: ALSGroup) -> String {
                    let per = group.cells.map { "\(HintFacts.coord($0)) \(HintFacts.digitsSet(HintFacts.sorted(f.cand($0) ?? [])))" }.joined(separator: "、")
                    return "\(HintFacts.coords(group.cells))（候选 \(per)；并集 \(HintFacts.digitsSet(group.digits))，格数 \(group.cells.count)、数字数 \(group.digits.count)，恰为 n 格 n+1 数）"
                }
                rs.append("前提①：组 A = \(describe(A))。组 B = \(describe(B))。两组互不相交且各自完全位于同一单元内（ALS 要求 n 格共享同一单元的候选并集恰为 n+1 个数）。")
                let common = HintFacts.sorted(A.digits.filter { B.digits.contains($0) })
                rs.append("前提②：两组共享数字 \(HintFacts.digits(common))（至少 2 个）。")
                if let portal = sharedPortal {
                    let ap = A.cells.filter { g.cand[$0] & SudokuConstants.bit(portal) != 0 }
                    let bp = B.cells.filter { g.cand[$0] & SudokuConstants.bit(portal) != 0 }
                    rs.append("前提③（锁扣）：看锁扣数字 \(portal)。它在 A 中的位置 \(HintFacts.coords(ap))、在 B 中的位置 \(HintFacts.coords(bp))；任意一对跨组位置都互相看见（同行/同列/同宫），所以两组不可能同时不含 \(portal)。换言之：A 取它，或 B 取它（或两者），至少一边含 \(portal)。")
                } else {
                    rs.append("前提③（锁扣）：在公共数字里找一个，使其在 A 中唯一位置看见 B 中它的全部位置（或反之）。本步未能定位到这样的单个锁扣，请当场核对。")
                }
                rs.append("推理：一个 ALS 有 n 格却有 n+1 个候选数字。每格只能填 1 个，最多填满 n 个数字，所以它至少有一个候选数字不能进这组格（将被“溢出”到外部）。")
                if let portal = sharedPortal {
                    rs.append("看锁扣 \(portal) 的两种情形：若 A 取 \(portal)，则 B 不能再取 \(portal)（B 含它的位置与 A 的位置相看见）；B 只剩 \(B.cells.count) 格却有 \(B.digits.count) 个候选，除 \(portal) 外的 \(t) 等公共数字必须由 B 的 \(B.cells.count) 格容纳，无法再溢出到外部。若 A 不取 \(portal)，A 的 \(A.cells.count) 格必须容纳它的 \(A.digits.count) 个候选（包括 \(t)），同样已满，不能溢出到外部。")
                }
                rs.append("具体到 \(t)：它在 A 的位置为 \(HintFacts.coords(aZ))，在 B 的位置为 \(HintFacts.coords(bZ))。同时看见这两组位置的外部格若取 \(t)，会与每组的占位冲突：A 已占 \(t) 时它与 A 冲突，A 未占时 B 占 \(t)，它与 B 冲突。因此外部格的候选 \(t) 不成立。")
                return wrap(lead, rs, resultLevel ? "" : "下一步：在 \(HintFacts.coords(pattern)) 里按候选并集拆出两个 n 格 n+1 数的组；找它们共享的数字里哪一个是“锁扣”（两侧候选位互相看见），再看不被锁的公共数字在外部哪里会冲突。")
            } else {
                return alsFallback(f, resultLevel: resultLevel, title: title)
            }
        case .xChain, .aic:
            let isAIC = f.technique == .aic
            let chain = f.chain
            if chain.count >= 3 {
                let first = chain[0], last = chain[chain.count - 1]
                let linkCount = chain.count - 1
                let digitLabel = isAIC ? "候选节点" : "数字 \(f.digit.map(String.init) ?? "?")"
                let lead: String
                if isAIC && first.cell == last.cell {
                    lead = resultLevel ? "AIC 首尾落在同一格 \(HintFacts.coord(first.cell))：\(first.cell == last.cell ? "\(first.digit) 与 \(last.digit)" : "") 两候选至少一端为真，导致同格其他候选被删。"
                        : "这条 AIC 链首尾回到同一格：两端是同一格的两个不同候选，至少一端为真。"
                } else if isAIC && first.digit == last.digit {
                    lead = resultLevel ? "AIC 首尾是同一数字 \(first.digit) 的两个候选，至少一端为真；同时看见首尾的 \(first.digit) 可删。"
                        : "这条 AIC 链从 \(HintFacts.coord(first.cell))(\(first.digit)) 走到 \(HintFacts.coord(last.cell))(\(last.digit))；两端至少一端为真。"
                } else if isAIC {
                    lead = resultLevel ? "AIC 链端 \(HintFacts.coord(first.cell))(\(first.digit)) 与 \(HintFacts.coord(last.cell))(\(last.digit)) 至少一端为真；同时受两端弱链排除的候选可删。"
                        : "沿 AIC 链从 \(HintFacts.coord(first.cell))(\(first.digit)) 走到 \(HintFacts.coord(last.cell))(\(last.digit))，观察两端如何共同排除某个候选。"
                } else {
                    lead = resultLevel ? "数字 \(f.digit ?? 0) 的 X-Chain 首尾 \(HintFacts.coord(first.cell))、\(HintFacts.coord(last.cell)) 至少一端为真；同时看见两端的 \(f.digit ?? 0) 可删。"
                        : "只追踪数字 \(f.digit ?? 0)：从 \(HintFacts.coord(first.cell)) 出发，沿强—弱链走到 \(HintFacts.coord(last.cell))，首尾有特殊约束。"
                }
                var rs: [String] = []
                rs.append("路径（\(linkCount) 段链接，\(linkCount % 2 == 1 ? "奇数" : "偶数")）：\(chainCellsText(f))。")
                var stepsTxt: [String] = []
                for i in 0..<linkCount {
                    let a = chain[i], b = chain[i + 1]
                    guard let link = a.linkToNext else { continue }
                    let relation: String
                    if a.cell == b.cell {
                        relation = "同一格的两个不同候选\(f.cand(a.cell)?.count == 2 ? "（该格只有这两个候选，不能同假）" : "")"
                    } else if a.digit == b.digit {
                        relation = "同一数字 \(a.digit) 的候选且\(f.relationship(a.cell, b.cell))"
                    } else {
                        relation = "同一格"
                    }
                    if link == .strong {
                        let why = a.cell == b.cell ? "同格异数，不能同假" : "所在单元中该数字只剩这两处候选（共轭对），必有一真、不能同假"
                        stepsTxt.append("\(HintFacts.coord(a.cell))(\(a.digit)) → 强链 → \(HintFacts.coord(b.cell))(\(b.digit))：\(relation)，\(why)")
                    } else {
                        let why: String
                        if a.cell == b.cell { why = "同格异数不能同时为真（弱链只要求不能同真）" }
                        else if a.digit == b.digit { why = "同单元同数字不能同时为真（弱链只要求不能同真）" }
                        else { why = "同格异数不能同时为真" }
                        stepsTxt.append("\(HintFacts.coord(a.cell))(\(a.digit)) → 弱链 → \(HintFacts.coord(b.cell))(\(b.digit))：\(relation)，\(why)")
                    }
                }
                rs.append(contentsOf: stepsTxt.map { "链段：\($0)。" })
                rs.append("推理：起点假/真两支。若起点 \(HintFacts.coord(first.cell))(\(first.digit)) 为假，沿第一条强链其邻点必须为真；真节点通过弱链压假下一节点，假节点又由强链逼真下一节点……强弱交替传到最后一条强链，终点 \(HintFacts.coord(last.cell))(\(last.digit)) 必为真。若起点为真则至少首端为真。总之两端（含起点）至少一端为真；终点不能为假。")
                if isAIC && first.cell == last.cell {
                    rs.append("此处首尾同格 \(HintFacts.coord(first.cell))：\(first.digit) 与 \(last.digit) 两个候选至少有一个为真；每格只能填一个数，因此该格的其他候选都不能与这两个已必占的候选同时成立，全部可删。")
                    if let e = f.step.eliminations.first {
                        rs.append("本步要删的就是 \(HintFacts.coord(e.cell)) 的其余候选 \(HintFacts.digits(e.digits))。")
                    }
                } else if let d0 = f.digit {
                    let e = f.step.eliminations.first
                    if let e, let cell = f.step.eliminations.first?.cell {
                        let ends = (first.cell, last.cell)
                        let relation = (isAIC && first.cell == last.cell) ? "同格" : "同时看见两端"
                        rs.append("被删格 \(HintFacts.coord(cell))（候选 \(HintFacts.digits(e.digits))）：它\(f.sees(cell, ends.0) ? "看见首端 \(HintFacts.coord(ends.0))" : "不看见首端")，\(f.sees(cell, ends.1) ? "看见尾端 \(HintFacts.coord(ends.1))" : "不看见尾端")；对应候选与为真的端点在同一约束单元内冲突。")
                        _ = relation
                    }
                    rs.append("结论：若把被排除的候选 \(d0)（或该格所列候选）当真，它会与首尾至少一个为真的端点冲突；因此该候选不成立。")
                }
                return wrap(lead, rs, resultLevel ? "" : "下一步：从起点沿链核对每段是强链还是弱链（可在棋盘实线/虚线看），再找链两端 \(HintFacts.coord(first.cell)) 与 \(HintFacts.coord(last.cell)) 的候选如何同时威胁某个格。")
            } else {
                let lead = "链证据不足以给出完整路径；先找出该数字在盘面中所有“恰好两处候选”的强链与同数字弱链。"
                return wrap(lead, ["本步未记录可用的链节点路径（chain 为空或过短），因此不编造具体链接。"], resultLevel ? "" : "下一步：从数字候选出发画强/弱链，寻找奇数长度的交替路径。")
            }
        case .skyscraper, .swordfish, .jellyfish, .xWing:
            return wrap("本步缺少鱼/楼结构所需证据。", ["请核对盘面候选。"], "继续检查。")
        }
    }

    // MARK: - 子集 / ALS / 染色辅助

    private static func nakedSubsetRender(_ f: HintFacts, n: Int, title: String, resultLevel: Bool) -> (String, String, [String], String) {
        let k = n
        let uText = f.units.first.map(HintFacts.unit) ?? "同一单元"
        let cells = f.pattern
        let dsn = cells.map { HintFacts.sorted(f.cand($0)) }
        let union = HintFacts.sorted(dsn.flatMap { $0 })
        let exact = f.grid != nil && union.count == k
        let lead = resultLevel
            ? "\(uText)里 \(HintFacts.coords(cells)) 被 \(HintFacts.digits(union)) 锁定；其他格中这些候选不再成立。"
            : "\(uText)里 \(HintFacts.coords(cells)) 的候选并集刚好压成 \(k) 个数字；\(k) 格正好被这 \(k) 个数字锁死。"
        var rs: [String] = []
        rs.append("前提①：\(uText)必须每格恰填一个数。看 \(k) 个格子 \(HintFacts.coords(cells))：一共填 \(k) 格，候选被限制在 \(f.grid != nil && exact ? HintFacts.digitsSet(union) : "这 \(k) 个数字") 里。")
        if f.grid != nil && exact {
            rs.append("前提②：逐格候选：\(dsn.enumerated().map { "\(HintFacts.coord(cells[$0.offset])) = \(HintFacts.digitsSet($0.element))" }.joined(separator: "；"))。并集恰好是 \(HintFacts.digits(union))（\(k) 个），格数与数字数相等。")
            rs.append("推理：\(k) 格各取一值，只能在这 \(k) 个数字中取，恰好把 \(HintFacts.digits(union)) 的 \(k) 个名额全部用完；\(uText)中这些数字不再有余额给其他格。")
        } else if f.grid != nil {
            rs.append("前提②：逐格候选并集为 \(HintFacts.digitsSet(union))；本步技巧要求它恰好为 \(k) 个数字，但本步实际并集并非如此——不按技巧名硬编结论。")
            rs.append("推理：只有当 \(k) 格候选并集刚好是 \(k) 个数字时，这几个数字的 \(k) 个名额才会被这 \(k) 格耗尽。")
        } else {
            rs.append("前提②：这 \(k) 格的候选并集为 \(k) 个数字，且每格至少含 2 个候选（本步未附候选表，请数一遍）。")
            rs.append("推理：这些格的填数被限制在并集的 \(k) 个数字里；\(k) 格填满恰好耗掉 \(k) 个数字，\(uText)其他格不能再含其中任何一个。")
        }
        if f.grid != nil {
            let extraDetails = cells.enumerated().map { i, c in
                let extra = f.elims(c).filter { !union.contains($0) }
                return "\(HintFacts.coord(c)) \(exact && dsn[i].count > k ? "本身含 \(HintFacts.digitsSet(dsn[i]))" : "候选 \(HintFacts.digitsSet(dsn[i]))")"
            }.joined(separator: "；")
            _ = extraDetails
        }
        rs.append("结论：\(uText)中其他格若含 \(HintFacts.digits(union))，这些数字都可以删；被锁定的 \(k) 格彼此怎么排还未确定。")
        return (title, lead, rs, resultLevel ? f.resultText() : "下一步：数这 \(k) 格的候选并集；若并集刚好 \(k) 个数字，再列同单元其他格仍保留哪些这些数字。")
    }

    private static func hiddenSubsetRender(_ f: HintFacts, n: Int, title: String, resultLevel: Bool) -> (String, String, [String], String) {
        let k = n
        let cells = f.pattern
        let uText = f.units.first.map(HintFacts.unit) ?? "同一单元"
        var chosen: [Int] = []
        if let g = f.grid, let u = f.units.first {
            chosen = (1...9).filter { d in
                let m = SudokuConstants.bit(d)
                return SudokuConstants.units[u].allSatisfy { g.values[$0] != 0 || g.cand[$0] & m == 0 || cells.contains($0) }
            }
        }
        let exact = chosen.count == k
        let dtext = exact ? HintFacts.digits(chosen) : "本步声称的 \(k) 个数字"
        let lead = resultLevel
            ? "\(uText)里数字 \(dtext) 只能在 \(HintFacts.coords(cells)) 中；这些格的其他候选全都可以删。"
            : "在\(uText)里反向看几个数字：\(dtext)的落点集合很小，只在 \(HintFacts.coords(cells)) 这 \(k) 格里；看看这些格还带着哪些别的候选。"
        var rs: [String] = []
        rs.append("前提①：\(uText)是完整的 1–9 单元。每个尚未落定的数字都必须保留至少一个落点，没出现过的数字各出现一次。")
        if exact {
            let posDetails = chosen.map { d -> String in
                let pos = f.positions(of: d, in: f.units.first ?? 0) ?? []
                return "\(d) 的候选位置 = \(HintFacts.coords(pos))"
            }.joined(separator: "；")
            rs.append("前提②：逐数字检查\(uText)中的候选位置：\(posDetails)。共 \(k) 个数字的落点全限定在 \(HintFacts.coords(cells)) 内。")
            let extras = cells.map { c in
                let extra = HintFacts.sorted((f.cand(c) ?? []).filter { !chosen.contains($0) })
                return "\(HintFacts.coord(c)) 的额外候选 \(HintFacts.digitsSet(extra))"
            }.joined(separator: "；")
            rs.append("前提③：这 \(k) 个位置各自还带着其他候选：\(extras)。")
            rs.append("推理：\(k) 个数字在\(uText)中各占一格，只能在 \(k) 个位置里选；\(k) 个位置刚好被 \(k) 个数字塞满。因此位置自己附带的非 \(dtext) 候选没有空间可去。")
        } else if f.grid != nil {
            let found = chosen.isEmpty ? "无" : HintFacts.digits(chosen)
            rs.append("事实核对：在 \(HintFacts.coords(cells)) 之外还找到以下候选位不受限的数字：\(found)。因此不能硬说这 \(k) 格已被 \(k) 个数字独占；本步只按未受限的数字作保守说明。")
            rs.append("推理：隐含子集成立的必要条件是恰有 \(k) 个数字的全部落点都在这 \(k) 格内。若现场盘面不满足，不应据此删候选。")
        } else {
            rs.append("前提②：在\(uText)里逐个数字找候选位；恰有 \(k) 个数字各自的所有候选都在 \(HintFacts.coords(cells)) 内（每数字至少 2 处候选）。本步未附候选表，请核数。")
            rs.append("推理：\(k) 个数字各占一个位置，共 \(k) 个；而可用位置正好 \(k) 个，挤满后没有多余额度留给这些位置携带的其他候选。")
        }
        rs.append("结论：删除 \(HintFacts.coords(cells)) 中不属于 \(dtext) 的候选。")
        return (title, lead, rs, resultLevel ? f.resultText() : "下一步：在\(uText)逐个数字核对落点，找出全部落点都被关在 \(HintFacts.coords(cells)) 的 \(k) 个数字，再写出这些格里多出来的候选。")
    }

    // MARK: - ALS 分解

    struct ALSGroup { var cells: [Int]; var digits: [Int]; var unionMask: CellMask }

    static func alsGroups(in candidates: [Int], grid: CandidateGrid) -> [ALSGroup] {
        guard candidates.count <= 8 else { return [] }
        var out: [ALSGroup] = []
        let sorted = candidates.sorted()
        // 优先在同一单元内枚举非空真子集（大小 <= 4 且 unionBitCount == size + 1）。
        for mask in 1..<(1 << sorted.count) {
            let subset = (0..<sorted.count).filter { mask & (1 << $0) != 0 }.map { sorted[$0] }
            guard subset.count <= 4 else { continue }
            var union: CellMask = 0
            var ok = true
            for c in subset {
                let m = grid.cand[c]
                if m == 0 { ok = false; break }
                union |= m
            }
            guard ok, union.nonzeroBitCount == subset.count + 1 else { continue }
            // ALS 定义：所选格都位于同一单元内，且并集恰为 size+1 个候选。
            let shareUnit = subset.allSatisfy { c in SudokuConstants.unitsOfCell[c].contains { u in subset.allSatisfy { SudokuConstants.units[u].contains($0) } } }
            guard shareUnit else { continue }
            out.append(ALSGroup(cells: subset, digits: SudokuConstants.digits(union), unionMask: union))
        }
        return out
    }

    struct ALSDecomp { var a: ALSGroup; var b: ALSGroup; var portal: Int?; var target: Int? }

    static func decomposeALS(_ f: HintFacts, g: CandidateGrid, pattern: [Int]) -> (a: ALSGroup, b: ALSGroup, sharedPortal: Int?, targetD: Int?)? {
        let groups = alsGroups(in: pattern, grid: g)
        guard groups.count >= 2 else { return nil }
        let elimDigits = Array(Set(f.step.eliminations.flatMap(\.digits))).sorted()
        var best: (score: Int, value: (ALSGroup, ALSGroup, Int?, Int?))?
        let allSet = Set(pattern)
        for i in 0..<groups.count {
            for j in (i + 1)..<groups.count {
                let A = groups[i], B = groups[j]
                guard Set(A.cells).isDisjoint(with: Set(B.cells)), Set(A.cells + B.cells) == allSet else { continue }
                let common = A.digits.filter { B.digits.contains($0) }
                guard common.count >= 2 else { continue }
                let relevant = Set(A.digits + B.digits).intersection(Set(f.step.eliminations.flatMap(\.digits)))
                guard !relevant.isEmpty || f.step.eliminations.isEmpty else { continue }
                var restricted: [Int] = []
                for d in common {
                    let aPos = A.cells.filter { g.cand[$0] & SudokuConstants.bit(d) != 0 }
                    let bPos = B.cells.filter { g.cand[$0] & SudokuConstants.bit(d) != 0 }
                    let allSee = aPos.allSatisfy { a in bPos.allSatisfy { b in f.sees(a, b) } }
                    let aStrong = aPos.count == 1 && bPos.allSatisfy { f.sees(aPos[0], $0) }
                    let bStrong = bPos.count == 1 && aPos.allSatisfy { f.sees($0, bPos[0]) }
                    if allSee || aStrong || bStrong { restricted.append(d) }
                }
                guard let target = common.first(where: { d in
                    let aPos = A.cells.filter { g.cand[$0] & SudokuConstants.bit(d) != 0 }
                    let bPos = B.cells.filter { g.cand[$0] & SudokuConstants.bit(d) != 0 }
                    guard !aPos.isEmpty, !bPos.isEmpty else { return false }
                    let validElimCells = f.step.eliminations.filter { e in e.digits.contains(d) }.map(\.cell)
                    guard !validElimCells.isEmpty else { return false }
                    return validElimCells.allSatisfy { c in aPos.allSatisfy { f.sees(c, $0) } && bPos.allSatisfy { f.sees(c, $0) } }
                }) else { continue }
                guard restricted.contains(where: { $0 != target }) else { continue }
                let portal = restricted.first(where: { $0 != target && common.contains($0) })
                let score = common.count * 10 + (portal != nil ? 3 : 0)
                if best == nil || score > best!.score {
                    best = (score, (A, B, portal ?? restricted.first(where: { $0 != target }), target))
                }
            }
        }
        guard let chosen = best?.value else { return nil }
        return (chosen.0, chosen.1, chosen.2, chosen.3)
    }

    private static func firstConflictingPair(_ cells: [Int], f: HintFacts) -> (Int, Int)? {
        for i in 0..<cells.count {
            for j in (i + 1)..<cells.count where f.sees(cells[i], cells[j]) {
                return (cells[i], cells[j])
            }
        }
        return nil
    }

    private static func seesAnyConflict(_ cells: [Int], f: HintFacts) -> Bool {
        for i in 0..<cells.count {
            for j in (i + 1)..<cells.count where f.sees(cells[i], cells[j]) { return true }
        }
        return false
    }

    // MARK: - ALS / chain fallback（少证据时）

    private static func alsFallback(_ f: HintFacts, resultLevel: Bool, title: String) -> (String, String, [String], String) {
        let lead = resultLevel ? "两个 ALS 的公共数字中，非锁扣数字可从同时看见两组的外部格删除。"
            : "找两个 n 格 n+1 数、互不相交的 ALS；它们的共享数字里有一个用于互相卡位，另一个才会成为被删目标。"
        return (title, lead, ["本步未附带能验证分组与锁扣的盘面候选，因此不点名具体组和锁扣。"], resultLevel ? f.resultText() : "下一步：根据盘面候选分出两个 ALS 组并核对它们的公共数字。")
    }

    private static func alsStepOnly(_ f: HintFacts, resultLevel: Bool, title: String) -> (String, String, [String], String) {
        let cellsText = HintFacts.coords(f.pattern)
        let target = f.digit.map { "数字 \($0)" } ?? "公共数字"
        let lead = resultLevel ? "两个 ALS 锁定公共数字：其中非锁扣的公共数字要从外部格删除。"
            : "把 \(cellsText) 拆成两个互不相交的 n 格 n+1 数 ALS，并找它们的公共数字。"
        return (title, lead, ["本步记录了 ALS 角色格 \(cellsText)，目标候选 \(target)。", "前提：两个 ALS 位于同一单元的若干空格内，各自格数比候选并集数少一，并且共享至少两个数字。", "在共享数字中，锁扣数字的两侧候选位互相看见；另一个公共数字若出现在同时看见两组的外部位置，就会无家可归。", "结论：删去本步所列外部格的候选。"], resultLevel ? f.resultText() : "下一步：核对两组的候选并集与共享数字，找出锁扣。")
    }
}
