//
//  DailyView.swift
//  SudokuGame / UI
//
//  日历上的弹窗。选择难度只影响本次确认，不改变当前对局。
//

import SwiftUI

struct DailyChallengePrompt: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let dateKey: String
    @State var difficulty: Difficulty
    let ordinary: ((Difficulty) -> Void)?
    let dismiss: () -> Void

    private var status: DailyStatus { model.dailyStatus(for: dateKey) }
    private var isToday: Bool { dateKey == model.todayKey }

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
            if status == .completed, let record = model.dailyRecords[dateKey] {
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
            } else {
                Text("\(status == .inProgress ? "继续" : "开始")\(isToday ? "今日挑战" : "挑战")？")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                if status == .inProgress {
                    Text("\(difficulty.displayName) · 已用时 \(TimeText.format(model.dailyPlayedSeconds(for: dateKey)))")
                        .font(.subheadline.monospacedDigit())
                } else if isToday {
                    Picker("难度", selection: $difficulty) {
                        ForEach(Difficulty.allCases, id: \.self) { level in
                            Label(level.displayName, systemImage: level.symbolName).tag(level)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("daily_difficulty")
                    Text("填数、记笔记或使用提示后，难度将锁定。")
                        .font(.footnote).foregroundStyle(palette.textSecondary)
                } else {
                    Text("补做难度：\(model.mainDifficulty.displayName)\n补做不计入连续天数。")
                        .font(.subheadline).foregroundStyle(palette.textSecondary)
                }
                actions
                if let ordinary {
                    Button("改玩普通游戏") {
                        dismiss()
                        ordinary(difficulty)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("daily_ordinary")
                }
            }
        }
        .controlSize(.large)
        .fixedSize(horizontal: false, vertical: true)
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(maxWidth: 360)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 28))
    }

    private var actions: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Button(role: .cancel, action: dismiss) {
                Text("取消").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .accessibilityIdentifier("daily_cancel")
            Button {
                let level = status == .notStarted && !isToday ? model.mainDifficulty : difficulty
                dismiss()
                model.startDailyGame(dateKey: dateKey, difficulty: level)
            } label: {
                Text(status == .inProgress ? "继续挑战" : "开始挑战")
                    .foregroundStyle(palette.onAccent)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .accessibilityIdentifier("daily_primary")
        }
    }
}
