import Testing
import Combine
import Foundation
import UserNotifications
@testable import FocusTimer

/// SessionEngine behavior over isolated stores and a clock the tests move
/// by hand, so no test waits on the real run timer.
@Suite("Session Engine")
@MainActor
struct SessionEngineTests {

    private final class SilentNotifications: SessionNotifying {
        func notify(stepCompleted kind: Step.Kind, stepLabel: String, taskLabel: String,
                    sound: UNNotificationSound?, offersStartAction: Bool) {}
        func notifyOvertimeEntered(taskLabel: String, sound: UNNotificationSound?) {}
        func notify(scheduleCompleted name: String) {}
        func cancelOvertimeReminder() {}
    }

    /// How long the user has been away, as the engine sees it.
    private final class FakeInput {
        var idleSeconds: TimeInterval = 0
    }

    private final class FakeClock {
        /// Noon, so no test crosses midnight unless it means to.
        var now = Calendar.current.startOfDay(for: Date()).addingTimeInterval(12 * 3600)
    }

    private let input = FakeInput()
    private let clock = FakeClock()
    private let sandbox: TestSandbox
    private let defaults: UserDefaults
    private let scheduleStore: ScheduleStore
    private let statsStore: StatsStore

    private let focus = Step(label: "Focus", minutes: 25, kind: .work)
    private let shortBreak = Step(label: "Break", minutes: 5, kind: .break)

    init() {
        sandbox = TestSandbox()
        defaults = sandbox.makeDefaults()
        scheduleStore = ScheduleStore(defaults: defaults)
        statsStore = StatsStore(defaults: defaults)
    }

    /// A second call over the same stores behaves like an app relaunch.
    private func makeEngine() -> SessionEngine {
        SessionEngine(defaults: defaults, scheduleStore: scheduleStore, statsStore: statsStore,
                      settings: AppSettings(defaults: defaults), notifications: SilentNotifications(),
                      idleSeconds: { [input] in input.idleSeconds },
                      now: { [clock] in clock.now })
    }

    private func makeEngine(running schedule: Schedule, autoAdvance: Bool = false) -> SessionEngine {
        scheduleStore.save(schedule)
        let engine = makeEngine()
        engine.autoAdvance = autoAdvance
        engine.idleDetectionEnabled = false
        engine.switchSchedule(to: schedule.id)
        engine.start()
        return engine
    }

    /// Lets time pass with the app awake but not ticking, then ticks once.
    private func play(_ engine: SessionEngine, seconds: Int) {
        clock.now += TimeInterval(seconds)
        engine.tick()
    }

    /// Runs the current step to its planned end.
    private func playStep(_ engine: SessionEngine) {
        play(engine, seconds: engine.timeRemaining)
    }

    @Test func completedFocusIsRecordedAndAdvancesToTheBreak() {
        let engine = makeEngine(running: Schedule(name: "S", steps: [focus, shortBreak]))
        playStep(engine)

        #expect(statsStore.todaySessions == 1)
        #expect(statsStore.todayFocusMinutes == 25)
        #expect(engine.currentStep.kind == .break)
        #expect(!engine.isRunning)
    }

    @Test func pausedSessionSurvivesRelaunch() {
        let engine = makeEngine(running: Schedule(name: "S", steps: [focus, shortBreak]))
        play(engine, seconds: 900)
        engine.prepareForTermination()

        let relaunched = makeEngine()
        #expect(relaunched.timeRemaining == 600)
        #expect(!relaunched.isRunning)
    }

    // MARK: - Countdown

    @Test func countdownFollowsTheClockAcrossPauses() {
        let engine = makeEngine(running: Schedule(name: "S", steps: [focus, shortBreak]))
        play(engine, seconds: 300)
        #expect(engine.timeRemaining == 1200)

        clock.now += 60   // no tick before the pause
        engine.pause()
        #expect(engine.timeRemaining == 1140)

        clock.now += 3600
        engine.start()
        play(engine, seconds: 40)
        #expect(engine.timeRemaining == 1100)
    }

