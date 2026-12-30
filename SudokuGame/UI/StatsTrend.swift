//
//  StatsTrend.swift
//  SudokuGame / UI
//

import Charts
import SwiftUI

/// 同难度、按完成顺序从左到右。横轴用局序而不是日期，避免同日多局重合。
struct StatsTrend: View {
    @Environment(\.palette) private var palette
    @State private var selection: Int?
    let results: [LatestResult]
    let average: Int?

    var body: some View {
        if let last = results.indices.last {
            let index = min(max((selection ?? results.count) - 1, 0), last)
            let result = results[index]
            VStack(alignment: .leading, spacing: 10) {
                Divider()
                HStack(alignment: .firstTextBaseline) {
                    Text("近 \(results.count) 局用时")
                        .font(.headline)
                        .accessibilityIdentifier("stats_trend_title")
                    Spacer()
                    if let average {
                        Text(comparison(seconds: result.seconds, average: average))
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(palette.accent)
                            .accessibilityIdentifier("stats_trend_comparison")
                    }
                }
                chart(index: index)
                HStack {
                    Text(index == last ? "最近一次" : "倒数第 \(results.count - index) 局")
                    Text(result.date)
                    Spacer()
                    Text(TimeText.format(result.seconds))
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                }
                .monospacedDigit()
                .font(.caption)
                .foregroundStyle(palette.textSecondary)
            }
        }
    }

    private func comparison(seconds: Int, average: Int) -> String {
        let delta = seconds - average
        if delta == 0 { return "与平均用时持平" }
        return "比平均用时" + (delta < 0 ? "快 " : "慢 ") + TimeText.format(abs(delta))
    }

    private func chart(index: Int) -> some View {
        let times = results.map(\.seconds)
        let low = times.min() ?? 0
        let high = times.max() ?? 0
        // 只差几秒或全部相同时仍留出刻度范围，不夸大微小波动。
        let padding = max(15, (high - low) / 6)
        let floor = max(0, low - padding)
        let ceiling = high + padding
        return Chart {
            ForEach(results.indices, id: \.self) { i in
                let x = PlottableValue.value("局序", i + 1)
                let y = PlottableValue.value("用时（秒）", times[i])
                AreaMark(x: x, yStart: .value("下界", floor), yEnd: y)
                    .foregroundStyle(.linearGradient(colors: [palette.accent.opacity(0.24), .clear],
                                                     startPoint: .top, endPoint: .bottom))
                    .accessibilityHidden(true)
                LineMark(x: x, y: y)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineJoin: .round))
                    .foregroundStyle(palette.accent)
                    .accessibilityHidden(true)
                PointMark(x: x, y: y)
                    .symbolSize(i == index ? 86 : 26)
                    .foregroundStyle(palette.accent)
                    .accessibilityLabel("第 \(i + 1) 局，\(results[i].date)")
                    .accessibilityValue(TimeText.format(times[i]))
            }
        }
        .chartXSelection(value: $selection)
        .chartXAxis(.hidden)
        .chartXScale(range: .plotDimension(startPadding: 8, endPadding: 8))
        .chartYScale(domain: floor...ceiling)
        .chartYAxis {
            AxisMarks(position: .leading, values: [floor, (floor + ceiling) / 2, ceiling]) { value in
                AxisGridLine(stroke: StrokeStyle(dash: [3, 4])).foregroundStyle(palette.gridLine)
                if let seconds = value.as(Int.self) {
                    AxisValueLabel { Text(TimeText.format(seconds)).font(.caption2.monospacedDigit()) }
                        .foregroundStyle(palette.textSecondary)
                }
            }
        }
        .frame(height: 132)
    }
}
