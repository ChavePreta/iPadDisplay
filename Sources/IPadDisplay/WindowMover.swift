import AppKit
import ApplicationServices

/// Moves the frontmost window onto the iPad display and back to where it was.
final class WindowMover {
    private let displayID: CGDirectDisplayID
    private var previousFrames: [(window: AXUIElement, frame: CGRect)] = []

    init(displayID: CGDirectDisplayID) {
        self.displayID = displayID
    }

    @discardableResult
    func toggleFrontWindow() -> String {
        guard AXIsProcessTrusted() else { return "Accessibility permission is missing." }
        guard let app = NSWorkspace.shared.frontmostApplication else { return "No frontmost app." }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return "\(app.localizedName ?? "The app") has no focused window."
        }
        let window = value as! AXUIElement
        guard let frame = frame(of: window) else { return "Could not read the window frame." }

        let ipad = CGDisplayBounds(displayID)
        if ipad.contains(CGPoint(x: frame.midX, y: frame.midY)) {
            let target: CGRect
            if let i = previousFrames.firstIndex(where: { CFEqual($0.window, window) }) {
                target = previousFrames.remove(at: i).frame
            } else {
                let main = CGDisplayBounds(CGMainDisplayID())
                target = CGRect(x: main.midX - frame.width / 2, y: main.midY - frame.height / 2,
                                width: frame.width, height: frame.height)
            }
            setFrame(window, target)
            return "Window moved back to the Mac."
        } else {
            previousFrames.removeAll { CFEqual($0.window, window) }
            previousFrames.append((window, frame))
            let menuBarHeight: CGFloat = 25
            setFrame(window, CGRect(x: ipad.minX, y: ipad.minY + menuBarHeight,
                                    width: ipad.width, height: ipad.height - menuBarHeight))
            return "Window sent to the iPad."
        }
    }

    private func frame(of window: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?, sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success
        else { return nil }
        var pos = CGPoint.zero, size = CGSize.zero
        AXValueGetValue(posRef as! AXValue, .cgPoint, &pos)
        AXValueGetValue(sizeRef as! AXValue, .cgSize, &size)
        return CGRect(origin: pos, size: size)
    }

    private func setFrame(_ window: AXUIElement, _ r: CGRect) {
        var pos = r.origin, size = r.size
        // Position is set before and after size: some apps clamp the size to the screen the window is on.
        if let p = AXValueCreate(.cgPoint, &pos) { AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, p) }
        if let s = AXValueCreate(.cgSize, &size) { AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, s) }
        if let p = AXValueCreate(.cgPoint, &pos) { AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, p) }
    }
}
