# Paithosh SDDM Login Theme Design

**Date:** 2026-11-30
**Status:** Draft (Pending User Approval)
**Target:** `sddm/paithosh/` + Quickshell Preview & Test Harness

---

## 1. Intent & Context

Design and implement an SDDM login greeter theme (`sddm/paithosh/`) that mirrors Paithosh's `shell/components/LockScreen.qml` 1:1 in visual language, geometry, elevation, typography, motion, and containment, while adding SDDM-specific login capabilities—most importantly a **session selector** (`KDE`, `Hyprland`, `Paithosh`, etc.) and minimal power/user controls.

### Environment & Architecture Constraint
- `LockScreen.qml` is built on **Quickshell** (`WlSessionLockSurface`, `Theme.qml`, `IslandSlot`, `AnimatedTextInput`, `SvgIcon`, `gooey.frag.qsb`).
- **SDDM** (`sddm-greeter-qt6`) runs in **pure Qt6 QML** (`QtQuick`, `QtQuick.Layouts`, `QtQuick.Effects`, `SddmComponents 2.0`) and does **not** have access to Quickshell singletons or `Theme.qml`.
- The current host OS (Fedora 45 KDE Plasma Desktop Edition) runs `plasmalogin.service` (`plasma-login-manager`) and does not have `sddm` / `sddm-greeter-qt6` installed locally, while `quickshell 0.3.2` is installed.
- Therefore, `sddm/paithosh/` must be **100% self-contained pure Qt6 QML** for real SDDM deployments, paired with a **Quickshell preview & automated test harness** (`sddm/paithosh/preview/PreviewHarness.qml` + `shell/scripts/test-sddm.sh`) that mocks `sessionModel`, `userModel`, and `sddm` so every state, animation, containment rule, and visual frame can be verified locally.

---

## 2. Goals, Non-Goals & Anti-Goals

### Goals
- **1:1 LockScreen Parity:** Floating `54px` (`r: 26`) Dynamic Island pill, concentric `34px` (`r: 17`) password well with `24×24` (`r: 12`) submit button, `12px → 16px` edge offset on hover/open, `surfaceBg` + wallpaper + `pillBg` dim scrim (`+0.12` on input open), error shake animation.
- **Session Selector:** Clean pill + anchored popover listing all sessions from SDDM `sessionModel` (`KDE Plasma`, `Hyprland`, `Paithosh`, etc.), showing the active session on the split pill and allowing mouse + keyboard selection.
- **User & Power Controls:** Minimal user indicator/switcher (when `userModel.count > 1` or editable username fallback) and compact power split pill (`Suspend`, `Reboot`, `Shut Down`).
- **Strict Standard Compliance:** Full compliance with `paithosh-ui-ux-standard` (`SddmTheme` 4-step dark ladder, concentric radii, `Open Sans` + `JetBrains Mono`, `SvgIcon` only, earned semantic colors) and `paithosh-motion-containment` (Zero Dead Animations, Strict Text & Content Containment).
- **Full Automated & Visual Testing:** Static audit, automated state/interaction/log test suite, and visual screenshot/video inspection.

### Non-Goals
- Replacing or modifying Fedora's `plasma-login-manager` (`plasmalogin`) system service configuration.
- Live `WeatherService`, `NotificationService`, or `MediaService` integration inside SDDM (pre-login greeters have no user session D-Bus/MPRIS).

### Anti-Goals
- Hardcoded neutral colors (`#000000`, `#181820`, `#ffffff`, `Qt.rgba(1, 1, 1, a)`) scattered in component files.
- `Theme.red`, `Theme.border`, emoji icons, icon fonts, or unclipped containers that leak text during spring overshoot.
- `0ms` state snaps (`visible` toggling without opacity/scale/width animation).

---

## 3. Approaches Considered

| Approach | Summary | Tradeoffs | Decision |
|---|---|---|---|
| **A. Pure Qt6 SDDM Theme + Split Pill Session/Power + Quickshell Test Harness** | Self-contained `sddm/paithosh/` (`Main.qml`, `SddmTheme.qml`, `components/`, `assets/icons/`) using Split Pills (`mainPill` + `sessionPill` + `powerPill`) and Tier 2 Anchored Popovers, plus a Quickshell `PreviewHarness.qml` for automated & visual testing. | Slightly more initial scaffolding (self-contained primitives + mock harness), but 100% faithful to `LockScreen.qml` & `paithosh-ui-ux-standard`, works on real SDDM, and is fully testable locally. | **Selected** |
| **B. Single-Pill Minimalist** | Only 1 pill containing password + inline session chip, no power/user controls. | Simpler, but crowds `mainPill` width and omits standard greeter power actions (`Suspend`/`Reboot`/`Shut Down`). | Rejected |

