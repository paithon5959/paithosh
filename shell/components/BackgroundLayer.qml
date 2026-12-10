import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import ".."
import "common"

Scope {
    id: root

    property bool visible: true
    readonly property string wallpaperDir: (Quickshell.env("HOME") || "/tmp") + "/.config/paithosh/wallpapers"
    readonly property string videoThumbDir: (Quickshell.env("XDG_CACHE_HOME") || ((Quickshell.env("HOME") || "/tmp") + "/.cache")) + "/paithosh/wallpaper-thumbs"
    readonly property string defaultWallpaperAsset: Quickshell.shellDir + "/assets/wallpapers/default.png"
    readonly property int maxWallpapers: 16

    property string initialWallpaperPath: ""
    property real initialVeilOpacity: 0.0
    property real targetVeilOpacity: 0.0
    property real targetStageScale: 1.0
    readonly property int exitFadeMs: Math.max(140, Math.round(280 / Math.max(0.1, Theme.speedMultiplier)))
    readonly property int enterFadeMs: Math.max(200, Math.round(460 / Math.max(0.1, Theme.speedMultiplier)))
    property bool _bootRevealed: false
    property bool _reloadVeilSettled: false
    property var wallpapers: []
    property var videoThumbMap: ({})
    property bool _videoThumbPending: false
    property bool _wallpaperOrderDirty: false
    property int currentIndex: 0
    property string currentWallpaperPath: ""
    readonly property string currentWallpaperPreviewUrl: previewUrlFor(currentWallpaperPath)
    property int _pendingIndex: -1
    property string _pendingPath: ""
    property url imgASource: ""
    property url imgBSource: ""
    property bool usingA: true
    property bool importing: false
    property bool liveWallpaperEnabled: false
    property bool liveWallpaperPaused: false
    readonly property bool effectiveLiveWallpaper: liveWallpaperEnabled && !Theme.wallpapersDisabled && !Theme.reduceMotion
    readonly property bool isCurrentVideo: isVideoPath(currentWallpaperPath)
    readonly property bool isCurrentGif: isAnimatedImagePath(currentWallpaperPath)
    property string transitionMode: "crossfade-scale" // "crossfade-scale" | "crossfade" | "instant"
    readonly property string effectiveTransitionMode: Theme.reduceMotion ? "crossfade" : transitionMode

    readonly property real effectiveVeilOpacity: (!_reloadVeilSettled && initialVeilOpacity > 0.001)
        ? initialVeilOpacity
        : targetVeilOpacity
    readonly property real effectiveStageScale: {
        if (!_bootRevealed) return 1.035;
        if (!_reloadVeilSettled && initialVeilOpacity > 0.001) return 1.02;
        return targetStageScale;
    }

    Component.onCompleted: {
        const initLocal = _toLocalPath(initialWallpaperPath);
        if (initLocal !== "") {
            // Soft reload: wallpaper is already cached & ready, start from opaque veil and reveal smoothly
            currentWallpaperPath = initLocal;
            if (!isVideoPath(initLocal)) imgASource = _toUrl(initLocal);
            usingA = true;
            _bootRevealed = true;
            if (initialVeilOpacity > 0.001) {
                reloadVeilSettleTimer.restart();
            } else {
                _reloadVeilSettled = true;
            }
        } else {
            // Cold boot: wait for saved settings / first wallpaper scan before revealing
            _reloadVeilSettled = true;
            bootFallbackTimer.restart();
        }
    }

    Timer {
        id: reloadVeilSettleTimer
        interval: 45
        repeat: false
        onTriggered: root._reloadVeilSettled = true
    }

    Timer {
        id: bootFallbackTimer
        interval: 260
        repeat: false
        onTriggered: root._bootRevealed = true
    }

    function _toUrl(path) {
        if (!path || path === "") return "";
        return path.startsWith("file://") ? path : ("file://" + path);
    }

    function _toLocalPath(path) {
        if (!path || path === "") return "";
        return path.startsWith("file://") ? path.slice(7) : path;
    }

    function isVideoPath(path) {
        if (!path) return false;
        const lower = String(path).toLowerCase();
        return lower.endsWith(".mp4") || lower.endsWith(".webm") || lower.endsWith(".mkv") || lower.endsWith(".mov");
    }

    function isAnimatedImagePath(path) {
        if (!path) return false;
        return String(path).toLowerCase().endsWith(".gif");
    }

    function previewUrlFor(path) {
        const local = _toLocalPath(path);
        if (!local) return "";
        if (!isVideoPath(local)) return _toUrl(local);
        return videoThumbMap[local] || "";
    }

    function ensureVideoThumbs() {
        const missing = [];
        const seen = {};
        const consider = function(p) {
            const local = _toLocalPath(p);
            if (!local || seen[local] || !isVideoPath(local)) return;
            seen[local] = true;
            if (!videoThumbMap[local]) missing.push(local);
        };
        consider(currentWallpaperPath);
        for (let i = 0; i < wallpapers.length; i++) consider(wallpapers[i]);
        if (missing.length === 0) return;
        if (videoThumbProc.running) {
            _videoThumbPending = true;
            return;
        }
        _videoThumbPending = false;
        videoThumbProc.command = [
            "sh", "-c",
            "dir=\"$1\"; shift; command -v ffmpeg >/dev/null 2>&1 || exit 0; mkdir -p \"$dir\"; " +
            "for src in \"$@\"; do " +
            "  [ -f \"$src\" ] || continue; " +
            "  key=$(printf '%s' \"$src\" | sha256sum | cut -c1-16); " +
            "  sig=$(stat -c '%Y-%s' -- \"$src\" 2>/dev/null || echo 0); " +
            "  dst=\"$dir/${key}-${sig}.jpg\"; " +
            "  if [ ! -s \"$dst\" ]; then " +
            "    tmp=\"$dir/.tmp-${key}-${sig}-$$.jpg\"; " +
            "    if ffmpeg -nostdin -hide_banner -loglevel error -y -i \"$src\" -frames:v 1 -vf \"scale='min(960,iw)':-2\" -q:v 3 \"$tmp\" 2>/dev/null && [ -s \"$tmp\" ]; then " +
            "      mv -f \"$tmp\" \"$dst\"; " +
            "    else rm -f \"$tmp\"; continue; fi; " +
            "  fi; " +
            "  printf '%s\\t%s\\n' \"$src\" \"$dst\"; " +
            "done",
            "_", videoThumbDir
        ].concat(missing);
        videoThumbProc.running = true;
    }

    function _promoteInList(url) {
        if (!url || url === "") return;
        const next = [url];
        for (let i = 0; i < wallpapers.length; i++) {
            if (wallpapers[i] !== url && next.length < maxWallpapers) {
                next.push(wallpapers[i]);
            }
        }
        wallpapers = next;
        currentIndex = 0;
        currentWallpaperPath = _toLocalPath(url);
    }

    function refreshWallpapers() {
        if (wallpaperScanProc.running) wallpaperScanProc.running = false;
        wallpaperScanProc.running = true;
    }

    function applyWallpaperIndex(idx) {
        const target = Math.max(0, Math.round(idx));
        if (wallpapers.length > 0) {
            const cl = Math.min(target, wallpapers.length - 1);
            _pendingIndex = -1;
            currentIndex = cl;
            currentWallpaperPath = _toLocalPath(wallpapers[cl]);
            setWallpaper(wallpapers[cl]);
        } else {
            _pendingIndex = target;
            if (!wallpaperScanProc.running) wallpaperScanProc.running = true;
        }
    }

    function applyWallpaperPath(path) {
        const local = _toLocalPath(path);
        if (!local) return;
        const url = _toUrl(local);
        if (wallpapers.length > 0) {
            const idx = wallpapers.indexOf(url);
            if (idx >= 0) {
                _pendingPath = "";
                _pendingIndex = -1;
                currentIndex = idx;
                currentWallpaperPath = local;
                setWallpaper(url);
                return;
            }
            // Fallback if file still exists externally or outside top 16
            _pendingPath = "";
            currentWallpaperPath = local;
            setWallpaper(url);
        } else {
            _pendingPath = local;
            currentWallpaperPath = local;
            if (imgASource.toString() === "" && imgBSource.toString() === "") {
                imgASource = url;
                usingA = true;
            }
        }
    }

    function selectWallpaper(path) {
        const local = _toLocalPath(path);
        if (!local) return;
        const url = _toUrl(local);
        const idx = wallpapers.indexOf(url);
        if (idx >= 0) currentIndex = idx;
        currentWallpaperPath = local;
        setWallpaper(url);
        Quickshell.execDetached(["touch", "--", local]);
        _wallpaperOrderDirty = true;
    }

    function commitWallpaperSort() {
        if (!_wallpaperOrderDirty) return;
        _wallpaperOrderDirty = false;
        if (currentWallpaperPath !== "") {
            _promoteInList(_toUrl(currentWallpaperPath));
        }
        refreshWallpapers();
    }

    function addAndApplyWallpaper(sourcePath) {
        const local = _toLocalPath(sourcePath);
        if (!local) return;
        importing = true;
        wallpaperImportProc.command = [
            "sh", "-c",
            "src=\"$1\"; dir=\"$2\"; mkdir -p \"$dir\"; " +
            "if [ ! -f \"$src\" ]; then exit 1; fi; " +
            "src_real=$(realpath \"$src\" 2>/dev/null || echo \"$src\"); " +
            "dir_real=$(realpath \"$dir\" 2>/dev/null || echo \"$dir\"); " +
            "case \"$src_real\" in \"$dir_real\"/*) " +
            "  touch -- \"$src_real\"; printf '%s\\n' \"$src_real\"; exit 0 ;; " +
            "esac; " +
            "base=$(basename -- \"$src\"); " +
            "dst=\"$dir_real/$base\"; " +
            "if [ -e \"$dst\" ]; then " +
            "  name=\"${base%.*}\"; ext=\"${base##*.}\"; ts=$(date +%Y%m%d%H%M%S); " +
            "  if [ \"$name\" = \"$base\" ]; then dst=\"$dir_real/${base}-${ts}\"; else dst=\"$dir_real/${name}-${ts}.${ext}\"; fi; " +
            "fi; " +
            "cp -- \"$src\" \"$dst\" && touch -- \"$dst\" && printf '%s\\n' \"$dst\"",
            "_", local, wallpaperDir
        ];
        if (wallpaperImportProc.running) wallpaperImportProc.running = false;
        wallpaperImportProc.running = true;
    }

    function nextWallpaper() {
        if (Theme.wallpapersDisabled || wallpapers.length === 0) return;
        currentIndex = (currentIndex + 1) % wallpapers.length;
        const url = wallpapers[currentIndex];
        currentWallpaperPath = _toLocalPath(url);
        setWallpaper(url);
    }

    function setWallpaper(path) {
        if (!path || path === "") return;
        const url = _toUrl(path);
        const local = _toLocalPath(url);
        currentWallpaperPath = local;
        if (isVideoPath(local)) {
            ensureVideoThumbs();
            const thumb = previewUrlFor(local);
            if (thumb === "") return;
            const activeThumb = usingA ? imgASource.toString() : imgBSource.toString();
            if (activeThumb === thumb) return;
            if (usingA) { imgBSource = thumb; usingA = false; }
            else { imgASource = thumb; usingA = true; }
            return;
        }
        const activeUrl = usingA ? imgASource.toString() : imgBSource.toString();
        if (activeUrl === url) return;
        if (usingA) {
            imgBSource = url;
            usingA = false;
        } else {
            imgASource = url;
            usingA = true;
        }
    }

    Process {
        id: videoThumbProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = (this.text || "").split("\n");
                let changed = false;
                const next = Object.assign({}, root.videoThumbMap);
                for (let i = 0; i < lines.length; i++) {
                    const line = lines[i].trim();
                    if (!line) continue;
                    const tab = line.indexOf("\t");
                    if (tab <= 0) continue;
                    const src = line.slice(0, tab);
                    const dst = line.slice(tab + 1);
                    if (src && dst) {
                        const url = root._toUrl(dst);
                        if (next[src] !== url) {
                            next[src] = url;
                            changed = true;
                        }
                    }
                }
                if (changed) {
                    root.videoThumbMap = next;
                    if (root.isCurrentVideo && next[root.currentWallpaperPath]) {
                        root.setWallpaper(root.currentWallpaperPath);
                    }
                }
            }
        }
        onExited: {
            if (root._videoThumbPending) {
                root._videoThumbPending = false;
                root.ensureVideoThumbs();
            }
        }
    }

    Process {
        id: wallpaperImportProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                root.importing = false;
                const dest = (this.text || "").trim();
                if (!dest) return;
                const url = root._toUrl(dest);
                root._promoteInList(url);
                root.setWallpaper(url);
            }
        }
        onExited: function(code) {
            if (code !== 0) root.importing = false;
        }
    }

    Timer {
        id: deferredWallpaperScanTimer
        interval: 1200
        running: true
        repeat: false
        onTriggered: {
            if (root.wallpapers.length === 0 && !wallpaperScanProc.running) {
                wallpaperScanProc.running = true;
            }
        }
    }

    Process {
        id: wallpaperScanProc
        command: [
            "sh", "-c",
            "mkdir -p \"$1\"; " +
            "if [ -z \"$(find \"$1\" -maxdepth 1 -type f \\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' -o -iname '*.gif' -o -iname '*.mp4' -o -iname '*.webm' -o -iname '*.mkv' -o -iname '*.mov' \\) -print -quit 2>/dev/null)\" ] && [ -f \"$2\" ]; then " +
            "  cp -- \"$2\" \"$1/paithosh-default.png\" 2>/dev/null || true; " +
            "fi; " +
            "find \"$1\" -maxdepth 1 -type f \\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' -o -iname '*.gif' -o -iname '*.mp4' -o -iname '*.webm' -o -iname '*.mkv' -o -iname '*.mov' \\) -printf '%T@ %p\\n' 2>/dev/null | sort -rn | head -n 16 | cut -d' ' -f2-",
            "_", root.wallpaperDir, root.defaultWallpaperAsset
        ]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = (this.text || "").split("\n").map(s => s.trim()).filter(s => s.length > 0);
                const list = lines.map(p => root._toUrl(p));
                root.wallpapers = list;
                root.ensureVideoThumbs();
                if (list.length > 0) {
                    let cl = 0;
                    if (root._pendingPath !== "") {
                        const targetUrl = root._toUrl(root._pendingPath);
                        const found = list.indexOf(targetUrl);
                        root._pendingPath = "";
                        root._pendingIndex = -1;
                        if (found >= 0) {
                            cl = found;
                        } else {
                            root.currentIndex = 0;
                            root.currentWallpaperPath = root._toLocalPath(targetUrl);
                            if (root.imgASource.toString() === "" && root.imgBSource.toString() === "") {
                                root.imgASource = targetUrl;
                            } else {
                                root.setWallpaper(targetUrl);
                            }
                            return;
                        }
                    } else {
                        const target = root._pendingIndex >= 0 ? root._pendingIndex : root.currentIndex;
                        cl = Math.max(0, Math.min(target, list.length - 1));
                        root._pendingIndex = -1;
                    }
                    root.currentIndex = cl;
                    root.currentWallpaperPath = root._toLocalPath(list[cl]);
                    if (root.imgASource.toString() === "" && root.imgBSource.toString() === "") {
                        root.imgASource = list[cl];
                    } else {
                        root.setWallpaper(list[cl]);
                    }
                } else {
                    root.currentIndex = 0;
                    root._pendingIndex = -1;
                    root._pendingPath = "";
                    if (root.imgASource.toString() === "" && root.imgBSource.toString() === "") {
                        root.currentWallpaperPath = root.defaultWallpaperAsset;
                        root.imgASource = root._toUrl(root.defaultWallpaperAsset);
                    }
                }
            }
        }
    }

    Variants {
        reloadableId: "paithoshBackgroundVariants"
        model: root.visible ? Quickshell.screens : []

        PanelWindow {
            id: bgWin
            required property var modelData
            screen: modelData

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            WlrLayershell.layer: WlrLayer.Background
            WlrLayershell.namespace: "paithosh-background"
            exclusionMode: ExclusionMode.Ignore
            color: Theme.surfaceBg

            // Theme-colored background layer (always beneath wallpaperStage; becomes the active desktop backdrop when wallpapers are disabled)
            Rectangle {
                id: themeBackdrop
                anchors.fill: parent
                color: Theme.surfaceBg

                ThemeGradientFill {
                    anchors.fill: parent
                    enabled: Theme.surfaceGradientEnabled
                    color1: Theme.surfaceBg
                    colorMid: Theme.surfaceBgMid
                    color2: Theme.surfaceBg2
                    angle: Theme.gradientAngle
                }
            }

            Item {
                id: wallpaperStage
                anchors.fill: parent
                opacity: (root._bootRevealed && !Theme.wallpapersDisabled) ? 1.0 : 0.0
                visible: opacity > 0.002
                scale: (Theme.wallpapersDisabled && root.effectiveTransitionMode === "crossfade-scale")
                    ? 1.03
                    : (Theme.reduceMotion ? 1.0 : root.effectiveStageScale)

                Behavior on opacity {
                    NumberAnimation {
                        duration: root.effectiveTransitionMode === "instant"
                            ? 0
                            : (Theme.reduceMotion ? 120 : (Theme.wallpapersDisabled ? root.exitFadeMs : root.enterFadeMs))
                        easing.type: Easing.OutCubic
                    }
                }
                Behavior on scale {
                    enabled: !Theme.reduceMotion
                    NumberAnimation {
                        duration: root.effectiveTransitionMode === "instant"
                            ? 0
                            : ((Theme.wallpapersDisabled || root.targetVeilOpacity > 0.01) ? root.exitFadeMs : root.enterFadeMs)
                        easing.type: (Theme.wallpapersDisabled || root.targetVeilOpacity > 0.01) ? Easing.InOutCubic : Easing.OutCubic
                    }
                }

                Image {
                    id: imgA
                    anchors.fill: parent
                    source: root.imgASource
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    smooth: true
                    sourceSize.width: Math.max(1, Math.round(bgWin.width * (bgWin.screen ? (bgWin.screen.devicePixelRatio || 1) : 1)))
                    sourceSize.height: Math.max(1, Math.round(bgWin.height * (bgWin.screen ? (bgWin.screen.devicePixelRatio || 1) : 1)))
                    opacity: root.usingA ? 1.0 : 0.0
                    scale: root.usingA ? 1.0 : (root.effectiveTransitionMode === "crossfade-scale" ? 1.03 : 1.0)
                    onStatusChanged: {
                        if (status === Image.Ready && !root._bootRevealed) {
                            bootFallbackTimer.stop();
                            root._bootRevealed = true;
                        }
                    }

                    Behavior on opacity {
                        NumberAnimation {
                            duration: root.effectiveTransitionMode === "instant" ? 0 : (Theme.reduceMotion ? 120 : Theme.smoothMs * 1.5)
                            easing.type: Easing.OutCubic
                        }
                    }
                    Behavior on scale {
                        enabled: !Theme.reduceMotion
                        NumberAnimation {
                            duration: root.effectiveTransitionMode === "instant" ? 0 : Theme.smoothMs * 1.8
                            easing.type: Easing.OutCubic
                        }
                    }
                }

                Image {
                    id: imgB
                    anchors.fill: parent
                    source: root.imgBSource
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    smooth: true
                    sourceSize.width: Math.max(1, Math.round(bgWin.width * (bgWin.screen ? (bgWin.screen.devicePixelRatio || 1) : 1)))
                    sourceSize.height: Math.max(1, Math.round(bgWin.height * (bgWin.screen ? (bgWin.screen.devicePixelRatio || 1) : 1)))
                    opacity: root.usingA ? 0.0 : 1.0
                    scale: root.usingA ? (root.effectiveTransitionMode === "crossfade-scale" ? 1.03 : 1.0) : 1.0
                    onStatusChanged: {
                        if (status === Image.Ready && !root._bootRevealed) {
                            bootFallbackTimer.stop();
                            root._bootRevealed = true;
                        }
                    }

                    Behavior on opacity {
                        NumberAnimation {
                            duration: root.effectiveTransitionMode === "instant" ? 0 : (Theme.reduceMotion ? 120 : Theme.smoothMs * 1.5)
                            easing.type: Easing.OutCubic
                        }
                    }
                    Behavior on scale {
                        enabled: !Theme.reduceMotion
                        NumberAnimation {
                            duration: root.effectiveTransitionMode === "instant" ? 0 : Theme.smoothMs * 1.8
                            easing.type: Easing.OutCubic
                        }
                    }
                }

                AnimatedImage {
                    id: liveGifImg
                    anchors.fill: parent
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    smooth: true
                    cache: false
                    source: (root.effectiveLiveWallpaper && root.isCurrentGif) ? root._toUrl(root.currentWallpaperPath) : ""
                    playing: root.effectiveLiveWallpaper && root.isCurrentGif && !root.liveWallpaperPaused
                    opacity: (root.effectiveLiveWallpaper && root.isCurrentGif && status === AnimatedImage.Ready) ? 1.0 : 0.0
                    visible: opacity > 0.002

                    Behavior on opacity {
                        NumberAnimation {
                            duration: root.effectiveTransitionMode === "instant" ? 0 : (Theme.reduceMotion ? 120 : Theme.smoothMs * 1.5)
                            easing.type: Easing.OutCubic
                        }
                    }
                }

                Loader {
                    id: liveVideoLoader
                    anchors.fill: parent
                    active: root.effectiveLiveWallpaper && root.isCurrentVideo && root.currentWallpaperPath !== ""
                    source: active ? "LiveWallpaperVideo.qml" : ""
                    onLoaded: {
                        if (!item) return;
                        item.source = Qt.binding(function() { return root._toUrl(root.currentWallpaperPath); });
                        item.playing = Qt.binding(function() { return root.effectiveLiveWallpaper && !root.liveWallpaperPaused; });
                        if (!root._bootRevealed) {
                            bootFallbackTimer.stop();
                            root._bootRevealed = true;
                        }
                    }
                }
            }

            // Cohesive OLED fade veil for Reload & Logout/Reboot/Shutdown lifecycle transitions
            Rectangle {
                id: transitionVeil
                anchors.fill: parent
                color: Theme.pillBg
                opacity: root.effectiveVeilOpacity
                visible: opacity > 0.002

                Behavior on opacity {
                    NumberAnimation {
                        duration: root.effectiveVeilOpacity > transitionVeil.opacity
                            ? root.exitFadeMs
                            : root.enterFadeMs
                        easing.type: root.effectiveVeilOpacity > transitionVeil.opacity ? Easing.InOutCubic : Easing.OutCubic
                    }
                }
            }
        }
    }
}
