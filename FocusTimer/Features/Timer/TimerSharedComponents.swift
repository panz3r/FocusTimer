import SwiftUI

/// The timer pieces of the popover — the app's single timer surface
/// (menu bar entry point).
///
/// Easter-egg state (ring taps, secret status) is ring-local and lives
/// inside TimerRingView.

// MARK: - Break prompts

enum BreakPrompts {
    static let all = [
        "Stand up and stretch for a minute.",
        "Get some water.",
        "Look out a window — give your eyes a rest.",
        "Take 5 slow, deep breaths.",
        "Roll your shoulders back and relax your jaw.",
        "Walk to another room and back.",
        "Close your eyes and rest for 30 seconds.",
        "Do a quick neck stretch — left, right, forward.",
        "Step outside if you can — even for 60 seconds.",
        "Refill your coffee or tea.",
    ]

    static func roll() -> String {
        guard let pick = all.randomElement() else { return "" }
        return String(localized: String.LocalizationValue(pick))
    }
}

// MARK: - Header bar

/// Icon + step label on the left; Social (gated), Stats and Settings
/// buttons on the right.
struct TimerHeaderBar: View {
    @ObservedObject var engine: SessionEngine
    var labelFont: Font = .headline
    var spacing: CGFloat = 7

    private var socialAvailable: Bool {
        SocialConfig.load().isExplicitlyEnabled
    }

