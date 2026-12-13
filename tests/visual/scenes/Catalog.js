.pragma library
.import "01_island_core.js" as S01
.import "02_island_slots.js" as S02
.import "03_liquid_splits.js" as S03
.import "04_popovers.js" as S04
.import "05_settings.js" as S05
.import "06_island_apps.js" as S06
.import "07_overlays_lock.js" as S07
.import "08_theme_bg.js" as S08
.import "09_modules.js" as S09
.import "10_micro_widgets.js" as S10
.import "11_hypr_compositor.js" as S11
.import "12_qa_matrix.js" as S12
.import "13_wlroots_compositor.js" as S13
.import "14_design_system_api.js" as S14

var _RAW_SUITES = [
    S01.SUITE,
    S02.SUITE,
    S03.SUITE,
    S04.SUITE,
    S05.SUITE,
    S06.SUITE,
    S07.SUITE,
    S08.SUITE,
    S09.SUITE,
    S10.SUITE,
    S11.SUITE,
    S12.SUITE,
    S13.SUITE,
    S14.SUITE
];

var SUITES = [];
var ALL_SCENES = [];
var TOTAL_SCENES = 0;
var TOTAL_STEPS = 0;

for (var i = 0; i < _RAW_SUITES.length; ++i) {
    var s = _RAW_SUITES[i];
    var scenes = s.scenes || [];
    for (var j = 0; j < scenes.length; ++j) {
        scenes[j].suiteId = s.id;
        scenes[j].suiteTitle = s.title;
        scenes[j].compositors = s.compositors || null;
        ALL_SCENES.push(scenes[j]);
        TOTAL_SCENES += 1;
        TOTAL_STEPS += (scenes[j].steps ? scenes[j].steps.length : 0);
    }
    SUITES.push(s);
}

function matchesCompositor(item, compId) {
    if (!item || !item.compositors || item.compositors.length === 0) return true;
    var target = (compId || "hyprland").toLowerCase();
    for (var i = 0; i < item.compositors.length; ++i) {
        var c = String(item.compositors[i] || "").toLowerCase();
        if (c === target) return true;
        if (c === "wlroots" && (target === "labwc" || target === "mangowm")) return true;
    }
    return false;
}

function findScene(sceneId) {
    for (var i = 0; i < ALL_SCENES.length; ++i) {
        if (ALL_SCENES[i].id === sceneId) return ALL_SCENES[i];
    }
    return null;
}