    @Test func lateTickEntersOvertimeWithTheTimeAlreadyWorked() {
        var schedule = Schedule(name: "S", steps: [focus, shortBreak])
        schedule.overtimeEnabled = true
        let engine = makeEngine(running: schedule)
        play(engine, seconds: 25 * 60 + 30)
        #expect(engine.isOvertime)
        #expect(engine.overtimeSeconds == 30)
    }

    @Test func overtimeContinuesAfterRelaunch() {
        var schedule = Schedule(name: "S", steps: [focus, shortBreak])
        schedule.overtimeEnabled = true
        let engine = makeEngine(running: schedule)
        playStep(engine)
        play(engine, seconds: 60)
        engine.prepareForTermination()

        clock.now += 600
        let relaunched = makeEngine()
        #expect(relaunched.overtimeSeconds == 60)
        relaunched.start()
        play(relaunched, seconds: 60)
        #expect(relaunched.overtimeSeconds == 120)
    }

    @Test func crashedSessionResumesWhereTheClockSays() {
        _ = makeEngine(running: Schedule(name: "S", steps: [focus, shortBreak]))
        clock.now += 300
        let relaunched = makeEngine()
        #expect(relaunched.isRunning)
        play(relaunched, seconds: 60)
        #expect(relaunched.timeRemaining == 25 * 60 - 360)
    }

    // MARK: - Skip

    @Test func skipDuringOvertimeRecordsTheFinishedFocus() {
        var schedule = Schedule(name: "S", steps: [focus, shortBreak])
        schedule.overtimeEnabled = true
        let engine = makeEngine(running: schedule)
        playStep(engine)
        #expect(engine.isOvertime)
        play(engine, seconds: 120)

        engine.skip()
        #expect(statsStore.todaySessions == 1)
        #expect(statsStore.todayFocusMinutes == 27)
        #expect(statsStore.todayOvertimeMinutes == 2)
        #expect(engine.completedWorkSteps == 1)
        #expect(engine.currentStep.kind == .break)
    }

    @Test func skipBeforeThePlannedEndRecordsNothing() {
        let engine = makeEngine(running: Schedule(name: "S", steps: [focus, shortBreak]))
        engine.skip()
        #expect(statsStore.todaySessions == 0)
        #expect(engine.currentStep.kind == .break)
    }

    @Test func skippingTheLastStepLeavesTheScheduleFinished() {
        let schedule = Schedule(name: "S", steps: [focus, shortBreak], repeatMode: .count(1))
        let engine = makeEngine(running: schedule, autoAdvance: true)
        playStep(engine)
        #expect(engine.currentStep.kind == .break)

        engine.skip()
        #expect(engine.isScheduleFinished)
        #expect(!engine.isRunning)
    }

    // MARK: - Editing the schedule while paused

    @Test func editsUnrelatedToTimingKeepThePausedCountdown() {
        let engine = makeEngine(running: Schedule(name: "S", steps: [focus, shortBreak]))
        play(engine, seconds: 900)
        engine.pause()

        engine.currentSchedule.dailyGoal = 5
        engine.currentSchedule.name = "Renamed"
        engine.currentSchedule.overtimeEnabled = true
        engine.currentSchedule.steps[0].label = "Writing"
        engine.currentSchedule.steps[1].minutes = 10

        #expect(engine.timeRemaining == 600)
        #expect(engine.currentStep.label == "Writing")
        #expect(makeEngine().timeRemaining == 600)   // still restorable
    }

    @Test func changingTheCurrentStepsDurationAppliesIt() {
        let engine = makeEngine(running: Schedule(name: "S", steps: [focus, shortBreak]))
        play(engine, seconds: 900)
        engine.pause()
        engine.currentSchedule.steps[0].minutes = 30
        #expect(engine.timeRemaining == 30 * 60)
    }