    var body: some View {
        HStack {
            HStack(spacing: spacing) {
                Image(systemName: engine.currentStep.kind.sfSymbol)
                    .foregroundStyle(engine.currentStep.kind.defaultColor)
                    .id("icon-\(engine.currentStep.id)")
                    .transition(.scale(scale: 0.6).combined(with: .opacity))

                Text(engine.currentStep.label)
                    .font(labelFont)
                    .id("label-\(engine.currentStep.id)")
                    .transition(.opacity)
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.75), value: engine.currentStep)

            Spacer()

            HStack(spacing: 12) {
                if socialAvailable {
                    Button { SocialWindowController.shared.open() } label: {
                        Image(systemName: "person.2").foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                Button { StatsWindowController.shared.open() } label: {
                    Image(systemName: "chart.bar").foregroundColor(.secondary)
                }
                .buttonStyle(.plain)

                Button {
                    // The header bar only carries the engine; fetch the
                    // settings singleton for the settings window.
                    ModernSettingsWindowController.shared.open(
                        engine: SessionEngine.shared,
                        settings: AppSettings.shared
                    )
                } label: {
                    Image(systemName: "gearshape").foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Task label (+ autocomplete)

struct TaskLabelField: View {
    @ObservedObject var engine: SessionEngine
    var font: Font = .caption
    var focus: FocusState<Bool>.Binding

    private var filteredSuggestions: [String] {
        let all = StatsStore.shared.recentLabels(limit: 8)
        let query = engine.taskLabel.trimmingCharacters(in: .whitespaces)
        if query.isEmpty { return all }
        return all.filter { $0.localizedCaseInsensitiveContains(query) && $0.lowercased() != query.lowercased() }
    }

    var body: some View {
        VStack(spacing: 4) {
            TextField("What are you working on?", text: $engine.taskLabel)
                .font(font)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .textFieldStyle(.plain)
                .lineLimit(1)
                .truncationMode(.tail)
                .focused(focus)

            if focus.wrappedValue && !filteredSuggestions.isEmpty {
                suggestionsView
            }
        }
    }

    private var suggestionsView: some View {
        VStack(spacing: 0) {
            ForEach(Array(filteredSuggestions.prefix(5).enumerated()), id: \.element) { _, label in
                if label != filteredSuggestions.first { Divider() }
                Button {
                    engine.taskLabel = label
                    focus.wrappedValue = false
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                        Text(label)
                            .font(.caption)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 7))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.white.opacity(0.08), lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 3, y: 2)
    }
}

// MARK: - Progress ring (includes the glow pulse + ring-tap easter egg)

struct TimerRingView: View {
    @ObservedObject var engine: SessionEngine
    var size: CGFloat
    var trackWidth: CGFloat
    var glowWidth: CGFloat
    var blurRadius: CGFloat
    var timeFontSize: CGFloat
    var statusFont: Font
    var initialGlowOpacity: Double = 0.2

    @State private var glowOpacity: Double
    @State private var ringTapCount = 0
    @State private var secretActive = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(engine: SessionEngine, size: CGFloat, trackWidth: CGFloat, glowWidth: CGFloat,
         blurRadius: CGFloat, timeFontSize: CGFloat, statusFont: Font,
         initialGlowOpacity: Double = 0.2) {
        self.engine = engine
        self.size = size
        self.trackWidth = trackWidth
        self.glowWidth = glowWidth
        self.blurRadius = blurRadius
        self.timeFontSize = timeFontSize
        self.statusFont = statusFont
        self.initialGlowOpacity = initialGlowOpacity
        _glowOpacity = State(initialValue: initialGlowOpacity)
    }

    private var color: Color { engine.currentStep.kind.defaultColor }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.secondary.opacity(0.15), lineWidth: trackWidth)
                .frame(width: size, height: size)

            Circle()
                .trim(from: 0, to: engine.progress)
                .stroke(color.opacity(glowOpacity),
                        style: StrokeStyle(lineWidth: glowWidth, lineCap: .round))
                .frame(width: size, height: size)
                .rotationEffect(.degrees(-90))
                .blur(radius: blurRadius)
                .animation(reduceMotion ? nil : .linear(duration: 0.9), value: engine.progress)

            Circle()
                .trim(from: 0, to: engine.progress)
                .stroke(color, style: StrokeStyle(lineWidth: trackWidth, lineCap: .round))
                .frame(width: size, height: size)
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .linear(duration: 0.9), value: engine.progress)

            // Overtime overlay: purple ring filling with the
            // overtime's own progress while the base ring stays full.
            if engine.isOvertime {
                Circle()
                    .trim(from: 0, to: engine.overtimeProgress)
                    .stroke(.purple, style: StrokeStyle(lineWidth: trackWidth, lineCap: .round))
                    .frame(width: size, height: size)
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : .linear(duration: 0.9), value: engine.overtimeProgress)
            }

            VStack(spacing: 6) {
                if engine.isOvertime {
                    // Overtime layout: the PLANNED duration moves
                    // above, smaller; the big counter ticks the overtime.
                    Text(engine.plannedFormatted)
                        .font(.system(size: timeFontSize * 0.4, weight: .thin, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
                Text(engine.isOvertime ? engine.overtimeFormatted : engine.formattedTime)
                    .font(.system(size: timeFontSize, weight: .thin, design: .monospaced))
                    .contentTransition(.numericText(countsDown: !engine.isOvertime))
                    .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.9),
                               value: engine.isOvertime ? engine.overtimeFormatted : engine.formattedTime)

                Text(statusLabel)
                    .font(statusFont)
                    .foregroundStyle(.secondary)
                    .id("status-\(statusLabel)")
                    .transition(.opacity)
                    .animation(.easeInOut(duration: 0.25), value: statusLabel)
            }
        }
        // Pulse the glow while running
        .onChange(of: engine.isRunning) { _, running in
            if running {
                if reduceMotion {
                    // Reduce Motion: static glow, no repeating pulse.
                    glowOpacity = 0.45
                } else {
                    withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
                        glowOpacity = 0.45
                    }
                }
            } else {
                withAnimation(.easeOut(duration: 0.4)) { glowOpacity = 0.0 }
            }
        }
        // Five ring taps reveal the easter egg
        .onTapGesture {
            ringTapCount += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { ringTapCount = 0 }
            if ringTapCount >= 5 {
                ringTapCount = 0
                secretActive = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { secretActive = false }
            }
        }
    }

    private var statusLabel: String {
        if secretActive { return String(localized: "🎉 you found it!") }
        if engine.isOvertime { return String(localized: "overtime") }
        if engine.isRunning {
            switch engine.taskLabel.trimmingCharacters(in: .whitespaces).lowercased() {
            case "🍅":                  return String(localized: "🍅 in progress")
            case "coffee", "☕":        return String(localized: "☕ brewing")
            case "42":                  return String(localized: "the answer 🌌")
            case "debug", "debugging":  return String(localized: "🐛 squashing bugs")
            default:                    return String(localized: "in progress")
            }
        }
        if engine.progress > 0 { return String(localized: "paused") }
        return String(localized: "ready")
    }
}

// MARK: - Step dots (completed work steps toward the long break)

struct StepDotsRow: View {
    let schedule: Schedule
    let completedWorkSteps: Int
    var dotSize: CGFloat = 8
    var spacing: CGFloat = 10

