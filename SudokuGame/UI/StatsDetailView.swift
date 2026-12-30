//
//  StatsDetailView.swift
//  SudokuGame / UI
//

import SwiftUI

struct StatsDetailView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @State private var difficulty: Difficulty?

    init(difficulty: Difficulty?) {
        _difficulty = State(initialValue: difficulty)
    }

    var body: some View {
        let stats = model.statsFor(difficulty)
        let recent = model.stats.latestResults(for: difficulty, limit: 10)
        StatsPage {
            StatsFilter(difficulty: $difficulty)
            VStack(spacing: 0) {
                StatsTimes(stats: stats)
                if let difficulty, recent.count >= 2 {
                    StatsTrend(results: Array(recent.reversed()), average: stats.averageSeconds)
                        .id(difficulty)
                        .padding(.horizontal, 17)
                        .padding(.bottom, 15)
                }
                VStack(spacing: 0) {
                    Divider()
                    row("开始局数", stats.started.formatted())
                    Divider()
                    row("完成局数", stats.completed.formatted())
                    Divider()
                    row("完成率", stats.rateText)
                    Divider()
                    row("完成总用时", TimeText.format(stats.totalSeconds))
                }
                .padding(.horizontal, 17)
                .padding(.bottom, 5)
            }
            .background(palette.surface, in: .rect(cornerRadius: 22))
            Text("平均时间只计已完成的对局，不含暂停时间。应用提示结果的对局不刷新最佳时间。")
                .font(.caption)
                .foregroundStyle(palette.textSecondary)
                .padding(.horizontal, 5)

            VStack(spacing: 5) {
                HStack {
                    Text("最近完成").font(.headline).accessibilityAddTraits(.isHeader)
                    Spacer()
                    NavigationLink {
                        StatsHistoryView(difficulty: difficulty)
                    } label: {
                        Text("查看全部").font(.subheadline).frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("stats_more_history")
                }
                .padding(.horizontal, 4)
                StatsRecords(results: Array(recent.prefix(3)))
            }
        }
        .navigationTitle((difficulty?.displayName ?? "全部") + "统计")
    }

    private func row(_ label: String, _ value: String) -> some View {
        LabeledContent(label) {
            Text(value).fontWeight(.semibold).monospacedDigit().foregroundStyle(palette.textPrimary)
        }
        .font(.subheadline)
        .foregroundStyle(palette.textSecondary)
        .padding(.vertical, 12)
    }
}

struct StatsHistoryView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @State private var difficulty: Difficulty?

    init(difficulty: Difficulty?) {
        _difficulty = State(initialValue: difficulty)
    }

    var body: some View {
        StatsPage {
            StatsFilter(difficulty: $difficulty)
            VStack(alignment: .leading, spacing: 7) {
                Label("主力难度 · \(model.mainDifficulty.displayName)", systemImage: "scope")
                    .font(.headline)
                    .foregroundStyle(palette.accent)
                Text("按最近 30 个完成局统计，次数相同取较高难度。完成不足 3 局时默认为入门。")
                    .font(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 4)
            StatsRecords(results: model.stats.latestResults(for: difficulty, limit: 8))
        }
        .navigationTitle("最近完成")
    }
}

private struct StatsFilter: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var difficulty: Difficulty?

    private var picker: some View {
        Picker("难度", selection: $difficulty) {
            Text("全部").tag(nil as Difficulty?)
            ForEach(Difficulty.allCases, id: \.self) { level in
                Text(level.displayName).tag(Optional(level))
            }
        }
        .accessibilityIdentifier("stats_filter")
    }

    var body: some View {
        if typeSize >= .xxLarge {
            picker.pickerStyle(.menu)
        } else {
            picker.pickerStyle(.segmented)
        }
    }
}

private struct StatsRecords: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let results: [LatestResult]

    var body: some View {
        VStack(spacing: 0) {
            if results.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "clock.badge.questionmark").font(.title2)
                    Text("暂无完成记录").font(.subheadline)
                        .accessibilityIdentifier("stats_empty")
                }
                .foregroundStyle(palette.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 124)
            } else {
                ForEach(results.indices, id: \.self) { index in
                    if index != 0 { Divider() }
                    let entry = results[index]
                    let stacked = typeSize >= .xxLarge
                    let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                         : AnyLayout(HStackLayout(spacing: 10))
                    layout {
                        StatsDifficultyLabel(difficulty: entry.difficulty)
                        if !stacked { Spacer(minLength: 0) }
                        Text(entry.date).font(.footnote).foregroundStyle(palette.textSecondary)
                        Text(TimeText.format(entry.seconds))
                            .font(.system(.body, design: .rounded, weight: .semibold))
                    }
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 12)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("stats_result_\(index)")
                }
            }
        }
        .padding(.horizontal, 16)
        .background(palette.surface, in: .rect(cornerRadius: 22))
    }
}
