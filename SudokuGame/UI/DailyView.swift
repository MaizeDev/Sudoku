//
//  DailyView.swift
//  SudokuGame / UI
//
//  仅查看已完成日期的成绩。
//

import SwiftUI

struct DailyResultView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    let dateKey: String
    let dismiss: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.32)
                .ignoresSafeArea()
                .onTapGesture(perform: dismiss)
                .accessibilityHidden(true)
            ViewThatFits(in: .vertical) {
                card.fixedSize(horizontal: false, vertical: true)
                ScrollView { card }.scrollBounceBehavior(.basedOnSize)
            }
            .padding(20)
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, dismiss)
    }

    private var card: some View {
        VStack(spacing: 16) {
            Text(dateKey)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(palette.textSecondary)
            if let record = model.dailyRecords[dateKey] {
                Label("挑战已完成", systemImage: "checkmark.circle.fill")
                    .font(.title2.bold())
                    .foregroundStyle(palette.accent)
                    .accessibilityAddTraits(.isHeader)
                Text("\(record.difficulty.displayName) · 用时 \(TimeText.format(record.seconds)) · 错误 \(record.mistakes) 次")
                    .font(.subheadline.monospacedDigit())
                    .accessibilityIdentifier("daily_result")
                Button("知道了", action: dismiss)
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("daily_close")
            }
        }
        .controlSize(.large)
        .fixedSize(horizontal: false, vertical: true)
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(maxWidth: 360)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 28))
    }
}