    @Test func removingTheCurrentBreakFallsBackToFocus() {
        let engine = makeEngine(running: Schedule(name: "S", steps: [focus, shortBreak]))
        playStep(engine)
        engine.currentSchedule.steps = [focus]
        #expect(engine.currentStep.kind == .work)
        #expect(engine.timeRemaining == 25 * 60)
    }

    // MARK: - Finished schedule

    @Test func startOnAFinishedScheduleRecordsNothing() {
        let engine = makeEngine(running: Schedule(name: "S", steps: [focus], repeatMode: .count(1)))
        playStep(engine)
        #expect(engine.isScheduleFinished)

        engine.start()
        #expect(!engine.isRunning)
        #expect(statsStore.todaySessions == 1)

        engine.reset()
        engine.start()
        #expect(engine.isRunning)
        #expect(engine.timeRemaining == 25 * 60)
    }

    @Test func changingTheDurationOfAFinishedScheduleReArmsIt() {
        let engine = makeEngine(running: Schedule(name: "S", steps: [focus], repeatMode: .count(1)))
        playStep(engine)
        engine.currentSchedule.steps[0].minutes = 30
        #expect(!engine.isScheduleFinished)
        #expect(engine.completedWorkSteps == 0)
        #expect(engine.timeRemaining == 30 * 60)
    }

    // MARK: - Idle

    @Test func idleFocusPausesAndResumesOnReturn() {
        let engine = makeEngine(running: Schedule(name: "S", steps: [focus, shortBreak]))
        engine.idleDetectionEnabled = true

        input.idleSeconds = 600
        engine.checkIdle()
        #expect(!engine.isRunning)

        input.idleSeconds = 1
        engine.checkIdle()
        #expect(engine.isRunning)
    }

    @Test func breaksKeepRunningWhileTheUserIsAway() {
        let engine = makeEngine(running: Schedule(name: "S", steps: [focus, shortBreak]), autoAdvance: true)
        engine.idleDetectionEnabled = true
        playStep(engine)
        #expect(engine.currentStep.kind == .break)

        input.idleSeconds = 600
        engine.checkIdle()
        #expect(engine.isRunning)
    }

    @Test func returningAfterMidnightDoesNotStartTheNewDay() {
        let engine = makeEngine(running: Schedule(name: "S", steps: [focus, shortBreak]))
        engine.idleDetectionEnabled = true
        input.idleSeconds = 600
        engine.checkIdle()

        clock.now += 86_400
        engine.resyncIfDayChanged()
        input.idleSeconds = 1
        engine.checkIdle()
        #expect(!engine.isRunning)
        #expect(engine.timeRemaining == 25 * 60)
    }

    @Test func switchingScheduleWhileIdlePausedDoesNotStartIt() {
        let other = Schedule(name: "Other", steps: [focus])
        scheduleStore.save(other)
        let engine = makeEngine(running: Schedule(name: "S", steps: [focus, shortBreak]))
        engine.idleDetectionEnabled = true
        input.idleSeconds = 600
        engine.checkIdle()

        engine.switchSchedule(to: other.id)
        input.idleSeconds = 1
        engine.checkIdle()
        #expect(!engine.isRunning)
    }

    // MARK: - Sleep

    @Test func sleepingDuringFocusCountsNothingAndResumesOnReturn() {
        let engine = makeEngine(running: Schedule(name: "S", steps: [focus, shortBreak]))
        engine.idleDetectionEnabled = true
        play(engine, seconds: 300)

        engine.systemWillSleep()
        engine.checkIdle()   // the click on "Sleep" is still recent input
        #expect(!engine.isRunning)

        clock.now += 1800
        engine.systemDidWake()
        engine.checkIdle()
        #expect(engine.isRunning)
        #expect(engine.timeRemaining == 1200)
        #expect(statsStore.todaySessions == 0)
    }

