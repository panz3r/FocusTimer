import Foundation
import ServiceManagement

/// Area 4 Phase 4: display/integration app settings, extracted from the
/// former TimerViewModel god object. Session-behavior knobs (autoAdvance,
/// idle detection) live on SessionEngine — the machinery consumes them
/// directly.
///
/// Every property persists through didSet, exactly as before the split.
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private let defaults: UserDefaults

    @Published var notificationsEnabled: Bool {
        didSet { defaults.set(notificationsEnabled, forKey: UserDefaultsKeys.notificationsEnabled) }
    }
    @Published var showTaskLabelInMenuBar: Bool {
        didSet { defaults.set(showTaskLabelInMenuBar, forKey: UserDefaultsKeys.showTaskLabelInMenuBar) }
    }
    @Published var notificationSound: NotificationSound {
        didSet { defaults.set(notificationSound.rawValue, forKey: UserDefaultsKeys.notificationSound) }
    }
    @Published var launchAtLogin: Bool {
        didSet {
            if launchAtLogin { try? SMAppService.mainApp.register() }
            else             { try? SMAppService.mainApp.unregister() }
        }
    }
    @Published var weeklyDigestEnabled: Bool {
        didSet {
            defaults.set(weeklyDigestEnabled, forKey: UserDefaultsKeys.weeklyDigestEnabled)
            if weeklyDigestEnabled { DigestChecker.shared.start() } else { DigestChecker.shared.stop() }
        }
    }
    @Published var weeklyBackupEnabled: Bool {
        didSet {
            defaults.set(weeklyBackupEnabled, forKey: UserDefaultsKeys.weeklyBackupEnabled)
            BackupScheduler.shared.restartIfNeeded()
        }
    }
    @Published var weeklyBackupMarkdownEnabled: Bool {
        didSet {
            defaults.set(weeklyBackupMarkdownEnabled, forKey: UserDefaultsKeys.weeklyBackupMarkdownEnabled)
        }
    }
    @Published var icloudSyncEnabled: Bool {
        didSet {
            defaults.set(icloudSyncEnabled, forKey: UserDefaultsKeys.icloudSyncEnabled)
            SyncCoordinator.shared.restartIfNeeded()
        }
    }

    /// Injectable defaults so tests run in an isolated domain.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let ud = defaults
        notificationsEnabled = ud.object(forKey: UserDefaultsKeys.notificationsEnabled) as? Bool ?? true
        showTaskLabelInMenuBar = ud.object(forKey: UserDefaultsKeys.showTaskLabelInMenuBar) as? Bool ?? false
        let soundRaw = ud.string(forKey: UserDefaultsKeys.notificationSound) ?? NotificationSound.systemDefault.rawValue
        notificationSound = NotificationSound(rawValue: soundRaw) ?? .systemDefault
        launchAtLogin = SMAppService.mainApp.status == .enabled
        weeklyDigestEnabled = ud.object(forKey: UserDefaultsKeys.weeklyDigestEnabled) as? Bool ?? true
        weeklyBackupEnabled = ud.object(forKey: UserDefaultsKeys.weeklyBackupEnabled) as? Bool ?? false
        weeklyBackupMarkdownEnabled = ud.object(forKey: UserDefaultsKeys.weeklyBackupMarkdownEnabled) as? Bool ?? false
        icloudSyncEnabled = ud.object(forKey: UserDefaultsKeys.icloudSyncEnabled) as? Bool ?? SyncCoordinator.iCloudDriveAvailable
    }
}
