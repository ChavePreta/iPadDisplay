import Foundation
import CoreGraphics

/// Tags events synthesized from iPad touches so the lock lets them through.
let kIPadEventMarker: Int64 = 0x1459

/// Keeps the Mac's physical mouse out of the iPad display while locked. The cursor is pinned
/// to the edge of the screen it came from, so hot corners keep working.
final class CursorLock {
    static var shared: CursorLock?

    let displayID: CGDirectDisplayID
    var locked = true
    private var tap: CFMachPort?

    init(displayID: CGDirectDisplayID) {
        self.displayID = displayID
    }

    /// False when macOS refuses the event tap (Accessibility not granted yet).
    func start() -> Bool {
        if tap != nil { return true }
        CursorLock.shared = self
        let types: [CGEventType] = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: cursorLockCallback, userInfo: nil)
        else { return false }
        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    fileprivate func reenable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    fileprivate func filter(_ event: CGEvent) {
        guard locked, event.getIntegerValueField(.eventSourceUserData) != kIPadEventMarker else { return }
        let ipad = CGDisplayBounds(displayID)
        let p = event.location
        guard ipad.contains(p) else { return }

        let from = CGEvent(source: nil)?.location ?? p
        let clamped = Geometry.clamp(p, into: homeDisplayBounds(for: from, excluding: ipad))
        event.location = clamped
        CGWarpMouseCursorPosition(clamped)
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    private func homeDisplayBounds(for point: CGPoint, excluding ipad: CGRect) -> CGRect {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &count)
        let others = ids.prefix(Int(count)).filter { $0 != displayID }.map { CGDisplayBounds($0) }
        if let b = others.first(where: { $0.contains(point) }) { return b }
        // The cursor was on the iPad (left there by a touch): send it back to the main screen.
        let main = CGDisplayBounds(CGMainDisplayID())
        return main == ipad ? (others.first ?? ipad) : main
    }
}

private func cursorLockCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                                userInfo: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        CursorLock.shared?.reenable()
    } else {
        CursorLock.shared?.filter(event)
    }
    return Unmanaged.passUnretained(event)
}