    @Test func focusStaysPausedAfterSleepWithoutIdleDetection() {
        let engine = makeEngine(running: Schedule(name: "S", steps: [focus, shortBreak]))
        engine.systemWillSleep()
        clock.now += 1800
        engine.systemDidWake()
        engine.checkIdle()
        #expect(!engine.isRunning)
        #expect(engine.timeRemaining == 25 * 60)
    }

    @Test func sleepDoesNotResumeAManualPause() {
        let engine = makeEngine(running: Schedule(name: "S", steps: [focus, shortBreak]))
        engine.idleDetectionEnabled = true
        engine.pause()
        engine.systemWillSleep()
        engine.systemDidWake()
        engine.checkIdle()
        #expect(!engine.isRunning)
    }

    @Test func breakSleptThroughEndsOnWakeNotBefore() {
        let engine = makeEngine(running: Schedule(name: "S", steps: [focus, shortBreak]), autoAdvance: true)
        playStep(engine)
        engine.systemWillSleep()
        play(engine, seconds: 1800)   // a maintenance wake
        #expect(engine.currentStep.kind == .break)

        engine.systemDidWake()
        #expect(engine.currentStep.kind == .work)
        #expect(engine.isRunning)
        #expect(engine.timeRemaining == 25 * 60)
    }

    @Test func breakSleptIntoTheNextDayWaitsAtTheFirstStep() {
        let engine = makeEngine(running: Schedule(name: "S", steps: [focus, shortBreak]), autoAdvance: true)
        playStep(engine)
        engine.systemWillSleep()
        clock.now += 86_400
        engine.systemDidWake()
        #expect(!engine.isRunning)
        #expect(engine.currentStep.kind == .work)
        #expect(engine.completedWorkSteps == 0)
    }

    // MARK: - Live session on other Macs

    @Test func resettingAnIdleTimerPublishesNoSession() {
        let engine = makeEngine()
        engine.autoAdvance = false
        let published = mirrors(from: engine) {
            engine.reset()
            engine.skip()
        }
        #expect(published.allSatisfy { $0 == nil })   // a session here would replace another Mac's
    }

    @Test func relaunchAnnouncesOnlyWhatOtherMacsDoNotKnow() throws {
        let fresh = makeEngine()
        let cleared = mirrors(from: fresh) { fresh.announceRestoredSession() }
        #expect(cleared.count == 1 && cleared[0] == nil)

        let engine = makeEngine(running: Schedule(name: "S", steps: [focus, shortBreak]))
        engine.prepareForTermination()
        let parked = makeEngine()
        #expect(mirrors(from: parked) { parked.announceRestoredSession() }.isEmpty)

        defaults.set(true, forKey: "resumeOnRelaunch")
        let resumed = makeEngine()
        let mirror = try #require(mirrors(from: resumed) { resumed.announceRestoredSession() }.first ?? nil)
        #expect(!mirror.paused)
    }

    private func mirrors(from engine: SessionEngine, during action: () -> Void) -> [SessionMirror?] {
        var published: [SessionMirror?] = []
        let subscription = engine.events.sink { event in
            if case .mirrorChanged(let mirror) = event { published.append(mirror) }
        }
        action()
        subscription.cancel()
        return published
    }

    // MARK: - Relaunch

    @Test func longBreakIsStillALongBreakAfterRelaunch() {
        var schedule = Schedule(name: "S", steps: [focus])
        schedule.longBreak = Step(label: "Long Break", minutes: 15, kind: .longBreak)
        schedule.insertedLongBreakEvery = 1
        let engine = makeEngine(running: schedule)
        playStep(engine)
        #expect(engine.currentStep.kind == .longBreak)
        engine.start()
        engine.prepareForTermination()

        let relaunched = makeEngine()
        #expect(relaunched.currentStep.kind == .longBreak)
        relaunched.start()
        playStep(relaunched)
        #expect(statsStore.todaySessions == 1)   // the focus only
    }
}
