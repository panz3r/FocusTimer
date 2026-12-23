import Foundation
import Combine
import SwiftUI
import UserNotifications

/// The live state a session mirrors to other Macs. Built by the
/// engine on session events; SyncCoordinator attaches its own identity.
struct SessionMirror {
    let id: UUID
    let kind: Step.Kind
    let label: String
    let startedAt: Date
    let durationSeconds: Int
    let paused: Bool
    let overtime: Bool
}

/// Events the engine publishes; SyncCoordinator (and the social push)
/// react instead of the engine calling into them directly.
enum SessionEngineEvent {
    /// The live-session mirror changed; nil clears it.
    case mirrorChanged(SessionMirror?)
    /// A work step was completed and recorded — stats changed.
    case workSessionRecorded
}

/// The notifications a session posts. NotificationManager in the app.
protocol SessionNotifying {
    func notify(stepCompleted kind: Step.Kind, stepLabel: String, taskLabel: String,
                sound: UNNotificationSound?, offersStartAction: Bool)
    func notifyOvertimeEntered(taskLabel: String, sound: UNNotificationSound?)
    func notify(scheduleCompleted name: String)
    func cancelOvertimeReminder()
}

extension NotificationManager: SessionNotifying {}

/// The session machinery. Owns the schedule progression, pause/resume
/// math (including idle pausing), the day-rollover poll, the task label
/// rule, and the live-session mirror publication via `events`.
///
/// Session-behavior knobs (autoAdvance, idle detection) live here because
/// the machinery consumes them directly; display/integration settings
/// live in AppSettings.
@MainActor
final class SessionEngine: ObservableObject {
    static let shared = SessionEngine(
        defaults: .standard, scheduleStore: .shared, statsStore: .shared,
        settings: .shared, notifications: NotificationManager.shared
    )

    private let defaults: UserDefaults
    private let scheduleStore: ScheduleStore
    private let statsStore: StatsStore
    private let settings: AppSettings
    private let notifications: SessionNotifying
    /// Seconds since the user last touched the Mac.
    private let idleSeconds: () -> TimeInterval
    private let now: () -> Date

    /// Session lifecycle + mirror + stats events.
    let events = PassthroughSubject<SessionEngineEvent, Never>()

    /// Whole seconds left, derived from the clock on every tick.
    @Published private(set) var timeRemaining: Int
    @Published private(set) var sessionStartDuration: Int
    @Published private(set) var isRunning = false
    @Published var currentSchedule: Schedule {
        didSet {
            scheduleStore.save(currentSchedule)
            // The settings pane edits the schedule's steps (labels,
            // durations, the break's existence) — the live step display
            // must follow. The editor is locked while running, so this
            // is always the idle or paused path.
            guard !isRunning else { return }
            followScheduleEdit(from: oldValue)
        }
    }
    @Published var currentStep: Step
    @Published private(set) var currentStepIndex = 0
    /// Completed work steps since the schedule started; drives the long-break
    /// cadence (`completedWorkSteps % insertedLongBreakEvery == 0`) and the
    /// cycle counter (a cycle = a focus block — breaks never count).
    @Published private(set) var completedWorkSteps = 0
    /// Overtime mode: a work step past its planned end, when the
    /// schedule opts in — the counter ticks UP from zero; the planned
    /// duration displays above it. A break never overtimes.
    @Published private(set) var isOvertime = false
    @Published private(set) var overtimeSeconds = 0
    /// Completed step minutes since the schedule started (`untilTotalMinutes`).
    @Published private(set) var accumulatedMinutes = 0
    /// Set when a `.count`/`.untilTotalMinutes` schedule runs to completion;
    /// the timer holds at zero until reset.
    @Published private(set) var isScheduleFinished = false
    @Published var completedPomodoros = 0

