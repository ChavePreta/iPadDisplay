# iPad Display

Turn an old iPad into an extra display for your Mac, with no app to install on the iPad.

iPad Display was built for the **4th-generation iPad (model A1459, 2012)**. That iPad stops at
**iOS 10.3.3**, so Apple's Sidecar (iPadOS 13+) does not support it, current Xcode can no longer
build 32-bit apps for it, and its Safari lacks WebRTC. The Mac app creates a real extended
display and streams it to a plain web page the iPad already knows how to open.

![How iPad Display works](docs/how-it-works.svg)

## Features

- **Real extended display.** macOS sees a monitor called "iPad A1459" (1024×768, HiDPI).
  Drag windows to it like any other display; other monitors (built-in, HDMI) are untouched.
- **Nothing to install on the iPad.** It opens a page in Safari; add it to the Home Screen to
  run full screen.
- **Touch control.** Tap to click, drag, hold to right-click, two-finger scroll.
- **Reference-only mode.** By default the Mac's mouse cannot enter the iPad display, so your
  main screen behaves as if it were the only one, hot corners included. The iPad still responds
  to touch, and a hotkey sends the front window over and back.
- **Menu bar app.** Status, the iPad's address, permissions, Open at Login and the log.
- **Landscape or portrait.** Switch the display between 1024×768 and 768×1024 from the menu bar
  or the iPad, without restarting; the choice is remembered.
- **Tunable on the iPad.** JPEG quality, Normal (1024×768) or Retina (2048×1536) resolution,
  scroll direction, live frame rate.
- **Access code.** The page only receives frames after sending a code that is stored on the Mac.

## Requirements

| | |
|---|---|
| Mac | macOS 14 or later (built and tested on macOS 27, Apple Silicon) |
| iPad | Any iPad with Safari; designed for the iPad 4 (A1459) on iOS 10.3.3 |
| Network | Mac and iPad on the same Wi-Fi network |
| Build tools | Xcode command line tools (Swift 5.9+) |

## Install

```sh
git clone https://github.com/ChavePreta/iPadDisplay.git
cd iPadDisplay
scripts/install-local.sh
```

The script builds a release, assembles `IPadDisplay.app` in `.build/app`, signs it ad hoc,
quits any running copy, installs it into `/Applications` and opens it.
Set `IPADDISPLAY_APP_DIR` to install somewhere else.

## First launch: permissions

iPad Display needs two macOS privacy permissions. On first launch it requests both and opens a
window listing them with a live status:

| Permission | Used for | Takes effect |
|---|---|---|
| **Screen Recording** | capturing the virtual display | after a relaunch |
| **Accessibility** | iPad touches, mouse lock, sending windows | immediately |

1. Click **Open Settings** on each row and turn on **IPadDisplay** in both lists
   (System Settings > Privacy & Security).
2. Click **Relaunch iPad Display** once.

The window closes on its own when everything is granted. If you close it earlier, the menu bar
offers **Grant Permissions…** until both are on.

## Connect the iPad

1. Open the menu bar item (lock icon + "iPad") and click one of the addresses under
   **Copy address for the iPad**, for example `http://YourMac.local:7459/?k=abc123`.
   The `.local` name survives IP changes; the numeric addresses are there as a fallback.
2. Open that address in Safari on the iPad.
3. Tap **Share > Add to Home Screen**, then open iPad Display from the Home Screen to run it
   full screen.
4. On the iPad, set **Settings > Display & Brightness > Auto-Lock > Never**: a web page cannot
   keep the screen awake on its own.

The page reconnects by itself when the Mac app restarts or the network drops.

## Using it

### On the iPad

| Gesture | On the Mac |
|---|---|
| Tap | click (two quick taps: double-click) |
| Tap and drag | drag with the button held |
| Hold about 0.5 s | right-click |
| Two fingers | scroll |
| Three fingers | open or close the settings panel |

The settings panel shows frames per second, size per frame and resolution, and lets you change
the image quality, switch between **Normal** and **Retina**, switch the display between
**Landscape** and **Portrait**, and invert two-finger scrolling. Quality, resolution and scrolling
are remembered on the iPad; the orientation belongs to the display and is remembered on the Mac.

### On the Mac

| Shortcut | Action |
|---|---|
| Ctrl+Option+Cmd+I | lock the mouse out of the iPad display, or let it in |
| Ctrl+Option+Cmd+J | send the front window to the iPad (fills the display); again to bring it back |

The menu bar icon shows a closed lock while the mouse is kept out, an open lock while it can
enter the iPad display, and a warning triangle while a permission is missing. The item is dimmed
while no iPad is connected.

**Orientation** in the menu switches the display between Landscape (1024×768) and Portrait
(768×1024). Windows on the iPad display stay on it, and the iPad page follows the new shape. Turn
the iPad itself to match.

The iPad display is placed to the left of the main screen and vertically centered, so it touches
none of the main screen's corners. If you rearrange it in System Settings > Displays, the next
launch puts it back.

## How it works

1. **Virtual display.** The app creates a monitor with `CGVirtualDisplay`, a private CoreGraphics
   API (the same one DeskPad and BetterDisplay use). Its declarations live in the
   `CGVirtualDisplayPrivate` target; the classes come from CoreGraphics at runtime.
2. **Capture.** ScreenCaptureKit captures only that display, in sRGB, at up to 30 fps. It only
   delivers a frame when something on the display changed, so a static screen costs nothing.
