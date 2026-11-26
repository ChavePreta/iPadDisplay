import AppKit
import ApplicationServices

/// Shown at launch when a permission is missing, so both are granted in one pass and the app
/// is relaunched at most once (Screen Recording only takes effect after a relaunch;
/// Accessibility applies immediately).
final class PermissionsWindow: NSObject, NSWindowDelegate {
    private let captureRunning: () -> Bool
    private var window: NSWindow?
    private var timer: Timer?
    private let screenIcon = NSImageView()
    private let screenState = NSTextField(labelWithString: "")
    private let axIcon = NSImageView()
    private let axState = NSTextField(labelWithString: "")
    private let relaunchButton = NSButton(title: "Relaunch iPad Display", target: nil, action: nil)

    init(captureRunning: @escaping () -> Bool) {
        self.captureRunning = captureRunning
        super.init()
    }

    var allGranted: Bool { captureRunning() && AXIsProcessTrusted() }

    func showIfNeeded() {
        if !allGranted { show() }
    }

    func show() {
        if window == nil { build() }
        refresh()
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func windowWillClose(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
    }

    private func build() {
        let title = NSTextField(labelWithString: "iPad Display needs two permissions")
        title.font = .boldSystemFont(ofSize: 15)
        let intro = NSTextField(wrappingLabelWithString:
            "Turn on iPad Display in both lists below. Screen Recording only takes effect after a relaunch, "
            + "so grant both first and then relaunch once.")

        let screenRow = row(icon: screenIcon, name: "Screen Recording",
                            detail: "Sends the image of the iPad display.",
                            state: screenState, action: #selector(openScreen))
        let axRow = row(icon: axIcon, name: "Accessibility",
                        detail: "iPad touches, mouse lock and sending windows.",
                        state: axState, action: #selector(openAX))

        relaunchButton.target = self
        relaunchButton.action = #selector(relaunchApp)
        relaunchButton.bezelStyle = .rounded
        relaunchButton.keyEquivalent = "\r"
        let later = NSButton(title: "Later", target: self, action: #selector(closeWindow))
        later.bezelStyle = .rounded
        let buttons = NSStackView(views: [NSView(), later, relaunchButton])
        buttons.orientation = .horizontal

        let stack = NSStackView(views: [title, intro, screenRow, axRow, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        for v in [intro, screenRow, axRow, buttons] {
            v.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40).isActive = true
        }

        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 300),
                         styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "iPad Display Permissions"
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.contentView = stack
        window = w
    }

    private func row(icon: NSImageView, name: String, detail: String, state: NSTextField, action: Selector) -> NSView {
        icon.symbolConfiguration = .init(pointSize: 20, weight: .regular)
        icon.setContentHuggingPriority(.required, for: .horizontal)
        let nameLabel = NSTextField(labelWithString: name)
        nameLabel.font = .boldSystemFont(ofSize: 13)
        let detailLabel = NSTextField(labelWithString: detail)
        detailLabel.textColor = .secondaryLabelColor
        state.font = .systemFont(ofSize: 11)
        let text = NSStackView(views: [nameLabel, detailLabel, state])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        let button = NSButton(title: "Open Settings", target: self, action: action)
        button.bezelStyle = .rounded
        let r = NSStackView(views: [icon, text, NSView(), button])
        r.orientation = .horizontal
        r.alignment = .centerY
        r.spacing = 10
        return r
    }

    private func refresh() {
        let capturing = captureRunning()
        let screenAllowed = capturing || CGPreflightScreenCaptureAccess()
        let ax = AXIsProcessTrusted()

        setIcon(screenIcon, ok: capturing, pending: screenAllowed && !capturing)
        screenState.stringValue = capturing ? "Granted" : (screenAllowed ? "Granted, relaunch to apply" : "Not granted")
        setIcon(axIcon, ok: ax, pending: false)
        axState.stringValue = ax ? "Granted" : "Not granted"
        relaunchButton.isEnabled = !capturing

        if capturing && ax, window?.isVisible == true {
            log("All permissions granted.")
            closeWindow()
        }
    }

    private func setIcon(_ view: NSImageView, ok: Bool, pending: Bool) {
        let name = ok ? "checkmark.circle.fill" : (pending ? "clock.fill" : "xmark.circle.fill")
        view.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        view.contentTintColor = ok ? .systemGreen : (pending ? .systemOrange : .systemRed)
    }

    @objc private func openScreen() {
        CGRequestScreenCaptureAccess()
        openPrivacyPane("Privacy_ScreenCapture")
    }

    @objc private func openAX() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        openPrivacyPane("Privacy_Accessibility")
    }

    @objc private func closeWindow() {
        window?.close()
    }

    @objc private func relaunchApp() {
        relaunch()
    }
}

func openPrivacyPane(_ anchor: String) {
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
        NSWorkspace.shared.open(url)
    }
}

/// Starts a fresh copy after this one exits (it must release the ports first).
func relaunch() -> Never {
    log("Relaunching.")
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/bin/sh")
    if Bundle.main.bundleURL.pathExtension == "app" {
        task.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
    } else {
        task.arguments = ["-c", "sleep 1; /usr/bin/open -a Terminal \"$0\"", CommandLine.arguments[0]]
    }
    try? task.run()
    exit(0)
}
