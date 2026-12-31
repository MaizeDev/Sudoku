//
//  HintWalkthrough.swift
//  SudokuGame / Core
//
//  提示的逐步拆解：每一帧 = 一句话 + 棋盘上点亮的内容（逐帧累积）。
//  本步与当前盘面对不上时返回 nil，界面回退到文字讲解。
//

import Foundation

final class HintWalkthrough {
    /// key：依据；alt：第二组依据；out：要删掉的候选。
    enum Tone { case key, alt, endpoint, out }

    struct Block: Hashable {
        let source: Int
        let target: Int
    }

    struct Link: Hashable {
        let from: Int, fromDigit: Int
        let to: Int, toDigit: Int
        let strong: Bool
    }

    struct Frame {
        var caption: String
        var evidence: [Int] = []          // 单数技巧：已点亮的证据格
        var struck: [Int] = []            // 唯一余数：已排除的数字
        var blocks: [Block] = []          // 隐性唯一：被挡住的空格
        var newCount = 0                  // 本帧新增项数，用于错开动画
        var marks: [Int: [Int: Tone]] = [:]
        var links: [Link] = []
        var currentLink: Link?
        var reveals = false
    }

    let step: SolveStep
    let grid: CandidateGrid
    var frames: [Frame] = []
    var related: Set<Int> = []
    /// 填数类技巧的目标格。
    var target: Int?
    var digit: Int?
    var isNakedSingle: Bool { step.technique == .nakedSingle }

    init?(hint: HintResult, notes: [CellMask]) {
        guard let grid = hint.evidenceGrid else { return nil }
        let step = hint.step
        self.step = step
        self.grid = grid
        for p in step.placements {
            guard has(p.cell, p.digit) else { return nil }
        }
        for e in step.eliminations {
            guard e.digits.allSatisfy({ has(e.cell, $0) }) else { return nil }
        }
        target = step.placements.first?.cell
        digit = step.placements.first?.digit ?? step.digit

        let built: Bool
        switch step.technique {
        case .nakedSingle: built = nakedSingle()
        case .hiddenSingle: built = hiddenSingle(notes: notes)
        case .pointing, .claiming: built = intersection()
        case .nakedPair, .nakedTriple: built = nakedSubset()
        case .hiddenPair, .hiddenTriple: built = hiddenSubset()
        case .xWing, .swordfish, .jellyfish: built = fish()
        case .bugPlusOne: built = bugPlusOne()
        case .xyWing: built = xyWing()
        case .xyzWing: built = xyzWing()
        case .wWing: built = wWing()
        case .alsXZ: built = alsXZ()
        case .skyscraper, .xChain, .aic: built = chain()
        case .simpleColoring: built = coloring()
        }
        guard built, !frames.isEmpty else { return nil }
    }

    func frame(_ index: Int) -> Frame { frames[min(max(index, 0), frames.count - 1)] }

    /// 某一帧需要保持明亮的格子。
    func lit(_ index: Int) -> Set<Int> {
        let f = frame(index)
        return related.union(f.evidence).union(f.marks.keys)
    }

    // MARK: - 公共工具

    func candidateMask(_ cell: Int) -> CellMask {
        grid.values[cell] == 0 ? grid.cand[cell] : 0
    }

    func candidates(_ cell: Int) -> [Int] { SudokuConstants.digits(candidateMask(cell)) }

    func has(_ cell: Int, _ d: Int) -> Bool {
        (1...9).contains(d) && candidateMask(cell) & SudokuConstants.bit(d) != 0
    }

    var units: [Int] { step.pattern.units.compactMap { HintFacts.unitIndex($0) } }

    func name(_ cell: Int) -> String { "\(cell / 9 + 1)行\(cell % 9 + 1)列" }

    func list(_ ds: [Int]) -> String { ds.sorted().map(String.init).joined(separator: "、") }

    func sees(_ a: Int, _ b: Int) -> Bool {
        a != b && (a / 9 == b / 9 || a % 9 == b % 9
                   || SudokuConstants.boxIndex(a) == SudokuConstants.boxIndex(b))
    }

    /// 在上一帧基础上追加一帧。
    func add(_ caption: String, _ change: (inout Frame) -> Void = { _ in }) {
        var f = frames.last ?? Frame(caption: "")
        f.caption = caption
        f.newCount = 0
        f.currentLink = nil
        change(&f)
        frames.append(f)
    }

    /// 结尾两帧：标红要删的候选，再给结论。
    func finishEliminations(_ reason: String) {
        let elims = step.eliminations
        add(reason) { f in
            for e in elims {
                for d in e.digits { f.marks[e.cell, default: [:]][d] = .out }
            }
        }
        add("删掉这些红色候选") { $0.reveals = true }
    }
}

/// 棋盘和提示卡共用一份推理。即使无法拆解，也只生成一次回退文案。
final class HintPlaybackPlan {
    let hint: HintResult
    let notes: [CellMask]?
    let walk: HintWalkthrough?
    let beats: [Beat]

    init(hint: HintResult, notes: [CellMask]?) {
        self.hint = hint
        self.notes = notes
        walk = notes.flatMap { HintWalkthrough(hint: hint, notes: $0) }
        beats = Self.makeBeats(hint: hint, walk: walk)
    }

    /// 一步讲解：一句话配一个棋盘画面。
    struct Beat {
        let stage: Int
        let links: Int
        let caption: String
    }

    private static func makeBeats(hint: HintResult, walk: HintWalkthrough?) -> [Beat] {
        // 拆解模式下 hintLinks 复用为帧序号
        if let walk {
            return walk.frames.enumerated().map { n, f in
                Beat(stage: f.reveals ? 2 : 1, links: n, caption: f.caption)
            }
        }
        let step = hint.step
        let d = step.digit.map { "\($0)" }
        let chain = step.chain ?? []
        var list = [Beat(stage: 0, links: 0, caption: "先看框出的\(unitText(hint))。")]
        list.append(Beat(stage: 1, links: 0, caption: chain.count >= 2 && d != nil
                         ? "盯住数字 \(d!)，关键是框出的这几格。" : "再看框出的关键格。"))
        let pairs = Array(zip(chain, chain.dropFirst()))
        if pairs.count > 6 {
            list.append(Beat(stage: 1, links: pairs.count, caption: "沿着连线看：实线表示至少一个成立，虚线表示不能同时成立。"))
        } else {
            for (i, (a, b)) in pairs.enumerated() {
                let rule = a.linkToNext == .strong ? "至少有一个成立" : "不能同时成立"
                list.append(Beat(stage: 1, links: i + 1,
                                 caption: "\(short(a.cell)) 的 \(a.digit) 和 \(short(b.cell)) 的 \(b.digit)：\(rule)。"))
            }
        }
        let end = step.placements.isEmpty
            ? "所以红框里的候选不可能成立，可以删掉。"
            : "所以" + step.placements.map { "\(short($0.cell)) 填 \($0.digit)" }.joined(separator: "，") + "。"
        list.append(Beat(stage: 2, links: pairs.count, caption: end))
        return list
    }

    private static func short(_ cell: Int) -> String { "\(cell / 9 + 1)行\(cell % 9 + 1)列" }

    private static func unitText(_ hint: HintResult) -> String {
        let names = hint.step.pattern.units.compactMap { label -> String? in
            guard let first = label.first, let n = Int(label.dropFirst()) else { return nil }
            switch first {
            case "R": return "第 \(n) 行"
            case "C": return "第 \(n) 列"
            case "B": return "第 \(n) 宫"
            default: return nil
            }
        }
        return names.isEmpty ? "区域" : names.joined(separator: "、")
    }
}
