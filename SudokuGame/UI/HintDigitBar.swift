//
//  HintDigitBar.swift
//  SudokuGame / UI
//
//  唯一余数的 1–9 排除条。
//

import SwiftUI

struct HintDigitBar: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let walk: HintWalkthrough
    let frame: HintWalkthrough.Frame
    let animate: Bool

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: typeSize.isAccessibilitySize ? 3 : 9), spacing: 4) {
            ForEach(1...9, id: \.self) { n in
                let order = frame.struck.firstIndex(of: n)
                let out = order != nil
                let answer = frame.reveals && n == (walk.digit ?? 0)
                Text("\(n)")
                    .font(.headline.monospacedDigit())
                    .strikethrough(out)
                    .foregroundStyle(answer ? palette.onAccent
                                     : (out ? palette.textSecondary.opacity(0.35) : palette.textPrimary))
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(answer ? palette.accent : palette.textSecondary.opacity(out ? 0.04 : 0.12)))
                    .animation(animate ? .easeOut(duration: 0.25).delay(delay(order)) : nil, value: out)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("已排除 " + frame.struck.sorted().map(String.init).joined(separator: " "))
    }

    private func delay(_ order: Int?) -> Double {
        guard let order else { return 0 }
        return Double(max(0, order - (frame.struck.count - frame.newCount))) * 0.18
    }
}