    private var color: Color { schedule.steps.first?.kind.defaultColor ?? .red }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Group {
            if let cadence = schedule.insertedLongBreakEvery, schedule.hasLongBreak {
                HStack(spacing: spacing) {
                    ForEach(0..<cadence, id: \.self) { i in
                        let filled = i < (completedWorkSteps % cadence)
                        Circle()
                            .fill(filled ? color : Color.secondary.opacity(contrast == .increased ? 0.45 : 0.25))
                            .frame(width: dotSize, height: dotSize)
                            .scaleEffect(filled ? 1.25 : 1.0)
                            .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.5), value: filled)
                    }
                }
            }
        }
    }
}

// MARK: - Captions

struct ScheduleCaptionView: View {
    let schedule: Schedule
    let completedWorkSteps: Int
    let currentKind: Step.Kind
    let stepIndex: Int

    var body: some View {
        Text(schedule.caption(
            completedWorkSteps: completedWorkSteps,
            currentKind: currentKind,
            stepIndex: stepIndex
        ))
        .font(.caption2)
        .foregroundStyle(.secondary)
    }
}

/// a session running on another Mac (shown while this one is idle).
struct RemoteSessionCaptionView: View {
    @ObservedObject var coordinator: SyncCoordinator
    @ObservedObject var engine: SessionEngine

    var body: some View {
        Group {
            if let remote = coordinator.remoteActiveSession, !engine.isRunning {
                if remote.overtime == true {
                    // Overtime on the other Mac: derived from the clock,
                    // frozen at pausedAt when paused (same as remaining).
                    let reference = remote.pausedAt ?? Date()
                    let overtimeMinutes = max(0, (Int(reference.timeIntervalSince(remote.startedAt)) - remote.durationSeconds) / 60)
                    Text("\(Step.Kind(rawValue: remote.type)?.localizedName ?? remote.type) on \(remote.host) · +\(overtimeMinutes)m overtime")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .transition(.opacity)
                } else {
                    Text("\(Step.Kind(rawValue: remote.type)?.localizedName ?? remote.type) on \(remote.host) · \(remote.remainingSeconds / 60)m left")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .transition(.opacity)
                }
            }
        }
    }
}

// MARK: - Controls row

struct TimerControlsRow: View {
    @ObservedObject var engine: SessionEngine
    var spacing: CGFloat = 14
    var controlSize: ControlSize = .regular
    var minWidth: CGFloat = 56
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var color: Color { engine.currentStep.kind.defaultColor }

    var body: some View {
        // The timer's primary controls — Apple's "most important
        // functional element" — in one glass container so adjacent
        // buttons blend their glass (Phase 3, Liquid Glass plan).
        GlassEffectContainer(spacing: spacing) {
            if engine.isOvertime {
                // Overtime controls: Done/Next replace Start/Skip —
                // both record planned + overtime; Reset keeps its
                // abort-without-recording semantics.
                HStack(spacing: spacing) {
                    Button("Reset") { engine.reset() }
                        .buttonStyle(.glass)
                        .controlSize(controlSize)

                    Button {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.7)) { engine.done() }
                    } label: {
                        Text("Done")
                            .frame(minWidth: minWidth)
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(.purple)
                    .controlSize(controlSize)

                    Button {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.7)) { engine.next() }
                    } label: {
                        Text("Next")
                            .frame(minWidth: minWidth)
                    }
                    .buttonStyle(.glass)
                    .controlSize(controlSize)
                }
            } else {
                HStack(spacing: spacing) {
                    Button("Reset") { engine.reset() }
                        .buttonStyle(.glass)
                        .controlSize(controlSize)

                    Button {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.7)) { engine.toggleTimer() }
                    } label: {
                        Text(engine.isRunning ? "Pause" : "Start")
                            .frame(minWidth: minWidth)
                            .contentTransition(.interpolate)
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(color)
                    .controlSize(controlSize)
                    .animation(.easeInOut(duration: 0.2), value: color)

                    Button("Skip") { engine.skip() }
                        .buttonStyle(.glass)
                        .controlSize(controlSize)
                }
            }
        }
    }
}

// MARK: - Goal footer

struct GoalFooterView: View {
    @ObservedObject var engine: SessionEngine
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var color: Color { engine.currentStep.kind.defaultColor }

