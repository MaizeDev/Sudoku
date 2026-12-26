//
//  NoteGridView.swift
//  SudokuGame / UI
//
//  格内 3×3 候选笔记。当前高亮数字：实心色块 + 特粗反白字。
//

import SwiftUI

public struct NoteGridView: View {
    let mask: CellMask
    let size: CGFloat
    let highlight: Int?
    let eliminations: [Int]
    let palette: Palette
    /// 处在实心选中格上时反色。
    var inverted: Bool = false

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

    private func note(_ digit: Int, step: CGFloat) -> some View {
        let present = mask & SudokuConstants.bit(digit) != 0
        let eliminated = eliminations.contains(digit)
        let highlighted = present && !eliminated && digit == highlight
        return ZStack {
            if highlighted {
                Circle().fill((inverted ? palette.onAccent : palette.accent).opacity(0.22))
            }
            if present || eliminated {
                Text("\(digit)")
                    .font(.system(size: step * (highlighted ? 0.86 : 0.76),
                                  weight: highlighted ? .black : (eliminated ? .bold : .semibold),
                                  design: .rounded))
                    .foregroundStyle(eliminated ? palette.wrong
                                     : (inverted ? palette.onAccent : (highlighted ? palette.accent : palette.note)))
                    .strikethrough(eliminated, color: palette.wrong)
                    .minimumScaleFactor(0.5)
            }
        }
        .frame(width: step, height: step)
    }
}
