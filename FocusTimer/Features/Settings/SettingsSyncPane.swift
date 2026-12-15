import SwiftUI

/// Sync pane: iCloud Drive toggle, last-sync state, manual sync, folder
/// access, and the privacy/unconfigured/error messaging — on the
/// SystemUI-style kit.
struct SyncPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject private var coordinator = SyncCoordinator.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingsCard(title: "iCloud Drive") {
                SettingsSwitchRow(symbol: "icloud",
                                  title: "Sync via iCloud Drive",
                                  caption: "Daily stats, session history and the live session, across your Macs",
                                  isOn: $settings.icloudSyncEnabled)
                if settings.icloudSyncEnabled {
                    SettingsRow(symbol: "clock.arrow.circlepath",
                                title: "Last sync",
                                caption: "Task labels are written to your iCloud Drive") {
                        Text(lastSyncText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    SettingsRow(symbol: "arrow.triangle.2.circlepath",
                                title: "Sync now",
                                caption: "Push and pull without waiting for the next poll") {
                        Button("Sync") { coordinator.syncNow() }
                    }
                    SettingsRow(symbol: "folder",
                                title: "iCloud folder",
                                caption: "The sync files, in Finder") {
                        Button("Open in Finder") {
                            NSWorkspace.shared.open(SyncCoordinator.syncFolder)
                        }
                    }
                }
            }

            switch coordinator.state {
            case .unconfigured:
                SettingsCard(title: "Not configured") {
                    Text("iCloud Drive isn't available on this Mac — sign in to iCloud, enable iCloud Drive, then reopen Settings.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            case .error(let message):
                SettingsCard(title: "Sync error") {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            default:
                EmptyView()
            }
        }
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }

    private var lastSyncText: String {
        guard let date = coordinator.lastSyncAt else { return "never" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
