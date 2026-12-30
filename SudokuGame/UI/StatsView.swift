//
//  StatsView.swift
//  SudokuGame / UI
//

import SwiftUI

public struct StatsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette

    public init() {}

    public var body: some View {
        StatsPage {
            HStack {
                Text("统计")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                NavigationLink {
                    StatsHistoryView(difficulty: nil)
                } label: {
                    Label("最近完成", systemImage: "clock.arrow.circlepath")
                        .font(.subheadline.weight(.medium))
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("stats_history")
            }
            .padding(.horizontal, 3)

            let total = model.stats.all
            VStack(spacing: 0) {
                StatsHero(stats: total)
                StatsTimes(stats: total)
            }
            .background(palette.surface, in: .rect(cornerRadius: 24))

            VStack(spacing: 6) {
                HStack {
                    Text("各难度表现").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    Spacer()
                    NavigationLink {
                        StatsDetailView(difficulty: nil)
                    } label: {
                        HStack(spacing: 4) {
                            Text("全部统计")
                            Image(systemName: "chevron.right").font(.caption.bold())
                        }
                        .font(.subheadline.weight(.medium))
                        .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("stats_tab_ALL")
                }
                .padding(.horizontal, 3)
                DifficultyStandings(stats: model.stats)
            }
        }
        .navigationTitle("统计")
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }
}

struct StatsPage<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) { content }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 18)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(AmbientBackground())
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

struct StatsDifficultyLabel: View {
    let difficulty: Difficulty

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: difficulty.symbolName)
                .font(.subheadline.weight(.semibold))
                .frame(width: 30, height: 30)
                .foregroundStyle(difficulty.tint)
                .background(difficulty.tint.opacity(0.13), in: .rect(cornerRadius: 10))
                .accessibilityHidden(true)
            Text(difficulty.displayName).font(.subheadline.weight(.semibold))
        }
    }
}

private struct DifficultyStandings: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let stats: StatsData

    var body: some View {
        VStack(spacing: 0) {
            if typeSize < .xxLarge {
                columns(header: true) {
                    Text("难度")
                } middle: {
                    Text("完成 / 开始")
                } trailing: {
                    Text("最佳时间")
                }
                .font(.caption)
                .foregroundStyle(palette.textSecondary)
                .padding(.vertical, 10)
                .accessibilityHidden(true)
                Divider()
            }
            ForEach(Difficulty.allCases, id: \.self) { difficulty in
                let record = stats.stats(for: difficulty)
                let best = record.bestSeconds.map(TimeText.format) ?? "—"
                NavigationLink {
                    StatsDetailView(difficulty: difficulty)
                } label: {
                    Group {
                        if typeSize >= .xxLarge {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    StatsDifficultyLabel(difficulty: difficulty)
                                    Spacer()
                                    chevron
                                }
                                Text("完成 \(record.completed) / 开始 \(record.started)")
                                Text("最佳时间 \(best)")
                            }
                            .font(.subheadline)
                            .padding(.vertical, 12)
                        } else {
                            columns {
                                StatsDifficultyLabel(difficulty: difficulty)
                            } middle: {
                                completion(record)
                            } trailing: {
                                Text(best).font(.system(.body, design: .rounded, weight: .semibold))
                            }
                            .frame(minHeight: 55)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(difficulty.displayName)
                .accessibilityValue("完成 \(record.completed) 局，开始 \(record.started) 局，最佳时间 \(best)")
                .accessibilityIdentifier("stats_tab_\(difficulty.rawValue)")
                if difficulty != Difficulty.allCases.last { Divider() }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 5)
        .background(palette.surface, in: .rect(cornerRadius: 22))
    }

    private var chevron: some View {
        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(palette.textSecondary)
    }

    private func columns(header: Bool = false, @ViewBuilder leading: () -> some View,
                         @ViewBuilder middle: () -> some View,
                         @ViewBuilder trailing: () -> some View) -> some View {
        HStack(spacing: 10) {
            leading().frame(maxWidth: .infinity, alignment: .leading)
            middle().frame(maxWidth: .infinity, alignment: .trailing)
            trailing().frame(maxWidth: .infinity, alignment: .trailing)
            chevron.opacity(header ? 0 : 1)
        }
    }

    private func completion(_ record: DifficultyStats) -> some View {
        VStack(alignment: .trailing, spacing: 5) {
            HStack(spacing: 4) {
                Text("\(record.completed)").fontWeight(.semibold)
                Text("/ \(record.started)").foregroundStyle(palette.textSecondary)
            }
            .font(.footnote)
            ProgressView(value: record.completionRate)
                .progressViewStyle(.linear)
                .tint(palette.accent)
        }
    }
}
