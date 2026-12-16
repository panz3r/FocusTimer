import AppKit
import SwiftUI

final class StatsWindowController {
    static let shared = StatsWindowController()

    private var window: NSWindow?

    private init() {}

    func open() {
        if let w = window, w.isVisible {
            w.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1030, height: 720),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                         backing: .buffered,
                         defer: false)
        w.title = "Stats"
        w.titlebarAppearsTransparent = true
        w.minSize = NSSize(width: 640, height: 520)
        // Width-capped: past ~1072 the 760 content column can't grow, so
        // the window stops there instead of filling with dead margins.
        w.contentMaxSize = NSSize(width: 1080, height: CGFloat.greatestFiniteMagnitude)
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let host = NSHostingView(rootView: StatsView())
        // The SwiftUI toolbar bridges into the AppKit titlebar (the
        // Settings window's recipe): glass items, no custom header.
        host.sceneBridgingOptions = [.toolbars]
        w.contentView = host
        // Autosave first (restores the user's frame when one is saved),
        // then first-launch-only centering — after the hookup, so the
        // centered frame is itself what gets saved.
        w.setFrameAutosaveName("StatsWindow")
        if UserDefaults.standard.object(forKey: "NSWindow Frame StatsWindow") == nil {
            w.center()
        }
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window = w
    }
}
