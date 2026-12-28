<p align="center">
  <img src="Assets/AppIcon-1024.png" width="112" height="112" alt="DualSense Trackpad App Icon" />
</p>

<h1 align="center">DualSense Trackpad for macOS</h1>

<p align="center">
  Turn your Sony PS5 DualSense or DualSense Edge into a precision macOS trackpad, gravity-aligned air mouse, media remote, battery LED indicator, and floating PS5-style on-screen keyboard — over <strong>USB-C</strong> or <strong>Bluetooth</strong>.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-13.0%2B-000000?style=flat-square&logo=apple&logoColor=white" alt="macOS 13.0+" />
  <img src="https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6.0" />
  <img src="https://img.shields.io/badge/Arch-Apple%20Silicon-0A84FF?style=flat-square" alt="Apple Silicon" />
  <img src="https://img.shields.io/badge/Transport-USB%20%26%20Bluetooth-0082FC?style=flat-square&logo=bluetooth&logoColor=white" alt="USB and Bluetooth" />
  <img src="https://img.shields.io/badge/Dependencies-Zero-30D158?style=flat-square" alt="Zero Dependencies" />
</p>

<p align="center">
  <img src="Assets/banner.png" width="100%" alt="PS5 DualSense wireless controller with glowing multi-touch ripples" />
</p>

---

## Screenshots

<table>
  <tr>
    <th width="33%">Menu Bar Popover</th>
    <th width="67%">Settings Window (6 Tabs)</th>
  </tr>
  <tr>
    <td align="center" valign="top">
      <img src="Assets/screenshots/menubar-popover.png" width="280" alt="Menu Bar Popover with live dual-finger visualizer" />
      <br />
      <sub>Live 2-finger visualizer, report rate (Hz), active gesture badge, battery readout, and quick toggles.</sub>
    </td>
    <td align="center" valign="top">
      <img src="Assets/screenshots/settings-window.png" width="540" alt="Settings window with Trackpad, Air Gesture, Keyboard, Buttons, Gestures, and Controller tabs" />
      <br />
      <sub>Dedicated tabs for Trackpad, Air Gesture, Keyboard, Buttons, Gestures, and Controller LEDs.</sub>
    </td>
  </tr>
</table>

<p align="center">
  <img src="Assets/screenshots/ps5-keyboard.png" width="680" alt="Floating frosted-glass PS5-style On-Screen Keyboard" />
  <br />
  <sub>Native frosted-glass floating PS5 On-Screen Keyboard — non-activating overlay with authentic controller navigation.</sub>
</p>

---

## What You Can Do

- **Precision Trackpad Control** — Sub-linear sensitivity curve (`0.15x–2.5x`) and adaptive EMA jitter smoothing tailored for the DualSense's compact 52×34 mm touchpad (`1920×1080` raw resolution).
- **Multi-Touch Gestures** — 1-finger tap-to-click, physical click & drag (including thumb-hold + second-finger slider drag), 2-finger tap right-click, bottom-right physical right-click, pixel-level scrolling with momentum and axis lock, and pinch-to-zoom (Native Smooth Zoom or `⌘+` / `⌘−`).
- **Anti-Accidental Touch Safeguards** — 2-finger landing grace (`75 ms`), post-scroll lift lockout (`220 ms`), tap stability window, outer-edge palm graze rejection, and click-freeze stabilization prevent cursor jumps and misfired clicks.
- **Gravity-Aligned Air Gesture (Gyro Mouse)** — Uses accelerometer + gyroscope fusion so horizontal steering feels natural at any holding angle. Includes configurable horizontal boost, deadzone, auto drift calibration, manual **Calibrate Now**, Y-invert, and `Hold R2` / `Hold L2` / `Always On` modes. Yields automatically whenever a finger touches the pad.
- **Floating PS5 On-Screen Keyboard** — Non-activating macOS frosted-glass overlay with authentic DualSense controls, visual center-aligned row navigation, hold-to-repeat D-Pad/Left Stick, fluid animations, optional experimental auto-open on text fields, and working `L2` Copy/Paste chords right inside keyboard mode.
- **D-Pad System & Now Playing Media Controls** — Volume & Display Brightness (with native macOS HUD) directly on the D-Pad, plus customizable **`Hold R1` + D-Pad** media playback across Spotify, Apple Music, YouTube, Netflix, VLC, and more.
- **Safe Trigger Chords** — Deliberate two-finger chords prevent accidental tab closes or quitting apps: `Hold R1 + ◯` (`⌘W`), `Hold L1 + hold ◯ (0.65 s)` (`⌘Q`), `Hold L2 + □` (`⌘C`), and `Hold L2 + △` (`⌘V`).
- **Mac & DualSense Battery LED Indicator** — Mirror your **Mac battery & AC power status** (default) or your **DualSense battery** onto the RGB lightbar and 5-LED player fuel gauge beneath the touchpad.
- **Native Spotlight Toggle** — Press **`△`** anytime to open or close Spotlight (`⌘Space`), verified against WindowServer state so it stays in sync even after moving the cursor.
- **Lightweight & Energy Efficient** — Runs as a menu-bar-only app (`LSUIElement`), schedules HID callbacks on `CFRunLoopMode.commonModes` (so sliders and menus never stall), gates UI updates when popovers are closed, skips redundant Bluetooth LED packets, and minimizes idle polling.

