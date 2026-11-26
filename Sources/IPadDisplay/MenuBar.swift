import AppKit
import Carbon
import ServiceManagement

/// Menu bar item: mouse lock, sending windows to the iPad, addresses and status.
final class MenuBar: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let lock: CursorLock
    private let mover: WindowMover
    private let urls: [String]
    private let permissions: PermissionsWindow
    private let isPortrait: () -> Bool
    private let setPortrait: (Bool) -> Void
    private let hotKeys = HotKeys()
    var lockAvailable = false { didSet { refresh() } }
    var connectedClients = 0 { didSet { refresh() } }

    private var isAppBundle: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    init(lock: CursorLock, mover: WindowMover, urls: [String], permissions: PermissionsWindow,
         isPortrait: @escaping () -> Bool, setPortrait: @escaping (Bool) -> Void) {
        self.lock = lock
        self.mover = mover
        self.urls = urls
        self.permissions = permissions
        self.isPortrait = isPortrait
        self.setPortrait = setPortrait
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        refresh()

        let mods = UInt32(controlKey | optionKey | cmdKey)
        hotKeys.register(id: 1, keyCode: UInt32(kVK_ANSI_I), modifiers: mods) { [weak self] in self?.toggleLock() }
        hotKeys.register(id: 2, keyCode: UInt32(kVK_ANSI_J), modifiers: mods) { [weak self] in self?.moveWindow() }
    }

    func refresh() {
        let problem = !permissions.allGranted
        let locked = lock.locked && lockAvailable
        let symbol = problem ? "exclamationmark.triangle" : (locked ? "lock.fill" : "lock.open")
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "iPad Display")
        image?.isTemplate = true
        item.button?.image = image
        item.button?.title = " iPad"
        item.button?.imagePosition = .imageLeft
        item.button?.appearsDisabled = connectedClients == 0
        item.button?.toolTip = problem ? "iPad Display: a permission is missing"
            : (locked ? "iPad Display: mouse locked out" : "iPad Display: mouse can enter the iPad")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        addInfo(menu, connectedClients > 0 ? "iPad connected" : "Waiting for the iPad…")
        if !permissions.allGranted {
            addAction(menu, "Grant Permissions…", #selector(showPermissions))
        }
        menu.addItem(.separator())

        if lockAvailable {
            let l = addAction(menu, lock.locked ? "Let Mouse Enter the iPad" : "Lock Mouse Out of the iPad",
                              #selector(toggleLock), key: "i")
            l.keyEquivalentModifierMask = [.control, .option, .command]
        }
        let w = addAction(menu, "Send Front Window to iPad / Bring Back", #selector(moveWindow), key: "j")
        w.keyEquivalentModifierMask = [.control, .option, .command]

        let orientation = NSMenu()
        let landscape = NSMenuItem(title: "Landscape (1024×768)", action: #selector(chooseLandscape), keyEquivalent: "")
        landscape.target = self
        landscape.state = isPortrait() ? .off : .on
        let portrait = NSMenuItem(title: "Portrait (768×1024)", action: #selector(choosePortrait), keyEquivalent: "")
        portrait.target = self
        portrait.state = isPortrait() ? .on : .off
        orientation.addItem(landscape)
        orientation.addItem(portrait)
        let orientationItem = NSMenuItem(title: "Orientation", action: nil, keyEquivalent: "")
        orientationItem.submenu = orientation
        menu.addItem(orientationItem)

        menu.addItem(.separator())
        addInfo(menu, "Copy address for the iPad:")
        for u in urls {
            let i = addAction(menu, "  " + u, #selector(copyURL(_:)))
            i.representedObject = u
        }

        menu.addItem(.separator())
        if isAppBundle {
            let login = addAction(menu, "Open at Login", #selector(toggleLogin))
            login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        }
        addAction(menu, "Open Log", #selector(openLog))
        addAction(menu, "Quit iPad Display", #selector(quit), key: "q")
    }

    @discardableResult
    private func addAction(_ menu: NSMenu, _ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        menu.addItem(i)
        return i
    }

    private func addInfo(_ menu: NSMenu, _ title: String) {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.isEnabled = false
        menu.addItem(i)
    }

    @objc func toggleLock() {
        guard lockAvailable else { return }
        lock.locked.toggle()
        log(lock.locked ? "Mouse locked out of the iPad." : "Mouse can enter the iPad.")
        refresh()
    }

    @objc func moveWindow() {
        // Give the previous app time to become frontmost again after the menu closes.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self else { return }
            log(self.mover.toggleFrontWindow())
        }
    }

    @objc func chooseLandscape() {
        setPortrait(false)
    }

    @objc func choosePortrait() {
        setPortrait(true)
    }

    @objc func showPermissions() {
        permissions.show()
    }

    @objc func copyURL(_ sender: NSMenuItem) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(sender.representedObject as? String ?? "", forType: .string)
    }

    @objc func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
                log("Will no longer open at login.")
            } else {
                try service.register()
                log("Will open at login.")
            }
        } catch {
            log("Could not change Open at Login: \(error.localizedDescription)")
        }
    }

    @objc func openLog() {
        NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/IPadDisplay.log"))
    }

    @objc func quit() {
        exit(0)
    }
}
