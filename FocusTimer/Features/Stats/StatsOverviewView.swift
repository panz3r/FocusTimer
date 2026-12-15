import SwiftUI
import Charts

/// The stats dashboard's hero card: the activity heatmap with a
/// sessions/focus-time metric picker and an aggregates line
/// (active days · average · best day).
struct StatsHeatmapCard: View {
    let range: Int
    @ObservedObject private var statsStore = StatsStore.shared
    @State private var metric: Metric = .sessions

    enum Metric: CaseIterable {
        case sessions
        case focusTime

        var localizedName: LocalizedStringKey {
            switch self {
            case .sessions:  return "Sessions"
            case .focusTime: return "Focus Time"
            }
        }
    }

    private var data: [StatsStore.DayStat] { StatsStore.shared.history(days: range) }

    var body: some View {
        StatsCard(title: "Activity", icon: "square.grid.3x3.bottommiddle.filled", accessory: { metricPicker }) {
            VStack(alignment: .leading, spacing: 12) {
                heatmapSection
                aggregateLine
            }
            .animation(.easeInOut(duration: 0.3), value: metric)
        }
        // Width capping/centering is the shell's job (it reflows the card
        // between the 3-column and 1+2 layouts).
    }

    // MARK: - Aggregates line

    private var activeDays: Int { data.filter { $0.sessions > 0 }.count }

    private var avgPerActiveDay: String {
        guard activeDays > 0 else { return "—" }
        return String(format: "%.1f", Double(data.reduce(0) { $0 + $1.sessions }) / Double(activeDays))
    }

    private var bestDay: String {
        data.max(by: { $0.sessions < $1.sessions })?.sessions.description ?? "—"
    }

    private var aggregateLine: some View {
        HStack(spacing: 16) {
            captionStat("Active days", "\(activeDays) of \(range)")
            captionStat("Avg / active day", avgPerActiveDay)
            captionStat("best day", bestDay)
        }
    }