---

## Controls & Shortcuts Cheat Sheet

### Trackpad & System Gestures

| Input | Action | Notes |
| --- | --- | --- |
| **1-finger slide** | Move cursor | Precision curve + adaptive smoothing |
| **1-finger tap** | Left click | Configurable tap stability |
| **2-finger tap** | Right click | Works with palm/bezel rejection |
| **Click bottom-right corner** | Right click | Optional physical zone (`0.65 × 0.62`) |
| **Physical click & drag** | Click & drag | Supports thumb-hold + 2nd finger drag |
| **2-finger slide** | Scroll (H/V) | Natural direction, axis lock & momentum |
| **2-finger pinch** | Zoom | Native Smooth Zoom or `⌘+` / `⌘−` |
| **2-finger double-tap** | Smart Zoom | Optional (off by default) |
| **Hold `L1` + swipe ↑** | Mission Control | L1-gated by default to avoid accidents |
| **Hold `L1` + swipe ↓** | App Exposé | Uses native `CoreDockSendNotification` |
| **Hold `L1` + swipe ← / →** | Switch Spaces | Isolated key events with `fn` flags |
| **Hold `L1` + 2-finger pinch** | Show Desktop | Native dock notification |
| **Mute button** | Pause / Resume | Instantly suspends controller input |

### Face Buttons, Safe Chords & Air Gesture

| Input | Default Action | Notes |
| --- | --- | --- |
| **`✕` (Cross)** | Left Click (hold to drag) | Customizable in **Settings → Buttons** |
| **`◯` (Circle)** | Right Click | Customizable in **Settings → Buttons** |
| **`□` (Square)** | Toggle PS5 Keyboard | Opens / closes floating keyboard overlay |
| **`△` (Triangle)** | Spotlight Search (`⌘Space`) | Synced toggle; stays free in keyboard mode |
| **`R1`** | None | Prevents accidental single-button hits |
| **Hold `R2` + move controller** | Air Gesture cursor | Also supports `Hold L2` or `Always On` |
| **Hold `R1` + tap `◯`** | Close Tab / Window (`⌘W`) | Safe two-finger confirmation chord |
| **Hold `L1` + hold `◯` (`0.65 s`)** | Quit App (`⌘Q`) | Long-hold prevents accidental quits |
| **Hold `L2` + `□`** | Copy (`⌘C`) | Works inside & outside keyboard mode |
| **Hold `L2` + `△`** | Paste (`⌘V`) | Works inside & outside keyboard mode |
| **Hold `L2` + `✕`** | Switch App (`⌘Tab`) | Keep `L2` held & tap `✕` to cycle apps; release `L2` to switch |

### D-Pad Volume, Brightness & Media Controls

