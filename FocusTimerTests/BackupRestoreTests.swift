import Testing
import Foundation
@testable import FocusTimer

/// Export on one Mac, import on another: what arrives, and what stays.
@Suite("Backup Restore")
struct BackupRestoreTests {

    private struct Mac {
        let defaults: UserDefaults
        let stats: StatsStore
        let schedules: ScheduleStore

        init(_ sandbox: TestSandbox) {
            defaults = sandbox.makeDefaults()
            stats = StatsStore(defaults: defaults)
            schedules = ScheduleStore(defaults: defaults)
        }

        /// Through real JSON, as a file would carry it.
        func export() throws -> BackupPayload {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(BackupPayload.self, from: SessionExport.makeJSONData(store: stats, schedules: schedules))
        }

        func diff(_ payload: BackupPayload) -> ImportChanges {
            SessionExport.diff(for: payload, store: stats, schedules: schedules)
        }

        func restore(_ payload: BackupPayload) {
            SessionExport.apply(payload, store: stats, schedules: schedules)
        }
    }

    private let sandbox = TestSandbox()
    private let custom = Schedule(name: "Writing", steps: [Step(label: "Write", minutes: 40, kind: .work)])

    @Test func restoresSchedulesAndMilestonesOnAnotherMac() throws {
        let old = Mac(sandbox), new = Mac(sandbox)
        old.schedules.save(custom)
        old.stats.mergeMilestones([10, 50])
        let active = new.schedules.activeScheduleId
        let presets = new.schedules.schedules.count

        let backup = try old.export()
        #expect(new.diff(backup).newSchedules == 1)   // the presets are on both Macs
        new.restore(backup)

        #expect(new.schedules.schedule(id: custom.id) == custom)
        #expect(new.schedules.schedules.count == presets + 1)
        #expect(new.schedules.activeScheduleId == active)
        #expect(new.stats.reachedMilestones == [10, 50])
        #expect(ScheduleStore(defaults: new.defaults).schedule(id: custom.id) == custom)   // persisted
    }

    @Test func importingTwiceChangesNothing() throws {
        let old = Mac(sandbox), new = Mac(sandbox)
        old.schedules.save(custom)
        let backup = try old.export()
        new.restore(backup)
        #expect(new.diff(backup).isEmpty)
        let before = new.schedules.schedules
        new.restore(backup)
        #expect(new.schedules.schedules == before)
    }

    @Test func aScheduleEditedSinceTheBackupIsKept() throws {
        let mac = Mac(sandbox)
        mac.schedules.save(custom)
        let backup = try mac.export()

        var edited = custom
        edited.steps[0].minutes = 45
        mac.schedules.save(edited)
        mac.restore(backup)
        #expect(mac.schedules.schedule(id: custom.id) == edited)
    }

    @Test func backupsFromOlderVersionsStillImport() throws {
        let old = Mac(sandbox), new = Mac(sandbox)
        var backup = try old.export()
        backup.schedules = nil
        backup.milestones = nil
        let file = try sandbox.makeFolder().appendingPathComponent("old.json")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(backup).write(to: file)

        let loaded = try SessionExport.loadPayload(from: file)
        #expect(loaded.schedules == nil)
        #expect(new.diff(loaded).isEmpty)
        let before = new.schedules.schedules
        new.restore(loaded)
        #expect(new.schedules.schedules == before)
    }
}