    // Session-behavior knobs (persisted; consumed by the machinery below).
    @Published var autoAdvance: Bool {
        didSet { defaults.set(autoAdvance, forKey: UserDefaultsKeys.autoAdvance) }
    }
    @Published var idleDetectionEnabled: Bool {
        didSet {
            defaults.set(idleDetectionEnabled, forKey: UserDefaultsKeys.idleDetectionEnabled)
            if idleDetectionEnabled { if isRunning { startIdleMonitor() } }
            else { stopIdleMonitor() }
        }
    }
    @Published var idlePauseThreshold: Int {
        didSet { defaults.set(idlePauseThreshold, forKey: UserDefaultsKeys.idlePauseThreshold) }
    }
    @Published var taskLabel: String {
        didSet { defaults.set(taskLabel, forKey: UserDefaultsKeys.taskLabel) }
    }
    /// Restores a session parked by a clean quit as RUNNING at relaunch
    /// (instead of paused). Crash-restored sessions always resume — this
    /// knob only governs the quit-as-pause path.
    @Published var resumeOnRelaunch: Bool {
        didSet { defaults.set(resumeOnRelaunch, forKey: UserDefaultsKeys.resumeOnRelaunch) }
    }

    private var timerCancellable: AnyCancellable?
    private var idleMonitorCancellable: AnyCancellable?
    private var pausedDueToIdle = false
    /// Between the sleep and wake notifications. macOS briefly runs apps
    /// during that time, and nothing should start or finish then.
    private var isAsleep = false
    /// Set when the day rolled over mid-run; consumed at the next step
    /// boundary (advance()) — the schedule restarts at its first step.
    private var pendingDayReset = false

    // Day-rollover tracking. Seeded at init; compared against
    // StatsStore.todayKey on a 60-second poll so "today" counters re-sync
    // when the calendar date changes while the app is open.
    private var lastSyncedDayKey: String
    private var daySyncCancellable: AnyCancellable?

    // identity of the live session, mirrored to iCloud Drive so
    // other Macs can show what's running. sessionStartedAt shifts forward
    // by the paused gap on resume, so now - sessionStartedAt is always the
    // time worked: the countdown here and on other Macs derives from it.
    private var activeSessionId = UUID()
    private var sessionStartedAt = Date()
    private var pausedAtLocally: Date?

    /// Dependencies are injectable so tests drive an engine over isolated
    /// stores; the app singleton uses the shared ones.
    init(defaults: UserDefaults, scheduleStore: ScheduleStore, statsStore: StatsStore,
         settings: AppSettings, notifications: SessionNotifying,
         idleSeconds: @escaping () -> TimeInterval = UserInput.secondsSinceLast,
         now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.scheduleStore = scheduleStore
        self.statsStore = statsStore
        self.settings = settings
        self.notifications = notifications
        self.idleSeconds = idleSeconds
        self.now = now
        lastSyncedDayKey = StatsStore.key(for: now())
        let ud = defaults

        autoAdvance = ud.object(forKey: UserDefaultsKeys.autoAdvance) as? Bool ?? true
        idleDetectionEnabled = ud.object(forKey: UserDefaultsKeys.idleDetectionEnabled) as? Bool ?? true
        let idleThresh = ud.integer(forKey: UserDefaultsKeys.idlePauseThreshold)
        idlePauseThreshold = idleThresh > 0 ? idleThresh : 5
        taskLabel = ud.string(forKey: UserDefaultsKeys.taskLabel) ?? ""
        resumeOnRelaunch = ud.object(forKey: UserDefaultsKeys.resumeOnRelaunch) as? Bool ?? false

        // The active schedule (ScheduleStore bootstraps the legacy
        // Pomodoro migration on first launch).
        let active = scheduleStore.active ?? Schedule.legacyPomodoro(
            work: 25, shortBreak: 5, longBreakMinutes: 15, cadence: 4
        )
        let firstStep = active.steps.first ?? Step(
            label: Step.Kind.work.defaultLabel, minutes: 25, kind: .work
        )
        currentSchedule = active
        currentStep = firstStep
        let firstDuration = firstStep.minutes * 60
        sessionStartDuration = firstDuration
        timeRemaining = firstDuration
        completedPomodoros = statsStore.todaySessions

        // Restart resilience: bring back the session the app quit with.
        restoreSnapshot()

        // poll once a minute so the UI's "today" counters reset
        // when the date rolls over without an app restart.
        daySyncCancellable = Timer.publish(every: 60, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.resyncIfDayChanged() }
    }

    // MARK: - Controls

    func toggleTimer() {
        isRunning ? pause() : start()
    }

