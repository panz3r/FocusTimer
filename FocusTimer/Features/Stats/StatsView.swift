import SwiftUI

/// Stats window shell: a period sidebar (Weather-style — each row is the
/// period plus its snapshot) and a scrollable detail area holding the
/// former tab panes stacked as sections. The toolbar is bridged into the
/// AppKit titlebar (the Settings recipe): sidebar toggle + export only.
struct StatsView: View {
    @ObservedObject private var statsStore = StatsStore.shared
    @State private var period: Period = .fourWeeks
    @State private var detailWidth: CGFloat = 0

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
                VStack(alignment: .leading, spacing: 16) {
                    StatsSummaryRow(range: range)
                    statsModuleArea
                    StatsLogCard(range: range)
                }
                .padding(16)
                // One content column for every row: 640 in the 1+2
                // regime, 980 when the cards go 3-up — centered.
                .frame(maxWidth: detailWidth >= 950 ? 980 : 640)
                .frame(maxWidth: .infinity)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { detailWidth = $0 }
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

    // MARK: - Activity + chart cards

    /// Reflows with the detail width — the Weather behavior:
    /// - wide: [Activity][Patterns][Overtime] in one row (the 3-column layout)
    /// - medium: Activity width-matched over the paired charts ("1 + 2")
    /// - narrow: everything stacked
    @ViewBuilder
    private var statsModuleArea: some View {
        if detailWidth >= 950 {
            HStack(alignment: .top, spacing: 16) {
                StatsHeatmapCard(range: range)
                StatsPatternsCard(range: range)
                StatsOvertimeCard(range: range)
            }
        } else {
            VStack(alignment: .leading, spacing: 16) {
                StatsHeatmapCard(range: range)
                if detailWidth >= 590 {
                    // A regular Grid proposes the row height to both cells,
                    // so the cards render at coherent heights.
                    Grid(alignment: .top) {
                        GridRow {
                            StatsPatternsCard(range: range)
                            StatsOvertimeCard(range: range)
                        }
                    }
                } else {
                    StatsPatternsCard(range: range)
                    StatsOvertimeCard(range: range)
                }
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
