//
//  HintWalkthrough+Chains.swift
//  SudokuGame / Core
//
//  摩天楼、X-Chain、AIC（强弱交替链）与单数链染色。
//

import Foundation

extension HintWalkthrough {
    func chain() -> Bool {
        let c = step.chain ?? []
        guard c.count >= 4, let head = c.first, let tail = c.last else { return false }
        related = Set(c.map(\.cell))
        add("先假设 \(name(head.cell)) 的 \(head.digit) 不成立") { f in
            f.marks[head.cell, default: [:]][head.digit] = .alt
        }
        for (a, b) in zip(c, c.dropFirst()) {
            let strong = a.linkToNext == .strong
            let rule = strong ? "至少一个成立" : "不能同时成立"
            add("\(name(a.cell))的 \(a.digit) 与 \(name(b.cell))的 \(b.digit)：\(rule)") { f in
                // 强弱交替着色：橙色为假，绿色随之为真
                if f.marks[b.cell]?[b.digit] == nil {
                    f.marks[b.cell, default: [:]][b.digit] = strong ? .key : .alt
                }
                f.links.append(Link(from: a.cell, fromDigit: a.digit, to: b.cell, toDigit: b.digit, strong: strong))
            }
        }
        add("顺着链推下来：两个端点至少有一个成立") { f in
            f.marks[head.cell, default: [:]][head.digit] = .key
            f.marks[tail.cell, default: [:]][tail.digit] = .key
        }
        finishEliminations("和两个端点都冲突的候选，一定是错的")
        return true
    }

    func coloring() -> Bool {
        guard let d = step.digit else { return false }
        let cells = step.pattern.cells
        var color: [Int: Int] = [:]
        var edges: [(Int, Int)] = []
        guard let start = cells.first else { return false }
        color[start] = 0
        var queue = [start]
        var head = 0
        while head < queue.count {
            let a = queue[head]
            head += 1
            for unit in SudokuConstants.units where unit.contains(a) {
                let spots = unit.filter { has($0, d) }
                guard spots.count == 2, let b = spots.first(where: { $0 != a }), color[b] == nil else { continue }
                color[b] = 1 - color[a, default: 0]
                edges.append((a, b))
                queue.append(b)
            }
        }
        guard color.count == cells.count else { return false }
        related = Set(cells)
        add("盯住数字 \(d)：只有两个位置的地方，必有一个成立")
        for (a, b) in edges {
            add("\(name(a)) 和 \(name(b)) 一真一假，染成两种颜色") { f in
                f.marks[a, default: [:]][d] = color[a] == 0 ? .key : .alt
                f.marks[b, default: [:]][d] = color[b] == 0 ? .key : .alt
                f.links.append(Link(from: a, fromDigit: d, to: b, toDigit: d, strong: true))
            }
        }
        add("绿色和橙色，必定有一整组是对的")
        if step.eliminations.allSatisfy({ color[$0.cell] != nil }) {
            finishEliminations("同一种颜色的两格互相冲突，所以这一色全错")
        } else {
            finishEliminations("同时看得见两种颜色的格子，不能填 \(d)")
        }
        return true
    }
}