    func start() {
        // A finished schedule holds at zero until reset. Running it would
        // complete the last step again and log a session nobody worked.
        guard !isScheduleFinished else { return }
        pausedDueToIdle = false
        isAsleep = false
        if let pausedAt = pausedAtLocally {
            // Resuming: shift the start time past the paused gap so derived
            // remaining time on other Macs stays truthful.
            sessionStartedAt = sessionStartedAt.addingTimeInterval(now().timeIntervalSince(pausedAt))
        } else {
            sessionStartedAt = now()
            activeSessionId = UUID()
        }
        pausedAtLocally = nil
        isRunning = true
        timerCancellable = Timer.publish(every: 1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.tick() }
        if idleDetectionEnabled { startIdleMonitor() }
        pushMirror(paused: false)
    }

    func pause() {
        endRun()
        pushMirror(paused: true)
    }

    /// Stops the session without mirroring a pause: the step is over, and
    /// other Macs only need to hear that it's gone.
    private func endRun() {
        stopTicking()
        stopIdleMonitor()
    }

    private func pauseForIdle() {
        // Idle monitor stays running to detect when user returns
        stopTicking()
        pushMirror(paused: true)
    }

    private func stopTicking() {
        if isRunning { syncToClock() }
        isRunning = false
        timerCancellable?.cancel()
        timerCancellable = nil
        pausedAtLocally = now()
    }

    private func startIdleMonitor() {
        idleMonitorCancellable?.cancel()
        idleMonitorCancellable = Timer.publish(every: 5, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.checkIdle() }
    }

    private func stopIdleMonitor() {
        idleMonitorCancellable?.cancel()
        idleMonitorCancellable = nil
        pausedDueToIdle = false
    }

    /// Fired by the idle monitor; internal so tests can call it directly.
    /// Only focus pauses: stepping away is what a break is for.
    func checkIdle() {
        guard !isAsleep else { return }
        let idleSecs = idleSeconds()

        if pausedDueToIdle {
            if idleSecs < 5.0 { start() } // user returned — auto-resume
        } else if isRunning, currentStep.kind == .work, idleSecs >= Double(idlePauseThreshold * 60) {
            pausedDueToIdle = true
            pauseForIdle()
        }
    }

    // MARK: - Sleep

    /// The Mac is about to sleep. Focus pauses, since nobody is working;
    /// a break keeps running. With idle detection on, this is an idle
    /// pause: focus resumes when the user is back.
    func systemWillSleep() {
        isAsleep = true
        guard isRunning, currentStep.kind == .work else { return }
        if idleDetectionEnabled {
            pausedDueToIdle = true
            pauseForIdle()
        } else {
            pause()
        }
    }

    func systemDidWake() {
        isAsleep = false
        resyncIfDayChanged()
        if isRunning, pendingDayReset {
            // A break slept through into another day: the new day waits
            // for the user instead of starting on wake.
            endRun()
            resetScheduleForNewDay()
            return
        }
        tick()   // a break may have ended meanwhile
    }

    func reset() {
        endRun()
        clearMirror()
        restartSchedulePositions()
        isRunning = false
    }

    func skip() {
        guard !isScheduleFinished else { return }
        // In overtime the focus step is already complete: skipping moves
        // on from it, it must not throw the session away.
        if isOvertime {
            done()
            return
        }
        endRun()
        clearMirror()
        advance()
        if autoAdvance, !isScheduleFinished { start() }
    }

    /// Restarts the schedule from its first step (hold state after a
    /// `.count`/`.untilTotalMinutes` schedule finishes).
    private func restartSchedulePositions() {
        pendingDayReset = false
        currentStepIndex = 0
        completedWorkSteps = 0
        accumulatedMinutes = 0
        isScheduleFinished = false
        pausedAtLocally = nil
        if let first = currentSchedule.steps.first {
            applyStep(first, at: 0)
        }
    }

    /// Fired every second by the run timer; internal so tests can call it
    /// directly. The clock is the source of truth: a late or missed tick
    /// (busy app, App Nap, sleep) delays the display, never the countdown.
    func tick() {
        guard isRunning, !isAsleep else { return }
        syncToClock()
        if !isOvertime, timeRemaining == 0 { sessionComplete() }
    }

