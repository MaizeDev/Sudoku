//
//  HintEngine.swift
//  SudokuGame / Core
//
//  三级提示入口：统一生成「方向线索 → 完整推理 → 具体结论」的结构化提示。
//  推理内容由 HintExplanation 按真实 SolveStep 证据生成；本文件不再用泛泛话术拼提示。
//

import Foundation

/// 提示等级：指区域 → 指技巧 → 给结果。
public enum HintLevel: Int, Codable, CaseIterable, Sendable {
    case area = 1
    case technique = 2
    case result = 3

    public var title: String {
        switch self {
        case .area: return "指区域"
        case .technique: return "指技巧"
        case .result: return "给结果"
        }
    }

    public var explanation: String {
        switch self {
        case .area: return "指出值得观察的区域、数字与依据"
        case .technique: return "讲清技巧的前提、角色与完整推理链"
        case .result: return "在同样推理上说明具体填数或删候选"
        }
    }
}

/// 单次提示的结果。
///
/// 旧字段（`level/step/text/highlightUnits/highlightCells`）保持兼容；
/// 新字段把「标题 — 一句结论 — 编号推理 — 明确动作」分开，供可读提示面板使用。
/// `text` 始终是由 `lead`、`reasoning`、`conclusion` 拼成的紧凑全文。
public struct HintResult: Equatable, Sendable {
    public var level: HintLevel
    public var step: SolveStep
    /// 本步推理时的候选快照，供文字、棋盘和应用动作共用。
    var evidenceGrid: CandidateGrid?
    public var text: String
    /// 高亮的单元下标（0...26），用于区域提示。
    public var highlightUnits: [Int]
    /// 高亮的格子（去重、升序）。
    public var highlightCells: [Int]
    /// 标题，例如“隐性唯一 · 第6行”或“观察线索 · 第6行”。
    public var title: String
    /// 一句话核心结论（按等级控制揭示程度）。
    public var lead: String
    /// 按「前提 → 排除/传播 → 结论」排序的编号解释段落（不含序号，UI 负责编号）。
    public var reasoning: [String]
    /// 明确动作：哪格填几、删哪些候选；低等级为下一步应关注什么。
    public var conclusion: String

    /// 旧调用兼容初始化。新字段有默认值；旧的五参调用及 `text:` 标签都继续可用。
    public init(level: HintLevel, step: SolveStep, text: String, highlightUnits: [Int], highlightCells: [Int],
                title: String = "", lead: String = "", reasoning: [String] = [], conclusion: String = "") {
        self.level = level
        self.step = step
        self.text = text
        self.highlightUnits = highlightUnits
        self.highlightCells = highlightCells
        self.title = title
        self.lead = lead
        self.reasoning = reasoning
        self.conclusion = conclusion
    }

    /// 结构化初始化：`text` 自动由 lead / 编号 reasoning / conclusion 拼成。
    public init(level: HintLevel, step: SolveStep,
                title: String, lead: String, reasoning: [String], conclusion: String,
                highlightUnits: [Int], highlightCells: [Int]) {
        self.init(level: level, step: step,
                  text: Self.composeText(lead: lead, reasoning: reasoning, conclusion: conclusion),
                  highlightUnits: highlightUnits, highlightCells: highlightCells,
                  title: title, lead: lead, reasoning: reasoning, conclusion: conclusion)
    }

    /// 紧凑全文：一句结论 + 编号推理 + 醒目结论。
    public static func composeText(lead: String, reasoning: [String], conclusion: String) -> String {
        var blocks: [String] = []
        if !lead.isEmpty { blocks.append(lead) }
        if !reasoning.isEmpty {
            blocks.append(reasoning.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n"))
        }
        if !conclusion.isEmpty { blocks.append("结论：\(conclusion)") }
        return blocks.joined(separator: "\n")
    }
}

public enum HintEngine {

