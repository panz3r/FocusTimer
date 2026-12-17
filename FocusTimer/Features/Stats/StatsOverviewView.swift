import SwiftUI

/// Which daily quantity a heatmap colors by.
enum StatsHeatmapMetric {
    case sessions
    case focusTime
}

/// The adaptive 16-week heatmap: cells exact-fit the measured width
/// (clamped 12–24pt), colored by the card's metric.
struct StatsHeatmap: View {
    let range: Int
    let metric: StatsHeatmapMetric
    @ObservedObject private var statsStore = StatsStore.shared
    @Environment(\.colorSchemeContrast) private var contrast

    private var highContrast: Bool { contrast == .increased }

    private let cellGap: CGFloat = 3
    private let rowLabelWidth: CGFloat = 34

    @State private var heatmapWidth: CGFloat = 0

    /// Adaptive cell size: the heatmap compresses gracefully in narrow
    /// cards and tops out at 24pt in wide ones. 55 = week-label column
    /// + gaps.
    private var cellSize: CGFloat {
        min(24, max(12, (heatmapWidth - 55) / 7))
    }

    private var heatmapData: [[StatsStore.DayStat?]] { buildHeatmap(days: range) }

    /// Cached — DateFormatter creation is expensive and these run per cell.
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEEE, MMM d"
        return f
    }()
    private static let weekFormatter: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("dMMM")
        return f
    }()

    /// Locale-aware day-of-week initials, Monday-first (matches the grid
    /// column order). Follows the system language (English renders
    /// M/_/W/_/F).
    private var dayOfWeekInitials: [String] {
        var symbols = Calendar.current.veryShortWeekdaySymbols   // Sun-first
        symbols.append(symbols.removeFirst())                    // rotate Sun to end
        return symbols
    }

    var body: some View {
        // Cells are fixed-size, so the centered block hugs the grid
        // instead of hugging the card's left edge.
        VStack(alignment: .center, spacing: 6) {
            // Weekday labels row (columns Mon..Sun)
            HStack(alignment: .top, spacing: cellGap) {
                Color.clear.frame(width: rowLabelWidth)
                ForEach(0..<7, id: \.self) { d in
                    Text(verbatim: dayOfWeekInitials[d])
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .frame(width: cellSize)
                }
            }

            // Week rows — time flows DOWN; each row is labeled with its
            // first in-range day (the Monday-aligned week start).
            ForEach(heatmapData.indices, id: \.self) { w in
                HStack(alignment: .top, spacing: cellGap) {
                    Text(weekLabel(for: heatmapData[w]))
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .frame(width: rowLabelWidth, alignment: .trailing)
                    ForEach(0..<7, id: \.self) { d in
                        let stat = heatmapData[w][d]
                        RoundedRectangle(cornerRadius: 4)
                            .fill(cellColor(for: stat))
                            .frame(width: cellSize, height: cellSize)
                            .help(cellTooltip(stat))
                    }
                }
            }

            // Legend
            HStack(spacing: 6) {
                Text("Less")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                ForEach([0, 1, 3, 5, 7], id: \.self) { level in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(legendColor(level))
                        .frame(width: 11, height: 11)
                }
                Text("More")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
            }
        }
        // Fill the card's width so the cells can be sized from the
        // measured width (they exact-fit it).
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { heatmapWidth = $0 }
    }

    private func weekLabel(for week: [StatsStore.DayStat?]) -> String {
        guard let first = week.compactMap({ $0 }).first else { return "" }
        return Self.weekFormatter.string(from: first.date)
    }

    /// Builds Monday-aligned week columns covering the last `days` days —
    /// the same filter the other cards use (never more than a month back
    /// for now). Days outside the range render empty (partial first week).
    private func buildHeatmap(days n: Int) -> [[StatsStore.DayStat?]] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        guard let start = cal.date(byAdding: .day, value: -(n - 1), to: today) else { return [] }
        let startDay = cal.startOfDay(for: start)
        let weekday = cal.component(.weekday, from: startDay)
        let daysFromMonday = weekday == 1 ? 6 : weekday - 2
        guard let gridStart = cal.date(byAdding: .day, value: -daysFromMonday, to: startDay) else { return [] }

        let allDays = StatsStore.shared.history(days: n + 7)
        var lookup: [String: StatsStore.DayStat] = [:]
        for day in allDays { lookup[DateFormatter.yyyyMMdd.string(from: day.date)] = day }

        var columns: [[StatsStore.DayStat?]] = []
        var weekStart = gridStart
        while weekStart <= today {
            var week: [StatsStore.DayStat?] = []
            for d in 0..<7 {
                guard let date = cal.date(byAdding: .day, value: d, to: weekStart) else {
                    week.append(nil); continue
                }
                if date < startDay || date > today {
                    week.append(nil)
                } else {
                    let key = DateFormatter.yyyyMMdd.string(from: date)
                    week.append(lookup[key] ?? StatsStore.DayStat(date: date, sessions: 0, focusMinutes: 0, overtimeMinutes: 0))
                }
            }
            columns.append(week)
            guard let next = cal.date(byAdding: .weekOfYear, value: 1, to: weekStart) else { break }
            weekStart = next
        }
        return columns
    }

    /// Heat intensity ramp; stronger steps under Increase Contrast.
    private var ramp: [Double] {
        highContrast ? [0.25, 0.5, 0.75, 0.9, 1.0] : [0.1, 0.3, 0.55, 0.75, 1.0]
    }

    private func cellColor(for stat: StatsStore.DayStat?) -> Color {
        guard let stat = stat else { return .clear }
        let o = ramp
        let tint = metric == .sessions ? Color.red : Color.blue
        switch metric {
        case .sessions:
            switch stat.sessions {
            case 0:      return Color.secondary.opacity(o[0])
            case 1:      return tint.opacity(o[1])
            case 2...3:  return tint.opacity(o[2])
            case 4...5:  return tint.opacity(o[3])
            default:     return tint.opacity(o[4])
            }
        case .focusTime:
            switch stat.focusMinutes {
            case 0:       return Color.secondary.opacity(o[0])
            case 1..<25:  return tint.opacity(o[1])
            case 25..<50: return tint.opacity(o[2])
            case 50..<90: return tint.opacity(o[3])
            default:      return tint.opacity(o[4])
            }
        }
    }

    private func legendColor(_ level: Int) -> Color {
        let o = ramp
        let tint = metric == .sessions ? Color.red : Color.blue
        switch level {
        case 0:  return Color.secondary.opacity(o[0])
        case 1:  return tint.opacity(o[1])
        case 3:  return tint.opacity(o[2])
        case 5:  return tint.opacity(o[3])
        default: return tint.opacity(o[4])
        }
    }

    private func cellTooltip(_ stat: StatsStore.DayStat?) -> String {
        guard let stat = stat else { return "" }
        let ds = Self.dayFormatter.string(from: stat.date)
        switch metric {
        case .sessions:
            switch stat.sessions {
            case 0:  return "\(ds) · no sessions"
            case 1:  return "\(ds) · 1 session"
            default: return "\(ds) · \(stat.sessions) sessions"
            }
        case .focusTime:
            return "\(ds) · \(StatsFormatting.hours(stat.focusMinutes)) focus"
        }
    }
}

