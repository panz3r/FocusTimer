import SwiftUI

@main
struct FocusTimerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    // Menu-bar app: no App-scene windows. The status item + popover are
    // the entry point (see AppDelegate); Settings, Stats and Social are
    // controller-managed windows opened on demand.
    var body: some Scene {
    }
}
