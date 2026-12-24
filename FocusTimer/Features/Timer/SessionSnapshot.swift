import Foundation

/// Restart resilience: engine state captured at every session transition
/// so a relaunch can restore a running/paused session. Deliberately
/// local-only (UserDefaults) — the iCloud mirror stays the cross-device
/// awareness channel; same-machine restore is this file's whole contract.
///
/// Two snapshot shapes, distinguished by `pausedAt`:
/// - `pausedAt != nil` — the app paused (idle-pause or a clean quit, which
///   parks the session paused). Restores frozen at `timeRemainingAtSave`.
/// - `pausedAt == nil` — the snapshot caught a running session, which only
///   happens on a crash/force-quit (`applicationWillTerminate` never ran).
///   Remaining is re-derived from the wall clock; if the step's time
///   already passed, the session drops — a resurrection can't claim
///   time that wasn't worked.
///
/// Expiry mirrors the iCloud awareness contract (`ActiveSession`): time
/// passed for running snapshots, paused for over a day otherwise.
struct SessionSnapshot: Codable, Equatable {
    let scheduleId: UUID
    let stepIndex: Int
    /// The step as served. The index alone can't identify a long break,
    /// which stands in for (or between) the schedule's own steps. nil in
    /// snapshots written by 2.4.1 and earlier.
    let step: Step?
    let completedWorkSteps: Int
    let accumulatedMinutes: Int
    let isScheduleFinished: Bool
    let taskLabel: String
    let sessionId: UUID
    let startedAt: Date
    let durationSeconds: Int
    /// The engine's countdown at save time — authoritative for paused
    /// restores (the tick timer is cancelled while paused, so this is
    /// exactly what the user saw on screen).
    let timeRemainingAtSave: Int
    /// Non-nil while the step runs in overtime mode (2.1.0) — the frozen
    /// overtime counter at save time.
    let overtimeSeconds: Int?
    /// Paused/idle-paused/clean-quit stamp; nil while running.
    let pausedAt: Date?
    let savedAt: Date

    /// Remaining seconds by wall clock — how the crash path (and every
    /// other Mac, via the mirror) accounts a running session. Paused
    /// sessions are frozen at their pause moment.
    func wallClockRemaining(at now: Date = Date()) -> Int {
        let reference = pausedAt ?? now
        return max(0, durationSeconds - Int(reference.timeIntervalSince(startedAt)))
    }

    func isExpired(at now: Date = Date()) -> Bool {
        if let pausedAt {
            return now.timeIntervalSince(pausedAt) > 24 * 3600
        }
        return wallClockRemaining(at: now) <= 0
    }
}
