//
//  HintWalkthrough+Singles.swift
//  SudokuGame / Core
//
//  唯一余数、隐性唯一、BUG+1。
//

import Foundation

extension HintWalkthrough {
    func nakedSingle() -> Bool {
        guard let t = target, let d = digit else { return false }
        let houses = [t / 9, 9 + t % 9, 18 + SudokuConstants.boxIndex(t)]
        related = Set(houses.flatMap { SudokuConstants.units[$0] })
        add("看这一格，它能填什么？")
        for (unit, label) in zip(houses, ["行", "列", "宫"]) {
            let struck = frames[frames.count - 1].struck
            var found: [(cell: Int, value: Int)] = []
            for cell in SudokuConstants.units[unit] {
                let v = Int(grid.values[cell])
                if v != 0, v != d, !struck.contains(v), !found.contains(where: { $0.value == v }) {
                    found.append((cell, v))
                }
            }
            if found.isEmpty { continue }
            let verb = struck.isEmpty ? "已经有" : "又排除了"
            add("这一\(label)\(verb) \(list(found.map(\.value)))") { f in
                f.evidence += found.map(\.cell)
                f.struck += found.map(\.value)
                f.newCount = found.count
            }
        }
        guard candidates(t) == [d], let last = frames.last else { return false }
        let excluded = (1...9).filter { $0 != d && !last.struck.contains($0) }
        if !excluded.isEmpty {
            add("这格的候选笔记还排除了 \(list(excluded))") { f in
                f.struck += excluded
                f.newCount = excluded.count
            }
        }
        add("只剩 \(d)，这一格填 \(d)") { $0.reveals = true }
        return true
    }

    func hiddenSingle(notes: [CellMask]) -> Bool {
        guard let t = target, let d = digit, let unit = units.first else { return false }
        let house = SudokuConstants.units[unit]
        let label = HintFacts.unit(unit)
        let empties = house.filter { grid.values[$0] == 0 }
        related = Set(house)
        // 笔记齐全且与实际候选一致时，直接从笔记切入
        let noted = notes.count == 81 && empties.allSatisfy { notes[$0] == grid.cand[$0] }
        add(noted ? "看\(label)的笔记：\(d) 只出现了一次" : "看\(label)：数字 \(d) 能放在哪？")

        guard grid.positions(of: d, in: unit) == [t] else { return false }
        var open = Set(empties.filter { $0 != t })
        let sources = (0..<81).filter { Int(grid.values[$0]) == d }
        var first = true
        while !open.isEmpty {
            // 每次挑挡住空格最多的那个 d，步骤最少
            let ranked = sources.map { s in (s, open.filter { sees(s, $0) }.sorted()) }
            guard let best = ranked.max(by: { $0.1.count < $1.1.count }), !best.1.isEmpty else {
                add("其余 \(open.count) 个空格的候选笔记已排除 \(d)") { f in
                    for c in open { f.marks[c] = [:] }
                }
                break
            }
            let lead = first && noted ? "因为" : ""
            add("\(lead)这个 \(d) 挡住了\(first ? "" : "另外") \(best.1.count) 个空格") { f in
                f.evidence.append(best.0)
                f.blocks += best.1.map { Block(source: best.0, target: $0) }
                f.newCount = best.1.count
            }
            open.subtract(best.1)
            first = false
        }
        add("\(label)里只有这一格能放 \(d)") { $0.reveals = true }
        return true
    }

    func bugPlusOne() -> Bool {
        guard let t = target, let d = digit else { return false }
        related = Set(SudokuConstants.units[t / 9])
        add("其余空格都只剩 2 个候选，只有这一格有 3 个") { f in
            for c in candidates(t) { f.marks[t, default: [:]][c] = .alt }
        }
        let twins = SudokuConstants.units[t / 9].filter { has($0, d) }
        add("这一行里，\(d) 出现了 \(twins.count) 次") { f in
            for c in twins { f.marks[c, default: [:]][d] = .key }
        }
        add("如果这格不是 \(d)，候选全部成对，题目会出现两个解")
        add("题目只有一个解，所以这格填 \(d)") { $0.reveals = true }
        return true
    }
}
