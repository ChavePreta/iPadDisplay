import Foundation
import AppKit
import CoreGraphics
import ApplicationServices

let options: Options
do {
    options = try Options.parse(Array(CommandLine.arguments.dropFirst()))
} catch {
    print("Invalid option: \(error) (see --help)"); exit(2)
}
if options.help {
    print("""
    Usage: IPadDisplay [options]
      --port N        HTTP port (WebSocket uses N+1). Default 7459
      --retina        start at 2048x1536 (sharper, heavier)
      --quality 0.6   initial JPEG quality (0.1 to 1.0)
      --fps 30        frame rate cap (1 to 60)
      --portrait      portrait display (768x1024)
      --token X       fixed access code
    """)
    exit(0)
}

NSApplication.shared.setActivationPolicy(.accessory)
let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
log("iPad Display \(version) starting (\(Bundle.main.bundlePath)).")

/// There is no terminal when running as an .app, so fatal errors are shown in an alert.
func fatal(_ message: String) -> Never {
    log("ERROR: \(message)")
    NSApplication.shared.activate(ignoringOtherApps: true)
    let alert = NSAlert()
    alert.messageText = "iPad Display"
    alert.informativeText = message
    alert.alertStyle = .critical
    alert.runModal()
    exit(1)
}

/// Persisted so the iPad's Home Screen shortcut keeps working across launches.
func loadToken() -> String {
    if let t = options.token { return t }
    let dir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/IPadDisplay", isDirectory: true)
    let file = dir.appendingPathComponent("token")
    if let t = try? String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
        return t
    }
    let alphabet = Array("abcdefghjkmnpqrstuvwxyz23456789")
    let t = String((0..<6).map { _ in alphabet.randomElement()! })
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try? t.write(to: file, atomically: true, encoding: .utf8)
    return t
}
let token = loadToken()
let port = options.port
let fps = options.fps

// MARK: Permissions (both requested up front, so both appear in System Settings at once)

if !CGPreflightScreenCaptureAccess() {
    log("Screen Recording permission is missing.")
    CGRequestScreenCaptureAccess()
}
if !AXIsProcessTrusted() {
    log("Accessibility permission is missing: touches and mouse lock are off until it is granted.")
    let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
    _ = AXIsProcessTrustedWithOptions(opts)
}

// MARK: Virtual display

let portraitKey = "portrait"
func displaySize(portrait: Bool) -> (Int, Int) { portrait ? (768, 1024) : (1024, 768) }

// --portrait wins over the orientation remembered from the last session.
var isPortrait = options.portrait || UserDefaults.standard.bool(forKey: portraitKey)
let (w, h) = displaySize(portrait: isPortrait)
guard let display = VirtualDisplay(pointsWide: w, pointsHigh: h) else {
    fatal("Could not create the virtual display.")
}
log("Virtual display created (\(w)x\(h) points, id \(display.displayID)).")

func placeAwayFromCorners() {
    let origin = Geometry.originAwayFromCorners(main: CGDisplayBounds(CGMainDisplayID()),
                                                size: CGSize(width: display.pointsWide, height: display.pointsHigh))
    var config: CGDisplayConfigRef?
    guard CGBeginDisplayConfiguration(&config) == .success else { return }
    CGConfigureDisplayOrigin(config, display.displayID, Int32(origin.x), Int32(origin.y))
    if CGCompleteDisplayConfiguration(config, .forSession) == .success {
        log("iPad display placed at \(Int(origin.x)),\(Int(origin.y)), clear of the corners.")
    }
}
DispatchQueue.main.asyncAfter(deadline: .now() + 1) { placeAwayFromCorners() }

// MARK: Servers

let input = Input(displayID: display.displayID)

func loadPage() -> Data? {
    if let url = Bundle.main.url(forResource: "index", withExtension: "html"),
       let d = try? Data(contentsOf: url) {
        return d
    }
    // Running from `swift build`: use the SwiftPM resource bundle.
    if Bundle.main.bundleURL.pathExtension != "app",
       let url = Bundle.module.url(forResource: "index", withExtension: "html", subdirectory: "Web") {
        return try? Data(contentsOf: url)
    }
    return nil
}
guard let pageData = loadPage() else { fatal("The iPad page (index.html) is missing from the app.") }