    /// 给定当前盘面，计算按难度排序的下一条可进展步骤（自动候选，不依赖玩家是否记了笔记）。
    /// 返回 `nil` 表示盘面冲突、已完成，或当前已实现技巧都找不到可进展步骤；调用方应如实说明，不要编造提示。
    public static func nextStep(board: Board, notes: [CellMask]? = nil) -> SolveStep? {
        _ = notes // 候选始终由盘面现场计算；解析器不会声称玩家已有哪些笔记。
        guard board.isValid else { return nil }
        let g = CandidateGrid(board: board)
        for t in HumanSolver.techniqueOrder {
            // 提示优先从「宫」解释隐性唯一（最容易观察）；求解器与评分仍用默认顺序
            let found = t == .hiddenSingle
                ? TechniqueFinder.hiddenSingle(g, unitOrder: Array(18..<27) + Array(0..<18))
                : TechniqueFinder.find(t, in: g)
            if let m = found {
                return SolveStep(technique: t, digit: m.digit,
                                 pattern: SolvePattern(cells: m.patternCells,
                                                       units: m.patternUnits.map { UnitLabel.label($0) }),
                                 eliminations: m.eliminations.map { Elimination(cell: $0.cell, digits: SudokuConstants.digits($0.mask)) },
                                 placements: m.placements, chain: m.chain, chainClosed: m.chainClosed,
                                 chainType: m.chainType, score: t.weight)
            }
        }
        return nil
    }

    /// 计算指定等级的提示；无可用步骤时返回 nil（与旧接口一致）。
    public static func hint(board: Board, level: HintLevel) -> HintResult? {
        guard let step = nextStep(board: board) else { return nil }
        return present(step: step, level: level, board: board)
    }

    /// 统一呈现入口（唯一构造 HintResult 的地方）。
    /// `board` 可选：提供时仅在盘面自动候选与本步完全一致时用于点名候选；否则保守退回仅基于 step 的推理，绝不杜撰候选。
    public static func present(step: SolveStep, level: HintLevel, board: Board?) -> HintResult {
        let grid = consistentGrid(step: step, board: board)
        return present(step: step, level: level, grid: grid)
    }

    /// 两参转发，兼容只持有 SolveStep 的调用方。
    public static func present(step: SolveStep, level: HintLevel) -> HintResult {
        present(step: step, level: level, board: nil)
    }

    /// 内部入口：允许测试直接注入构造样例的候选网格。
    static func present(step: SolveStep, level: HintLevel, grid: CandidateGrid?) -> HintResult {
        let presentation = HintExplanation.make(step: step, level: level, grid: grid)
        var result = HintResult(level: level, step: step,
                          title: presentation.title, lead: presentation.lead,
                          reasoning: presentation.reasoning, conclusion: presentation.conclusion,
                          highlightUnits: presentation.highlightUnits,
                          highlightCells: presentation.highlightCells)
        result.evidenceGrid = grid
        return result
    }

    /// 无可用步骤时的诚实说明：不构造 HintResult，也不编造推理。
    public static func noStepReason(board: Board) -> String {
        if !board.isValid { return "盘面有同行、同列或同宫重复的数字，请先撤销或改正冲突；当前不能可靠推理。" }
        if board.values.allSatisfy({ $0 != 0 }) { return "盘面已经填满，没有待提示的空格。" }
        return "当前盘面未找到已实现的逻辑技巧可直接推进；这不等于题目无解，可先撤销最近几步或检查已填数字。"
    }

