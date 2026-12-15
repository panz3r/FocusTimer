import SwiftUI

/// Shortcuts pane: global hotkey enable + the two key recorders, on the
/// SystemUI-style kit.
struct ShortcutsPane: View {
    @ObservedObject var hotkeys: HotkeyManager

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingsCard(title: "Global hotkeys") {
                SettingsSwitchRow(symbol: "globe",
                                  title: "Global shortcuts",
                                  caption: "Work from anywhere, even when FocusTimer isn't focused",
                                  isOn: $hotkeys.hotkeysEnabled)
                if hotkeys.hotkeysEnabled {
                    SettingsRow(symbol: "play.circle",
                                title: "Start / Pause",
                                caption: "The key combo that starts or pauses the timer") {
                        KeyRecorder(
                            label: hotkeys.toggleHotkeyLabel,
                            onStartRecording: { HotkeyManager.shared.unregister() },
                            onCancel: { if hotkeys.hotkeysEnabled { HotkeyManager.shared.register() } },
                            onRecord: { code, mods, label in
                                hotkeys.updateToggleHotkey(code: code, mods: mods, label: label)
                            }
                        )
                    }
                    SettingsRow(symbol: "forward.circle",
                                title: "Skip",
                                caption: "Jump straight to the next step") {
                        KeyRecorder(
                            label: hotkeys.skipHotkeyLabel,
                            onStartRecording: { HotkeyManager.shared.unregister() },
                            onCancel: { if hotkeys.hotkeysEnabled { HotkeyManager.shared.register() } },
                            onRecord: { code, mods, label in
                                hotkeys.updateSkipHotkey(code: code, mods: mods, label: label)
                            }
                        )
                    }
                }
            }
        }
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }
}