    var body: some View {
        let done    = engine.goalDone
        let goal    = engine.dailyGoal
        let reached = done >= goal

        return VStack(spacing: 8) {
            HStack {
                Image(systemName: reached ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(reached ? .green : color)
                    .font(.caption)

                // Unit-aware: sessions or total focus minutes
                // (overtime included).
                if engine.currentSchedule.goalUnit == .focusMinutes {
                    Text(reached ? "Goal reached · \(goal) min" : "\(done) of \(goal) min today")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                        .animation(reduceMotion ? nil : .spring(response: 0.4), value: done)
                } else {
                    Text(reached ? "Goal reached · \(done) sessions" : "\(done) of \(goal) sessions today")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                        .animation(reduceMotion ? nil : .spring(response: 0.4), value: done)
                }
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.secondary.opacity(0.12))
                        .frame(height: 3)
                    Capsule()
                        .fill(reached ? Color.green : color)
                        .frame(
                            width: min(geo.size.width * CGFloat(done) / CGFloat(max(goal, 1)), geo.size.width),
                            height: 3
                        )
                        .animation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.8), value: done)
                }
            }
            .frame(height: 3)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        // The day's goal as a glass card at the popover's bottom
        // (the Phase 3 language) — the old hairline divider is gone.
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - Update / error banners

struct UpdateBannersView: View {
    @ObservedObject var updater: UpdateChecker
    @ObservedObject var autoUpdater: AutoUpdater

    var body: some View {
        VStack(spacing: 6) {
            if let ver = updater.availableVersion { updateBanner(ver) }
            if let inc = updater.incompatibleUpdate { incompatibleBanner(inc) }
            if case .failed(let msg) = autoUpdater.phase { errorBanner(msg) }
        }
    }

    /// Whether any banner would render — the popover keeps the view out
    /// of the layout entirely when idle (a zero-height child still earns
    /// double VStack spacing above and below).
    static func hasContent(updater: UpdateChecker, autoUpdater: AutoUpdater) -> Bool {
        if updater.availableVersion != nil { return true }
        if updater.incompatibleUpdate != nil { return true }
        if case .failed = autoUpdater.phase { return true }
        return false
    }

    /// OS-incompatible update: informational only — no install
    /// action, the running app stays untouched.
    private func incompatibleBanner(_ info: (version: String, requires: String)) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "info.circle")
            Text("v\(info.version) requires macOS \(info.requires) — not available for this Mac")
                .font(.caption2)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(Color.secondary.opacity(0.15))
        .clipShape(RoundedRectangle(cornerRadius: 7))
    }

    private func updateBanner(_ ver: String) -> some View {
        Group {
            switch autoUpdater.phase {
            case .idle:
                Button {
                    if let url = updater.downloadURL {
                        AutoUpdater.shared.startUpdate(from: url)
                    } else if let page = updater.releasesPageURL {
                        // No asset in the feed — the releases page derived
                        // from the configured endpoint (never hard-coded).
                        NSWorkspace.shared.open(page)
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.down.circle")
                        Text("v\(ver) available — Update Now")
                    }
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(Color.blue.opacity(0.75))
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)

            case .downloading(let p):
                VStack(spacing: 3) {
                    Text("Downloading… \(Int(p * 100))%")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.85))
                    GeometryReader { geo in
                        Capsule().fill(Color.white.opacity(0.35)).frame(height: 3)
                        Capsule().fill(Color.white).frame(width: geo.size.width * p, height: 3)
                    }
                    .frame(height: 3)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.blue.opacity(0.75))
                .clipShape(RoundedRectangle(cornerRadius: 7))

            case .installing:
                HStack(spacing: 5) {
                    ProgressView().controlSize(.mini).colorScheme(.dark)
                    Text("Installing…")
                }
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.85))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(Color.blue.opacity(0.75))
                .clipShape(RoundedRectangle(cornerRadius: 7))

            case .failed:
                EmptyView()
            }
        }
    }

    private func errorBanner(_ msg: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "exclamationmark.triangle")
            Text(msg)
            Spacer()
            Button {
                AutoUpdater.shared.phase = .idle
            } label: {
                Text(verbatim: "✕")
            }
            .font(.caption2.weight(.bold))
        }
        .font(.caption2)
        .foregroundStyle(.white.opacity(0.9))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color.red.opacity(0.75))
        .clipShape(RoundedRectangle(cornerRadius: 7))
    }
}
