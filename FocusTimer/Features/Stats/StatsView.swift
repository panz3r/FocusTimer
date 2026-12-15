import SwiftUI

/// Stats window shell: a period sidebar (Weather-style — each row is the
/// period plus its snapshot) and a scrollable detail area holding the
/// former tab panes stacked as sections. The toolbar is bridged into the
/// AppKit titlebar (the Settings recipe): sidebar toggle + export only.
struct StatsView: View {
    @ObservedObject private var statsStore = StatsStore.shared
    @State private var period: Period = .fourWeeks

    /// The stats window's view range. Raw value = day count.
    enum Period: Int, CaseIterable, Identifiable {
        case oneWeek = 7
        case twoWeeks = 14
        case fourWeeks = 28

        var id: Int { rawValue }
        var days: Int { rawValue }

        var localizedName: LocalizedStringKey {
            switch self {
            case .oneWeek:   return "1 week"
            case .twoWeeks:  return "2 weeks"
            case .fourWeeks: return "4 weeks"
            }
        }
    }

    private var range: Int { period.days }
    private var data: [StatsStore.DayStat] { StatsStore.shared.history(days: range) }

    var body: some View {
        NavigationSplitView {
            List(selection: $period) {
                ForEach(Period.allCases) { period in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(period.localizedName)
                        Text(snapshot(period))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .tag(period)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 280)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    StatsOverviewView(range: range)
                    StatsFooterView(data: data, range: range)
                    StatsPatternsView(range: range)
                    StatsLogView(range: range)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    Button("JSON backup…") { SessionExport.runExportDialog(.jsonBackup) }
                    Button("CSV…") { SessionExport.runExportDialog(.csv) }
                    Button("Markdown summary…") { SessionExport.runExportDialog(.markdown) }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .help("Export…")
            }
        }
    }

    /// Sidebar row snapshot for a period: "62 · 26h 40m".
    private func snapshot(_ period: Period) -> String {
        let data = StatsStore.shared.history(days: period.days)
        let sessions = data.reduce(0) { $0 + $1.sessions }
        let focus = data.reduce(0) { $0 + $1.focusMinutes }
        return "\(sessions) · \(StatsFormatting.hours(focus))"
    }
}

/// Shared formatting helper for focus-time strings ("45m", "2h 25m").
enum StatsFormatting {
    static func hours(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes)m" }
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }
}

/// Bottom footer with aggregate stats (shown on the Overview and Patterns
/// tabs).
struct StatsFooterView: View {
    let data: [StatsStore.DayStat]
    let range: Int

    var body: some View {
        HStack(spacing: 24) {
            footerStat("Avg / active day", avgPerActiveDay)
            footerStat("Active days", "\(data.filter { $0.sessions > 0 }.count) of \(range)")
            footerStat("Total focus", StatsFormatting.hours(data.reduce(0) { $0 + $1.focusMinutes }))
            Spacer()
            Button("Quit") { NSApplication.shared.terminate(nil) }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
    }

    private func footerStat(_ label: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.caption.weight(.semibold))
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var avgPerActiveDay: String {
        let active = data.filter { $0.sessions > 0 }
        guard !active.isEmpty else { return "—" }
        let avg = Double(active.reduce(0) { $0 + $1.sessions }) / Double(active.count)
        return String(format: "%.1f", avg)
    }
}
