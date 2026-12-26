//
//  HintWalkthrough+Wings.swift
//  SudokuGame / Core
//
//  XY-Wing、XYZ-Wing、W-Wing、ALS-XZ。
//

import Foundation

extension HintWalkthrough {
    private func show(_ cell: Int, _ caption: String, tone: Tone = .key) {
        let cs = candidates(cell)
        add(caption) { f in
            for d in cs { f.marks[cell, default: [:]][d] = tone }
        }
    }

    func xyWing() -> Bool {
        let cells = step.pattern.cells
        guard let z = step.digit, cells.count == 3,
              let pivot = cells.first(where: { !has($0, z) }) else { return false }
        let wings = cells.filter { $0 != pivot }
        let p = candidates(pivot)
        guard p.count == 2 else { return false }
        related = Set(cells)
        show(pivot, "中心格 \(name(pivot)) 只能是 \(list(p))", tone: .alt)
        for w in wings { show(w, "翼格 \(name(w)) 只能是 \(list(candidates(w)))") }
        for x in p {
            guard let w = wings.first(where: { has($0, x) }) else { return false }
            add("中心填 \(x)，\(name(w)) 就只能填 \(z)")
        }
        finishEliminations("两个翼至少有一个是 \(z)，同时看得见两翼的格子不能填 \(z)")
        return true
    }

    func xyzWing() -> Bool {
        let cells = step.pattern.cells
        guard let z = step.digit, cells.count == 3,
              let pivot = cells.first(where: { candidates($0).count == 3 }) else { return false }
        let wings = cells.filter { $0 != pivot }
        related = Set(cells)
        show(pivot, "中心格 \(name(pivot)) 可能是 \(list(candidates(pivot)))", tone: .alt)
        for w in wings { show(w, "翼格 \(name(w)) 只能是 \(list(candidates(w)))") }
        for x in candidates(pivot) where x != z {
            guard let w = wings.first(where: { has($0, x) }) else { return false }
            add("中心填 \(x)，\(name(w)) 就只能填 \(z)")
        }
        add("中心自己填 \(z) 也一样：三格里必有一个 \(z)")
        finishEliminations("同时看得见这三格的地方不能填 \(z)")
        return true
    }

    func wWing() -> Bool {
        let c = step.chain ?? []
        guard c.count == 4, let z = step.digit else { return false }
        let (a, x, y, b) = (c[0].cell, c[1].cell, c[2].cell, c[3].cell)
        let d = c[1].digit
        related = Set([a, x, y, b])
        add("\(name(a)) 和 \(name(b)) 的候选完全相同") { f in
            for cell in [a, b] {
                for n in candidates(cell) { f.marks[cell, default: [:]][n] = .alt }
            }
        }
        add("另一处的 \(d) 只有两个位置，必有一个成立") { f in
            f.marks[x, default: [:]][d] = .key
            f.marks[y, default: [:]][d] = .key
            f.links.append(Link(from: x, fromDigit: d, to: y, toDigit: d, strong: true))
        }
        add("\(name(x)) 是 \(d)，则 \(name(a)) 只能是 \(z)") { f in
            f.links.append(Link(from: a, fromDigit: d, to: x, toDigit: d, strong: false))
        }
        add("\(name(y)) 是 \(d)，则 \(name(b)) 只能是 \(z)") { f in
            f.links.append(Link(from: y, fromDigit: d, to: b, toDigit: d, strong: false))
        }
        finishEliminations("两端至少有一个 \(z)，同时看得见两端的格子不能填 \(z)")
        return true
    }

    func alsXZ() -> Bool {
        guard let z = step.digit, let sets = splitALS(z) else { return false }
        let (a, b, x) = sets
        related = Set(a + b)
        for (cells, label, tone) in [(a, "A", Tone.key), (b, "B", Tone.alt)] {
            let ds = Set(cells.flatMap { candidates($0) })
            add("\(label) 组：\(cells.count) 格共有 \(list(Array(ds))) 这 \(ds.count) 个候选") { f in
                for c in cells {
                    for d in candidates(c) { f.marks[c, default: [:]][d] = tone }
                }
            }
        }
        add("两组的 \(x) 互相看得见，所以 \(x) 最多进其中一组")
        add("没拿到 \(x) 的那组，剩下的数正好填满，必定含 \(z)")
        finishEliminations("看得见两组所有 \(z) 的格子，不能填 \(z)")
        return true
    }

    /// pattern 已排序丢失了分组，这里按 ALS 定义重新拆成两组。
    private func splitALS(_ z: Int) -> ([Int], [Int], Int)? {
        let cells = step.pattern.cells
        guard cells.count >= 2, cells.count <= 8 else { return nil }

        func isALS(_ set: [Int]) -> Bool {
            Set(set.flatMap { candidates($0) }).count == set.count + 1
                && SudokuConstants.units.contains { unit in set.allSatisfy { unit.contains($0) } }
        }

        for mask in 1..<((1 << cells.count) - 1) {
            let a = cells.indices.filter { mask & (1 << $0) != 0 }.map { cells[$0] }
            let b = cells.filter { !a.contains($0) }
            guard isALS(a), isALS(b) else { continue }
            let za = a.filter { has($0, z) }, zb = b.filter { has($0, z) }
            guard !za.isEmpty, !zb.isEmpty,
                  step.eliminations.allSatisfy({ e in (za + zb).allSatisfy { sees(e.cell, $0) } })
            else { continue }
            for x in 1...9 where x != z {
                let xa = a.filter { has($0, x) }, xb = b.filter { has($0, x) }
                if !xa.isEmpty, !xb.isEmpty, xa.allSatisfy({ p in xb.allSatisfy { sees(p, $0) } }) {
                    return (a, b, x)
                }
            }
        }
        return nil
    }
}
