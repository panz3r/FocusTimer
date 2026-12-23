import Testing
import Foundation
import UserNotifications
@testable import FocusTimer

/// SessionEngine behavior over isolated stores. Time is stepped with
/// `tick()`, so no test waits on the real run timer.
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

    private let input = FakeInput()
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
                      idleSeconds: { [input] in input.idleSeconds })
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

    /// Runs the current step to its planned end.
    private func playStep(_ engine: SessionEngine) {
        engine.timeRemaining = 0
        engine.tick()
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
        engine.timeRemaining = 600
        engine.prepareForTermination()

        let relaunched = makeEngine()
        #expect(relaunched.timeRemaining == 600)
        #expect(!relaunched.isRunning)
    }

    // MARK: - Skip

    @Test func skipDuringOvertimeRecordsTheFinishedFocus() {
        var schedule = Schedule(name: "S", steps: [focus, shortBreak])
        schedule.overtimeEnabled = true
        let engine = makeEngine(running: schedule)
        playStep(engine)
        #expect(engine.isOvertime)
        for _ in 0..<120 { engine.tick() }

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

    // MARK: - Relaunch

    @Test func longBreakIsStillALongBreakAfterRelaunch() {
        var schedule = Schedule(name: "S", steps: [focus, shortBreak])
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
