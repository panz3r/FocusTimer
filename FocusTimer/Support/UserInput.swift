import CoreGraphics
import Foundation

/// System-wide input activity, read without any permission prompt.
enum UserInput {
    /// Everything that counts as being at the Mac. Reading usually means
    /// scrolling only, so the mouse moving is not enough.
    private static let activity: [CGEventType] = [
        .keyDown, .flagsChanged, .mouseMoved, .scrollWheel,
        .leftMouseDown, .rightMouseDown, .otherMouseDown,
        .leftMouseDragged, .rightMouseDragged, .otherMouseDragged
    ]

    static func secondsSinceLast() -> TimeInterval {
        activity
            .map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }
            .min() ?? 0
    }
}
