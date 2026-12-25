import SwiftUI

/// A data-driven timer schedule. `steps` rotate in order; `longBreak`
/// (when present) replaces the next break after every
/// `insertedLongBreakEvery` completed work steps.
struct Schedule: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var steps: [Step]
    var longBreak: Step? = nil
    var insertedLongBreakEvery: Int? = nil
    var repeatMode: RepeatMode = .infinite
    /// Task label remembered when a non-work step clears it.
    var lastUsedLabel: String? = nil
    /// Daily goal target for this schedule (work steps only).
    var dailyGoal: Int = 8
    /// The goal's unit: `.sessions` or `.focusMinutes` — the
    /// amount's meaning.
    var goalUnit: GoalUnit = .sessions
    /// Per-schedule opt-in: when the planned end of a work step is reached,
    /// tracking continues as overtime instead of stopping.
    var overtimeEnabled: Bool = false

    var hasLongBreak: Bool { longBreak != nil }

    /// The definition behind a served step, the long break included.
    func step(id: UUID) -> Step? {
        steps.first { $0.id == id } ?? (longBreak?.id == id ? longBreak : nil)
    }

    /// Popover caption. Cycles count focus blocks: a work
    /// step shows the cycle it opens ("Cycle 4"); a break shows the
    /// cycle it closes ("Cycle 3" after focus 3) — a break never
    /// advances the count. Single-step schedules show the step position.
    func caption(completedWorkSteps: Int, currentKind: Step.Kind, stepIndex: Int) -> String {
        if steps.count > 1 {
            let cycle = currentKind == .work ? completedWorkSteps + 1 : completedWorkSteps
            return "\(name) · Cycle \(cycle)"
        }
        return "\(name) · Step \(stepIndex + 1)"
    }

    /// Pure progression engine: given the just-completed step and
    /// the running totals, returns the next step — or nil when the schedule
    /// has finished (`.count` cycles played, or `.untilTotalMinutes` budget
    /// reached). Pure so it can be verified headlessly.
    static func nextStep(
        schedule: Schedule,
        after finishedStep: Step,
        currentStepIndex: Int,
        completedWorkSteps: Int,
        accumulatedMinutes: Int
    ) -> (step: Step, index: Int)? {
        guard !schedule.steps.isEmpty else { return nil }

        let nextIndex = (currentStepIndex + 1) % schedule.steps.count
        var nextStep = schedule.steps[nextIndex]

        switch schedule.repeatMode {
        case .count(let n):
            // "N cycles" = N focus blocks (a break never counts). The run
            // finishes after the Nth focus's break — a rest boundary — or
            // immediately when no rest follows (work-only schedules).
            if completedWorkSteps >= n {
                if finishedStep.kind != .work { return nil }
                if nextStep.kind == .work { return nil }
            }
        case .untilTotalMinutes(let budget):
            if accumulatedMinutes >= budget { return nil }
        case .infinite:
            break
        }

        // Long break: after every Nth completed work step, the next step
        // is served as the long break — UPGRADE the short break when one
        // follows, or INSERT it between focus blocks when the schedule
        // has none (the step list is untouched: it's a served override).
        // Requires at least one completed work step — 0 % N == 0 must
        // not trigger before any work has happened.
        if finishedStep.kind == .work,
           let cadence = schedule.insertedLongBreakEvery, cadence > 0,
           completedWorkSteps > 0,
           completedWorkSteps % cadence == 0,
           let longBreak = schedule.longBreak {
            nextStep = longBreak
        }

        // Budget trim: the final step plays only the minutes that remain.
        if case .untilTotalMinutes(let budget) = schedule.repeatMode {
            let left = budget - accumulatedMinutes
            if left < nextStep.minutes {
                nextStep.minutes = max(1, left)
            }
        }

        return (nextStep, nextIndex)
    }

    /// The default (pre-schedules) strategy's name — also the fallback
    /// schedule name for session-log entries recorded before schedules
    /// existed.
    static let legacyName = "Pomodoro"

    /// Compact description for pickers ("25/5 × 4 → 15 long break").
    var summary: String {
        var text = steps.map { "\($0.minutes)" }.joined(separator: "/")
        if let cadence = insertedLongBreakEvery, let longBreak {
            text += " × \(cadence) → \(longBreak.minutes) long break"
        }
        return text
    }

    /// Equal in everything the user can set, whatever the ids.
    func hasSameContent(as other: Schedule) -> Bool {
        func normalized(_ schedule: Schedule) -> Schedule {
            var copy = schedule
            copy.id = id
            copy.lastUsedLabel = nil
            for index in copy.steps.indices { copy.steps[index].id = id }
            copy.longBreak?.id = id
            return copy
        }
        return normalized(self) == normalized(other)
    }

    // MARK: - Built-in presets (seeded once; editable afterwards)

    static func legacyPomodoro(work: Int, shortBreak: Int,
                               longBreakMinutes: Int, cadence: Int) -> Schedule {
        Schedule(
            name: "Pomodoro",
            steps: [
                // "Work" is the traditional Pomodoro term — the schedule
                // keeps it even though the generic type is named "Focus".
                Step(label: "Work", minutes: work, kind: .work),
                Step(label: Step.Kind.break.defaultLabel, minutes: shortBreak, kind: .break)
            ],
            longBreak: Step(label: Step.Kind.longBreak.defaultLabel, minutes: longBreakMinutes, kind: .longBreak),
            insertedLongBreakEvery: cadence
        )
    }

    static var seedPresets: [Schedule] {
        [
            legacyPomodoro(work: 25, shortBreak: 5, longBreakMinutes: 15, cadence: 4),
            Schedule(
                name: "Deep Work",
                steps: [Step(label: "Deep Work", minutes: 90, kind: .work)],
                repeatMode: .infinite
            ),
            Schedule(
                name: "52/17 Flowtime",
                steps: [
                    Step(label: Step.Kind.work.defaultLabel, minutes: 52, kind: .work),
                    Step(label: "Break", minutes: 17, kind: .break)
                ]
            ),
            Schedule(
                name: "Sprint Focus",
                steps: [
                    Step(label: Step.Kind.work.defaultLabel, minutes: 60, kind: .work),
                    Step(label: "Break", minutes: 10, kind: .break)
                ]
            )
        ]
    }
}

