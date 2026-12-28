pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property var islandAppHits: []
    property string islandSearchQuery: ""
    property var _catalogCache: ({})
    property var _reqCache: ({})
    property int _cacheRevision: 0

    function _invalidateCache() {
        _catalogCache = ({});
        _reqCache = ({});
        _cacheRevision += 1;
    }

    Connections {
        target: DesktopEntries.applications
        function onValuesChanged() { root._invalidateCache(); }
    }

    Connections {
        target: ModuleService
        function onRevisionChanged() { root._invalidateCache(); }
    }

    function mapCategory(cats) {
        if (!cats || cats.length === 0) return "System";
        for (let i = 0; i < cats.length; ++i) {
            const c = String(cats[i]).toLowerCase();
            if (c.indexOf("game") !== -1) return "Games";
            if (c.indexOf("development") !== -1 || c.indexOf("ide") !== -1) return "Dev";
            if (c.indexOf("audio") !== -1 || c.indexOf("video") !== -1 || c.indexOf("music") !== -1) return "Media";
        }
        return "System";
    }

    function iconForCategory(cat, appId) {
        const id = String(appId || "").toLowerCase();
        if (id.indexOf("kitty") !== -1 || id.indexOf("terminal") !== -1 || id.indexOf("konsole") !== -1) return "terminal";
        if (id.indexOf("dolphin") !== -1 || id.indexOf("files") !== -1 || id.indexOf("thunar") !== -1) return "folder";
        if (id.indexOf("settings") !== -1 || id.indexOf("systemsettings") !== -1) return "settings";
        if (cat === "Media") return "music";
        if (cat === "Dev") return "terminal";
        return "settings";
    }

    function builtinApps(category) {
        void ModuleService.revision;
        const catFilter = category || "All";
        const builtins = [
            { id: "paithosh-files", name: "Files", category: "System", keywords: "file manager folder explorer paithosh", iconName: "", fallbackSvg: "folder", islandApp: "files" },
            { id: "paithosh-settings", name: "Settings", category: "System", keywords: "preferences control panel config paithosh", iconName: "", fallbackSvg: "settings", islandApp: "settings" },
            { id: "paithosh-software", name: "Software", category: "System", keywords: "software store apps modules flatpak install remove packages paithosh", iconName: "", fallbackSvg: "packages", islandApp: "software" }
        ];
        const mods = ModuleService.installedModules || [];
        for (let i = 0; i < mods.length; ++i) {
            const m = mods[i];
            if (!m || !m.entryView || m.entryView === "") continue;
            builtins.push({
                id: "paithosh-mod-" + m.id,
                name: m.name || m.id,
                category: m.category || "System",
                keywords: (m.keywords || "") + " module paithosh",
                iconName: "",
                fallbackSvg: m.icon || "layers",
                islandApp: m.id
            });
        }
        if (catFilter === "All") return builtins;
        return builtins.filter(function(b) { return b.category === catFilter; });
    }

    property var recentAppIds: []

    function recordLaunch(appId) {
        if (!appId) return;
        const key = String(appId).split("#")[0];
        const next = [key];
        for (let i = 0; i < recentAppIds.length; ++i) {
            if (recentAppIds[i] !== key) next.push(recentAppIds[i]);
        }
        if (next.length > 12) next.length = 12;
        recentAppIds = next;
        _invalidateCache();
    }

    function allApps(category, includeBuiltins) {
        void _cacheRevision;
        const catFilter = category || "All";
        const key = catFilter + "|" + (includeBuiltins ? "1" : "0");
        if (_catalogCache[key]) return _catalogCache[key];
        const out = includeBuiltins ? builtinApps(catFilter).slice() : [];
        const entries = DesktopEntries.applications ? DesktopEntries.applications.values : [];
        if (entries) {
            for (let i = 0; i < entries.length; ++i) {
                const e = entries[i];
                if (!e || e.noDisplay || !e.name) continue;
                const cat = mapCategory(e.categories);
                if (catFilter !== "All" && cat !== catFilter) continue;
                out.push({
                    id: String(e.id || e.name) + "#" + i,
                    name: e.name,
                    genericName: e.genericName || "",
                    comment: e.comment || "",
                    category: cat,
                    iconName: e.icon || "",
                    fallbackSvg: iconForCategory(cat, e.id),
                    entry: e
                });
            }
        }
        if (recentAppIds.length > 0) {
            const rankMap = {};
            for (let r = 0; r < recentAppIds.length; ++r) {
                rankMap[recentAppIds[r]] = r;
            }
            out.sort(function(a, b) {
                const aBuiltin = Boolean(a.islandApp);
                const bBuiltin = Boolean(b.islandApp);
                if (aBuiltin !== bBuiltin) return aBuiltin ? -1 : 1;
                if (aBuiltin && bBuiltin) return 0;
                const ka = String(a.id || "").split("#")[0];
                const kb = String(b.id || "").split("#")[0];
                const ra = rankMap.hasOwnProperty(ka) ? rankMap[ka] : 9999;
                const rb = rankMap.hasOwnProperty(kb) ? rankMap[kb] : 9999;
                return ra - rb;
            });
        }
        _catalogCache[key] = out;
        return out;
    }

    function _getReqBundle(category, includeBuiltins) {
        const catFilter = category || "All";
        const key = catFilter + "|" + (includeBuiltins ? "1" : "0");
        if (_reqCache[key]) return _reqCache[key];
        const catalog = allApps(catFilter, includeBuiltins);
        const byId = {};
        const reqItems = [];
        for (let i = 0; i < catalog.length; ++i) {
            const it = catalog[i];
            byId[it.id] = it;
            reqItems.push({
                id: it.id,
                primary: it.name || "",
                secondary: it.genericName || it.comment || "",
                keywords: (it.keywords || "") + " " + (it.category || "") + " " + (it.comment || "")
            });
        }
        const bundle = { byId: byId, reqItems: reqItems };
        _reqCache[key] = bundle;
        return bundle;
    }

    function quickMatchSync(query, limit) {
        const q = String(query || "").trim().toLowerCase();
        if (q === "") return [];
        const catalog = allApps("All", true);
        const prefix = [];
        const contains = [];
        for (let i = 0; i < catalog.length; ++i) {
            const it = catalog[i];
            const nameLow = String(it.name || "").toLowerCase();
            if (nameLow.startsWith(q)) {
                prefix.push(it);
            } else if (nameLow.indexOf(q) !== -1 || String(it.keywords || "").toLowerCase().indexOf(q) !== -1) {
                contains.push(it);
            }
        }
        const merged = prefix.concat(contains);
        const maxN = (typeof limit === "number" && limit > 0) ? limit : 4;
        return merged.slice(0, maxN);
    }

    function rankApps(channel, query, category, includeBuiltins, limit, cb) {
        const q = String(query || "").trim();
        if (q === "") {
            SearchService.cancel(channel);
            const catalog = allApps(category, includeBuiltins);
            const slice = (typeof limit === "number" && limit > 0) ? catalog.slice(0, limit) : catalog.slice(0, 24);
            if (cb) cb(slice);
            return;
        }
        const bundle = _getReqBundle(category, includeBuiltins);
        const byId = bundle.byId;
        SearchService.rank(channel, q, bundle.reqItems, limit || 24, function(hits) {
            const ranked = [];
            for (let i = 0; i < hits.length; ++i) {
                const h = hits[i];
                const base = byId[h.id];
                if (!base) continue;
                ranked.push({
                    id: base.id,
                    name: base.name,
                    category: base.category,
                    iconName: base.iconName,
                    fallbackSvg: base.fallbackSvg,
                    islandApp: base.islandApp || "",
                    entry: base.entry || null,
                    score: h.score,
                    highlightRanges: h.ranges || []
                });
            }
            if (cb) cb(ranked);
        });
    }

    function updateIslandSearch(query) {
        const q = String(query || "").trim();
        root.islandSearchQuery = q;
        if (q === "") {
            SearchService.cancel("island-apps");
            root.islandAppHits = [];
            return;
        }
        rankApps("island-apps", q, "All", true, 4, function(hits) {
            if (root.islandSearchQuery !== q) return;
            root.islandAppHits = hits;
        });
    }

    function openApp(appItem, shellState) {
        if (!appItem) return;
        recordLaunch(appItem.id);
        if (appItem.islandApp && shellState) {
            if (appItem.islandApp === "settings") {
                shellState.settingsSpotlight = "";
                shellState.settingsPage = "home";
            }
            shellState.openIslandApp(appItem.islandApp, null);
            return;
        }
        if (shellState) shellState.closePopovers();
        launchApp(appItem);
    }

    // Legacy signature kept for shell.qml caller passing ("", "All"); query is intentionally ignored.
    function searchApps(query, category) {
        return allApps(category, false).slice(0, 24);
    }

    function launchApp(appItem) {
        if (!appItem) return;
        recordLaunch(appItem.id);
        if (appItem.entry && typeof appItem.entry.execute === "function") {
            appItem.entry.execute();
        }
    }

    function openExternalFiles() {
        Quickshell.execDetached(["sh", "-c", "command -v dolphin >/dev/null && dolphin || xdg-open \"$HOME\""]);
    }

    function openExternalSettings() {
        Quickshell.execDetached(["sh", "-c", "command -v systemsettings >/dev/null && systemsettings || notify-send 'Paithosh' 'Settings app external launcher'"]);
    }

    function openUrl(url) {
        Quickshell.execDetached(["xdg-open", url]);
        const browsers = ["firefox", "google-chrome", "chromium", "brave", "zen", "vivaldi", "librewolf", "floorp", "microsoft-edge", "opera", "epiphany"];
        for (let i = 0; i < browsers.length; ++i) {
            if (CompositorService.focusWindowByApp(browsers[i], browsers[i], "")) break;
        }
    }

    function searchWeb(query) {
        openUrl("https://www.google.com/search?q=" + encodeURIComponent(query));
    }

    property var _pendingPathShellState: null

    Process {
        id: resolvePathProc
        stdout: StdioCollector {
            onStreamFinished: {
                const resolved = text.trim() || FileService.homeDir;
                FileService.pendingOpenPath = resolved;
                if (root._pendingPathShellState) {
                    root._pendingPathShellState.openIslandApp("files", null);
                    root._pendingPathShellState = null;
                }
            }
        }
    }

    function openPath(rawPath, shellState) {
        const p = (rawPath || "").trim();
        const rel = p.startsWith("/") ? p.slice(1) : p;
        if (!shellState) {
            openExternalFiles();
            return;
        }
        if (rel === "") {
            FileService.pendingOpenPath = FileService.homeDir;
            shellState.openIslandApp("files", null);
            return;
        }
        root._pendingPathShellState = shellState;
        const script =
            "if [ -e \"$1\" ]; then printf '%s' \"$1\"; " +
            "elif [ -e \"$HOME/$2\" ]; then printf '%s' \"$HOME/$2\"; " +
            "else cap=\"$(printf '%s' \"$2\" | sed 's/^./\\U&/')\"; " +
            "  if [ -e \"$HOME/$cap\" ]; then printf '%s' \"$HOME/$cap\"; else printf '%s' \"$HOME\"; fi; " +
            "fi";
        if (resolvePathProc.running) resolvePathProc.running = false;
        resolvePathProc.command = ["sh", "-c", script, "_", p, rel];
        resolvePathProc.running = true;
    }
}