| Input | Action | Notes |
| --- | --- | --- |
| **D-Pad ↑ / ↓** | Volume Up / Down | Hold to repeat, native macOS HUD |
| **D-Pad ← / →** | Brightness Down / Up | Hold to repeat, native macOS HUD |
| **Hold `R1` + D-Pad ↑** | Play / Pause | Customizable (`Hold R1`, `Hold L2`, or Off) |
| **Hold `R1` + D-Pad ↓** | Mute / Unmute | `Hold R2` is excluded to avoid Air Gesture conflict |
| **Hold `R1` + D-Pad →** | Next Track | Works system-wide with Now Playing media |
| **Hold `R1` + D-Pad ←** | Previous Track | Works system-wide with Now Playing media |

### PS5 On-Screen Keyboard Mode

| Input | Action |
| --- | --- |
| **D-Pad / Left Stick** | Move key highlight (hold to repeat) |
| **`✕` (Cross)** | Type / press highlighted key |
| **`□` (Square)** | Backspace / delete |
| **`L2` (tap / release)** | Toggle Shift (`abc` ↔ `ABC`) — skipped when used for `L2 + □ / △` |
| **`R2`** | Return / Enter |
| **`L1` / `R1`** | Switch Letters (`abc`) ↔ Numbers & Symbols (`123`) |
| **`◯` (Circle)** | Close keyboard (or click **✓ Done** / **✕**) |
| **`△` (Triangle)** | Spotlight Search toggle (stays free so it never conflicts) |
| **Hold `L2` + `□` / `△`** | Copy (`⌘C`) / Paste (`⌘V`) directly while typing |

---

## LED Battery & Direct AC Power Guide

Choose **Mac Battery & AC** *(default)* or **DualSense Battery** under **Settings → Controller**. You can also enable the 5 player LEDs below the touchpad as a 1–5 LED battery fuel gauge.

| Lightbar Color | Effect | Meaning |
| --- | --- | --- |
| **Cyan** | Solid | Full & running directly on AC / USB power |
| **Emerald Green** | Breathing | Charging (`80%–99%`) |
| **Amber / Gold** | Breathing | Charging (`< 80%`) |
| **Green** | Solid | Discharging (`80%–100%`) |
| **Lime** | Solid | Discharging (`50%–79%`) |
| **Orange** | Solid | Discharging (`25%–49%`) |
| **Red** | Pulsing | Low battery (`< 25%`) |
| **Magenta** | Pulsing | Power / charger / temperature alert |

*(When the app is paused, lightbar brightness dims to 35% so you can tell at a glance. You can also switch to **Active / Paused** blue/amber mode or **Controller Default**.)*

---

## Supported Hardware & macOS Versions

| Category | Support |
| --- | --- |
| **Controllers** | Sony PS5 DualSense (`0x054C:0x0CE6`) · DualSense Edge (`0x054C:0x0DF2`) |
| **Connection** | USB-C wired (`0x01`, 64-byte report) · Bluetooth wireless (`0x31`, 78-byte report, auto-unlocked via feature report `0x05`) |
| **macOS Versions** | macOS 13 Ventura, macOS 14 Sonoma, macOS 15 Sequoia, and newer releases |
| **Architecture** | Prebuilt release binaries target **Apple Silicon** (`macos-15` CI runners); Intel Macs can build locally from source |
| **Toolchain** | Swift 6.0 / Xcode Command Line Tools (zero external Swift packages) |

---

## How It Works

```mermaid
flowchart LR
    A["PS5 DualSense / Edge\n(USB 0x01 · BT 0x31)"] -->|"IOHIDDevice\n(commonModes)"| B["DualSenseReportParser\n(CRC-32 · Touch · IMU · Battery)"]
    B --> C["GestureEngine\n(Smoothing · Scroll · Pinch · Palm Guard)"]
    B --> D["AirMouseEngine\n(Gravity-Aligned Gyro Yaw)"]
    B --> E["VirtualKeyboardController\n(PS5 Key Grid & Chords)"]
    C --> F["MacEventInjector\n(CGEvent · CoreDock · NX Media Keys)"]
    D --> F
    E --> F
    G["MacPowerMonitor\n(IOKit.ps AC & Battery)"] --> H["LED Output Builder\n(RGB Lightbar + 5 Player LEDs)"]
    B --> H
    H -->|"IOHIDDeviceSetReport"| A
```