    private func captionStat(_ label: LocalizedStringKey, _ value: String) -> some View {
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

    // MARK: - Metric picker

    private var metricPicker: some View {
        HStack(spacing: 2) {
            ForEach(Metric.allCases, id: \.self) { m in
                Button { metric = m } label: {
                    Text(m.localizedName)
                        .font(.subheadline.weight(metric == m ? .semibold : .regular))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(metric == m ? Color.accentColor.opacity(0.15) : Color.clear)
                        .foregroundStyle(metric == m ? Color.accentColor : .secondary)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Color(NSColor.controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.2), lineWidth: 1))
        .frame(width: 190)
    }

    // MARK: - Heatmap

    private let heatmapWeeks = 16
    private let cellGap: CGFloat = 3

    @State private var heatmapWidth: CGFloat = 0

    /// Adaptive cell size: the heatmap compresses gracefully when the card
    /// shares a row (the 3-column layout) and tops out at 24pt when the
    /// card is wide. 62 = day-label column + gaps.
    private var cellSize: CGFloat {
        min(24, max(12, (heatmapWidth - 62) / 16))
    }

    private var heatmapData: [[StatsStore.DayStat?]] { buildHeatmap(weeks: heatmapWeeks) }
    private var heatmapLabels: [String?] { monthLabels(for: heatmapData) }

    /// Locale-aware day-of-week initials, Monday-first (matches the grid
    /// column order). Follows the system language (English renders
    /// M/_/W/_/F).
    private var dayOfWeekInitials: [String] {
        var symbols = Calendar.current.veryShortWeekdaySymbols   // Sun-first
        symbols.append(symbols.removeFirst())                    // rotate Sun to end
        return symbols
    }

    private var heatmapSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Month labels row
            HStack(alignment: .top, spacing: cellGap) {
                Color.clear.frame(width: 18)
                ForEach(0..<heatmapData.count, id: \.self) { w in
                    Color.clear
                        .frame(width: cellSize, height: 12)
                        .overlay(alignment: .leading) {
                            if let label = heatmapLabels[w] {
                                Text(label)
                                    .font(.system(size: 9))
                                    .foregroundStyle(.secondary)
                                    .fixedSize()
                            }
                        }
                }
            }

            // Grid
            HStack(alignment: .top, spacing: cellGap) {
                // Day-of-week labels
                VStack(alignment: .trailing, spacing: cellGap) {
                    ForEach(0..<7, id: \.self) { d in
                        Text(verbatim: dayOfWeekInitials[d])
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            .frame(width: 14, height: cellSize)
                    }
                }

                // Week columns
                ForEach(0..<heatmapData.count, id: \.self) { w in
                    VStack(spacing: cellGap) {
                        ForEach(0..<7, id: \.self) { d in
                            let stat = heatmapData[w][d]
                            RoundedRectangle(cornerRadius: 4)
                                .fill(cellColor(for: stat))
                                .frame(width: cellSize, height: cellSize)
                                .help(cellTooltip(stat))
                        }
                    }
                }
            }

            // Legend
            HStack(spacing: 6) {
                Spacer()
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

    private func buildHeatmap(weeks n: Int) -> [[StatsStore.DayStat?]] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let weekday = cal.component(.weekday, from: today)
        let daysFromMonday = weekday == 1 ? 6 : weekday - 2
        guard let thisMonday = cal.date(byAdding: .day, value: -daysFromMonday, to: today),
              let startDate  = cal.date(byAdding: .weekOfYear, value: -(n - 1), to: thisMonday)
        else { return [] }

        let allDays = StatsStore.shared.history(days: n * 7 + 7)
        var lookup: [String: StatsStore.DayStat] = [:]
        for day in allDays { lookup[DateFormatter.yyyyMMdd.string(from: day.date)] = day }

        var result: [[StatsStore.DayStat?]] = []
        for w in 0..<n {
            var week: [StatsStore.DayStat?] = []
            for d in 0..<7 {
                guard let date = cal.date(byAdding: .day, value: w * 7 + d, to: startDate) else {
                    week.append(nil); continue
                }
                if date > today {
                    week.append(nil)
                } else {
                    let key = DateFormatter.yyyyMMdd.string(from: date)
                    week.append(lookup[key] ?? StatsStore.DayStat(date: date, sessions: 0, focusMinutes: 0, overtimeMinutes: 0))
                }
            }
            result.append(week)
        }
        return result
    }

    private func monthLabels(for weeks: [[StatsStore.DayStat?]]) -> [String?] {
        var labels = [String?]()
        var prevMonth = -1
        var lastLabelIdx = -4
        let cal = Calendar.current
        let fmt = DateFormatter()
        fmt.dateFormat = "MMM"
        for (idx, week) in weeks.enumerated() {
            if let first = week.compactMap({ $0 }).first {
                let m = cal.component(.month, from: first.date)
                if m != prevMonth {
                    prevMonth = m
                    if idx - lastLabelIdx >= 3 {
                        labels.append(fmt.string(from: first.date))
                        lastLabelIdx = idx
                    } else {
                        labels.append(nil)
                    }
                } else {
                    labels.append(nil)
                }
            } else {
                labels.append(nil)
            }
        }
        return labels
    }

    private func cellColor(for stat: StatsStore.DayStat?) -> Color {
        guard let stat = stat else { return .clear }
        switch metric {
        case .sessions:
            switch stat.sessions {
            case 0:      return Color.secondary.opacity(0.1)
            case 1:      return Color.red.opacity(0.3)
            case 2...3:  return Color.red.opacity(0.55)
            case 4...5:  return Color.red.opacity(0.75)
            default:     return Color.red
            }
        case .focusTime:
            switch stat.focusMinutes {
            case 0:       return Color.secondary.opacity(0.1)
            case 1..<25:  return Color.blue.opacity(0.3)
            case 25..<50: return Color.blue.opacity(0.55)
            case 50..<90: return Color.blue.opacity(0.75)
            default:      return Color.blue
            }
        }
    }

    private func legendColor(_ level: Int) -> Color {
        switch metric {
        case .sessions:
            switch level {
            case 0:  return Color.secondary.opacity(0.1)
            case 1:  return Color.red.opacity(0.3)
            case 3:  return Color.red.opacity(0.55)
            case 5:  return Color.red.opacity(0.75)
            default: return Color.red
            }
        case .focusTime:
            switch level {
            case 0:  return Color.secondary.opacity(0.1)
            case 1:  return Color.blue.opacity(0.3)
            case 3:  return Color.blue.opacity(0.55)
            case 5:  return Color.blue.opacity(0.75)
            default: return Color.blue
            }
        }
    }

    private func cellTooltip(_ stat: StatsStore.DayStat?) -> String {
        guard let stat = stat else { return "" }
        let fmt = DateFormatter()
        fmt.dateFormat = "EEEE, MMM d"
        let ds = fmt.string(from: stat.date)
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

/// The glanceable trio — sessions, focus time, streak — as Weather-style
/// stat cards in an adaptive grid (pairs on narrow windows).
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
