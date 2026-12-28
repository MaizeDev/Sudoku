//
//  HintWalkthrough+Chains.swift
//  SudokuGame / Core
//
//  摩天楼、X-Chain、AIC（强弱交替链）与单数链染色。
//

import Foundation

extension HintWalkthrough {
    func chain() -> Bool {
        let nodes = step.chain ?? []
        guard nodes.count >= 4, nodes.count.isMultiple(of: 2),
              let head = nodes.first, let tail = nodes.last, tail.linkToNext == nil,
              nodes.allSatisfy({ has($0.cell, $0.digit) }) else { return false }
        related = Set(nodes.map(\.cell))
        add("假设 \(name(head.cell)) 不是 \(head.digit)。橙色表示排除，绿色表示推得成立。") { f in
            f.marks[head.cell, default: [:]][head.digit] = .alt
        }
        for (i, pair) in zip(nodes, nodes.dropFirst()).enumerated() {
            let (a, b) = pair
            let strong = i.isMultiple(of: 2)
            guard a.linkToNext == (strong ? .strong : .weak) else { return false }
            let premise: String
            if a.cell == b.cell {
                guard a.digit != b.digit, !strong || candidates(a.cell).count == 2 else { return false }
                premise = strong ? "这格只剩两个候选" : "一格只能填一个数"
            } else {
                guard a.digit == b.digit,
                      let unit = SudokuConstants.unitsOfCell[a.cell].first(where: {
                          SudokuConstants.units[$0].contains(b.cell) && (!strong || grid.positions(of: a.digit, in: $0).count == 2)
                      }) else { return false }
                let house = HintFacts.unit(unit)
                premise = strong ? "\(house)只有两处能填 \(a.digit)" : "\(house)不能重复填 \(a.digit)"
            }
            let from = "\(name(a.cell))\(strong ? "不是" : "是") \(a.digit)"
            let to = "\(name(b.cell))\(strong ? "必是" : "不是") \(b.digit)"
            add("\(premise)。\(from)，所以\(to)。") { f in
                f.marks[b.cell, default: [:]][b.digit] = strong ? .key : .alt
                let link = Link(from: a.cell, fromDigit: a.digit, to: b.cell, toDigit: b.digit, strong: strong)
                f.links.append(link)
                f.currentLink = link
            }
        }
        add("若起点不成立，终点就成立。所以紫圈两端至少有一个成立。") { f in
            // 撤销假设分支的真假颜色；端点只表示二者的析取，不表示各自为真。
            f.marks = [:]
            for node in [head, tail] { f.marks[node.cell, default: [:]][node.digit] = .endpoint }
            f.links = []
        }
        add("红色候选若成立，会同时排除两个紫圈，产生矛盾。") { f in
            for e in step.eliminations {
                for d in e.digits {
                    f.marks[e.cell, default: [:]][d] = .out
                    for end in [head, tail] {
                        f.links.append(Link(from: e.cell, fromDigit: d, to: end.cell, toDigit: end.digit, strong: false))
                    }
                }
            }
        }
        add("删掉与两端都冲突的红色候选") { $0.reveals = true }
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
        guard Set(color.keys) == Set(cells) else { return false }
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