    /// Updates the readouts from the time worked so far.
    private func syncToClock() {
        let elapsed = max(0, Int(now().timeIntervalSince(sessionStartedAt)))
        if isOvertime {
            overtimeSeconds = max(0, elapsed - sessionStartDuration)
        } else {
            timeRemaining = max(0, sessionStartDuration - elapsed)
        }
    }

    private func sessionComplete() {
        // Overtime: the planned end is a cue, not a stop — when the
        // schedule opts in, tracking continues (breaks never overtime).
        if currentStep.kind == .work, currentSchedule.overtimeEnabled {
            enterOvertime()
            return
        }
        completeCurrentStep()
    }

    /// The natural completion path: records the just-finished step and
    /// advances (auto-advance honored). `overtimeMinutes` is non-zero when
    /// the step ran past its planned end; `notify` is false on the
    /// overtime-done path (the cue already fired at the planned end).
    private func completeCurrentStep(overtimeMinutes: Int = 0, notify: Bool = true) {
        endRun()
        clearMirror()

        let completedMinutes = Int(Double(sessionStartDuration) / 60.0)
        accumulatedMinutes += completedMinutes

        if notify, settings.notificationsEnabled {
            settings.notificationSound.playAtSessionEnd()
            notifications.notify(
                stepCompleted: currentStep.kind,
                stepLabel: currentStep.label,
                taskLabel: taskLabel,
                sound: settings.notificationSound.unSound,
                offersStartAction: !autoAdvance
            )
        }

        if currentStep.kind == .work {
            completedWorkSteps += 1
            statsStore.recordSession(
                durationMinutes: completedMinutes,
                taskLabel: taskLabel,
                stepLabel: currentStep.label,
                scheduleName: currentSchedule.name,
                overtimeMinutes: overtimeMinutes
            )
            // Read the post-increment count from the store instead of
            // `+= 1` on a possibly stale value.
            completedPomodoros = statsStore.todaySessions
            events.send(.workSessionRecorded)
        }

        isOvertime = false
        overtimeSeconds = 0
        advance()
        if autoAdvance && !isScheduleFinished { start() }
    }

    private func enterOvertime() {
        isOvertime = true
        syncToClock()
        // Defensive: a fresh overtime never inherits a stale pending slot.
        notifications.cancelOvertimeReminder()
        if settings.notificationsEnabled {
            settings.notificationSound.playAtSessionEnd()
            notifications.notifyOvertimeEntered(taskLabel: taskLabel, sound: settings.notificationSound.unSound)
        }
        pushMirror(paused: false)
    }

    /// Overtime Done: record planned + overtime and take the normal
    /// completion path (auto-advance honored).
    func done() {
        finishOvertime(autoStart: false)
    }

    /// Overtime Next: Done + immediately start the next step.
    func next() {
        finishOvertime(autoStart: true)
    }

    private func finishOvertime(autoStart: Bool) {
        guard isOvertime else { return }
        completeCurrentStep(overtimeMinutes: Int(Double(overtimeSeconds) / 60.0), notify: false)
        if autoStart, !isRunning, !isScheduleFinished { start() }
    }

    /// re-reads today's counters from the store after a backup
    /// import merges data in. Setting the @Published property re-renders
    /// every view bound to the engine.
    func refreshFromStore() {
        completedPomodoros = statsStore.todaySessions
    }

    /// re-syncs the "today" counters when the calendar day has
    /// rolled over while the app was open. Cheap no-op when the day is
    /// unchanged. Called from the 60-second poll and from
    /// AppDelegate.applicationDidBecomeActive (fast recovery after sleep).
    func resyncIfDayChanged() {
        let today = StatsStore.key(for: now())
        guard today != lastSyncedDayKey else { return }
        lastSyncedDayKey = today
        completedPomodoros = statsStore.todaySessions

        // Day rollover = a fresh schedule run. The store is day-keyed
        // (the count above already resets); the schedule's RUN state was
        // never reset — morning showed yesterday's mid-cycle step, stale
        // dots, and a stale long-break cadence.
        // - Running: never interrupt in-flight work — reset at the next
        //   step boundary (advance() consumes the flag; skip() routes
        //   through it too). The midnight-crossing step records to the
        //   new day (existing store behavior).
        // - Idle or paused: reset now. A paused step from yesterday is
        //   discarded — pause-preservation is a within-day guarantee
        //   (the mirror + snapshot clean up with the reset).
        if isRunning {
            pendingDayReset = true
        } else {
            resetScheduleForNewDay()
        }
    }

