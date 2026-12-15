import Testing
@testable import FocusTimer

/// Area 4: pure progression engine (Schedule.nextStep) — cadence upgrades,
/// budget trim, repeat-mode completion.
@Suite("Schedule Progression")
struct ScheduleProgressionTests {

    private func walk(_ schedule: Schedule, iterations: Int) -> (kinds: [Step.Kind], minutes: [Int]) {
        var step = schedule.steps[0]
        var index = 0
        var workSteps = 0
        var accumulated = 0
        var kinds: [Step.Kind] = []
        var minutes: [Int] = [step.minutes]

        for _ in 0..<iterations {
            if step.kind == .work { workSteps += 1 }
            accumulated += step.minutes
            guard let next = Schedule.nextStep(
                schedule: schedule,
                after: step,
                currentStepIndex: index,
                completedWorkSteps: workSteps,
                accumulatedMinutes: accumulated
            ) else { break }
            step = next.step
            index = next.index
            kinds.append(step.kind)
            minutes.append(step.minutes)
        }
        return (kinds, minutes)
    }

    @Test func cadenceUpgradeSequence() {
        // Legacy Pomodoro with cadence 3: the long break replaces every 3rd
        // break; the next long break lands after the 6th work completion.
        let schedule = Schedule.legacyPomodoro(work: 25, shortBreak: 5, longBreakMinutes: 15, cadence: 3)
        let result = walk(schedule, iterations: 9)
        #expect(result.kinds == [
            .break, .work, .break, .work, .longBreak, .work, .break, .work, .break
        ])
    }

    @Test func cadenceInsertsLongBreakWithoutShortBreaks() {
        // A no-break schedule (Deep Work-style) with a cadence: the long
        // break is SERVED between focus blocks — focus, long, focus, long…
        let schedule = Schedule(
            name: "Deep Work",
            steps: [Step(label: "Deep Work", minutes: 90, kind: .work)],
            longBreak: Step(label: "Long Break", minutes: 20, kind: .longBreak),
            insertedLongBreakEvery: 2
        )
        let result = walk(schedule, iterations: 5)
        // The cadence counts WORK steps: the long break lands after every
        // 2nd focus — focus, focus, LONG, focus, focus, LONG…
        #expect(result.kinds == [.work, .longBreak, .work, .work, .longBreak])
        #expect(result.minutes == [90, 90, 20, 90, 90, 20])   // + the seeded first step
    }

    @Test func zeroWorkUpgradeGuard() {
        // Before any work completes, 0 % N == 0 must NOT upgrade the break.
        let schedule = Schedule.legacyPomodoro(work: 25, shortBreak: 5, longBreakMinutes: 15, cadence: 4)
        let next = Schedule.nextStep(
            schedule: schedule,
            after: schedule.steps[0],        // work
            currentStepIndex: 0,
            completedWorkSteps: 0,
            accumulatedMinutes: 0
        )
        #expect(next?.step.kind == .break)
        #expect(next?.step.minutes == 5)   // the plain short break, not the long one
    }

    @Test func budgetTrimAndFinish() {
        let schedule = Schedule(
            name: "Budget",
            steps: [
                Step(label: "Work", minutes: 25, kind: .work),
                Step(label: "Break", minutes: 10, kind: .break)
            ],
            repeatMode: .untilTotalMinutes(30)
        )
        let result = walk(schedule, iterations: 3)
        // work 25 completes; the break is trimmed to the 5 remaining minutes;
        // completing it reaches the budget -> schedule finished.
        #expect(result.kinds == [.break])
        #expect(result.minutes == [25, 5])
    }

    @Test func countFinishAfterNCycles() {
        let schedule = Schedule(
            name: "Twice",
            steps: [
                Step(label: "Work", minutes: 25, kind: .work),
                Step(label: "Break", minutes: 5, kind: .break)
            ],
            repeatMode: .count(2)
        )
        let result = walk(schedule, iterations: 6)
        // "2 cycles" = 2 focus blocks: w b w b, then finished — the run
        // ends after the second cycle's break (a rest boundary). kinds
        // records NEXT-step kinds, so the final completion produces none.
        #expect(result.kinds == [.break, .work, .break])
    }

    @Test func countFinishesAtTheFocusForWorkOnlySchedules() {
        // Single-step schedule: no break follows, so the run ends right
        // at the Nth focus completion.
        let schedule = Schedule(
            name: "Solo",
            steps: [Step(label: "Work", minutes: 25, kind: .work)],
            repeatMode: .count(3)
        )
        let result = walk(schedule, iterations: 6)
        #expect(result.kinds == [.work, .work])
    }

    @Test func countIgnoresBreaksInMultiFocusSchedules() {
        // [Focus, Focus, Break] with .count(2): breaks never count, so
        // two focus blocks + their shared break, then done.
        let schedule = Schedule(
            name: "Doubles",
            steps: [
                Step(label: "Focus", minutes: 25, kind: .work),
                Step(label: "Focus", minutes: 25, kind: .work),
                Step(label: "Break", minutes: 10, kind: .break)
            ],
            repeatMode: .count(2)
        )
        let result = walk(schedule, iterations: 6)
        #expect(result.kinds == [.work, .break])
    }

    @Test func captions() {
        let multi = Schedule.legacyPomodoro(work: 25, shortBreak: 5, longBreakMinutes: 15, cadence: 4)
        // Work steps show the cycle they open...
        #expect(multi.caption(completedWorkSteps: 0, currentKind: .work, stepIndex: 0) == "Pomodoro · Cycle 1")
        #expect(multi.caption(completedWorkSteps: 3, currentKind: .work, stepIndex: 0) == "Pomodoro · Cycle 4")
        // ...breaks show the cycle they CLOSE — a break never advances
        // the count.
        #expect(multi.caption(completedWorkSteps: 3, currentKind: .break, stepIndex: 1) == "Pomodoro · Cycle 3")

        // Single-step schedules show the true step position.
        let single = Schedule(name: "Deep Work", steps: [Step(label: "Deep Work", minutes: 90, kind: .work)])
        #expect(single.caption(completedWorkSteps: 2, currentKind: .work, stepIndex: 2) == "Deep Work · Step 3")
    }
}