/// The caption row shared by the two heatmap cards.
private func statsCaption(_ label: LocalizedStringKey, _ value: String) -> some View {
    HStack(spacing: 4) {
        Text(label)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
        Text(value)
            .font(.caption2.weight(.semibold))
            .contentTransition(.numericText())
    }
}

/// "Activity": the sessions heatmap + the period's aggregates.
struct StatsActivityCard: View {
    let range: Int
    @ObservedObject private var statsStore = StatsStore.shared

    private var data: [StatsStore.DayStat] { StatsStore.shared.history(days: range) }

    var body: some View {
        StatsCard(title: "Activity", icon: "square.grid.3x3.bottommiddle.filled") {
            VStack(alignment: .leading, spacing: 12) {
                StatsHeatmap(range: range, metric: .sessions)
                HStack(spacing: 16) {
                    statsCaption("Active days", "\(activeDays) of \(range)")
                    statsCaption("Avg / active day", avgPerActiveDay)
                    statsCaption("best day", bestDay)
                }
            }
        }
    }

    private var activeDays: Int { data.filter { $0.sessions > 0 }.count }

    private var avgPerActiveDay: String {
        guard activeDays > 0 else { return "—" }
        return String(format: "%.1f", Double(data.reduce(0) { $0 + $1.sessions }) / Double(activeDays))
    }

    private var bestDay: String {
        data.max(by: { $0.sessions < $1.sessions })?.sessions.description ?? "—"
    }
}

/// "Focus Time": the focus-minutes heatmap + its aggregates.
struct StatsFocusTimeCard: View {
    let range: Int
    @ObservedObject private var statsStore = StatsStore.shared

    private var data: [StatsStore.DayStat] { StatsStore.shared.history(days: range) }

    var body: some View {
        StatsCard(title: "Focus Time", icon: "clock") {
            VStack(alignment: .leading, spacing: 12) {
                StatsHeatmap(range: range, metric: .focusTime)
                HStack {
                    statsCaption("Total focus", StatsFormatting.hours(totalFocusMinutes))
                    Spacer()
                    statsCaption("best day", bestDayFocus)
                }
            }
        }
    }

    private var totalFocusMinutes: Int { data.reduce(0) { $0 + $1.focusMinutes } }

    private var bestDayFocus: String {
        guard let best = data.max(by: { $0.focusMinutes < $1.focusMinutes }), best.focusMinutes > 0 else { return "—" }
        return StatsFormatting.hours(best.focusMinutes)
    }
}

/// The glanceable trio — sessions, focus time, streak — as Weather-style
/// stat cards in a fixed 3-column row (the cards grow with the window).
struct StatsSummaryRow: View {
    let range: Int
    @ObservedObject private var statsStore = StatsStore.shared

    private var data: [StatsStore.DayStat] { StatsStore.shared.history(days: range) }

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 16) {
            StatsCard(title: "sessions", icon: "timer") {
                statValue("\(data.reduce(0) { $0 + $1.sessions })")
            }
            StatsCard(title: "Focus Time", icon: "clock") {
                statValue(StatsFormatting.hours(data.reduce(0) { $0 + $1.focusMinutes }))
            }
            StatsCard(title: "day streak", icon: "flame") {
                statValue("\(StatsStore.shared.currentStreak)")
            }
        }
    }

    private func statValue(_ value: String) -> some View {
        Text(value)
            .font(.title2.weight(.semibold))
            .contentTransition(.numericText())
    }
}
