//
//  HintWalkthrough+Subsets.swift
//  SudokuGame / Core
//
//  区块摒除、数对 / 三链数、鱼。
//

import Foundation

extension HintWalkthrough {
    func intersection() -> Bool {
        let u = units
        guard u.count >= 2, let d = step.digit else { return false }
        let (base, other) = (u[0], u[1])
        let cells = step.pattern.cells
        related = Set(SudokuConstants.units[base] + SudokuConstants.units[other])
        add("先看\(HintFacts.unit(base))里的数字 \(d)")
        add("\(HintFacts.unit(base))里，\(d) 只能放在这 \(cells.count) 格") { f in
            for c in cells { f.marks[c, default: [:]][d] = .key }
        }
        add("它们都在\(HintFacts.unit(other))，所以\(HintFacts.unit(other))的 \(d) 一定在其中")
        finishEliminations("\(HintFacts.unit(other))的其他格子就不能再放 \(d)")
        return true
    }

    func nakedSubset() -> Bool {
        guard let unit = units.first else { return false }
        let cells = step.pattern.cells
        let digits = Set(cells.flatMap { candidates($0) })
        guard digits.count == cells.count else { return false }
        related = Set(SudokuConstants.units[unit])
        add("在\(HintFacts.unit(unit))里找候选很少的格子")
        for c in cells {
            let cs = candidates(c)
            add("\(name(c))只能是 \(list(cs))") { f in
                for d in cs { f.marks[c, default: [:]][d] = .key }
            }
        }
        add("\(cells.count) 个格子正好分掉 \(list(Array(digits))) 这 \(digits.count) 个数")
        finishEliminations("\(HintFacts.unit(unit))的其他格子不能再用它们")
        return true
    }

    func hiddenSubset() -> Bool {
        guard let unit = units.first else { return false }
        let cells = step.pattern.cells
        var kept = Set<Int>()
        for c in cells {
            let removed = step.eliminations.first { $0.cell == c }?.digits ?? []
            kept.formUnion(candidates(c).filter { !removed.contains($0) })
        }
        guard kept.count == cells.count else { return false }
        related = Set(SudokuConstants.units[unit])
        add("看\(HintFacts.unit(unit))里 \(list(Array(kept))) 的位置")
        for d in kept.sorted() {
            let spots = cells.filter { has($0, d) }
            add("\(d) 只能放在这 \(spots.count) 格") { f in
                for c in spots { f.marks[c, default: [:]][d] = .key }
            }
        }
        add("\(kept.count) 个数占满了这 \(cells.count) 格")
        finishEliminations("所以这几格里的其他候选都放不进来")
        return true
    }

    func fish() -> Bool {
        let bases = units
        guard let d = step.digit, let first = bases.first else { return false }
        let rowBase = first < 9
        let cells = step.pattern.cells
        let covers = Set(cells.map { rowBase ? 9 + $0 % 9 : $0 / 9 }).sorted()
        related = Set((bases + covers).flatMap { SudokuConstants.units[$0] })
        add("盯住数字 \(d)，看 \(bases.count) 条\(rowBase ? "行" : "列")")
        for unit in bases {
            let spots = cells.filter { SudokuConstants.units[unit].contains($0) }
            add("\(HintFacts.unit(unit))里，\(d) 只能在这 \(spots.count) 格") { f in
                for c in spots { f.marks[c, default: [:]][d] = .key }
            }
        }
        let coverNames = covers.map { HintFacts.unit($0) }.joined(separator: "、")
        add("这些位置只落在\(coverNames)，它们的 \(d) 已被这几\(rowBase ? "行" : "列")分完")
        finishEliminations("\(coverNames)的其他格子不能再放 \(d)")
        return true
    }
}
