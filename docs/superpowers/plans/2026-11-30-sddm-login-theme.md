# Paithosh SDDM Login Theme Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a self-contained Qt6 SDDM login theme (`sddm/paithosh/`) matching `LockScreen.qml` 1:1 with a session selector (`KDE`, `Hyprland`, `Paithosh`, etc.) and minimal power/user controls, plus a Quickshell preview/test harness and full automated + visual verification.

**Architecture:** `sddm/paithosh/components/LoginView.qml` holds all visual UI and state logic using self-contained `SddmTheme` tokens and primitives (`SvgIcon`, `AdaptiveClipRect`, `IslandSlot`, `AnimatedTextInput`, `PillButton`). `sddm/paithosh/Main.qml` binds `LoginView` to real SDDM globals (`sessionModel`, `userModel`, `sddm`, `config`), while `sddm/paithosh/preview/PreviewHarness.qml` binds the exact same `LoginView` to mock models inside Quickshell for live IPC/state/log/visual testing.

**Tech Stack:** Qt6 QML (`QtQuick`, `QtQuick.Layouts`, `QtQuick.Effects`, `SddmComponents 2.0`), Quickshell 0.3.2 (test harness), Bash (`shell/scripts/test-sddm.sh`), `spectacle` / `ffmpeg` (visual capture).

