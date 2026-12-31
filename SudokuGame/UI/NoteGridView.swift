//
//  NoteGridView.swift
//  SudokuGame / UI
//
//  格内 3×3 候选笔记。当前高亮数字：对比色圆底 + 加粗数字。
//

import SwiftUI

struct NoteLayout: Equatable {
    let mask: CellMask
    var visible: CellMask { (mask & SudokuConstants.allDigits) | eliminated }
    let eliminated: CellMask
    let highlight: Int?

    init(mask: CellMask, highlight: Int?, eliminations: [Int]) {
        var removed: CellMask = 0
        for d in eliminations where (1...9).contains(d) { removed |= SudokuConstants.bit(d) }
        eliminated = removed
        // 提示可删除玩家还未记下的候选；删除线优先于同数高亮。
        self.mask = mask
        if let highlight, (1...9).contains(highlight), mask & ~removed & SudokuConstants.bit(highlight) != 0 {
            self.highlight = highlight
        } else {
            self.highlight = nil
        }
    }

    static func center(_ digit: Int, side: CGFloat, step: CGFloat, rightToLeft: Bool) -> CGPoint {
        let col = (digit - 1) % 3 - 1
        let row = (digit - 1) / 3 - 1
        return CGPoint(x: side / 2 + CGFloat(rightToLeft ? -col : col) * step,
                       y: side / 2 + CGFloat(row) * step)
    }
}

/// 笔记没有独立交互；整格的点击与无障碍朗读仍由 BoardCellView 负责。
public struct NoteGridView: View, Equatable {
    @Environment(\.palette) private var palette
    @Environment(\.layoutDirection) private var direction
    let layout: NoteLayout
    let size: CGFloat
    let selected: Bool

    public nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.layout == rhs.layout && lhs.size == rhs.size && lhs.selected == rhs.selected
    }

    public var body: some View {
        let step = size / 3.15
        let base = selected ? palette.onSelected : palette.note
        let wrong = palette.wrong
        let match = palette.noteMatchColors(selected: selected)
        let rtl = direction == .rightToLeft
        Canvas { context, _ in
            var remaining = layout.visible
            while remaining != 0 {
                let digit = SudokuConstants.digit(remaining)
                remaining &= remaining - 1
                let center = NoteLayout.center(digit, side: size, step: step, rightToLeft: rtl)
                let highlighted = layout.highlight == digit
                let eliminated = layout.eliminated & SudokuConstants.bit(digit) != 0
                if highlighted {
                    let rect = CGRect(x: center.x - step / 2, y: center.y - step / 2, width: step, height: step)
                    context.fill(Path(ellipseIn: rect), with: .color(match.fill))
                }
                let text = Text("\(digit)")
                    .font(.system(size: step * (highlighted ? 0.86 : 0.76),
                                  weight: highlighted ? .black : (eliminated ? .bold : .semibold),
                                  design: .rounded))
                    .foregroundStyle(eliminated ? wrong : (highlighted ? match.text : base))
                    .strikethrough(eliminated, color: wrong)
                context.draw(text, at: center, anchor: .center)
            }
        }
        .frame(width: size, height: size)
        .transaction { $0.animation = nil }
    }
}
