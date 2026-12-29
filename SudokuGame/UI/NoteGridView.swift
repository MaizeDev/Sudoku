//
//  NoteGridView.swift
//  SudokuGame / UI
//
//  格内 3×3 候选笔记。当前高亮数字：浅色圆底 + 加粗数字。
//

import SwiftUI

public struct NoteGridView: View {
    let mask: CellMask
    let size: CGFloat
    let highlight: Int?
    let eliminations: [Int]
    let palette: Palette
    var selected: Bool = false

    public var body: some View {
        let step = size / 3.15
        VStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { col in
                        note(row * 3 + col + 1, step: step)
                    }
                }
            }
        }
        .frame(width: size, height: size)
    }

    @ViewBuilder
    private func note(_ digit: Int, step: CGFloat) -> some View {
        let present = mask & SudokuConstants.bit(digit) != 0
        let eliminated = eliminations.contains(digit)
        let highlighted = present && !eliminated && digit == highlight
        if present || eliminated {
            let baseColor = selected ? palette.onSelected : palette.note
            let matchTint = selected ? palette.onSelected : palette.accent
            let matchFill = palette.noteMatchFill ?? matchTint.opacity(0.22)
            let matchText = palette.noteMatchFill == nil ? matchTint : palette.onAccent
            Text("\(digit)")
                .font(.system(size: step * (highlighted ? 0.86 : 0.76),
                              weight: highlighted ? .black : (eliminated ? .bold : .semibold),
                              design: .rounded))
                .foregroundStyle(eliminated ? palette.wrong : (highlighted ? matchText : baseColor))
                .strikethrough(eliminated, color: palette.wrong)
                .minimumScaleFactor(0.5)
                // 圆底跟随数字的固定格位，切换高亮时不改变布局或插值文字样式。
                .frame(width: step, height: step, alignment: .center)
                .background {
                    Circle().fill(highlighted ? matchFill : .clear)
                }
                .transaction { $0.animation = nil }
        } else {
            Color.clear.frame(width: step, height: step)
        }
    }
}