**Spec:** [2026-11-30-sddm-login-theme-design.md](file:///home/paithon/Projects/paithosh/docs/superpowers/specs/2026-11-30-sddm-login-theme-design.md)

## Global Constraints

- Pure Qt6 QML inside `sddm/paithosh/` (except `preview/PreviewHarness.qml`): zero `Quickshell` imports in `Main.qml`, `SddmTheme.qml`, or `components/`.
- **4-Step Dark Ladder (`SddmTheme.*`):** `pillBg`, `surfaceBg`, `surfaceRaised`, `cardBg` → `cardHover`. Zero hardcoded neutral hexes (`#000000`, `#181820`, `#ffffff`, `Qt.rgba(1, 1, 1, a)`) outside `SddmTheme.qml`.
- **Forbidden tokens:** Never use `Theme.red`, `Theme.border`, raw `TextInput` (always `AnimatedTextInput` with `textColor:`), emojis, or icon fonts.
- **Typography:** `SddmTheme.fontSans` (`"Open Sans"`) for prose/labels; `SddmTheme.fontMono` (`"JetBrains Mono"`) for numbers/counts/shortcuts/passwords.
- **Zero Dead Animations & Strict Text Containment:** Every state/mount/unmount/hover/press animates (`springMs: 420ms OutBack`, `smoothMs: 320ms OutCubic`, press `scale: 0.92–0.96`); every animated container has `clip: true`, `Layout.minimumWidth: 0`, and `elide: Text.ElideRight`.

## Review Focus

- **Long session / user / password strings:** 32+ char session names, long usernames, and 40-char passwords must elide or clip cleanly inside `mainPill`, `sessionPill`, and `sessionPopover` without overflowing or breaking pill centering.
- **Pairwise & 3-way state transitions:** Opening `sessionPopover` while `inputOpen` or `powerPopoverOpen` is active must smoothly close the competing popover (`0ms` snap forbidden) and keep `barPosition: "bottom"` mirroring intact.
- **Auth error + retry flow:** `loginFailed` must trigger `shakeAnim`, show `"Wrong password"` in `SddmTheme.dangerText`, keep `inputOpen: true`, and clear the error immediately when the user types again.
- **Empty / single-item `userModel` or `sessionModel`:** Single user hides user-switcher chevron cleanly; missing `sessionModel` index falls back safely without `undefined` text.
- **Preset & `reduceMotion` switching:** Switching `OLED Pure` ↔ `Nord Frost` and `reduceMotion: true` must preserve legible contrast (`accentFg`) and zero animation glitches.

---

### Task 1: SDDM Metadata, Config, SVG Icons, `SddmTheme.qml` & Core Primitives

**Files:**
- Create: `sddm/paithosh/metadata.desktop`
- Create: `sddm/paithosh/theme.conf`
- Create: `sddm/paithosh/SddmTheme.qml`
- Create: `sddm/paithosh/qmldir`
- Create: `sddm/paithosh/assets/icons/*.svg` (copied from `shell/assets/icons/`)
- Create: `sddm/paithosh/components/AdaptiveClipRect.qml`
- Create: `sddm/paithosh/components/IslandSlot.qml`
- Create: `sddm/paithosh/components/AnimatedTextInput.qml`
- Create: `sddm/paithosh/components/PillButton.qml`
- Create: `sddm/paithosh/components/SvgIcon.qml`

**Interfaces:**
- Produces: `SddmTheme` singleton (`pillBg`, `surfaceBg`, `surfaceRaised`, `cardBg`, `cardHover`, `borderSubtle`, `text`, `textSub`, `textMuted`, `accent`, `accentFg`, `ok`, `info`, `warn`, `danger`, `dangerText`, `fontSans`, `fontMono`, `islandHeight`, `islandRadius`, `topOffsetRest`, `topOffsetHover`, `splitGap`, `springMs`, `smoothMs`, `springOvershoot`, `motionEasing`, `reduceMotion`, `applyPreset(name)`).
- Produces: `SvgIcon` (`sourceName`, `iconSize`, `color`), `AdaptiveClipRect` (`radius`, `color`, `border`), `IslandSlot` (`open`, `maxSlotWidth`, `targetWidth`), `AnimatedTextInput` (`textColor`, `echoMode`, `text`), `PillButton` (`text`, `iconName`, `active`, `subtle`, `danger`, `fixedHeight`, `radius`, `fillWidth`).

- [ ] **Step 1: Create `metadata.desktop`, `theme.conf`, `qmldir`, and copy required SVG icons**
  Copy `lock.svg`, `unlock.svg`, `arrow-right.svg`, `chevron-right.svg`, `check.svg`, `power.svg`, `refresh.svg`, `moon.svg`, `monitor.svg`, `layers.svg`, `paithosh.svg`, `terminal.svg`, `user.svg` (or `circle-dot.svg` if `user.svg` absent), `alert-triangle.svg`, `close.svg` from `shell/assets/icons/` into `sddm/paithosh/assets/icons/`.

- [ ] **Step 2: Create `sddm/paithosh/SddmTheme.qml`**
  Implement `pragma Singleton` with `OLED Pure`, `Nord Frost`, `Mica Monochrome`, `Mica Dark`, `Adaptive` presets and `applyPreset(name)` function.

- [ ] **Step 3: Create `sddm/paithosh/components/` primitives**
  Port `AdaptiveClipRect.qml`, `IslandSlot.qml`, `AnimatedTextInput.qml` (pure Qt6, no `SoundService`), `PillButton.qml`, and `SvgIcon.qml` to use `../SddmTheme.qml` (`import ".."`).

- [ ] **Step 4: Run static check on Task 1 files**
  Verify `qmldir` syntax, all referenced SVG icons exist in `sddm/paithosh/assets/icons/`, and zero `Quickshell` imports or forbidden tokens exist.

---

### Task 2: `LoginView.qml` (1:1 LockScreen + Session/User/Power) & `Main.qml` (SDDM Entry)

**Files:**
- Create: `sddm/paithosh/components/LoginView.qml`
- Create: `sddm/paithosh/Main.qml`

**Interfaces:**
- Consumes: `SddmTheme`, `AdaptiveClipRect`, `IslandSlot`, `AnimatedTextInput`, `PillButton`, `SvgIcon`.
- Produces: `LoginView.qml` with properties:
  - `property var sessionModel` (`count`, `lastIndex`, `data` or JS array fallback)
  - `property var userModel` (`count`, `lastIndex`, `lastUser`)
  - `property string backgroundSource: ""`
  - `property string barPosition: "top"` (`"top"` | `"bottom"`)
  - `property int dimOpacity: 36`
  - `property bool authenticating: false`
  - `property bool isError: false`
  - `property bool loginSuccess: false`
  - `property bool inputOpen: false`
  - `property bool sessionPopoverOpen: false`
  - `property bool powerPopoverOpen: false`
  - `property bool userPopoverOpen: false`
  - `property int selectedSessionIndex: 0`
  - `property string selectedUser: ""`
  - Signals: `loginRequested(string user, string password, int sessionIndex)`, `suspendRequested()`, `rebootRequested()`, `powerOffRequested()`.
  - Methods: `triggerAuthError()`, `triggerAuthSuccess()`, `clearError()`, `setInputOpen(bool)`, `toggleSessionPopover()`, `togglePowerPopover()`, `selectSession(int idx)`.

- [ ] **Step 1: Implement `sddm/paithosh/components/LoginView.qml`**
  Build backdrop + wallpaper + dim scrim (`+0.12` on `inputOpen`), centered stage (`mainPill` + `sessionPill` + `powerPill`) with `top`/`bottom` mirroring, `mainPill` (`user` anchor + `IslandSlot` lock/password well + `hh:mm` clock), `sessionPopover` (`r: 26, pad: 16`, session rows `r: 14` with `check` icon and `Wayland`/`X11` mono tag), `powerPopover` (`Suspend`, `Reboot`, `Shut Down`), `userPopover` (when `userCount > 1`), `shakeAnim`, and full keyboard handling (`Escape` unwind, `F2`/`Alt+S` session toggle, `ArrowUp`/`ArrowDown` session nav, printable key auto-open).

- [ ] **Step 2: Implement `sddm/paithosh/Main.qml`**
  Import `QtQuick`, `SddmComponents 2.0`, `components`. Bind `LoginView` to `sessionModel`, `userModel`, `config`, and `Connections { target: sddm; onLoginFailed -> triggerAuthError(); onLoginSucceeded -> triggerAuthSuccess() }`.

- [ ] **Step 3: Verify `LoginView.qml` and `Main.qml` static compliance**
  Check `clip: true`, `Layout.minimumWidth: 0`, `elide: Text.ElideRight`, `SddmTheme.*` usage, and zero `Quickshell` imports.

---

### Task 3: Quickshell Preview & Automated Test Suite (`PreviewHarness.qml` + `test-sddm.sh`)

**Files:**
- Create: `sddm/paithosh/preview/PreviewHarness.qml`
- Create: `shell/scripts/test-sddm.sh`

**Interfaces:**
- Consumes: `sddm/paithosh/components/LoginView.qml`, `sddm/paithosh/SddmTheme.qml`.
- Produces: `IpcHandler { target: "sddm"; ... }` in `PreviewHarness.qml` + executable `shell/scripts/test-sddm.sh`.

- [ ] **Step 1: Create `sddm/paithosh/preview/PreviewHarness.qml`**
  Quickshell `FloatingWindow` / `PanelWindow` hosting `LoginView` with mock `sessionModel` (`KDE Plasma`, `Hyprland`, `Hyprland (uwsm)`, `Paithosh`, `Long Custom Compositor Session Name Exceeding Pill Width`), mock `userModel` (`paithon`, `guest`), and `IpcHandler` (`target: "sddm"`) exposing `setState`, `openInput`, `typePassword`, `submitLogin`, `triggerError`, `triggerSuccess`, `openSessionPopover`, `selectSession`, `openPowerPopover`, `openUserPopover`, `setBarPosition`, `setPreset`, `setReduceMotion`, `reset`, `getState`.

- [ ] **Step 2: Write `shell/scripts/test-sddm.sh`**
  1. Static audit (forbidden tokens, `clip: true`, `elide`, SVG existence, zero `Quickshell` in `Main.qml`/`SddmTheme.qml`/`components/`).
  2. Launch `quickshell -p sddm/paithosh/preview/PreviewHarness.qml` with log capture (`/tmp/paithosh-sddm-test.log`).
  3. Exercise all states & pairwise transitions via `quickshell ipc call sddm ...`, asserting `getState` outputs and zero QML/JS/binding-loop warnings in the log.
  4. Capture visual frames (`spectacle` or `grim` if available) for visual inspection.

- [ ] **Step 3: Run `bash /home/paithon/Projects/paithosh/shell/scripts/test-sddm.sh` and fix any issues**
  Verify exit code `0`, zero warnings, and inspect captured screenshots with `read_file`.