    /// 只有全部模式格、落子格、待删候选都与当前盘面自动候选吻合时才返回网格。
    private static func consistentGrid(step: SolveStep, board: Board?) -> CandidateGrid? {
        guard let board, board.isValid else { return nil }
        let g = CandidateGrid(board: board)
        guard !step.placements.isEmpty || !step.eliminations.isEmpty else { return nil }
        for c in Set(step.pattern.cells) where g.values[c] != 0 { return nil }
        for p in step.placements {
            guard g.values[p.cell] == 0, g.cand[p.cell] & SudokuConstants.bit(p.digit) != 0 else { return nil }
        }
        for e in step.eliminations {
            guard g.values[e.cell] == 0 else { return nil }
            for d in e.digits where g.cand[e.cell] & SudokuConstants.bit(d) == 0 { return nil }
        }
        return g
    }
}

/// 技巧通俗解释（i18n key 约定：technique.<NAME>.explain）。保留旧接口，供旧调用/文案复用。
/// 新的可读推理由 HintExplanation 按本步真实坐标与候选生成。
public enum TechniqueText {
    public static func explain(_ step: SolveStep) -> String {
        let d = step.digit.map { "数字 \($0) " } ?? ""
        switch step.technique {
        case .nakedSingle:
            return "这一格只剩一个候选数，直接填入即可。"
        case .hiddenSingle:
            return "在它所在的行/列/宫里，这个数字只有这一个位置可放。"
        case .pointing:
            return "\(d)在一个宫里只出现在同一行（或列），那么这一行（列）宫外的这个数字都可以排除。"
        case .claiming:
            return "\(d)在一行（或列）里只出现在同一个宫中，那么宫里其他格子的这个数字都可以排除。"
        case .nakedPair:
            return "同一区域里有两格只包含相同的两个候选数，这两个数就不能再出现在区域的其他格子。"
        case .hiddenPair:
            return "两个数字在同一区域里都只出现在同样的两格中，这两格就只能填这两个数，其他候选可删除。"
        case .nakedTriple:
            return "同一区域里三格的候选并集恰好是三个数，这三个数被这三格锁定，区域里其他格不能再含它们。"
        case .hiddenTriple:
            return "三个数字在同一区域里都只出现在同样的三格中，这三格的其他候选都可以删除。"
        case .xWing:
            return "\(d)在两行（列）中都只出现在相同的两列（行），形成一个矩形；矩形外的这两列（行）里可以排除这个数字。"
        case .skyscraper:
            return "\(d)在两行（列）中各有两处候选，其中一端共列（行）对齐。两个“楼顶”至少一个必为真，它们共同影响的格子可排除该数字。"
        case .xyWing:
            return "枢纽格只有两个候选（X、Y），它的两个双值同伴分别共享 X、Z 与 Y、Z；无论枢纽取哪个，Z 都落在某个同伴里，同时看见两个同伴的格子可排除 Z。"
        case .bugPlusOne:
            return "盘面几乎呈现“每个候选数在区域内都成对出现”的 BUG 形态，只有一格多出一个候选，这格就必须取这个额外候选。"
        case .swordfish:
            return "\(d)在三行中都只出现在相同的三列（行），形成三阶鱼；这三列（行）里其余位置的该数字可以排除。"
        case .xyzWing:
            return "枢纽格有三个候选（X、Y、Z），两个双值同伴合起来覆盖这三个数并都含 Z；同时看见枢纽与两个同伴的格子可排除 Z。"
        case .wWing:
            return "两个相同的双值格被数字 \(d) 的共轭对（强链）桥接；两端都含的另一个候选 Z 可以从同时看见这两格的格子中排除。"
        case .simpleColoring:
            return "把数字 \(d) 的共轭对交替染成两色：同色相冲则该色全假；若某候选同时看见两色，或与两色都构成共轭，则可排除。"
        case .jellyfish:
            return "\(d)在四行中都只出现在相同的四列（行），形成四阶鱼；这四列（行）里其余位置的该数字可以排除。"
        case .xChain:
            return "从候选 \(d) 的一个强链端点出发，强弱链交替推理；链首尾若同时杀死某个候选，则该候选不成立。路径上实线为强链、虚线为弱链。"
        case .aic:
            return "沿候选节点强弱链交替推理，链的两端至少一端为真；同时与两端构成弱链的候选可以删除。实线是强链，虚线是弱链。"
        case .alsXZ:
            return "两个几乎锁定集（ALS）共享至少两个数字、且其中一个数字的公共位彼此互见，则不被限制的公共数字不能出现在同时看见两组该数字位置的外部格子中。"
        }
    }
}
