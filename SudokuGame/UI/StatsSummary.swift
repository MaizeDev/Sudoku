//
//  StatsSummary.swift
//  SudokuGame / UI
//

import SwiftUI

extension DifficultyStats {
    var rateText: String {
        started > 0 ? completionRate.formatted(.percent.precision(.fractionLength(0))) : "—"
    }
}

struct StatsHero: View {
    @Environment(\.colorScheme) private var scheme
    let stats: DifficultyStats

    private var blues: [Color] {
        if scheme == .dark {
            return [Color(red: 0.07, green: 0.16, blue: 0.34),
                    Color(red: 0.11, green: 0.26, blue: 0.54),
                    Color(red: 0.19, green: 0.37, blue: 0.65)]
        }
        return [Color(red: 0.08, green: 0.25, blue: 0.65),
                Color(red: 0.13, green: 0.36, blue: 0.84),
                Color(red: 0.42, green: 0.59, blue: 0.98)]
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                summary.fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                SudokuTiles()
                    .frame(minWidth: 94, maxWidth: 134, minHeight: 120)
                    .accessibilityHidden(true)
            }
            summary
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 21)
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity, minHeight: 160, alignment: .leading)
        .background(LinearGradient(colors: blues, startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(.rect(cornerRadius: 24))
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("累计完成").font(.subheadline.weight(.medium))
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text("\(stats.completed)")
                    .font(.system(size: 54, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .accessibilityIdentifier("stats_completed")
                Text("局").font(.body.weight(.medium))
            }
            if stats.started > 0 {
                Text("共开始 \(stats.started) 局 · 完成率 \(stats.rateText)")
                    .font(.footnote.weight(.medium))
            } else {
                Text("还没有完成记录").font(.footnote)
            }
        }
    }
}

/// 装饰用的立体九宫格，不代表进度或某一局的盘面。
private struct SudokuTiles: View {
    @Environment(\.colorScheme) private var scheme
    private let digits = ["5", "", "2", "", "9", "", "7", "", "3"]

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height) * 0.295
            let gap = side * 0.15
            VStack(spacing: gap) {
                ForEach(0..<3) { row in
                    HStack(spacing: gap) {
                        ForEach(0..<3) { column in
                            tile(digits[3 * row + column], side: side)
                        }
                    }
                }
            }
            .rotationEffect(.degrees(28))
            .rotation3DEffect(.degrees(36), axis: (x: 1, y: 0, z: 0), perspective: 0.22)
            .shadow(color: .black.opacity(0.24), radius: 7, x: 3, y: 10)
            .frame(width: proxy.size.width, height: proxy.size.height)
            .offset(y: -3)
        }
    }

    private func tile(_ digit: String, side: CGFloat) -> some View {
        let gold = digit == "9"
        let base = gold ? Color(red: 1, green: 0.74, blue: 0.22)
            : digit.isEmpty ? Color(red: 0.32, green: 0.55, blue: 0.96) : Color(red: 0.8, green: 0.89, blue: 1)
        let shape = RoundedRectangle(cornerRadius: side * 0.24)
        return ZStack {
            shape.fill(base).brightness(-0.14).offset(y: side * 0.13)
            shape.fill(base)
            shape.fill(.linearGradient(colors: [.white.opacity(digit.isEmpty ? 0.3 : 0.8), .clear],
                                       startPoint: .topLeading, endPoint: .bottomTrailing))
            Text(verbatim: digit)
                .font(.system(size: side * 0.68, weight: .bold, design: .rounded))
                .foregroundStyle(gold ? Color(red: 0.56, green: 0.29, blue: 0.03)
                                     : Color(red: 0.12, green: 0.31, blue: 0.73))
        }
        .frame(width: side, height: side)
        .compositingGroup()
        .brightness(scheme == .dark ? -0.11 : 0)
        .shadow(color: .black.opacity(0.18), radius: 2, y: 4)
        .offset(y: gold ? -side * 0.12 : 0)
    }
}

struct StatsTimes: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let stats: DifficultyStats

    var body: some View {
        let stacked = typeSize >= .xxLarge
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 0))
        layout {
            metric("最佳时间", stats.bestSeconds, "trophy.fill", palette.hint, "best")
            Divider()
            metric("平均时间", stats.averageSeconds, "clock", palette.accent, "average")
            Divider()
            metric("最近一次", stats.lastSeconds, "clock.arrow.circlepath", palette.accent, "last")
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, stacked ? 16 : 4)
        .padding(.vertical, 18)
    }

    private func metric(_ label: String, _ seconds: Int?, _ symbol: String, _ color: Color, _ id: String) -> some View {
        let stacked = typeSize >= .xxLarge
        let layout = stacked ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 5))
        return layout {
            HStack(spacing: 4) {
                Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true)
                Text(label).foregroundStyle(palette.textSecondary)
            }
            .font(stacked ? .subheadline : .caption)
            if stacked { Spacer(minLength: 0) }
            Text(seconds.map(TimeText.format) ?? "—")
                .font(.system(.title3, design: .rounded, weight: .semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .accessibilityIdentifier("stats_\(id)")
        }
        .frame(maxWidth: .infinity)
    }
}