---

## 4. Visual & Interaction Architecture

### 4.1 Directory Structure
```text
sddm/paithosh/
├── metadata.desktop          # SDDM theme metadata (Qt6, MainScript=Main.qml)
├── theme.conf                # Configurable preset (OLED Pure / Nord Frost / etc.), wallpaper, barPosition, dimOpacity
├── Main.qml                  # SDDM entry point (binds SddmComponents / sessionModel / userModel / sddm)
├── SddmTheme.qml             # Self-contained 4-step elevation tokens, presets, typography, motion curves
├── components/
│   ├── LoginView.qml         # Shared UI view used by both Main.qml (SDDM) and PreviewHarness.qml (test)
│   ├── AdaptiveClipRect.qml  # Concentric rounded clipping container
│   ├── IslandSlot.qml        # Spring-animated horizontal slot (clip: true)
│   ├── AnimatedTextInput.qml # Character fade + sliding caret input (no raw TextInput)
│   ├── PillButton.qml        # Canonical button with spring press scale + hover
│   └── SvgIcon.qml           # 2x supersampled SVG icon with MultiEffect tinting
├── assets/icons/             # Copied 24x24 stroke="1.8" SVGs from shell/assets/icons/
└── preview/
    └── PreviewHarness.qml    # Quickshell window + IPC/keyboard test driver with mock SDDM models
```
*Design call:* Extracting the UI into `components/LoginView.qml` (receiving `modelData` / `sessionModel` / `userModel` / `authBridge` properties) ensures `Main.qml` (SDDM) and `PreviewHarness.qml` (Quickshell test harness) run the **exact same UI code** without duplication.

### 4.2 Backdrop & Elevation
1. **Base Canvas:** `SddmTheme.surfaceBg` (`#0b0b0c` in `OLED Pure`, `#212734` in `Nord Frost`).
2. **Wallpaper Layer:** Optional `Image` (`PreserveAspectCrop`) from `config.background` with `smooth: true`.
3. **Dim Scrim:** `SddmTheme.pillBg` at `dimOpacity / 100.0` (default `0.36`), smoothly animating (`smoothMs: 320ms OutCubic`) to `min(0.82, baseDim + 0.12)` when password input is open.

### 4.3 Top/Bottom Centered Stage (`mainPill` + Split Pills)
Respects `barPosition` (`"top"` default or `"bottom"` mirrored, matching `LockScreen.qml`):
- **`mainPill` (`H: 54, r: 26, color: SddmTheme.pillBg, border: 1px SddmTheme.borderSubtle`):**
  - **Left Anchor:** Active user pill/label (`userModel.lastUser` or selected user, `Open Sans 15px DemiBold`, `elide: Text.ElideRight`, max width `140px`). If multiple users exist, clicking opens a compact user popover; otherwise acts as a clean identity anchor.
  - **Center Expanding Slots (`IslandSlot`):**
    - *Idle:* `lock` `SvgIcon` (`16px`, `SddmTheme.textSub`).
    - *Input Open:* `lock`/`unlock` icon + concentric **Password Well** (`H: 34, r: 17`, `width: clamp(188, 248)`, `clip: true`, `AnimatedTextInput` with `echoMode: TextInput.Password`, `font.family: SddmTheme.fontMono`, `font.pixelSize: 15`) + concentric **Submit Button** (`24×24, r: 12`, `SddmTheme.accent` bg, `SddmTheme.accentFg` `arrow-right` icon).
    - *Error State:* `shakeAnim` horizontal spring shake (`-10 → +10 → -7 → +7 → -3 → 0`), `SddmTheme.danger` border (`@ 0.55`), `"Wrong password"` in `SddmTheme.dangerText`.
    - *Success State:* `unlock` icon + `SddmTheme.ok` border (`@ 0.55`) + `"Unlocked"` in `SddmTheme.ok`.
  - **Right Anchor:** Clock (`hh:mm`, `Open Sans 22px Bold`, `SddmTheme.text`) — matching `LockScreen.qml` right anchor.
