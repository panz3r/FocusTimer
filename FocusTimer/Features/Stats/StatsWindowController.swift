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
        let w = NSWindow(
            contentRect: .zero,
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        w.title = "Stats"
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let host = NSHostingView(rootView: StatsView())
        // The SwiftUI toolbar bridges into the AppKit titlebar (the
        // Settings window's recipe): glass toolbar items, no custom header.
        host.sceneBridgingOptions = [.toolbars]
        w.contentView = host
        w.setContentSize(host.fittingSize)
        w.center()
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window = w
    }
}
