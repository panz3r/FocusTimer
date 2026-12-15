import SwiftUI

/// Schedules pane: the canonical Pomodoro-shape editor — the Schedule
/// card (picker + name), the Focus step (display name + duration), the
/// Breaks (short-break toggle + length, the long-break cadence), the
/// daily goal, overtime, and the repeat mode. All locked while a
/// session runs (locked decision: no mid-session schedule changes).
struct SchedulesPane: View {
    @ObservedObject var engine: SessionEngine
    @ObservedObject private var scheduleStore = ScheduleStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            scheduleCard
            editorCards
                .disabled(engine.isRunning)
        }
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }

    private var scheduleCard: some View {
        SettingsCard(title: "Schedule") {
            SettingsRow(symbol: "list.bullet",
                        title: "Active schedule",
                        caption: engine.isRunning
                            ? "Reset the timer to edit or switch schedules."
                            : "Which of your schedules the timer follows") {
                Picker("", selection: scheduleSelection) {
                    ForEach(scheduleStore.schedules) { schedule in
                        Text(schedule.name).tag(schedule.id)
                    }
                }
                .labelsHidden()
                .fixedSize()
                .disabled(engine.isRunning)
            }
            SettingsRow(symbol: "character.cursor.ibeam",
                        title: "Name",
                        caption: "Shown in the picker and the session log") {
                TextField("Schedule name", text: scheduleName)
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 170)
            }
        }
    }

    private var editorCards: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingsCard(title: "Focus step") {
                SettingsRow(symbol: "character.cursor.ibeam",
                            title: "Display name",
                            caption: "How the focus step is named in the timer and the log") {
                    TextField("Focus", text: focusLabel)
                        .textFieldStyle(.plain)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 170)
                }
                SettingsRow(symbol: "timer",
                            title: "Duration",
                            caption: "The focus step's length") {
                    HStack(spacing: 6) {
                        Stepper(value: focusMinutes, in: 1...240) {
                            Text(verbatim: "\(focusMinutes.wrappedValue)")
                        }
                        .font(.callout)
                        Text("min")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            SettingsCard(title: "Breaks") {
                SettingsSwitchRow(symbol: "cup.and.saucer",
                                  title: "Short break",
                                  caption: "A break between focus blocks",
                                  isOn: hasShortBreak)
                if hasShortBreak.wrappedValue {
                    SettingsRow(symbol: "timer",
                                title: "Short break duration",
                                caption: "The short break's length") {
                        HStack(spacing: 6) {
                            Stepper(value: shortBreakMinutes, in: 1...60) {
                                Text(verbatim: "\(shortBreakMinutes.wrappedValue)")
                            }
                            .font(.callout)
                            Text("min")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                // The long break: INDEPENDENT of the short one — a
                // no-short-break schedule serves it between focus blocks
                // (the engine inserts it at the cadence).
                SettingsSwitchRow(symbol: "moon",
                                  title: "Long break",
                                  caption: "Upgrade every Nth break to the long one",
                                  isOn: autoLongBreak)
                if autoLongBreak.wrappedValue {
                    SettingsRow(symbol: "repeat",
                                title: "Long break cadence",
                                caption: "How many work steps before a long break should occur") {
                        HStack(spacing: 6) {
                            Stepper(value: longBreakCadence, in: 2...8) {
                                Text(verbatim: "\(longBreakCadence.wrappedValue)")
                            }
                            .font(.callout)
                            Text("work steps")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                    SettingsRow(symbol: "hourglass",
                                title: "Long break duration",
                                caption: "The long break's length") {
                        HStack(spacing: 6) {
                            Stepper(value: longBreakMinutes, in: 1...60) {
                                Text(verbatim: "\(longBreakMinutes.wrappedValue)")
                            }
                            .font(.callout)
                            Text("min")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            SettingsCard(title: "Daily goal") {
                SettingsMenuRow(symbol: "target",
                                title: "Unit",
                                selection: $engine.currentSchedule.goalUnit) {
                    Text("Sessions").tag(GoalUnit.sessions)
                    Text("Focus minutes").tag(GoalUnit.focusMinutes)
                }
                SettingsRow(symbol: "flag",
                            title: "Amount",
                            caption: "Today's target, in the unit above") {
                    HStack(spacing: 6) {
                        if engine.currentSchedule.goalUnit == .focusMinutes {
                            Stepper(value: $engine.currentSchedule.dailyGoal, in: 15...720, step: 15) {
                                Text(verbatim: "\(engine.currentSchedule.dailyGoal)")
                            }
                            .font(.callout)
                            Text("min")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        } else {
                            Stepper(value: $engine.currentSchedule.dailyGoal, in: 1...20) {
                                Text(verbatim: "\(engine.currentSchedule.dailyGoal)")
                            }
                            .font(.callout)
                            Text("sessions")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            SettingsCard(title: "Overtime") {
                SettingsSwitchRow(symbol: "hourglass",
                                  title: "Allow overtime",
                                  caption: "Keep counting past a work step's planned end",
                                  isOn: $engine.currentSchedule.overtimeEnabled)
            }

            SettingsCard(title: "Repeats") {
                SettingsMenuRow(symbol: "repeat",
                                title: "When to stop",
                                selection: repeatKind) {
                    Text("Always").tag(RepeatKind.infinite)
                    Text("N cycles").tag(RepeatKind.count)
                    Text("N minutes").tag(RepeatKind.total)
                }
                if repeatKind.wrappedValue == .count {
                    SettingsRow(symbol: "number",
                                title: "Cycles",
                                caption: "How many cycles to run") {
                        Stepper(value: repeatCount, in: 1...20) {
                            Text(verbatim: "\(repeatCount.wrappedValue)")
                        }
                        .font(.callout)
                    }
                }
                if repeatKind.wrappedValue == .total {
                    SettingsRow(symbol: "number",
                                title: "Total minutes",
                                caption: "Stop after this many completed minutes") {
                        Stepper(value: repeatTotalMinutes, in: 5...480, step: 5) {
                            Text(verbatim: "\(repeatTotalMinutes.wrappedValue)")
                        }
                        .font(.callout)
                    }
                }
            }
        }
    }

    // MARK: - Canonical-shape bindings

    /// The focus step's display name (steps[0].label).
    private var focusLabel: Binding<String> {
        Binding(
            get: { engine.currentSchedule.steps[0].label },
            set: { engine.currentSchedule.steps[0].label = $0.isEmpty ? Step.Kind.work.defaultLabel : $0 }
        )
    }

    /// The focus step's duration (steps[0].minutes).
    private var focusMinutes: Binding<Int> {
        Binding(
            get: { engine.currentSchedule.steps[0].minutes },
            set: { engine.currentSchedule.steps[0].minutes = $0 }
        )
    }

    /// The short break's EXISTENCE: the canonical shape = [focus] or
    /// [focus, break] — on: insert the break; off: drop the breaks.
    private var hasShortBreak: Binding<Bool> {
        Binding(
            get: { engine.currentSchedule.steps.count > 1 },
            set: { wants in
                var steps = engine.currentSchedule.steps
                if wants {
                    guard steps.count == 1 else { return }
                    steps.append(Step(label: Step.Kind.break.defaultLabel, minutes: 5, kind: .break))
                } else {
                    steps = Array(steps.prefix(1))
                }
                engine.currentSchedule.steps = steps
            }
        )
    }

    /// The short break's duration (steps[1].minutes).
    private var shortBreakMinutes: Binding<Int> {
        Binding(
            get: { engine.currentSchedule.steps.count > 1 ? engine.currentSchedule.steps[1].minutes : 5 },
            set: {
                guard engine.currentSchedule.steps.count > 1 else { return }
                engine.currentSchedule.steps[1].minutes = $0
            }
        )
    }

    // MARK: - Repeat-mode bindings

    private enum RepeatKind {
        case infinite, count, total
    }

    private var repeatKind: Binding<RepeatKind> {
        Binding(
            get: {
                switch engine.currentSchedule.repeatMode {
                case .infinite:               return .infinite
                case .count:                  return .count
                case .untilTotalMinutes:      return .total
                }
            },
            set: { kind in
                switch kind {
                case .infinite: engine.currentSchedule.repeatMode = .infinite
                case .count:    engine.currentSchedule.repeatMode = .count(2)
                case .total:    engine.currentSchedule.repeatMode = .untilTotalMinutes(120)
                }
            }
        )
    }

    private var repeatCount: Binding<Int> {
        Binding(
            get: {
                if case .count(let n) = engine.currentSchedule.repeatMode { return n }
                return 2
            },
            set: { engine.currentSchedule.repeatMode = .count($0) }
        )
    }

    private var repeatTotalMinutes: Binding<Int> {
        Binding(
            get: {
                if case .untilTotalMinutes(let m) = engine.currentSchedule.repeatMode { return m }
                return 120
            },
            set: { engine.currentSchedule.repeatMode = .untilTotalMinutes($0) }
        )
    }

    private var autoLongBreak: Binding<Bool> {
        Binding(
            get: { engine.currentSchedule.insertedLongBreakEvery != nil },
            set: { enabled in
                engine.currentSchedule.insertedLongBreakEvery = enabled ? 4 : nil
                if enabled, engine.currentSchedule.longBreak == nil {
                    engine.currentSchedule.longBreak = Step(
                        label: Step.Kind.longBreak.defaultLabel,
                        minutes: 15,
                        kind: .longBreak
                    )
                }
            }
        )
    }

    private var longBreakCadence: Binding<Int> {
        Binding(
            get: { engine.currentSchedule.insertedLongBreakEvery ?? 4 },
            set: { engine.currentSchedule.insertedLongBreakEvery = $0 }
        )
    }

    private var longBreakMinutes: Binding<Int> {
        Binding(
            get: { engine.currentSchedule.longBreak?.minutes ?? 15 },
            set: { engine.currentSchedule.longBreak?.minutes = $0 }
        )
    }

    private var scheduleSelection: Binding<UUID> {
        Binding(
            get: { engine.currentSchedule.id },
            set: { engine.switchSchedule(to: $0) }
        )
    }

    private var scheduleName: Binding<String> {
        Binding(
            get: { engine.currentSchedule.name },
            set: { engine.currentSchedule.name = $0.isEmpty ? String(localized: "Untitled") : $0 }
        )
    }
}