    /// Day rollover: park the current state and restart the schedule at
    /// its first step (label rule applied, same entry path as switching
    /// schedules). Paused/running state is intentionally lost.
    private func resetScheduleForNewDay() {
        stopIdleMonitor()   // an idle-paused session must not come back as a new one
        clearMirror()
        applyFreshFirstStep()
    }

    /// Zeroes the schedule's run state and applies its first step —
    /// shared by the day-rollover reset and advance()'s boundary reset.
    private func applyFreshFirstStep() {
        pendingDayReset = false
        currentStepIndex = 0
        completedWorkSteps = 0
        accumulatedMinutes = 0
        isScheduleFinished = false
        pausedAtLocally = nil
        if let first = currentSchedule.steps.first {
            applyLabelRule(entering: first, schedule: currentSchedule)
            applyStep(first, at: 0)
        }
    }

    // MARK: - Derived display state

    var progress: Double {
        guard sessionStartDuration > 0 else { return 0 }
        return Double(sessionStartDuration - timeRemaining) / Double(sessionStartDuration)
    }

    /// Per-schedule daily goal.
    var dailyGoal: Int { currentSchedule.dailyGoal }

    /// Today's done-value toward the goal, in the schedule's unit:
    /// completed sessions, or TOTAL focus minutes (overtime included —
    /// you focused the time, the goal counts it).
    var goalDone: Int {
        currentSchedule.goalUnit == .sessions
            ? completedPomodoros
            : statsStore.todayFocusMinutes
    }

    var formattedTime: String {
        String(format: "%02d:%02d", timeRemaining / 60, timeRemaining % 60)
    }

    // MARK: - Overtime readouts

    /// The ticking overtime counter (counts UP).
    var overtimeFormatted: String {
        String(format: "%02d:%02d", overtimeSeconds / 60, overtimeSeconds % 60)
    }

    /// The step's planned duration — frozen during overtime (the small
    /// readout above the ticking overtime counter).
    var plannedFormatted: String {
        String(format: "%02d:%02d", sessionStartDuration / 60, sessionStartDuration % 60)
    }

    /// The overtime's own fraction of the step (drives the purple ring).
    var overtimeProgress: Double {
        guard sessionStartDuration > 0 else { return 0 }
        return min(1, Double(overtimeSeconds) / Double(sessionStartDuration))
    }

    // MARK: - Schedule progression

    /// Computes and applies the next step via the pure progression engine
    /// (Schedule.nextStep). The just-completed step's kind drives the
    /// long-break upgrade; finished `.count`/`.untilTotalMinutes` schedules
    /// hold until reset.
    private func advance() {
        // Day rolled over mid-run: the boundary lands here — the schedule
        // restarts at its first step instead of computing the next one.
        // Callers keep their own auto-advance.
        if pendingDayReset {
            applyFreshFirstStep()
            return
        }
        guard let next = Schedule.nextStep(
            schedule: currentSchedule,
            after: currentStep,
            currentStepIndex: currentStepIndex,
            completedWorkSteps: completedWorkSteps,
            accumulatedMinutes: accumulatedMinutes
        ) else {
            finishSchedule()
            return
        }

        applyLabelRule(entering: next.step, schedule: currentSchedule)
        applyStep(next.step, at: next.index)
    }