3. **Encode and send.** Each frame is encoded as JPEG with ImageIO and sent over a WebSocket
   (port 7460). The page itself is served over HTTP (port 7459). Both servers use
   Network.framework, with no third-party dependencies.
4. **Flow control.** Only one frame is in flight per client. The iPad acknowledges each frame
   once the image has loaded, and the Mac then sends the newest frame, skipping any that went
   stale. Latency stays bounded even when the iPad decodes slowly.
5. **Touch input.** The page sends touches as JSON with coordinates normalized to the image. The
   Mac maps them onto the virtual display and posts `CGEvent` mouse and scroll events.
6. **Mouse lock.** An event tap watches mouse movement. While locked, a movement from the Mac's
   own mouse that would land on the iPad display is clamped to the edge of the screen it came
   from. Events generated from iPad touches carry a marker and pass through.

The iPad page is written in strict ES5 for iOS 10 Safari: no WebRTC, Media Source Extensions or
`createImageBitmap`. Frames are shown by turning each JPEG into a Blob URL on a single `<img>`.

## Command-line options

Run from the build directory, for development or a non-default setup:

```sh
.build/release/IPadDisplay --help
```

| Option | Default | Description |
|---|---|---|
| `--port N` | 7459 | HTTP port; the WebSocket uses N+1 |
| `--retina` | off | start at 2048×1536 instead of 1024×768 |
| `--quality Q` | 0.6 | initial JPEG quality, 0.1 to 1.0 |
| `--fps N` | 30 | frame rate cap, 1 to 60 |
| `--portrait` | remembered | start in portrait (768×1024), overriding the remembered orientation |
| `--token X` | generated | fixed access code instead of the stored one |

## Performance tips

- Start with **Normal** resolution. Retina looks sharper, but decoding 2048×1536 JPEGs is heavy
  for the iPad 4's A6X chip.
- Lower the quality in the three-finger panel if the frame rate drops.
- Best suited to content that changes now and then: chat, mail, documentation, dashboards,
  a terminal. Video and fast animation will stutter.
- A 5 GHz Wi-Fi network with both devices near the router helps latency.

## Troubleshooting

| Symptom | What to do |
|---|---|
| macOS keeps asking for Screen Recording although it is on | Remove **IPadDisplay** from the list with the minus button, launch the app, grant it again and relaunch. |
| "Could not open ports 7459/7460" | Another copy is running, or another program uses the port. Quit the other copy, or run with `--port`. |
| The iPad shows "Invalid access code" | Open the full address from the menu again; the `k=` part must match the Mac. |
| The `.local` address does not open | Use one of the numeric addresses from the menu. |
| Touches do nothing | Accessibility is missing; the menu shows **Grant Permissions…**. |
| The page loads but stays black | Screen Recording is missing or the app was not relaunched after granting it. |

The log is at `~/Library/Logs/IPadDisplay.log` (menu > **Open Log**).

## Security

- The app only accepts connections on your local network. Anyone on that network who knows the
  access code can see the iPad display and click on it, so treat the address like a password.
- The access code is stored in `~/Library/Application Support/IPadDisplay/token`. Delete the file
  to generate a new one (the iPad's Home Screen shortcut must then be added again).
- Traffic is plain HTTP and WebSocket, not encrypted. Use it on networks you trust.

## Development

```sh
swift build                 # debug build
swift test                  # unit tests
./start.command             # run from the build in Terminal.app
scripts/build-app.sh        # assemble .build/app/IPadDisplay.app without installing
```

When running from a terminal, the terminal app needs the permissions instead of IPadDisplay.
Inside Claude Code or TermPane, Screen Recording is not attributed to the program, so use
Terminal.app (or `start.command`).

The app is signed ad hoc with a designated requirement pinned to the bundle identifier
`com.ipaddisplay`, so privacy permissions survive rebuilds.

The unit tests cover the pure logic: lock and placement geometry, multi-click counting,
command-line options and the access code check. Permissions, capture, the event tap and iOS 10
Safari can only be tested on the devices.

### Project layout

```
Sources/
  CGVirtualDisplayPrivate/    declarations for the private CGVirtualDisplay API
  IPadDisplay/
    main.swift                startup: options, permissions, display, servers, menu
    VirtualDisplay.swift      creates the virtual display
    Capture.swift             ScreenCaptureKit capture
    JPEG.swift                JPEG encoding
    Server.swift              HTTP server, WebSocket server, flow control, log
    Input.swift               touches to CGEvent
    CursorLock.swift          mouse lock (event tap)
    WindowMover.swift         send the front window to the iPad and back
    HotKeys.swift             global hotkeys
    MenuBar.swift             menu bar item
    PermissionsWindow.swift   permissions window and relaunch
    Geometry.swift            pure logic: coordinates, placement, clicks, options
    Web/index.html            the iPad page (ES5)
Tests/IPadDisplayTests/       unit tests
Resources/Info.plist          app bundle metadata
scripts/                      build-app.sh, install-local.sh
docs/                         README images
```

## Limitations

- `CGVirtualDisplay` is a private API: a future macOS update could change or remove it.
- Wi-Fi only. A web page on the iPad cannot receive data over the USB cable.
- One virtual display at a time.
- No audio, and no keyboard input from the iPad.

## License

PolyForm Internal Use 1.0.0. Copyright (c) 2026 ChavePreta. See [LICENSE](LICENSE).