let streamServer: StreamServer
let httpServer: HTTPServer
do {
    httpServer = try HTTPServer(port: port, page: { pageData })
    streamServer = try StreamServer(port: port + 1, token: token, input: input, quality: options.quality,
                                    scale: options.scale, info: ["w": w, "h": h, "o": isPortrait ? "portrait" : "landscape"])
} catch {
    fatal("Could not open ports \(port)/\(port + 1). Is another copy already running? (\(error))")
}

// MARK: Capture (retried until Screen Recording is granted)

let capture = Capture(displayID: display.displayID, pointsWide: w, pointsHigh: h) { pb in
    streamServer.newFrame(pb)
}
var captureRunning = false
streamServer.onScaleChange = { s in
    Task {
        do { try await capture.update(scale: s, fps: fps) }
        catch { log("Could not change resolution: \(error)") }
    }
}

func startCapture(attempt: Int = 1) {
    // Touching ScreenCaptureKit without the permission makes macOS prompt again, so wait for the
    // preflight check instead (it turns true on the launch after the permission is granted).
    guard CGPreflightScreenCaptureAccess() else {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { startCapture(attempt: attempt) }
        return
    }
    Task { @MainActor in
        do {
            try await capture.start(scale: options.scale, fps: fps)
            captureRunning = true
            menuBar.refresh()
            log("Capture started.")
        } catch {
            if attempt == 1 { log("Capture failed: \(error.localizedDescription). Retrying every 3 s.") }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { startCapture(attempt: attempt + 1) }
        }
    }
}

// MARK: Addresses

func ipv4Addresses() -> [String] {
    var result: [String] = []
    var ifaddr: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
    defer { freeifaddrs(ifaddr) }
    for p in sequence(first: first, next: { $0.pointee.ifa_next }) {
        let a = p.pointee
        guard let sa = a.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET),
              (a.ifa_flags & UInt32(IFF_LOOPBACK)) == 0, (a.ifa_flags & UInt32(IFF_UP)) != 0 else { continue }
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
        let ip = String(cString: host)
        if !ip.hasPrefix("169.254.") { result.append(ip) }
    }
    return result
}

var urls: [String] = []
if let hostName = SCDynamicStoreHelper.localHostName(), !hostName.isEmpty {
    urls.append("http://\(hostName).local:\(port)/?k=\(token)")
}
for ip in ipv4Addresses() { urls.append("http://\(ip):\(port)/?k=\(token)") }

log("Open in Safari on the iPad (same Wi-Fi):")
for u in urls { log("   " + u) }

signal(SIGINT) { _ in exit(0) }
signal(SIGTERM) { _ in exit(0) }

// MARK: Mouse lock, menu and permissions window

let cursorLock = CursorLock(displayID: display.displayID)
let permissions = PermissionsWindow(captureRunning: { captureRunning })
let menuBar = MenuBar(lock: cursorLock, mover: WindowMover(displayID: display.displayID), urls: urls,
                      permissions: permissions, isPortrait: { isPortrait }, setPortrait: { setOrientation(portrait: $0) })
streamServer.onClientsChange = { n in menuBar.connectedClients = n }
streamServer.onOrientationChange = { setOrientation(portrait: $0) }

func setOrientation(portrait: Bool) {
    guard portrait != isPortrait else { return }
    let (nw, nh) = displaySize(portrait: portrait)
    guard display.resize(pointsWide: nw, pointsHigh: nh) else {
        log("Could not switch the iPad display to \(nw)x\(nh).")
        return
    }
    isPortrait = portrait
    UserDefaults.standard.set(portrait, forKey: portraitKey)
    log("iPad display is now \(portrait ? "portrait" : "landscape") (\(nw)x\(nh)).")
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { placeAwayFromCorners() }
    Task {
        do { try await capture.resize(pointsWide: nw, pointsHigh: nh, scale: streamServer.scale, fps: fps) }
        catch { log("Could not resize the capture: \(error)") }
        streamServer.updateInfo(["w": nw, "h": nh, "o": portrait ? "portrait" : "landscape"])
    }
}

/// The lock needs Accessibility; it turns itself on as soon as the permission shows up.
func startLockWhenTrusted() {
    if cursorLock.start() {
        menuBar.lockAvailable = true
        log("Mouse locked out of the iPad. Toggle from the menu or with Ctrl+Option+Cmd+I.")
    } else {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { startLockWhenTrusted() }
    }
}
startLockWhenTrusted()
startCapture()

// Give the first capture attempt a moment, so an already-granted Screen Recording is not reported missing.
DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
    permissions.showIfNeeded()
    menuBar.refresh()
}

NSApplication.shared.run()
