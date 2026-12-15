import AppKit
import SwiftUI

/// The from-scratch settings window (the Liquid Glass era): rebuilt on
/// the AppKit-hosting patterns that actually work, replacing the legacy
/// two-pane window one tab at a time. UNWIRED for now — a preview only
/// (auto-opened once at launch); the legacy window stays the real
/// settings until this one covers every section and is approved.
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
///   must sit on the sidebar column's content to work at all
/// - `.fullSizeContentView` + transparent titlebar: the sidebar runs
///   behind the traffic lights (the modern Settings look)
/// - Resizable with a floor + frame autosave: panes scroll, the window
///   remembers its size
@MainActor
final class ModernSettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = ModernSettingsWindowController()
    private var window: NSWindow?

    func open(engine: SessionEngine, settings: AppSettings) {
        // The window is created ONCE per app lifetime: close = hide,
        // reopen = the same window with the user's frame intact. (The
        // old isVisible guard re-created the window on every reopen —
        // the frame then alternated between the saved and the default.)
        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        // contentRect-driven creation: the window is EXACTLY 795×675 at
        // birth (the size the user settled on; an
        // NSWindow(contentViewController:) init would inflate it to the
        // content's ideal size before sizingOptions could apply).
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 795, height: 675),
                           styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                           backing: .buffered,
                           defer: false)
        let host = NSHostingView(rootView: ModernSettingsView(engine: engine, settings: settings))
        host.sceneBridgingOptions = [.toolbars, .title]
        win.contentView = host
        win.title = "FocusTimer Settings"
        win.titlebarAppearsTransparent = true
        win.minSize = NSSize(width: 580, height: 620)
        // Autosave first (restores the user's frame when one is saved),
        // then first-launch-only centering — after the hookup, so the
        // centered frame is itself what gets saved.
        win.setFrameAutosaveName("ModernSettingsWindow")
        if UserDefaults.standard.object(forKey: "NSWindow Frame ModernSettingsWindow") == nil {
            win.center()
        }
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
        case general       // renamed from the legacy "Behavior"; top-most
        case schedules     // tab 1 of the migration; more join after review
        case notifications
        case shortcuts
        case social
        case sync
        case data

        var id: String { rawValue }

        var localizedName: LocalizedStringKey {
            switch self {
            case .general:       return "General"
            case .schedules:     return "Schedules"
            case .notifications: return "Notifications"
            case .shortcuts:     return "Shortcuts"
            case .social:        return "Social"
            case .sync:          return "Sync"
            case .data:          return "Data"
            }
        }

        var icon: String {
            switch self {
            case .general:       return "gearshape"
            case .schedules:     return "timer"
            case .notifications: return "bell"
            case .shortcuts:     return "keyboard"
            case .social:        return "person.2"
            case .sync:          return "icloud"
            case .data:          return "externaldrive"
            }
        }
    }

    @State private var history: [Tab] = [.general]
    @State private var historyIndex = 0
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    private var tab: Tab { history[historyIndex] }

    private func pick(_ newTab: Tab) {
        guard newTab != tab else { return }
        history = Array(history[...historyIndex]) + [newTab]   // a new pick truncates the forward stack
        historyIndex += 1
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            List(selection: Binding(get: { tab }, set: { pick($0) })) {
                ForEach(Tab.allCases) { item in
                    Label(item.localizedName, systemImage: item.icon)
                        .tag(item)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 320, ideal: 340, max: 380)
            .toolbar(removing: .sidebarToggle)
            .safeAreaInset(edge: .bottom) {
                Text("Version \(appVersion)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    content
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        // The window title = the current tab (bridged to the AppKit
        // titlebar), like Xcode's per-pane settings titles.
        .navigationTitle(tab.localizedName)
        // Header: our own .navigation toggle (the auto one is removed on
        // the sidebar above) and the window title — visible, AppKit-side
        // — rendering after it: [traffic][toggle][title].
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button {
                    columnVisibility = columnVisibility == .all ? .detailOnly : .all
                } label: {
                    Image(systemName: "sidebar.left")
                }
            }
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    guard historyIndex > 0 else { return }
                    historyIndex -= 1
                } label: {
                    Image(systemName: "chevron.backward")
                }
                .disabled(historyIndex == 0)
                .keyboardShortcut("[", modifiers: .command)

                Button {
                    guard historyIndex < history.count - 1 else { return }
                    historyIndex += 1
                } label: {
                    Image(systemName: "chevron.forward")
                }
                .disabled(historyIndex >= history.count - 1)
                .keyboardShortcut("]", modifiers: .command)
            }
        }
        // Resizable window (min 580×620, persisted by the controller's
        // frame autosave); panes scroll — the detail stretches with the
        // window.
        .frame(minWidth: 580, minHeight: 620)
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .general:
            // The legacy Behavior pane, renamed General in this window's
            // sidebar (the pane's content is unchanged).
            BehaviorPane(engine: engine, settings: settings)
        case .schedules:
            SchedulesPane(engine: engine)
        case .notifications:
            NotificationsPane(settings: settings)
        case .shortcuts:
            ShortcutsPane(hotkeys: HotkeyManager.shared)
        case .social:
            SocialPane()
        case .sync:
            SyncPane(settings: settings)
        case .data:
            DataPane(engine: engine, settings: settings)
        }
    }
}
