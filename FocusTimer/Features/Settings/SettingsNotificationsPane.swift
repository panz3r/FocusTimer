import SwiftUI

/// Notifications pane: the alerts master toggle + digest, the completion
/// sound, and the pipeline test — on the SystemUI-style kit.
struct NotificationsPane: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingsCard(title: "Alerts") {
                SettingsSwitchRow(symbol: "bell",
                                  title: "Notifications",
                                  caption: "Banners and sounds when steps complete",
                                  isOn: $settings.notificationsEnabled)
                if settings.notificationsEnabled {
                    SettingsSwitchRow(symbol: "calendar",
                                      title: "Weekly digest",
                                      caption: "A Sunday-evening summary of your week",
                                      isOn: $settings.weeklyDigestEnabled)
                }
            }

            if settings.notificationsEnabled {
                SettingsCard(title: "Sound") {
                    SettingsRow(symbol: "speaker.wave.2",
                                title: "Sound",
                                caption: "What plays when a step ends") {
                        HStack(spacing: 6) {
                            Button { settings.notificationSound.preview() } label: {
                                Image(systemName: "speaker.wave.2")
                                    .foregroundStyle(settings.notificationSound.canPreview ? .secondary : .tertiary)
                            }
                            .buttonStyle(.plain)
                            .disabled(!settings.notificationSound.canPreview)

                            Picker("", selection: $settings.notificationSound) {
                                ForEach(NotificationSound.allCases, id: \.self) {
                                    Text($0.rawValue).tag($0)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 100)
                        }
                    }
                }

                SettingsCard(title: "Test") {
                    SettingsRow(symbol: "paperplane.fill",
                                title: "Test notification",
                                caption: "One tap: verify banners, sounds and permissions") {
                        Button("Send…") {
                            Task { await NotificationManager.shared.sendTestNotificationWithPermissionFlow() }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }
}
