# Changelog

Format based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [0.1.0] - unreleased

### Added
- Virtual display "iPad A1459" (1024x768 HiDPI, `--portrait` for 768x1024) through the private
  `CGVirtualDisplay` API (`VirtualDisplay.swift`, `CGVirtualDisplayPrivate` target).
- ScreenCaptureKit capture, JPEG via ImageIO and WebSocket streaming with flow control
  (one frame in flight, acknowledged with `ack`) (`Capture.swift`, `JPEG.swift`, `Server.swift`).
- ES5 iPad page for iOS 10 Safari: tap, drag, right-click, two-finger scroll, three-finger panel
  with quality, resolution and stats (`Web/index.html`).
- Persistent access code in `~/Library/Application Support/IPadDisplay/token`.
- Mouse lock keeping the cursor out of the iPad display (event tap in `CursorLock.swift`),
  Ctrl+Option+Cmd+I/J hotkeys (`HotKeys.swift`), send front window to the iPad
  (`WindowMover.swift`) and menu bar item (`MenuBar.swift`).
- iPad display placed clear of the main screen's corners (`Geometry.originAwayFromCorners`).
- `IPadDisplay.app` packaging into `.build/app` (`scripts/build-app.sh`, `scripts/install-local.sh`), bundle ID
  `com.ipaddisplay`, log at `~/Library/Logs/IPadDisplay.log`, alerts on fatal errors,
  capture retried every 3 s and Open at Login (`SMAppService`).
- Permissions window at launch listing Screen Recording and Accessibility with live status and a
  single Relaunch button (`PermissionsWindow.swift`).
- Landscape/portrait switch at runtime from the menu bar (Orientation submenu) and the iPad panel;
  the display changes mode in place (`VirtualDisplay.resize`), the capture follows
  (`Capture.resize`), connected pages get the new size (`StreamServer.updateInfo`), and the choice
  is stored in user defaults (`portrait`).
- XCTest unit tests for geometry, click counting, options and access code.
