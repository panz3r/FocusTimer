import AppKit
import SwiftUI

/// The from-scratch settings window (the Liquid Glass era): rebuilt on
/// the AppKit-hosting patterns that actually work, replacing the legacy
/// two-pane window one tab at a time. The legacy window stays until
/// this one covers every section.
///
/// Lessons baked in (from this migration's probes + Vorssaint/Pulse's
/// public solutions for the same architecture):
/// - `contentViewController` + `sceneBridgingOptions = [.toolbars]`:
///   the SwiftUI toolbar bridges into the AppKit titlebar; without the
///   bridging the items never materialize
/// - The window title stays VISIBLE (default): with `.navigation`
///   toolbar items macOS renders [traffic][items][title] — the toggle
///   before the title, the standard sidebar-window header
/// - The sidebar toggle is OURS (a custom `.navigation` item): SwiftUI
///   adds its own only to windows it creates, and `.toolbar(removing:)`
///   is flaky across hosting styles — owning it is deterministic
/// - `.fullSizeContentView`: the sidebar runs behind the traffic lights
///   (the modern Settings look)
/// - Resizable with a floor + frame autosave: panes scroll, the window
///   remembers its size
@MainActor
final class ModernSettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = ModernSettingsWindowController()
    private var window: NSWindow?

    func open(engine: SessionEngine, settings: AppSettings) {
        if let existing = window, existing.isVisible {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let host = NSHostingController(rootView: ModernSettingsView(engine: engine, settings: settings))
        host.sceneBridgingOptions = [.toolbars]

        let win = NSWindow(contentViewController: host)
        win.title = "FocusTimer Settings"
        win.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        win.titlebarAppearsTransparent = true
        win.minSize = NSSize(width: 580, height: 620)
        win.setFrameAutosaveName("ModernSettingsWindow")
        win.isReleasedWhenClosed = false
        win.delegate = self
        window = win

        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }
}

/// The shell: a sidebar list (one section today — more land one at a
/// time) + a detail pane. Sections enumerate in one place; adding a tab
/// = a case + a pane view.
struct ModernSettingsView: View {
    @ObservedObject var engine: SessionEngine
    @ObservedObject var settings: AppSettings

    enum Tab: String, CaseIterable, Identifiable {
        case schedules, behavior, notifications, shortcuts, social, sync, data

        var id: String { rawValue }

        /// Localized display name — rawValue is a runtime value, so the
        /// catalog needs literal keys.
        var localizedName: LocalizedStringKey {
            switch self {
            case .schedules:     return "Schedules"
            case .behavior:      return "Behavior"
            case .notifications: return "Notifications"
            case .shortcuts:     return "Shortcuts"
            case .social:        return "Social"
            case .sync:          return "Sync"
            case .data:          return "Data"
            }
        }

        var icon: String {
            switch self {
            case .schedules:     return "timer"
            case .behavior:      return "gearshape"
            case .notifications: return "bell"
            case .shortcuts:     return "keyboard"
            case .social:        return "person.2"
            case .sync:          return "icloud"
            case .data:          return "externaldrive"
            }
        }
    }

    @State private var tab: Tab = .schedules
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            List(selection: $tab) {
                ForEach(Tab.allCases) { item in
                    Label(item.localizedName, systemImage: item.icon)
                        .tag(item)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(162)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Label(tab.localizedName, systemImage: tab.icon)
                        .font(.title3.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    content
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button {
                    columnVisibility = columnVisibility == .all ? .detailOnly : .all
                } label: {
                    Image(systemName: "sidebar.left")
                }
            }
        }
        .frame(minWidth: 580, minHeight: 620)
    }

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .schedules:     SchedulesPane(engine: engine)
        case .behavior:      BehaviorPane(engine: engine, settings: settings)
        case .notifications: NotificationsPane(settings: settings)
        case .shortcuts:     ShortcutsPane(hotkeys: HotkeyManager.shared)
        case .social:        SocialPane()
        case .sync:          SyncPane(settings: settings)
        case .data:          DataPane(engine: engine, settings: settings)
        }
    }
}
