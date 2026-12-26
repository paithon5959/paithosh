pragma Singleton
import QtQuick

QtObject {
    id: root

        readonly property var _catalog: [
        ["home", "Home", [
            ["home-specs", "System specifications", "Processor, memory, graphics and storage overview", "cpu ram gpu disk specs hardware", "home"],
            ["home-volume", "Master Volume", "Quick audio output volume level", "sound audio speaker mute", "volume"],
            ["home-brightness", "Display Brightness", "Backlight brightness level", "screen backlight dim light", "sun"]
        ]],
        ["system", "System", [
            ["system-compositor", "Session Compositor", "Choose Hyprland or MangoWM for next login", "compositor wm hyprland mangowm wlroots session switch", "layers"],
            ["system-dnd", "Do Not Disturb", "Silence popups on the Dynamic Island status bar", "dnd notifications silence quiet dynamic island", "bell-off"],
            ["system-power-mode", "Power mode", "Tune CPU governor and thermal profile", "performance balanced powersave cpu", "bolt"],
            ["system-reload-shell", "Reload Shell", "Smoothly reload Quickshell and compositor config", "reload shell restart quickshell qs hyprctl mmsg", "refresh"],
            ["system-gc-shell", "Oh my god, this shell too bloated", "\u201CLet go of your illusions and return to the world that is the case.\u201D", "oh my god this shell too bloated gc garbage collect ram memory bloat subahibi purge clean", "sparkles"],
            ["system-blackspace-preview", "Can i see inside?", "Do you want to see?", "can i see inside blackspace fallback recovery paisho preview omori", "eye"]
        ]],
        ["display", "Display", [
            ["display-primary", "Primary screen", "Choose which monitor is the primary display for shell UI and layout", "primary main screen monitor display anchor", "monitor"],
            ["display-scale", "Scale", "Change the size of text, apps, and other items", "hidpi dpi zoom fractional scaling", "maximize"],
            ["display-resolution", "Display resolution", "Adjust the resolution to fit your connected display", "monitor screen 1080p 1440p 4k refresh rate", "monitor"],
            ["display-orientation", "Display orientation", "Rotate screen layout for Wayland output", "rotate portrait landscape", "refresh"],
            ["display-external-virtual", "External & Virtual Display", "Configure 2nd screen arrangement, mirror or extend layout for remote desktop", "external display virtual display dual screen extend mirror sunshine moonlight", "monitor"]
        ]],
        ["sound", "Sound & Audio", [
            ["sound-output", "Output volume", "Master playback volume and output devices", "speaker headphone pipewire sink audio", "volume"],
            ["sound-normalize", "Loudness normalization", "Prevents sudden loud spikes at low volume", "normalization loud limiter compressor spike anti-startle night audio", "sliders"],
            ["sound-system", "System Sound", "Independent SFX volume for UI, alerts and feedback", "system sound sfx effects ui notification alert volume mute independent", "bell"],
            ["sound-input", "Input volume", "Master microphone gain and input devices", "mic microphone recording pipewire source", "mic"],
            ["sound-apps", "Application volume", "Per-application playback volume and mute", "app application mixer stream volume mute pipewire", "music"]
        ]],
        ["input", "Input", [
            ["input-keyboard", "Keyboard Layout & Press Delay", "System XKB layout preview, repeat delay and repeat rate", "keyboard layout variant xkb preview repeat delay press delay rate fcitx", "keyboard"],
            ["input-mouse", "Mouse & Touchpad Sensitivity", "Pointer speed, flat/adaptive acceleration, natural scroll & speed preview", "mouse touchpad sensitivity acceleration flat adaptive natural scroll tap to click preview", "pointer"],
            ["input-tablet", "Tablet (osu! \u2022 OpenTabletDriver)", "Interactive tablet area, live pen preview, plugins, filters & pen bindings", "tablet osu opentabletdriver otd area filters hawku plugins pen binding profile import export", "tablet"]
        ]],
        ["performance", "Performance", [
            ["perf-power-mode", "Power mode", "Switch between Power save, Balanced, and Performance", "power mode power save saver balanced performance cpu governor thermal battery", "bolt"],
            ["perf-reduce-motion", "Reduce motion~", "hacky way to increase performance", "performance reduce motion fps smooth blur shadow gooey animations potato pc", "gauge"],
            ["perf-blatant-optimization", "Blatant optimization", "Suspend Paithosh shell during fullscreen apps or games, then restore automatically", "blatant optimization performance game gaming fullscreen exe suspend shell ram cpu fps", "cpu"],
            ["perf-blatant-keep-services", "Keep service running", "Hide shell interface only while keeping keybinds and background services active", "keep service running keybind blatant optimization background headless shell ui", "layers"]
        ]],
        ["updates", "Updates", [
            ["updates-shell", "Paithosh Update", "Update shell from GitHub main branch or stable releases", "paithosh shell git repo pull self update reload release stable main github", "bolt"],
            ["updates-software-manager", "Software & Modules", "Install or remove Paithosh modules, Flatpak, and system apps", "software store manager modules flatpak install remove music packages", "packages"],
            ["updates-shell-stream", "Shell Update Stream", "Choose between Main (GitHub) and Release (Stable)", "update stream channel release stable main github branch", "download"],
            ["updates-hypr-sync", "Hyprland Default Config", "Sync defaults/hypr Lua config & automatic backup", "hyprland config lua defaults sync backup", "code"],
            ["updates-packages", "Updates", "System repositories & installed packages", "pacman aur apt upgrade software check updates", "package-update"]
        ]],
        ["backup", "Backup & Restore", [
            ["backup-system", "System Backup & Btrfs Snapshot", "Verified Btrfs subvolume snapshots, kernel check & system rollback", "backup restore snapshot btrfs system rollback verify grubby update major", "shield"],
            ["backup-data", "User Data Backup (.pak Store)", "Save & restore important /home folders as .pak ZIP archives", "backup data pak zip store home documents projects pictures desktop archive restore verify import", "archive"]
        ]],
        ["storage", "Storage", [
            ["storage-overview", "Storage & File Sight", "Disk breakdown across apps, OS, shell, tmp/cache and user documents", "storage disk space gb usage apps os shell cache documents folders", "hard-drive"],
            ["storage-shredder", "Shredder (File Cleanup)", "Clean caches and stale large user files with configurable age threshold", "shredder cleanup stale old large files cache trash root sudo", "trash"]
        ]],
        ["wifi", "Wi-Fi", [
            ["wifi-network", "Wi-Fi", "Wireless networks, SSIDs and connection status", "wireless internet network ssid wlan", "wifi"]
        ]],
        ["vpn", "VPN & Proxy", [
            ["vpn-wireguard", "VPN & Proxy", "WireGuard tunnel, proxy mode, custom DNS & kill switch", "wireguard wg0 tunnel dns proxy privacy", "shield"],
            ["vpn-tailscale", "Tailscale Remote Access", "Connect phone via KDE Connect & Remote Desktop from anywhere", "tailscale vpn remote access phone kde connect moonlight shields up login", "globe"]
        ]],
        ["discord_rpc", "Discord RPC", [
            ["network-discord-rpc", "Discord RPC", "Live Discord Rich Presence, Linux larper presets & custom flex", "discord rpc rich presence larper satire status custom client id yield pause", "message-square"]
        ]],
        ["kde_connect", "KDE Connect", [
            ["kde-connect-devices", "KDE Connect", "Pair phones, toggle LAN & Bluetooth transports, and manage devices", "kde connect phone android pair unpair wireless lan bluetooth device", "smartphone"],
            ["kde-connect-drop", "Dynamic Island File Drop", "Drag files from file manager onto Dynamic Island to share to phone", "kde connect drag drop file manager send phone island share", "smartphone"],
            ["kde-connect-controls", "Phone Controls & Sharing", "Ping, ring, send clipboard, browse files, lock & remote commands", "kde connect ping ring find my phone clipboard lock unlock browse files notifications remote commands", "smartphone"]
        ]],
        ["personalization", "Personalization", [
            ["pers-themes", "Theme presets", "Quick desktop theme presets and live preview", "theme palette colors preset dark light", "palette"],
            ["pers-share-code", "Quick Share Code", "Export or import personalization & .paish profile files", "paish profile export import share theme", "copy"],
            ["pers-window-blur", "Window Blur (Kawase)", "Frosted translucency behind panels", "glass blur kawase transparency", "droplet"],
            ["pers-animations", "Hyprland Animations", "Smooth spring window transitions", "motion spring bezier animations", "sparkles"],
            ["pers-dynamic-island-autohide", "Dynamic Island Auto-Hide", "Hide status bar when fullscreen or overlapped", "dynamic island notch status bar autohide fullscreen overlap dodge cursor hover ghost", "maximize"],
            ["pers-active-border", "Active Border Highlight", "Crisp outline on focused window", "focus border window outline", "square-rounded"]
        ]],
        ["appearance", "Appearance", [
            ["app-wallpaper-color", "Adjust colors based on what you see", "Automatically match Solid (3\u20135) or Gradient (10\u201312) colors to wallpaper", "adjust colors based on what you see wallpaper adaptive dynamic solid gradient match palette", "eye"],
            ["app-wallpaper-border", "Adaptive Window Border", "Tint each window border to match the wallpaper behind it", "adaptive window border region wallpaper color hyprland dynamic border", "square-rounded"],
            ["app-surface-theme", "Global Surface Theme", "Contrast & backdrop style synced across apps", "dark light surface contrast backdrop", "contrast"],
            ["app-accent-style", "Surface & Gradients", "Per-tier Shell, Surface & Accent gradient switches, angle & palette swatches", "accent color hue saturation gradient shell surface pillbg surfacebg angle", "sparkles"],
            ["app-theme-studio", "Theme Color & Gradient Studio", "Edit shell, surface, accent, raised, text & border colors with HSV & hex", "shell color pillbg surfacebg surface raised text border palette hex studio", "palette"],
            ["app-disable-wallpapers", "Wallpapers", "Toggle desktop wallpaper on/off (uses manual theme surface color & gradient when off)", "wallpapers disable wallpapers solid background theme color no wallpaper off manual", "image"],
            ["app-wallpaper", "Wallpaper & Transitions", "Background image preview, Crossfade + Scale, Crossfade & Instant", "wallpaper background image picture transition crossfade", "image"],
            ["app-decoration-blur", "Decoration, Motion & Blur", "Corner rounding, drop shadows, inactive opacity, spring & Kawase blur", "rounding radius shadow blur opacity spring stiffness damping", "sparkles"]
        ]],
        ["cursor", "Appearance \u203a Cursor", [
            ["cursor-style", "Cursor Style", "Classic Sharp, Soft Stem & Smooth Wedge Paithosh custom cursors", "cursor pointer mouse theme shape style sharp soft wedge hyprcursor", "pointer"],
            ["cursor-size", "Cursor Size", "Scale custom cursor consistently across Hyprland, GTK and Qt", "cursor size scale px pointer xcursor hyprcursor gtk qt", "maximize"],
            ["cursor-color", "Cursor Color & Auto Contrast", "Screen-adaptive contrast, follow theme accent or fixed color", "cursor color auto contrast adaptive theme accent fixed hex", "contrast"],
            ["cursor-motion-blur", "Motion Blur Cursor (Experimental)", "Velocity-aligned directional ghost trail overlay", "cursor motion blur trail experimental overlay afterimage", "sparkles"]
        ]],
        ["keybind", "Binding", [
            ["keybind-shortcuts", "Binding", "Shortcuts, apps, screenshot & Island IPC", "keybind shortcut hotkey keys super", "keyboard"]
        ]],
        ["layout", "Layout", [
            ["layout-tiling", "Layout & Window Mode", "Tiling, Floating, window gaps & borders", "hyprland tiling floating spawn mode gaps borders", "layout"],
            ["layout-dynamic-island", "Dynamic Island Bar", "Control position (top/bottom), auto-hide, corner radius & screen edge offset", "dynamic island status bar position top bottom notch pill corner radius edge offset fullscreen overlap", "move-vertical"]
        ]],
        ["lockscreen", "Lock Screen", [
            ["lockscreen-effects", "Ambient visual effects", "Snowfall, rain, wind breeze & particle intensity on lock screen", "lock screen snow snowfall rain wind breeze particles weather effect", "snowflake"],
            ["lockscreen-audio", "Ambient sound & Silent mode", "Gentle wind, soft rain, winter air, silent lock screen & lock SFX", "lock screen sound audio silent mute wind rain snow sfx quiet", "music"],
            ["lockscreen-notifications", "Lock screen notifications", "Unread bell badge, toast cards & hide sensitive content", "lock screen notifications toast bell privacy hide sensitive content", "bell"],
            ["lockscreen-media", "Lock screen media player", "Floating media split-pill with playback controls on lock screen", "lock screen media player music controls mpris", "play"],
            ["lockscreen-alerts", "Lock screen system alerts", "Low battery, high temperature overheat & charger alerts", "lock screen system alerts low battery high temperature overheat thermal charger", "bolt"]
        ]],
        ["accessibility", "Accessibility", [
            ["accessibility-recording-codec", "Video Codec", "Choose hardware (VAAPI / NVENC) or software (CPU) encoder for screen recording", "record recording codec encoder h264 h265 hevc vaapi nvenc libx264 libx265 software hardware gpu cpu wf-recorder", "video"],
            ["accessibility-macro-clipboard", "Macro Clipboard", "Collect multiple screenshots, text, or files and paste them together with Ctrl+V", "macro clipboard multi copy paste batch ctrl click accessibility", "layers"],
            ["accessibility-mouse-emu", "Mouse Emulation", "Control cursor, clicks, and scroll from keyboard with acceleration and curved steering", "mouse emulation keyboard cursor hjkl alt acceleration curve smooth arc fluid steering pointer accessibility", "pointer"],
            ["accessibility-remote-desktop", "Remote Desktop", "Stream a 2nd virtual display via Sunshine & Moonlight, pair devices with PIN, and manage security", "remote desktop sunshine moonlight pair pin encryption virtual display dual screen", "monitor"]
        ]],
        ["about", "About", [
            ["about-system", "About", "Paithosh shell version, OS & hardware info", "version os kernel info about", "info"]
        ]]
    ]

    property var islandSettingsHits: []
    property var matchedPages: ({})
    property var matchedTitles: ({})
    property string lastSettingsQuery: ""
    property int searchRevision: 0

    property var _reqCache: null
    property var _byIdCache: null

    function _ensureCache() {
        if (_reqCache !== null) return;
        const reqs = [];
        const byId = {};
        for (let g = 0; g < _catalog.length; ++g) {
            const grp = _catalog[g];
            const page = grp[0], pageLabel = grp[1], items = grp[2];
            for (let i = 0; i < items.length; ++i) {
                const it = items[i];
                const e = { id: it[0], page: page, pageLabel: pageLabel, title: it[1], subtitle: it[2], keywords: it[3], icon: it[4] };
                byId[e.id] = e;
                reqs.push({ id: e.id, primary: e.title, secondary: e.subtitle, keywords: e.keywords + " " + pageLabel });
            }
        }
        _reqCache = reqs;
        _byIdCache = byId;
    }

    function _foldSimple(str) {
        return String(str || "")
            .normalize("NFD")
            .replace(/[\u0300-\u036f]/g, "")
            .replace(/[đĐ]/g, "d")
            .toLowerCase();
    }

    function _tokens(query) {
        const clean = _foldSimple(query).replace(/[-_./]+/g, " ").trim();
        if (clean === "") return [];
        return clean.split(/\s+/);
    }

    function rankAsync(channel, query, limit, cb) {
        const q = String(query || "").trim();
        if (q === "") {
            SearchService.cancel(channel);
            if (cb) cb([]);
            return;
        }
        _ensureCache();
        SearchService.rank(channel, q, _reqCache, limit || 0, function(hits) {
            const out = [];
            for (let i = 0; i < hits.length; ++i) {
                const h = hits[i];
                const e = _byIdCache[h.id];
                if (!e) continue;
                out.push({
                    id: e.id,
                    page: e.page,
                    pageLabel: e.pageLabel,
                    title: e.title,
                    subtitle: e.subtitle,
                    icon: e.icon,
                    score: h.score,
                    highlightRanges: h.ranges || []
                });
            }
            if (cb) cb(out);
        });
    }

    function updateIslandSearch(query) {
        const q = String(query || "").trim();
        if (q === "") {
            SearchService.cancel("island-settings");
            islandSettingsHits = [];
            return;
        }
        rankAsync("island-settings", q, 4, function(hits) {
            root.islandSettingsHits = hits;
        });
    }

    function updateSettingsSearch(query, onReady) {
        const q = String(query || "").trim();
        lastSettingsQuery = q;
        if (q === "") {
            SearchService.cancel("settings-view");
            matchedPages = {};
            matchedTitles = {};
            searchRevision += 1;
            if (onReady) onReady([]);
            return;
        }
        rankAsync("settings-view", q, 0, function(hits) {
            const pages = {};
            const titles = {};
            for (let i = 0; i < hits.length; ++i) {
                const h = hits[i];
                if (pages[h.page] === undefined || h.score > pages[h.page]) {
                    pages[h.page] = h.score;
                }
                titles[String(h.title || "").toLowerCase()] = true;
            }
            root.matchedPages = pages;
            root.matchedTitles = titles;
            root.searchRevision += 1;
            if (onReady) onReady(hits);
        });
    }


    function pageHasMatch(pageKey, query) {
        const q = String(query || "").trim();
        if (q === "") return true;
        // Touch searchRevision so QML bindings re-evaluate when Rust hits arrive
        const _rev = searchRevision;
        if (_rev >= 0 && q === lastSettingsQuery) {
            return matchedPages[pageKey] !== undefined;
        }
        return false;
    }

    function matchesText(query, title, subtitle, extraKeywords) {
        const q = String(query || "").trim();
        if (q === "") return true;
        const _rev = searchRevision;
        if (_rev >= 0 && q === lastSettingsQuery && matchedTitles[String(title || "").toLowerCase()]) {
            return true;
        }
        const tokens = _tokens(q);
        if (tokens.length === 0) return true;
        const raw = _foldSimple((title || "") + " " + (subtitle || "") + " " + (extraKeywords || ""));
        const spaced = raw.replace(/[-_./]+/g, " ");
        const compact = raw.replace(/[^a-z0-9]+/g, "");
        for (let i = 0; i < tokens.length; ++i) {
            if (spaced.indexOf(tokens[i]) === -1 && compact.indexOf(tokens[i]) === -1) return false;
        }
        return true;
    }
}
