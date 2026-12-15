import SwiftUI

/// General pane (the legacy "Behavior"): startup, timer behavior, and
/// the menu-bar label — the first pane on the SystemUI-style kit.
struct BehaviorPane: View {
    @ObservedObject var engine: SessionEngine
    @ObservedObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingsCard(title: "Startup") {
                SettingsSwitchRow(symbol: "power",
                                  title: "Launch at Login",
                                  caption: "Open FocusTimer when you log in",
                                  isOn: $settings.launchAtLogin)
            }

            SettingsCard(title: "Timer") {
                SettingsSwitchRow(symbol: "forward.end",
                                  title: "Auto-advance sessions",
                                  caption: "Start the next step when one ends",
                                  isOn: $engine.autoAdvance)
                SettingsSwitchRow(symbol: "moon.zzz",
                                  title: "Pause when idle",
                                  caption: "Auto-pause after a stretch without input",
                                  isOn: $engine.idleDetectionEnabled)
                if engine.idleDetectionEnabled {
                    SettingsRow(symbol: "timer",
                                title: "Idle threshold",
                                caption: "Minutes of inactivity before the pause") {
                        Stepper("\(engine.idlePauseThreshold) min", value: $engine.idlePauseThreshold, in: 2...30)
                            .font(.callout)
                    }
                }
                SettingsSwitchRow(symbol: "arrow.uturn.backward.circle",
                                  title: "Resume after relaunch",
                                  caption: "A session parked by quitting continues when the app reopens",
                                  isOn: $engine.resumeOnRelaunch)
            }

            SettingsCard(title: "Menu bar") {
                SettingsSwitchRow(symbol: "menubar.rectangle",
                                  title: "Show label in menu bar",
                                  caption: "The task label next to the countdown",
                                  isOn: $settings.showTaskLabelInMenuBar)
            }
        }
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }
}
