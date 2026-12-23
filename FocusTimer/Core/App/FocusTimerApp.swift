import Foundation
import SwiftUI

/// Entry point. Unit tests are hosted inside the app binary, so a test run
/// gets an inert app: no AppDelegate means no timer, hotkeys, notification
/// prompt or iCloud sync running against the developer's real data.
@main
enum Main {
    static func main() {
        if isRunningTests {
            TestHostApp.main()
        } else {
            FocusTimerApp.main()
        }
    }

    /// Set by Xcode in the test host's environment.
    private static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }
}

struct FocusTimerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Window("FocusTimer", id: "main") {
            MainWindowView()
                .environmentObject(SessionEngine.shared)
                .environmentObject(AppSettings.shared)
        }
        .windowResizability(.contentSize)
    }
}

private struct TestHostApp: App {
    var body: some Scene {
    }
}
