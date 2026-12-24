import Foundation

/// Schedule persistence + active-schedule management.
/// Stored as JSON at UserDefaults["schedules.v1"]; the active id sits in
/// UserDefaults["schedules.active"].
///
/// First-launch bootstrap (legacy migration): builds a "Pomodoro" schedule
/// from the legacy UserDefaults keys (workDuration / shortBreakDuration /
/// longBreakDuration / sessionsBeforeLongBreak) and seeds the built-in
/// presets. Guarded by a one-shot flag, so it never runs twice.
final class ScheduleStore: ObservableObject {
    static let shared = ScheduleStore()

    @Published private(set) var schedules: [Schedule] = []
    @Published private(set) var activeScheduleId: UUID?

    private static let storeKey = UserDefaultsKeys.schedulesStore
    private static let activeKey = UserDefaultsKeys.schedulesActive
    private static let migratedKey = "schedules.migrated_v1"
    private static let goalMigrationKey = "schedules.goalPerSchedule_v4"
    private static let canonicalShapeKey = "schedules.canonical_v5"

    private let defaults: UserDefaults

    /// Injectable defaults so tests run in an isolated domain; the app
    /// singleton uses `.standard` (behavior unchanged).
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        bootstrap()
    }

    var active: Schedule? {
        schedules.first { $0.id == activeScheduleId } ?? schedules.first
    }

    func schedule(id: UUID) -> Schedule? {
        schedules.first { $0.id == id }
    }

    /// Inserts or updates a schedule (the ViewModel's active copy edits land
    /// here through its didSet).
    func save(_ schedule: Schedule) {
        if let index = schedules.firstIndex(where: { $0.id == schedule.id }) {
            schedules[index] = schedule
        } else {
            schedules.append(schedule)
        }
        persist()
    }

    func setActive(id: UUID) {
        guard schedules.contains(where: { $0.id == id }) else { return }
        activeScheduleId = id
        defaults.set(id.uuidString, forKey: Self.activeKey)
    }

    func delete(id: UUID) {
        guard schedules.count > 1, id != activeScheduleId else { return }
        schedules.removeAll { $0.id == id }
        persist()
    }

    // MARK: - Import

    /// The schedules of a backup that aren't here yet. One already present
    /// by id stays as it is now, and so does an identical one under another
    /// id: every install seeds its own copies of the presets.
    func newSchedules(in incoming: [Schedule]) -> [Schedule] {
        incoming.filter { candidate in
            !candidate.steps.isEmpty && !schedules.contains {
                $0.id == candidate.id || $0.hasSameContent(as: candidate)
            }
        }
    }

    func mergeImport(_ incoming: [Schedule]) {
        let fresh = newSchedules(in: incoming)
        guard !fresh.isEmpty else { return }
        schedules.append(contentsOf: fresh)
        persist()
    }

    // MARK: - Persistence & migration

    private func persist() {
        if let data = try? JSONEncoder().encode(schedules) {
            defaults.set(data, forKey: Self.storeKey)
        }
        if let id = activeScheduleId {
            defaults.set(id.uuidString, forKey: Self.activeKey)
        }
    }

    private func bootstrap() {
        let ud = defaults

        if let data = ud.data(forKey: Self.storeKey),
           let decoded = try? JSONDecoder().decode([Schedule].self, from: data),
           !decoded.isEmpty {
            schedules = decoded
            if let saved = ud.string(forKey: Self.activeKey),
               let id = UUID(uuidString: saved),
               decoded.contains(where: { $0.id == id }) {
                activeScheduleId = id
            } else {
                activeScheduleId = schedules.first?.id
            }
            applyPerScheduleGoalMigrationIfNeeded()
            applyCanonicalShapeMigrationIfNeeded()
            return
        }

        // First launch: migrate the legacy Pomodoro settings
        // into a schedule, then seed the built-in presets.
        let work   = ud.integer(forKey: UserDefaultsKeys.workDuration)
        let short  = ud.integer(forKey: UserDefaultsKeys.shortBreakDuration)
        let long   = ud.integer(forKey: UserDefaultsKeys.longBreakDuration)
        let cadence = ud.integer(forKey: UserDefaultsKeys.sessionsBeforeLongBreak)
        let legacyGoal = ud.object(forKey: UserDefaultsKeys.dailyGoal) as? Int ?? 8

        var seeded = Schedule.seedPresets
        seeded[0] = Schedule.legacyPomodoro(
            work: work > 0 ? work : 25,
            shortBreak: short > 0 ? short : 5,
            longBreakMinutes: long > 0 ? long : 15,
            cadence: cadence > 0 ? cadence : 4
        )
        schedules = seeded.map { schedule in
            var updated = schedule
            updated.dailyGoal = legacyGoal
            return updated
        }
        activeScheduleId = schedules.first?.id
        persist()
        ud.set(true, forKey: Self.migratedKey)
        ud.set(true, forKey: Self.goalMigrationKey)
    }

    /// The daily goal moved from a global setting to a
    /// per-schedule field. One-shot: seed every stored schedule with the
    /// legacy global goal so the user's target carries over (they can then
    /// differentiate per schedule). Required migration — preserves data.
    /// Uses the INJECTED defaults (the flag's domain = the store's own —
    /// test-isolated).
    private func applyPerScheduleGoalMigrationIfNeeded() {
        guard defaults.object(forKey: Self.goalMigrationKey) == nil else { return }
        let legacyGoal = defaults.object(forKey: UserDefaultsKeys.dailyGoal) as? Int ?? 8
        schedules = schedules.map { schedule in
            var updated = schedule
            updated.dailyGoal = legacyGoal
            return updated
        }
        persist()
        defaults.set(true, forKey: Self.goalMigrationKey)
    }

    /// The Pomodoro-shape normalization (one-shot): every schedule
    /// = [focus] (+ [the first break after it]). The settings UI edits
    /// the canonical fields; non-canonical stored schedules
    /// (multi-focus / multi-break) trim to the shape here — extras drop.
    /// Injected defaults: the flag's domain = the store's own.
    private func applyCanonicalShapeMigrationIfNeeded() {
        guard defaults.object(forKey: Self.canonicalShapeKey) == nil else { return }
        schedules = schedules.map { schedule in
            var s = schedule
            let workIndex = s.steps.firstIndex { $0.kind == .work }
            // NB: dropFirst's slice keeps the original's indices —
            // firstIndex is already absolute; no offset math.
            let breakIndex = workIndex.flatMap { work in
                s.steps.dropFirst(work + 1).firstIndex { $0.kind != .work }
            }
            var steps: [Step] = []
            if let workIndex { steps.append(s.steps[workIndex]) }
            if let breakIndex { steps.append(s.steps[breakIndex]) }
            if steps.isEmpty {
                steps = [Step(label: Step.Kind.work.defaultLabel, minutes: 25, kind: .work)]
            }
            s.steps = steps
            return s
        }
        persist()
        defaults.set(true, forKey: Self.canonicalShapeKey)
    }
}