- **`sessionPill` (Split Pill 1, `splitGap: 14px`, `H: 54, r: 26`):**
  - Displays mapped session `SvgIcon` (`paithosh` for Paithosh, `layers` for Hyprland, `monitor` for KDE/Plasma, `terminal` fallback) + active session name (`Open Sans 13px DemiBold`, `elide: Text.ElideRight`, `maxWidth: 136px`) + `chevron-right` rotating `0° → 90°` when `sessionPopoverOpen` is true.
  - Press scale `0.94` (`OutBack`), hover border `accent @ 0.40` (or `accent @ 0.55` when popover open).
- **`powerPill` (Split Pill 2, `splitGap: 14px`, `54×54, r: 26`):**
  - Centered `power` `SvgIcon` (`16px`). Clicking toggles `powerPopoverOpen`.

### 4.4 Tier 2 Anchored Popovers (Session & Power)
- Anchored `10px` below `sessionPill` / `powerPill` (or `10px` above when `barPosition === "bottom"`, with `transformOrigin` flipped `Item.Top ↔ Item.Bottom`).
- Outer card: `radius: 26`, `padding: 16`, `color: SddmTheme.pillBg`, `1px SddmTheme.borderSubtle`, `clip: true`.
- **Session Popover (`width: 280px`):**
  - Header: `"SESSION"` uppercase (`9px`, `letterSpacing: 0.6`, `SddmTheme.textMuted`) + session count in `SddmTheme.fontMono` (`11px`).
  - List (`spacing: 6px`): Concentric `radius: 14px` rows (`height: 44px`, `clip: true`).
    - Resting: `SddmTheme.cardBg` (`hover` → `SddmTheme.cardHover`), `1px SddmTheme.borderSubtle`.
    - Active session: `SddmTheme.accent @ 0.14` fill + `1.5px SddmTheme.accent` border + `check` `SvgIcon` on the right.
    - Text: Session name (`13px DemiBold`, `SddmTheme.fontSans`, `Layout.minimumWidth: 0`, `elide: Text.ElideRight`) + optional environment tag (`Wayland` / `X11` in `10px SddmTheme.fontMono` `SddmTheme.textMuted`).
- **Power Popover (`width: 220px`):**
  - `PillButton` stack (`height: 36px, radius: 12px`): `Suspend` (`moon`), `Reboot` (`refresh`), `Shut Down` (`power`, `danger: true`).

### 4.5 Keyboard & Motion Contract
- Any printable key when idle opens `slotPassword`, focuses `passwordInput`, and inserts the typed character.
- `Enter` / `Return` submits login; `Escape` unwinds popovers first, then clears & collapses empty password input.
- `F2` or `Alt+S` toggles `sessionPopoverOpen`; `ArrowUp`/`ArrowDown` navigates sessions; `Enter` confirms.
- **Zero Dead Animations:** Every mount/unmount, popover open/close, pill width change, border highlight, hover, and press uses `SddmTheme.springMs` (`420ms OutBack`) or `SddmTheme.smoothMs` (`320ms OutCubic`).
- **Strict Text Containment:** Every pill, slot, row, and popover sets `clip: true`, `Layout.minimumWidth: 0`, and `elide: Text.ElideRight`.

---

## 5. Verification Plan ("có test đầy đủ")

1. **Static Standard & Containment Audit (`shell/scripts/test-sddm.sh`):**
   - Verify no forbidden tokens (`Theme.red`, `Theme.border`, raw `TextInput`, hardcoded hex colors outside `SddmTheme.qml`, emojis).
   - Verify `clip: true` and `elide:` on all text-bearing animated containers.
2. **Automated Quickshell State & Log Suite (`shell/scripts/test-sddm.sh`):**
   - Launch `PreviewHarness.qml` with `quickshell` and drive IPC commands across all states & pairwise transitions:
     - `idle` → `inputOpen` → `typing` (including 40-char long password containment) → `authError` (shake) → `authSuccess`
     - `sessionPopover` open → select `KDE Plasma`, `Hyprland`, `Paithosh`, and a 32-char long session name (verify no overflow)
     - `powerPopover` open → hover/click states
     - `barPosition: "top"` vs `"bottom"`
     - `preset: "OLED Pure"` vs `"Nord Frost"`
     - `reduceMotion: true` vs `false`
   - Assert zero QML/JS/binding-loop warnings in Quickshell log.
3. **Visual Capture & Inspection:**
   - Capture screenshots/recording during `test-sddm.sh` (using `spectacle` / `ffmpeg` or `grim` if available) and inspect rendered frames to confirm concentricity, text containment, and animation smoothness.
