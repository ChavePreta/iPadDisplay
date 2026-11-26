import Foundation
import CoreGraphics
import ApplicationServices

/// Turns iPad touches (normalized 0..1 coordinates) into mouse events on the virtual display.
final class Input {
    private let displayID: CGDirectDisplayID
    private var clicks = ClickCounter()
    private var clickCount: Int64 = 1
    private var warnedAccessibility = false

    init(displayID: CGDirectDisplayID) {
        self.displayID = displayID
    }

    private func point(_ x: Double, _ y: Double) -> CGPoint {
        Geometry.normalizedToGlobal(x: x, y: y, in: CGDisplayBounds(displayID))
    }

    private func post(_ type: CGEventType, _ p: CGPoint, button: CGMouseButton = .left, clicks: Int64 = 1) {
        guard let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: button) else { return }
        e.setIntegerValueField(.mouseEventClickState, value: clicks)
        e.setIntegerValueField(.eventSourceUserData, value: kIPadEventMarker)
        e.post(tap: .cghidEventTap)
    }

    private func registerDown(_ p: CGPoint) {
        clickCount = clicks.register(p, at: ProcessInfo.processInfo.systemUptime)
    }

    func handle(_ m: [String: Any]) {
        guard let t = m["t"] as? String else { return }
        if !AXIsProcessTrusted() {
            if !warnedAccessibility {
                warnedAccessibility = true
                log("Ignoring iPad touches: Accessibility permission is missing.")
            }
            return
        }
        let x = m["x"] as? Double ?? 0, y = m["y"] as? Double ?? 0
        let p = point(x, y)
        switch t {
        case "click":
            registerDown(p)
            post(.mouseMoved, p)
            post(.leftMouseDown, p, clicks: clickCount)
            post(.leftMouseUp, p, clicks: clickCount)
        case "down":
            registerDown(p)
            post(.mouseMoved, p)
            post(.leftMouseDown, p, clicks: clickCount)
        case "move":
            post(.leftMouseDragged, p, clicks: clickCount)
        case "up":
            post(.leftMouseUp, p, clicks: clickCount)
        case "rclick":
            post(.mouseMoved, p)
            post(.rightMouseDown, p, button: .right)
            post(.rightMouseUp, p, button: .right)
        case "scroll":
            let dx = Int32((m["dx"] as? Double ?? 0).rounded())
            let dy = Int32((m["dy"] as? Double ?? 0).rounded())
            if dx == 0 && dy == 0 { return }
            post(.mouseMoved, p)
            if let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0) {
                e.location = p
                e.setIntegerValueField(.eventSourceUserData, value: kIPadEventMarker)
                e.post(tap: .cghidEventTap)
            }
        default:
            break
        }
    }
}