enum RepeatMode: Codable, Equatable {
    case infinite
    case count(Int)                 // run the schedule N full cycles
    case untilTotalMinutes(Int)     // stop after N minutes of completed steps
}

/// The daily goal's unit: completed sessions or total focus
/// minutes. The schedule's `dailyGoal` is the AMOUNT; the unit gives it
/// meaning. Overtime counts toward the minutes goal (total-focus
/// semantics, matching focusMinutes).
enum GoalUnit: String, Codable {
    case sessions
    case focusMinutes
}

// Tolerant decoding: fields added after v1 (like dailyGoal) default
// gracefully when missing from older stores/backups, instead of failing
// the whole decode. Lives in an extension so the memberwise init survives.
extension Schedule {
    enum CodingKeys: String, CodingKey {
        case id, name, steps, longBreak, insertedLongBreakEvery, repeatMode, lastUsedLabel, dailyGoal, overtimeEnabled, goalUnit
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id   = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? "Untitled"
        steps = try container.decodeIfPresent([Step].self, forKey: .steps) ?? []
        longBreak = try container.decodeIfPresent(Step.self, forKey: .longBreak)
        insertedLongBreakEvery = try container.decodeIfPresent(Int.self, forKey: .insertedLongBreakEvery)
        repeatMode = try container.decodeIfPresent(RepeatMode.self, forKey: .repeatMode) ?? .infinite
        lastUsedLabel = try container.decodeIfPresent(String.self, forKey: .lastUsedLabel)
        dailyGoal = try container.decodeIfPresent(Int.self, forKey: .dailyGoal) ?? 8
        overtimeEnabled = try container.decodeIfPresent(Bool.self, forKey: .overtimeEnabled) ?? false
        goalUnit = try container.decodeIfPresent(GoalUnit.self, forKey: .goalUnit) ?? .sessions
    }
}

struct Step: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var label: String
    var minutes: Int
    var kind: Kind

    enum Kind: String, Codable, CaseIterable {
        case work, `break`, longBreak
    }
}

extension Step.Kind {
    /// Localized display name — used for cross-Mac captions and
    /// notification titles. (defaultLabel stays English: it seeds
    /// stored step data.)
    var localizedName: String {
        switch self {
        case .work:      return String(localized: "Focus")
        case .break:     return String(localized: "Short Break")
        case .longBreak: return String(localized: "Long break")
        }
    }

    var defaultLabel: String {
        switch self {
        case .work:      return "Focus"
        case .break:     return "Short Break"
        case .longBreak: return "Long Break"
        }
    }

    var defaultColor: Color {
        switch self {
        case .work:      return .red
        case .break:     return .green
        case .longBreak: return .teal
        }
    }

    var sfSymbol: String {
        switch self {
        case .work:      return "timer"
        case .break:     return "cup.and.saucer"
        case .longBreak: return "leaf"
        }
    }
}