1. **Direct HID Access** — Opens the DualSense natively through `IOKit.hid` (no kext or driver install needed). Over Bluetooth, it requests feature report `0x05` to unlock full 78-byte `0x31` touchpad, IMU, and battery packets.
2. **Smooth Gesture & Gyro Pipelines** — `GestureEngine` and `AirMouseEngine` process raw coordinates, gravity-referenced yaw, deadzones, landing graces, and palm rejection entirely in pure Swift (covered by unit tests).
3. **Native macOS Injection** — `MacEventInjector` dispatches sanitized `CGEvent` mouse/scroll/key events on an isolated `.privateState` source, triggers Mission Control/Exposé/Show Desktop via `CoreDockSendNotification`, and fires `NX_KEYTYPE_*` hardware media keys.
4. **Two-Way Feedback** — Sends CRC-32-validated RGB and Player LED output reports back to the controller whenever battery, AC status, or pause state changes.

---

## Installation

### Option 1: Download from GitHub Releases *(Recommended)*

1. Open the **Releases** tab on GitHub and download **`DualSenseTrackpad-<version>-macOS.dmg`** (or `.zip`).
   - Verify integrity optionally against `SHA256SUMS.txt`.
2. Open the DMG and drag **DualSense Trackpad** into **Applications**.
3. **First launch (Gatekeeper):** Because release builds are ad-hoc signed without a paid Apple Developer ID, **right-click → Open** the app (or approve it once under **System Settings → Privacy & Security**).
4. Click the controller icon in the top-right menu bar and grant **Accessibility** (and **Input Monitoring** if the controller isn't detected).

### Pairing Over Bluetooth

1. Hold **Create + PS** until the DualSense lightbar flashes rapidly.
2. Pair it in **System Settings → Bluetooth**.
3. The app automatically detects the wireless connection and unlocks full touchpad + gyroscope telemetry.

### Option 2: Build from Source

```bash
# 1. Run unit tests
swift test

# 2. Build and ad-hoc sign dist/DualSenseTrackpad.app
chmod +x Scripts/build_app.sh
./Scripts/build_app.sh

# 3. Launch
open dist/DualSenseTrackpad.app
```

> **Note after rebuilding locally:** Ad-hoc signatures change per build. If macOS pauses cursor control after replacing the app, toggle **DualSense Trackpad** off and back on under **System Settings → Privacy & Security → Accessibility**.

---

## Automated Releases (GitHub Actions)

This repository includes two workflows under `.github/workflows/`:

- **CI (`.github/workflows/ci.yml`)** — Runs `swift test` and `./Scripts/build_app.sh` on every push or pull request to `main`.
- **Release macOS App (`.github/workflows/release.yml`)** — Runs automatically whenever a **Pull Request is merged into `main`** (or manually via **Actions → Release macOS App → Run workflow**). It automatically bumps the semantic version tag (`feat:` → minor, `BREAKING CHANGE:` / `!:` → major, everything else → patch), runs tests, builds `DualSenseTrackpad.app`, packages a drag-to-Applications **`.dmg`**, a **`.zip`**, and **`SHA256SUMS.txt`**, pushes the new `v*` tag, and publishes the release with an auto-generated changelog in the **Releases** tab.

> Add `[skip release]` to a commit/PR title to merge without cutting a new release.

---

## Privacy, Security & Efficiency

- **100% Local & Offline** — No analytics, no telemetry, no network calls, and no external dependencies.
- **No Persistent Keylogging** — Only observes controller HID reports and, when you opt into the experimental keyboard auto-open toggle, checks the active Accessibility element's role and bounding box.
- **Memory & Event Safety** — Bounds-checked HID report buffers, clean callback unregistration before closing devices, finite/`Int32`-clamped `CGEvent` coordinates, balanced `dlopen`/`dlclose` handles, and sanitized modifier flags.
- **Low Power Footprint** — Adaptive polling timers, UI-visibility gating, static 0 Hz LED updates (with 0.22 s breathing only when pulsing), and report-diff suppression keep CPU and Bluetooth wakeups minimal.

---

## Contributing

Issues and pull requests are welcome! Please run `swift test` and `./Scripts/build_app.sh` locally before opening a PR.
