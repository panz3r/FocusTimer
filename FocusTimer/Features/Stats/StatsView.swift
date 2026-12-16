import SwiftUI

/// Stats window shell: a period sidebar (Weather-style — each row is the
/// period plus its snapshot) and a scrollable detail of paired cards.
/// The toolbar is bridged into the AppKit titlebar (the Settings recipe):
/// sidebar toggle + export only.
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
                    let data = StatsStore.shared.history(days: period.days)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(period.localizedName)
                        HStack(spacing: 4) {
                            Text("\(data.reduce(0) { $0 + $1.sessions })")
                                .font(.caption.weight(.semibold))
                            Text("sessions")
                            Spacer(minLength: 12)
                            Text(StatsFormatting.hours(data.reduce(0) { $0 + $1.focusMinutes }))
                                .font(.caption.weight(.semibold))
                            Text("Focus Time").textCase(.lowercase)
                        }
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
                LazyVStack(alignment: .leading, spacing: 16) {
                    StatsSummaryRow(range: range)
                    statsModuleArea
                    StatsLogCard(range: range)
                }
                .padding(16)
                // One content column at every width — centered.
                .frame(maxWidth: 760)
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

    // MARK: - Chart card rows

    /// Pairs above the single-column floor, stacked below it — cards never
    /// squash. Each Grid keeps its pair at coherent heights.
    @ViewBuilder
    private var statsModuleArea: some View {
        if detailWidth >= 560 {
            Grid(horizontalSpacing: 16, verticalSpacing: 16) {
                GridRow {
                    StatsActivityCard(range: range)
                    StatsFocusTimeCard(range: range)
                }
            }
            Grid(horizontalSpacing: 16, verticalSpacing: 16) {
                GridRow {
                    StatsPatternsCard(range: range)
                    StatsOvertimeCard(range: range)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 16) {
                StatsActivityCard(range: range)
                StatsFocusTimeCard(range: range)
                StatsPatternsCard(range: range)
                StatsOvertimeCard(range: range)
            }
        }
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
