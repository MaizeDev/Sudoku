//
//  StatsView.swift
//  SudokuGame / UI
//
//  个人记录：按难度分别统计 + 「全部」汇总。
//

import SwiftUI

public struct StatsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selected: Difficulty? = nil // nil = 全部

    public init() {}

    @State private var showRecent = false

    public var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Picker("页面", selection: $showRecent) {
                    Text("概览").tag(false)
                    Text("最近完成").tag(true)
                }
                .pickerStyle(.segmented)
                if showRecent {
                    recentCard
                } else {
                    picker
                    summaryCard
                    detailGrid
                }
            }
            .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 8)
            .frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(AmbientBackground())
        #if os(iOS)
        .navigationTitle("统计")
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private var rowLayout: AnyLayout {
        typeSize >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout())
    }

    private var picker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(nil, "全部")
                ForEach(Difficulty.allCases, id: \.self) { d in
                    chip(d, d.displayName)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func chip(_ d: Difficulty?, _ title: String) -> some View {
        let active = selected == d
        return Button {
            selected = d
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .foregroundStyle(active ? palette.onAccent : palette.textPrimary)
                .background(Capsule().fill(active ? palette.accent : palette.surface))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("stats_tab_\(d?.rawValue ?? "ALL")")
    }

    private var current: DifficultyStats { model.statsFor(selected) }

    private var summaryCard: some View {
        let s = current
        let title = selected?.displayName ?? "全部难度"
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(.headline).foregroundStyle(palette.textPrimary)
                Spacer()
                if let rate = Optional(s.completionRate), s.started > 0 {
                    Text("完成率 \(Int((rate * 100).rounded()))%")
                        .font(.caption.weight(.semibold)).foregroundStyle(palette.accent)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Capsule().fill(palette.accent.opacity(0.12)))
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 12) {
                metric("最佳时间", s.bestSeconds.map(TimeText.format) ?? "--:--", "trophy.fill", palette.hint, "best")
                metric("平均时间", s.averageSeconds.map(TimeText.format) ?? "--:--", "clock.fill", palette.accent, "average")
                metric("完成 / 开始", "\(s.completed) / \(s.started)", "checkmark.circle.fill", palette.accent, "completed")
                metric("最近一次", s.lastSeconds.map(TimeText.format) ?? "--:--", "arrow.clockwise.circle.fill", palette.textSecondary, "last")
            }
            Text("平均时间仅统计完成局，不含暂停时间；应用提示结果的对局不刷新最佳。")
                .font(.caption2).foregroundStyle(palette.textSecondary)
        }
        .card()
    }

    private func metric(_ title: String, _ value: String, _ symbol: String, _ color: Color, _ id: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.caption).foregroundStyle(color)
                Text(title).font(.caption).foregroundStyle(palette.textSecondary)
            }
            Text(value).font(.system(.title3, design: .rounded).weight(.bold)).foregroundStyle(palette.textPrimary)
                .accessibilityIdentifier("stats_\(id)")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(palette.surfaceAlt.opacity(0.55)))
    }

    private var detailGrid: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(selected == nil ? "各难度概览" : "明细").font(.headline).foregroundStyle(palette.textPrimary)
            if selected == nil {
                ForEach(Difficulty.allCases, id: \.self) { d in
                    let st = model.stats.stats(for: d)
                    rowLayout {
                        Image(systemName: d.symbolName).foregroundStyle(palette.accent).frame(width: 22)
                        Text(d.displayName).font(.subheadline.weight(.semibold)).foregroundStyle(palette.textPrimary)
                        Spacer()
                        Text("完成 \(st.completed) / \(st.started)").font(.caption).foregroundStyle(palette.textSecondary)
                        Text(st.bestSeconds.map(TimeText.format) ?? "--:--")
                            .font(.subheadline.monospacedDigit()).foregroundStyle(palette.textPrimary)
                    }
                    .padding(.vertical, 1)
                    if d != Difficulty.allCases.last { Divider() }
                }
            } else {
                row("开始局数", "\(current.started)")
                row("完成局数", "\(current.completed)")
                row("完成率", current.started > 0 ? "\(Int((current.completionRate * 100).rounded()))%" : "--")
                row("完成总用时", TimeText.format(current.totalSeconds))
                row("平均完成时间", current.averageSeconds.map(TimeText.format) ?? "--:--")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func row(_ title: String, _ value: String) -> some View {
        rowLayout {
            Text(title).font(.subheadline).foregroundStyle(palette.textSecondary)
            Spacer()
            Text(value).font(.subheadline.weight(.semibold)).foregroundStyle(palette.textPrimary)
        }
        .padding(.vertical, 4)
    }

    private var recentCard: some View {
        let recent = Array(model.stats.recentCompleted.reversed().prefix(8))
        return VStack(alignment: .leading, spacing: 8) {
            Text("最近完成").font(.headline).foregroundStyle(palette.textPrimary)
            if recent.isEmpty {
                Text("还没有完成记录，开始第一局吧。").font(.caption).foregroundStyle(palette.textSecondary)
            } else {
                ForEach(Array(recent.enumerated()), id: \.offset) { _, r in
                    rowLayout {
                        Image(systemName: r.difficulty.symbolName).font(.caption).foregroundStyle(palette.accent)
                        Text(r.difficulty.displayName).font(.subheadline).foregroundStyle(palette.textPrimary)
                        Spacer()
                        Text(r.date).font(.caption.monospacedDigit()).foregroundStyle(palette.textSecondary)
                        Text(TimeText.format(r.seconds)).font(.subheadline.monospacedDigit()).foregroundStyle(palette.textPrimary)
                    }
                }
            }
            Divider()
            HStack {
                Label("当前主力难度", systemImage: "scope").font(.caption).foregroundStyle(palette.textSecondary)
                Spacer()
                Text(model.mainDifficulty.displayName).font(.caption.weight(.bold)).foregroundStyle(palette.accent)
            }
            Text("主力难度 = 最近 30 个已完成局中完成次数最多的难度（并列取较高者）；完成不足 3 局默认入门。")
                .font(.caption2).foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}
