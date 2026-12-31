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
