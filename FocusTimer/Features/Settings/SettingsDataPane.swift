import SwiftUI

/// Data pane: JSON backup export/import (restore), and the weekly
/// auto-backup options — on the SystemUI-style kit.
struct DataPane: View {
    @ObservedObject var engine: SessionEngine
    @ObservedObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingsCard(title: "Backup & restore") {
                SettingsRow(symbol: "square.and.arrow.up",
                            title: "Export backup…",
                            caption: "Everything: daily stats, the session log, milestones") {
                    Button("Export…") { SessionExport.runExportDialog(.jsonBackup) }
                }
                SettingsRow(symbol: "square.and.arrow.down",
                            title: "Import backup…",
                            caption: "Merges a backup into your data — idempotent") {
                    Button("Import…") {
                        SessionExport.runImportDialog {
                            engine.refreshFromStore()
                            SyncCoordinator.shared.queueWrite()
                        }
                    }
                }
            }

            SettingsCard(title: "Weekly auto-backup") {
                SettingsSwitchRow(symbol: "calendar",
                                  title: "Weekly auto-backup",
                                  caption: "A Sunday-evening snapshot to a folder of your choice",
                                  isOn: $settings.weeklyBackupEnabled)
                if settings.weeklyBackupEnabled {
                    SettingsSwitchRow(symbol: "doc.text",
                                      title: "Include Markdown summary",
                                      caption: "Adds a human-readable summary next to the JSON",
                                      isOn: $settings.weeklyBackupMarkdownEnabled)
                    SettingsRow(symbol: "folder",
                                title: "Backup folder",
                                caption: "Where the snapshots land") {
                        Button("Choose…") { chooseBackupFolder() }
                    }
                }
            }
        }
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }

    private func chooseBackupFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Use Folder")
        panel.message = String(localized: "Weekly backups will be written to this folder.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        BackupScheduler.setFolder(url)
    }
}