    /// Label rule: non-work steps clear the label (remembered on the
    /// schedule); the next work step restores it.
    private func applyLabelRule(entering step: Step, schedule: Schedule) {
        if step.kind == .work {
            if taskLabel.trimmingCharacters(in: .whitespaces).isEmpty,
               let last = schedule.lastUsedLabel, !last.isEmpty {
                taskLabel = last
            }
        } else {
            let trimmed = taskLabel.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return }
            var updated = schedule
            updated.lastUsedLabel = trimmed
            currentSchedule = updated   // persists through didSet
        }
    }

    /// Brings the live step in line with an edited schedule. A paused
    /// countdown survives every edit that leaves its own step's timing
    /// alone (goal, name, labels, the other steps).
    private func followScheduleEdit(from old: Schedule) {
        if old.id == currentSchedule.id,
           let before = old.step(id: currentStep.id),
           let after = currentSchedule.step(id: currentStep.id) {
            if before.minutes == after.minutes, before.kind == after.kind {
                currentStep.label = after.label
            } else if isScheduleFinished {
                restartSchedulePositions()
            } else {
                applyStep(after, at: currentStepIndex)
            }
            return
        }
        if isScheduleFinished {
            restartSchedulePositions()
            return
        }
        // Another schedule, or the current step is gone (e.g. the break
        // was removed while the index was at 1): clamp to what's left.
        let index = min(currentStepIndex, max(currentSchedule.steps.count - 1, 0))
        applyStep(currentSchedule.steps[index], at: index)
    }

    private func applyStep(_ step: Step, at index: Int) {
        // Any newly applied step ends the previous state — if an overtime
        // was running (done/next/skip/schedule switch/day rollover), its
        // snoozed reminder is stale now.
        notifications.cancelOvertimeReminder()
        currentStepIndex = index
        currentStep = step
        pausedAtLocally = nil
        isOvertime = false
        overtimeSeconds = 0
        sessionStartDuration = step.minutes * 60
        timeRemaining = sessionStartDuration
        persistSnapshotIfInSession()
    }

    private func finishSchedule() {
        isScheduleFinished = true
        isRunning = false
        timerCancellable?.cancel()
        timerCancellable = nil
        stopIdleMonitor()
        pausedAtLocally = nil
        timeRemaining = 0
        clearMirror()
        // A snoozed overtime reminder has nothing to act on anymore.
        notifications.cancelOvertimeReminder()
        if settings.notificationsEnabled {
            notifications.notify(scheduleCompleted: currentSchedule.name)
        }
    }

    // MARK: - Schedule editing (Settings pane)

    /// Switches the active schedule — disallowed while a session is
    /// running (reset first). Applies the schedule's first step immediately.
    func switchSchedule(to id: UUID) {
        guard !isRunning else { return }
        guard let schedule = scheduleStore.schedule(id: id) else { return }
        stopIdleMonitor()   // same as a new day: nothing left to resume
        currentSchedule = schedule
        // Mark the new schedule active — the didSet above saves schedule
        // DATA only; without this the stored active id stays stale and the
        // selection is lost on relaunch (bootstrap restores the old id).
        scheduleStore.setActive(id: id)
        isScheduleFinished = false
        pendingDayReset = false
        currentStepIndex = 0
        completedWorkSteps = 0
        accumulatedMinutes = 0
        pausedAtLocally = nil
        if let first = schedule.steps.first {
            applyLabelRule(entering: first, schedule: schedule)
            applyStep(first, at: 0)
        }
        clearMirror()
        isRunning = false
    }

    func addStepToCurrentSchedule() {
        currentSchedule.steps.append(Step(
            label: Step.Kind.work.defaultLabel,
            minutes: 25,
            kind: .work
        ))
    }

    func removeStepFromCurrentSchedule(_ id: UUID) {
        guard currentSchedule.steps.count > 1 else { return }
        currentSchedule.steps.removeAll { $0.id == id }
    }

    // MARK: - Live-session mirror (via events)

    /// Repeats the current state for listeners that subscribed after init
    /// had already restored a session. A session restored paused needs
    /// nothing: its mirror was written when it paused.
    func announceRestoredSession() {
        if isRunning {
            pushMirror(paused: false)
        } else if pausedAtLocally == nil {
            events.send(.mirrorChanged(nil))   // clears what a crash left behind
        }
    }

    private func pushMirror(paused: Bool) {
        persistSnapshot()
        events.send(.mirrorChanged(SessionMirror(
            id: activeSessionId,
            kind: currentStep.kind,
            label: currentStep.label,
            startedAt: sessionStartedAt,
            durationSeconds: sessionStartDuration,
            paused: paused,
            overtime: isOvertime
        )))
    }

    private func clearMirror() {
        clearSnapshot()
        events.send(.mirrorChanged(nil))
    }

    // MARK: - Restart resilience (local snapshots)

    private static let snapshotKey = UserDefaultsKeys.sessionSnapshot

    /// Captures the full session state. Only called while a session exists
    /// (running or paused) — piggybacks on the mirror transitions, which
    /// already fire at every meaningful change.
    private func persistSnapshot() {
        let snapshot = SessionSnapshot(
            scheduleId: currentSchedule.id,
            stepIndex: currentStepIndex,
            step: currentStep,
            completedWorkSteps: completedWorkSteps,
            accumulatedMinutes: accumulatedMinutes,
            isScheduleFinished: isScheduleFinished,
            taskLabel: taskLabel,
            sessionId: activeSessionId,
            startedAt: sessionStartedAt,
            durationSeconds: sessionStartDuration,
            timeRemainingAtSave: timeRemaining,
            overtimeSeconds: isOvertime ? overtimeSeconds : nil,
            pausedAt: pausedAtLocally,
            savedAt: now()
        )
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: Self.snapshotKey)
        }
    }

    /// Between transitions the engine can be merely idle on a step (e.g. a
    /// completed step without auto-advance): nothing worth restoring.
    private func persistSnapshotIfInSession() {
        if isRunning || pausedAtLocally != nil {
            persistSnapshot()
        } else {
            clearSnapshot()
        }
    }

    private func clearSnapshot() {
        defaults.removeObject(forKey: Self.snapshotKey)
    }

    /// Quit = pause: parks a running session paused (snapshot + mirror)
    /// so the relaunch restores it truthfully. Must run BEFORE
    /// SyncCoordinator.flushNow() so the paused mirror reaches iCloud.
    func prepareForTermination() {
        guard isRunning else { return }
        pause()
    }

    /// Rebuilds a session from the local snapshot at init.
    ///
    /// - Clean quit mid-step (`pausedAt != nil`): restore paused, frozen at
    ///   the saved countdown; auto-starts only when `resumeOnRelaunch` is on.
    /// - Crash mid-step (`pausedAt == nil`): restore running if still live
    ///   by wall clock — otherwise drop (can't claim unworked time).
    /// - Anything expired (paused > 24 h, shared with the awareness
    ///   contract), finished, or referencing a schedule that is not the
    ///   active one drops to a fresh idle state.
    private func restoreSnapshot() {
        guard let data = defaults.data(forKey: Self.snapshotKey),
              let snapshot = try? JSONDecoder().decode(SessionSnapshot.self, from: data),
              !snapshot.isExpired(at: now()),
              !snapshot.isScheduleFinished,
              let schedule = scheduleStore.schedule(id: snapshot.scheduleId),
              schedule.id == scheduleStore.active?.id,
              schedule.steps.indices.contains(snapshot.stepIndex) else {
            clearSnapshot()
            // A dropped state can carry a pending snoozed reminder (quit
            // mid-overtime) — nothing will act on it anymore.
            notifications.cancelOvertimeReminder()
            return
        }

        currentSchedule = schedule
        currentStepIndex = snapshot.stepIndex
        currentStep = snapshot.step ?? schedule.steps[snapshot.stepIndex]
        completedWorkSteps = snapshot.completedWorkSteps
        accumulatedMinutes = snapshot.accumulatedMinutes
        taskLabel = snapshot.taskLabel
        activeSessionId = snapshot.sessionId
        sessionStartedAt = snapshot.startedAt
        sessionStartDuration = snapshot.durationSeconds

        overtimeSeconds = snapshot.overtimeSeconds ?? 0
        isOvertime = snapshot.overtimeSeconds != nil

        if let pausedAt = snapshot.pausedAt {
            // Parked by a clean quit (or idle-pause): restore paused with
            // the exact countdown the user saw, then honor the toggle.
            // The start is rebuilt from that countdown: versions that
            // counted ticks saved the two out of step.
            timeRemaining = snapshot.timeRemainingAtSave
            pausedAtLocally = pausedAt
            let worked = isOvertime ? sessionStartDuration + overtimeSeconds : sessionStartDuration - timeRemaining
            sessionStartedAt = pausedAt.addingTimeInterval(-Double(worked))
            isRunning = false
            pushMirror(paused: true)
            if resumeOnRelaunch { start() }
        } else {
            // Crash: the wall clock decides; resume what's still live. A
            // pause of zero length makes start() continue this session
            // instead of beginning a new one.
            timeRemaining = snapshot.wallClockRemaining(at: now())
            pausedAtLocally = now()
            isRunning = false
            start()
        }
    }
}
