.pragma library

var SUITE = {
    id: "07_overlays_lock",
    title: "07. Modals, LockScreen & Overlays",
    scenes: [
        {
            id: "overlay.modal-confirm-relogin",
            title: "ModalOverlay (Confirm & Relogin)",
            source: "shell/components/ModalOverlay.qml",
            description: "Tests confirm and relogin modal backdrop fade + 190ms OutBack scale entry.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Modal: confirm", cmds: [{ target: "visualtest", fn: "openModal", args: ["confirm"] }], afterMs: 460 },
                { type: "action", label: "Open Modal: relogin", cmds: [{ target: "visualtest", fn: "openModal", args: ["relogin"] }], afterMs: 460 },
                { type: "reset", label: "Close Modal", cmds: [{ target: "visualtest", fn: "openModal", args: [""] }] }
            ]
        },
        {
            id: "modal.labwc-deprecation-notice",
            title: "ModalOverlay (Labwc Deprecation Notice)",
            source: "shell/components/ModalOverlay.qml",
            description: "Verifies final Labwc release deprecation modal entry, copy containment, and dismiss.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Labwc Deprecation Modal", cmds: [{ target: "visualtest", fn: "openModal", args: ["labwc-deprecated"] }], afterMs: 460 },
                { type: "assert", label: "Verify modalKind === labwc-deprecated", prop: "modalKind", expect: "labwc-deprecated", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "wait", label: "Inspect copy & action buttons", ms: 600 },
                { type: "reset", label: "Close Modal", cmds: [{ target: "visualtest", fn: "openModal", args: [""] }] },
                { type: "assert", label: "Verify modal closed", prop: "modalKind", expect: "", cmds: [{ target: "visualtest", fn: "getState" }] }
            ]
        },
        {
            id: "overlay.modal-multi-progress",
            title: "ModalOverlay (Multi & Progress)",
            source: "shell/components/ModalOverlay.qml",
            description: "Tests multi-action dialog and animated progress bar modal.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Modal: multi", cmds: [{ target: "visualtest", fn: "openModal", args: ["multi"] }], afterMs: 460 },
                { type: "action", label: "Open Modal: progress", cmds: [{ target: "visualtest", fn: "openModal", args: ["progress"] }], afterMs: 500 },
                { type: "reset", label: "Close Modal", cmds: [{ target: "visualtest", fn: "openModal", args: [""] }] }
            ]
        },
        {
            id: "overlay.modal-monitor-symmetry",
            title: "ModalOverlay (Monitor Layout Top/Bottom)",
            source: "shell/components/ModalOverlay.qml",
            description: "Tests edge-docked monitor modal and Bottom-Bar transformOrigin flip.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Monitor Modal (Top)", cmds: [{ target: "visualtest", fn: "openModal", args: ["monitor"] }], afterMs: 480 },
                { type: "action", label: "Flip Bar → Bottom", cmds: [{ target: "visualtest", fn: "setBarPosition", args: ["bottom"] }], afterMs: 480 },
                { type: "reset", label: "Close & restore Top", cmds: [{ target: "visualtest", fn: "setBarPosition", args: ["top"] }, { target: "visualtest", fn: "openModal", args: [""] }] }
            ]
        },
        {
            id: "overlay.new-display-modal",
            title: "ModalOverlay (New Display Plug-in & Virtual)",
            source: "shell/components/ModalOverlay.qml",
            description: "Tests centered fullscreen new-display modal for physical HDMI and Remote Desktop virtual display.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Plug in Physical Display (HDMI-A-1)", cmds: [{ target: "visualtest", fn: "openNewDisplayModal", args: ["HDMI-A-1", "false"] }], afterMs: 480 },
                { type: "assert", label: "Verify modalKind === new-display", prop: "modalKind", expect: "new-display", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "wait", label: "Inspect physical display options", ms: 700 },
                { type: "action", label: "Connect Virtual Display (PAITHOSH-VIRTUAL)", cmds: [{ target: "visualtest", fn: "openNewDisplayModal", args: ["PAITHOSH-VIRTUAL", "true"] }], afterMs: 480 },
                { type: "assert", label: "Verify modalKind === new-display", prop: "modalKind", expect: "new-display", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "wait", label: "Inspect virtual display options", ms: 700 },
                { type: "reset", label: "Close Modal", cmds: [{ target: "visualtest", fn: "openModal", args: [""] }] },
                { type: "assert", label: "Verify modal closed", prop: "modalKind", expect: "", cmds: [{ target: "visualtest", fn: "getState" }] }
            ]
        },
        {
            id: "overlay.lockscreen-lock-unlock",
            title: "LockScreen (Real WlSessionLock Lifecycle)",
            source: "shell/components/LockScreen.qml",
            description: "Engages real WlSessionLock ONLY inside nested Hyprland, then unlocks smoothly without PAM.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Engage LockScreen (snow)", cmds: [{ target: "visualtest", fn: "lockPreview", args: ["snow", "100", "36"] }], afterMs: 750 },
                { type: "assert", label: "Verify locked === true", prop: "locked", expect: "true", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "wait", label: "Observe LockScreen idle state", ms: 800 },
                { type: "action", label: "Smooth Preview Unlock", cmds: [{ target: "visualtest", fn: "lockForceUnlock" }], afterMs: 750 },
                { type: "assert", label: "Verify locked === false", prop: "locked", expect: "false", cmds: [{ target: "visualtest", fn: "getState" }] }
            ]
        },
        {
            id: "overlay.lockscreen-auth-shake",
            title: "LockScreen (Auth Error Shake)",
            source: "shell/components/LockScreen.qml",
            description: "Triggers password pill auth-failure shake animation and Theme.danger border flash.",
            steps: [
                { type: "setup", label: "Lock nested session", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "lockPreview", args: ["none", "100", "36"] }], afterMs: 700 },
                { type: "action", label: "Trigger Auth Error Shake #1", cmds: [{ target: "visualtest", fn: "lockTriggerError" }], afterMs: 700 },
                { type: "action", label: "Trigger Auth Error Shake #2", cmds: [{ target: "visualtest", fn: "lockTriggerError" }], afterMs: 700 },
                { type: "reset", label: "Unlock nested session", cmds: [{ target: "visualtest", fn: "lockForceUnlock" }], afterMs: 700 }
            ]
        },
        {
            id: "overlay.lockscreen-ambient-fx",
            title: "LockAmbientEffect (Snow / Rain / Wind)",
            source: "shell/components/LockAmbientEffect.qml",
            description: "Cycles all 4 lockscreen particle presets and live intensity/dim sliders.",
            steps: [
                { type: "setup", label: "Lock nested session", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "lockPreview", args: ["snow", "110", "36"] }], afterMs: 700 },
                { type: "action", label: "Effect: Snow", cmds: [{ target: "visualtest", fn: "lockSetEffect", args: ["snow", "120", "36"] }], afterMs: 900 },
                { type: "action", label: "Effect: Rain", cmds: [{ target: "visualtest", fn: "lockSetEffect", args: ["rain", "120", "42"] }], afterMs: 900 },
                { type: "action", label: "Effect: Wind", cmds: [{ target: "visualtest", fn: "lockSetEffect", args: ["wind", "130", "32"] }], afterMs: 900 },
                { type: "action", label: "Effect: None (clean)", cmds: [{ target: "visualtest", fn: "lockSetEffect", args: ["none", "100", "36"] }], afterMs: 500 },
                { type: "reset", label: "Unlock nested session", cmds: [{ target: "visualtest", fn: "lockForceUnlock" }], afterMs: 700 }
            ]
        },
        {
            id: "overlay.lockscreen-widgets",
            title: "LockScreen (Media / Notif / Alert Widgets)",
            source: "shell/components/LockScreen.qml",
            description: "Populates Media + Notifications + System Alert while locked and toggles privacy mode.",
            steps: [
                { type: "setup", label: "Seed Media + Alert + Lock", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "setMediaPreview", args: ["true", "true"] }, { target: "visualtest", fn: "setAlertMode", args: ["2"] }, { target: "visualtest", fn: "lockPreview", args: ["none", "100", "36"] }], afterMs: 700 },
                { type: "action", label: "Show all lock widgets", cmds: [{ target: "visualtest", fn: "lockSetWidgets", args: ["true", "false", "true", "true"] }], afterMs: 600 },
                { type: "action", label: "Hide notification content (Privacy)", cmds: [{ target: "visualtest", fn: "lockSetWidgets", args: ["true", "true", "true", "true"] }], afterMs: 600 },
                { type: "reset", label: "Unlock & reset", cmds: [{ target: "visualtest", fn: "lockForceUnlock" }, { target: "visualtest", fn: "resetAll" }], afterMs: 700 }
            ]
        },
        {
            id: "overlay.session-transition",
            title: "SessionTransitionOverlay (Curtain Dry-Run)",
            source: "shell/components/SessionTransitionOverlay.qml",
            description: "Tests reload and power transition curtains without restarting or logging out.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Reload Curtain → exiting", cmds: [{ target: "visualtest", fn: "sessionTransitionPreview", args: ["reload", "exiting"] }], afterMs: 550 },
                { type: "action", label: "Reload Curtain → revealing", cmds: [{ target: "visualtest", fn: "sessionTransitionPreview", args: ["reload", "revealing"] }], afterMs: 550 },
                { type: "action", label: "Power Curtain → fading", cmds: [{ target: "visualtest", fn: "sessionTransitionPreview", args: ["power", "fading"] }], afterMs: 550 },
                { type: "reset", label: "Restore idle", cmds: [{ target: "visualtest", fn: "sessionTransitionPreview", args: ["reload", "idle"] }] }
            ]
        },
        {
            id: "overlay.cursor-motion-and-pen",
            title: "CursorMotionOverlay (Curved Blur & osu! Pen)",
            source: "shell/components/CursorMotionOverlay.qml",
            description: "Drives synthetic figure-8 cursor motion blur along a curved cubic Bezier path and osu! tablet pen pressure ring.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Start Curved Motion Blur Figure-8 Sweep", cmds: [{ target: "visualtest", fn: "cursorPreview", args: ["motion-blur", "0.90", "100"] }], afterMs: 2200 },
                { type: "action", label: "Switch → osu! Tablet Pen Ring", cmds: [{ target: "visualtest", fn: "cursorPreview", args: ["pen", "0.75", "100"] }], afterMs: 1400 },
                { type: "reset", label: "Stop cursor overlay", cmds: [{ target: "visualtest", fn: "cursorPreview", args: ["off", "0.65", "600"] }] }
            ]
        }
    ]
};
