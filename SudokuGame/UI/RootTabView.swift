//
//  RootTabView.swift
//  SudokuGame / UI
//
//  底部导航（系统 TabView，自带液态玻璃标签栏）。对局页不在标签栏内，全屏呈现。
//

import SwiftUI

struct RootTabView: View {
    @EnvironmentObject private var model: AppModel

    private enum Page: Hashable {
        case home, calendar, stats, settings
    }

    /// 标签选中项由路由推导；每日挑战页归属「首页」。
    private var selection: Binding<Page> {
        Binding(
            get: {
                switch model.route {
                case .calendar: return .calendar
                case .stats: return .stats
                case .settings: return .settings
                case .home, .daily, .game: return .home
                }
            },
            set: { page in
                switch page {
                case .home: model.route = .home
                case .calendar: model.route = .calendar
                case .stats: model.route = .stats
                case .settings: model.route = .settings
                }
            }
        )
    }

    var body: some View {
        // v2：圣诞节主题走全新可爱 3D 视图（独立文件 UI/Christmas3D/）；默认主题完全走原系统 TabView。
        if model.settings.theme == .christmas {
            Christmas3DRootView()
        } else {
            systemTabs
        }
    }

    private var systemTabs: some View {
        TabView(selection: selection) {
            Tab("首页", systemImage: "square.grid.3x3.fill", value: Page.home) {
                NavigationStack {
                    if model.route == .daily {
                        DailyView()
                    } else {
                        HomeView()
                    }
                }
            }
            Tab("日历", systemImage: "calendar", value: Page.calendar) {
                NavigationStack { CalendarView() }
            }
            Tab("统计", systemImage: "chart.bar.fill", value: Page.stats) {
                NavigationStack { StatsView() }
            }
            Tab("设置", systemImage: "gearshape.fill", value: Page.settings) {
                NavigationStack { SettingsView() }
            }
        }
    }
}
