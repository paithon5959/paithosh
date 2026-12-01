pragma Singleton
import QtQuick
import Quickshell

Singleton {
    id: root

    property var islandAppHits: []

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
            { id: "paithosh-software", name: "Software", category: "System", keywords: "software store apps modules flatpak install remove packages paithosh", iconName: "", fallbackSvg: "download", islandApp: "software" }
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

    function allApps(category, includeBuiltins) {
        const catFilter = category || "All";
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
        return out;
    }

    function rankApps(channel, query, category, includeBuiltins, limit, cb) {
        const q = String(query || "").trim();
        const catalog = allApps(category, includeBuiltins);
        if (q === "") {
            SearchService.cancel(channel);
            const slice = (typeof limit === "number" && limit > 0) ? catalog.slice(0, limit) : catalog.slice(0, 24);
            if (cb) cb(slice);
            return;
        }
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
        SearchService.rank(channel, q, reqItems, limit || 24, function(hits) {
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
        rankApps("island-apps", q, "All", q !== "", 4, function(hits) {
            root.islandAppHits = hits;
        });
    }

    function searchAllApps(query, limit) {
        const q = String(query || "").trim();
        const max = limit || 4;
        if (q === "") return allApps("All", false).slice(0, max);
        return islandAppHits.slice(0, max);
    }

    function openApp(appItem, shellState) {
        if (!appItem) return;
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

    function searchApps(query, category) {
        const q = String(query || "").trim().toLowerCase();
        const catalog = allApps(category, false);
        if (q === "") return catalog.slice(0, 24);
        const out = [];
        for (let i = 0; i < catalog.length; ++i) {
            const e = catalog[i];
            const hay = (e.name + " " + (e.genericName || "") + " " + (e.comment || "") + " " + e.category).toLowerCase();
            if (hay.indexOf(q) !== -1) {
                out.push(e);
                if (out.length >= 24) break;
            }
        }
        return out;
    }

    function launchApp(appItem) {
        if (!appItem) return;
        if (appItem.entry && typeof appItem.entry.execute === "function") {
            appItem.entry.execute();
        } else if (appItem.cmd) {
            launchCommand(appItem.cmd);
        }
    }

    function launchCommand(cmdArray) {
        if (Array.isArray(cmdArray)) {
            Quickshell.execDetached(cmdArray);
        } else if (typeof cmdArray === "string" && cmdArray !== "") {
            Quickshell.execDetached(["sh", "-c", cmdArray]);
        }
    }

    function openExternalFiles() {
        Quickshell.execDetached(["sh", "-c", "command -v dolphin >/dev/null && dolphin || xdg-open \"$HOME\""]);
    }

    function openExternalSettings() {
        Quickshell.execDetached(["sh", "-c", "command -v systemsettings >/dev/null && systemsettings || notify-send 'Paithosh' 'Settings app external launcher'"]);
    }

    function searchWeb(query) {
        Quickshell.execDetached(["xdg-open", "https://duckduckgo.com/?q=" + encodeURIComponent(query)]);
    }
}
