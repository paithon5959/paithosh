import QtQuick
import Quickshell
import "pq.js" as PQ

Scope {
    id: svc

    required property var api
    required property string moduleId
    required property string moduleDir

    property bool running: true
    property bool allowBackground: false
    property bool decayEnabled: true
    property bool viewOpen: false
    property bool loaded: false
    property int tickCounter: 0
    property string lastSavedText: "Not saved yet"

    // Smoothed score velocity (points per second)
    property int scorePerSec: 0
    property real _lastScoreSample: 0

    // In-game Day & Hour clock driving Adventure / Rest / Action phase
    property int day: 1
    property int hour: 6
    readonly property string currentPhase: hour < 8 ? "Adventure" : (hour < 16 ? "Rest" : "Action")

    // Hidden internal fatigue / decay stat (0..100; higher = slower score & mult drain)
    property real _fatigue: 12.0
    property real adventureWeight: 0.33
    property real restWeight: 0.34
    property real actionWeight: 0.33

    property var hero: PQ.createHero()
    property var mapZones: PQ.MAP_ZONES
    property string prevZoneId: "town"
    property var controlPoints: [
        { x: 0.28, y: 0.38 },
        { x: 0.65, y: 0.72 }
    ]

    readonly property bool shouldTick: svc.running && (svc.viewOpen || svc.allowBackground)

    function addLog(h, msg) {
        var next = (h.logs || []).slice(0, 7);
        next.unshift(msg);
        h.logs = next;
    }

    function recalcHighScore(h) {
        if (h.score > (h.highScore || 0)) h.highScore = h.score;
    }

    function zoneById(id) {
        for (var i = 0; i < svc.mapZones.length; i++) {
            if (svc.mapZones[i].id === id) return svc.mapZones[i];
        }
        return svc.mapZones[0];
    }

    function moveHeroToZone(h, zoneId) {
        var target = zoneById(zoneId);
        if (!target) return;
        if (h.zoneId !== target.id) svc.prevZoneId = h.zoneId;
        h.zoneId = target.id;
        h.heroCol = target.col;
        h.heroRow = target.row;
    }

    function updateSplitPill() {
        if (!svc.api || !svc.api.setSplitPill || !svc.api.clearSplitPill) return;
        if (svc.allowBackground && svc.running) {
            svc.api.setSplitPill("shell-quest", {
                icon: "shell-quest",
                text: PQ.formatScore(svc.hero.score),
                tone: "accent",
                onClick: function() {
                    if (svc.api && svc.api.openModule) svc.api.openModule("shell-quest");
                }
            });
        } else {
            svc.api.clearSplitPill("shell-quest");
        }
    }

    function saveState() {
        if (!svc.api || !svc.api.writeConfig) return;
        var payload = {
            version: 1,
            allowBackground: svc.allowBackground,
            decayEnabled: svc.decayEnabled,
            running: svc.running,
            hero: svc.hero,
            mapZones: svc.mapZones,
            prevZoneId: svc.prevZoneId,
            controlPoints: svc.controlPoints,
            _fatigue: svc._fatigue,
            day: svc.day,
            hour: svc.hour,
            adventureWeight: svc.adventureWeight,
            restWeight: svc.restWeight,
            actionWeight: svc.actionWeight,
            savedAt: Date.now()
        };
        svc.api.writeConfig("shell-quest", payload, function(ok) {
            svc.lastSavedText = ok ? "Saved just now" : "Save failed";
        });
    }

    function loadState() {
        if (!svc.api || !svc.api.readConfig) {
            svc.loaded = true;
            return;
        }
        svc.api.readConfig("shell-quest", {}, function(cfg, ok) {
            if (ok && cfg && typeof cfg === "object") {
                if (typeof cfg.allowBackground === "boolean") svc.allowBackground = cfg.allowBackground;
                if (typeof cfg.decayEnabled === "boolean") svc.decayEnabled = cfg.decayEnabled;
                if (typeof cfg.running === "boolean") svc.running = cfg.running;
                if (cfg.hero && typeof cfg.hero === "object" && cfg.hero.name) {
                    var base = PQ.createHero();
                    svc.hero = Object.assign(base, cfg.hero);
                }
                if (Array.isArray(cfg.mapZones) && cfg.mapZones.length === PQ.MAP_ZONES.length) {
                    svc.mapZones = cfg.mapZones;
                }
                if (typeof cfg.prevZoneId === "string" && cfg.prevZoneId !== "") {
                    svc.prevZoneId = cfg.prevZoneId;
                }
                if (Array.isArray(cfg.controlPoints) && cfg.controlPoints.length > 0) {
                    svc.controlPoints = cfg.controlPoints;
                }
                if (typeof cfg._fatigue === "number") svc._fatigue = Math.max(0, Math.min(100, cfg._fatigue));
                if (typeof cfg.day === "number") svc.day = Math.max(1, Math.floor(cfg.day));
                if (typeof cfg.hour === "number") svc.hour = ((Math.floor(cfg.hour) % 24) + 24) % 24;
                if (typeof cfg.adventureWeight === "number") svc.adventureWeight = cfg.adventureWeight;
                if (typeof cfg.restWeight === "number") svc.restWeight = cfg.restWeight;
                if (typeof cfg.actionWeight === "number") svc.actionWeight = cfg.actionWeight;
                if (cfg.savedAt) svc.lastSavedText = "Loaded saved state";
            }
            svc.loaded = true;
            svc.updateSplitPill();
        });
    }

    function setAllowBackground(enabled) {
        svc.allowBackground = !!enabled;
        svc.updateSplitPill();
        svc.saveState();
    }

    function setDecayEnabled(enabled) {
        svc.decayEnabled = !!enabled;
        svc.saveState();
    }

    function setRunning(val) {
        svc.running = !!val;
        svc.updateSplitPill();
        svc.saveState();
    }

    function regenerateMap() {
        svc.mapZones = PQ.generateMapZones();
        var cur = zoneById(svc.hero.zoneId);
        var h = Object.assign({}, svc.hero);
        h.heroCol = cur.col;
        h.heroRow = cur.row;
        svc.hero = h;
        svc.saveState();
    }

    function rerollHero() {
        var prevHigh = svc.hero.highScore || 0;
        var h = PQ.createHero();
        h.highScore = prevHigh;
        svc.hero = h;
        svc.prevZoneId = "town";
        svc.saveState();
        svc.updateSplitPill();
    }

    function resetAllData() {
        svc.hero = PQ.createHero();
        svc.mapZones = PQ.MAP_ZONES;
        svc.prevZoneId = "town";
        svc._fatigue = 12.0;
        svc.day = 1;
        svc.hour = 6;
        svc.adventureWeight = 0.33;
        svc.restWeight = 0.34;
        svc.actionWeight = 0.33;
        svc.controlPoints = [
            { x: 0.28, y: 0.38 },
            { x: 0.65, y: 0.72 }
        ];
        svc.saveState();
        svc.updateSplitPill();
    }

    function applyCurveBalance(advW, restW, actW, qualityAcc) {
        var total = Math.max(0.01, advW + restW + actW);
        svc.adventureWeight = Number((advW / total).toFixed(3));
        svc.restWeight = Number((restW / total).toFixed(3));
        svc.actionWeight = Number((actW / total).toFixed(3));

        // Update hero multiplier softly toward a sustainable target instead of stacking infinitely
        var targetFloor = 1.0 + (svc.hero.shop.lens || 0) * 0.15 + (qualityAcc / 100) * 1.25;
        var h = Object.assign({}, svc.hero);
        if (h.multiplier > targetFloor + 2.0) {
            h.multiplier = Number((targetFloor + 2.0).toFixed(2));
        } else if (qualityAcc >= 80 && h.multiplier < targetFloor) {
            h.multiplier = Number(Math.min(targetFloor, h.multiplier + 0.15).toFixed(2));
        }
        svc.hero = h;
        // Fatigue is no longer wiped on click — Rest must occur over real ticks/hours.
        svc.saveState();
    }

    function setSkillFocus(skillId) {
        var h = Object.assign({}, svc.hero);
        h.activeSkill = skillId;
        if (skillId === "mining") moveHeroToZone(h, "mine");
        else if (skillId === "forging") moveHeroToZone(h, "forge");
        else if (skillId === "hunting") moveHeroToZone(h, "forest");
        svc.hero = h;
        svc.saveState();
    }

    function buyUpgrade(item) {
        var count = svc.hero.shop[item.id] || 0;
        var cost = PQ.itemCost(item, count);
        if (svc.hero.gold < cost) return;

        var h = Object.assign({}, svc.hero);
        h.gold -= cost;
        var shopCopy = Object.assign({}, h.shop);
        shopCopy[item.id] = count + 1;
        h.shop = shopCopy;

        if (item.effect === "mult") {
            h.multiplier = Number((h.multiplier + 0.15).toFixed(2));
        }
        var gain = Math.round(4500 * h.multiplier);
        h.score += gain;
        recalcHighScore(h);
        moveHeroToZone(h, "town");
        addLog(h, "Bought " + item.name + " Lv." + (count + 1) + " • +" + PQ.formatScore(gain));
        svc.hero = h;
        svc.saveState();
        svc.updateSplitPill();
    }

    function trainSkill(h, skillId, baseXp) {
        var nextSkills = [];
        for (var i = 0; i < h.skills.length; i++) {
            var sk = Object.assign({}, h.skills[i]);
            if (sk.id === skillId) {
                var bonus = 1.0;
                if (skillId === "mining") bonus += (h.shop.pickaxe || 0) * 0.25;
                if (skillId === "forging") bonus += (h.shop.anvil || 0) * 0.25;
                if (skillId === "hunting") bonus += (h.shop.bow || 0) * 0.25;
                sk.xp += Math.round(baseXp * bonus);
                h.score += Math.round(PQ.randInt(180, 420) * h.multiplier * bonus);
                if (sk.xp >= sk.xpNeeded) {
                    sk.level += 1;
                    sk.xp -= sk.xpNeeded;
                    sk.xpNeeded = Math.round(sk.xpNeeded * 1.3);
                    h.multiplier = Number((h.multiplier + 0.10).toFixed(2));
                    h.score += Math.round(9500 * h.multiplier);
                    addLog(h, sk.name + " Lv." + sk.level + " • +0.10x mult");
                }
            }
            nextSkills.push(sk);
        }
        h.skills = nextSkills;
    }

    function tick() {
        var h = Object.assign({}, svc.hero);
        svc.tickCounter += 1;

        // Advance in-game clock (+1h every 4 ticks)
        if (svc.tickCounter % 4 === 0) {
            svc.hour += 1;
            if (svc.hour >= 24) {
                svc.hour = 0;
                svc.day += 1;
                addLog(h, "Day " + svc.day + " dawned.");
            }
        }

        // Hidden fatigue / decay model driven by curve balance + current Day/Hour phase
        var phaseAdv = svc.currentPhase === "Adventure" ? 0.35 : 0.0;
        var phaseRest = svc.currentPhase === "Rest" ? 0.55 : 0.0;
        var phaseAct = svc.currentPhase === "Action" ? 0.45 : 0.0;

        var effAdv = svc.adventureWeight + phaseAdv;
        var effRest = svc.restWeight + phaseRest;
        var effAct = svc.actionWeight + phaseAct;

        var load = effAct * 1.9 + effAdv * 0.35 - effRest * 2.1;
        svc._fatigue = Math.max(0, Math.min(100, svc._fatigue + load * 0.85));
        var fatigueFactor = Math.max(0.35, 1.0 - (svc._fatigue / 135));

        if (svc.tickCounter % 8 === 0) {
            // Adventure boosts/stabilizes accuracy; neglecting Adventure lets it drift down
            var advDelta = (effAdv - 0.32) * 12 - (svc._fatigue > 60 ? 2 : 0);
            h.accuracy = Math.max(35, Math.min(100, Math.round(h.accuracy + advDelta)));
        }

        if (svc.decayEnabled && svc.tickCounter % 10 === 0) {
            var multDrain = svc._fatigue > 65 ? 0.04 : (svc._fatigue > 35 ? 0.02 : 0.01);
            if (h.multiplier > 1.0) {
                h.multiplier = Number(Math.max(1.0, h.multiplier - multDrain).toFixed(2));
            }
            if (svc._fatigue > 70) {
                var scoreDrain = Math.round(svc._fatigue * 14);
                h.score = Math.max(0, h.score - scoreDrain);
                if (svc.tickCounter % 30 === 0) {
                    addLog(h, "Exhausted • pace slowed (rebalance Rest on curve)");
                }
            }
        }

        h.actionProgress += Math.round(PQ.randInt(15, 25) * (0.7 + svc.actionWeight * 1.1) * fatigueFactor);
        trainSkill(h, h.activeSkill, Math.max(2, Math.round(PQ.randInt(7, 12) * fatigueFactor)));

        if (h.actionProgress >= h.actionTarget) {
            h.actionProgress = 0;

            if (h.encumbrance >= h.maxEncumbrance) {
                moveHeroToZone(h, "town");
                var earned = Math.round(PQ.randInt(18, 36) * h.level * (1 + (h.shop.pickaxe || 0) * 0.15));
                h.gold += earned;
                h.encumbrance = 0;
                var salePts = Math.round(3200 * h.multiplier);
                h.score += salePts;
                h.actionText = "Sold loot to /dev/null merchant";
                addLog(h, "Sold loot for " + earned + "g • +" + PQ.formatScore(salePts));

                if (h.gold >= 40 * h.level) {
                    var upgrade = PQ.pick(PQ.GEAR_TIERS);
                    var cost = 40 * h.level;
                    h.gold -= cost;
                    if (upgrade.slot === "Weapon") h.weapon = upgrade.name;
                    else h.armor = upgrade.name;
                    addLog(h, "Equipped " + upgrade.name + " (-" + cost + "g)");
                }
            } else {
                var monster = PQ.pick(PQ.MONSTERS);
                // Low accuracy reduces action success rate!
                var successChance = Math.max(0.30, Math.min(1.0, h.accuracy / 100));
                if (Math.random() > successChance) {
                    h.actionText = "Missed " + monster + " (low accuracy)";
                    addLog(h, "Action failed vs " + monster + " • acc " + h.accuracy + "%");
                } else {
                    var loot = PQ.pick(PQ.LOOT);
                    var xpGain = PQ.randInt(20, 34);
                    var actionBoost = 0.75 + svc.actionWeight * 1.45;
                    var pts = Math.round(xpGain * 95 * h.multiplier * actionBoost * (1 + (h.shop.anvil || 0) * 0.25));
                    h.xp += xpGain;
                    h.score += pts;
                    h.questProgress += PQ.randInt(18, 30);
                    h.encumbrance += 1;
                    h.actionText = "Executing " + monster + "...";

                    if (h.questProgress > 75) moveHeroToZone(h, "boss");
                    else if (h.encumbrance % 2 === 0) moveHeroToZone(h, "dungeon");
                    else if (h.activeSkill === "mining") moveHeroToZone(h, "mine");
                    else if (h.activeSkill === "forging") moveHeroToZone(h, "forge");
                    else moveHeroToZone(h, "forest");

                    addLog(h, "Slayed " + monster + " • +" + pts.toLocaleString() + " • " + loot);

                    if (h.questProgress >= h.questTarget) {
                        var bonus = PQ.randInt(35, 65);
                        var qPts = Math.round(bonus * 420 * h.multiplier);
                        h.xp += bonus;
                        h.score += qPts;
                        addLog(h, "Quest done: " + h.questName + " • +" + qPts.toLocaleString());
                        h.questName = PQ.pick(PQ.QUESTS);
                        h.questProgress = 0;
                    }

                    if (h.xp >= h.xpNeeded) {
                        h.level += 1;
                        h.xp -= h.xpNeeded;
                        h.xpNeeded = Math.round(h.xpNeeded * 1.35);
                        h.str += PQ.randInt(1, 3);
                        h.dex += PQ.randInt(1, 3);
                        h.intStat += PQ.randInt(1, 3);
                        h.multiplier = Number((h.multiplier + 0.08).toFixed(2));
                        h.score += Math.round(15000 * h.multiplier);
                        addLog(h, "Level up • Lv." + h.level + " • +0.08x mult");
                    }
                }
            }
        }

        recalcHighScore(h);
        var instantRate = (h.score - svc._lastScoreSample) / 0.42;
        svc.scorePerSec = Math.round(svc.scorePerSec * 0.7 + instantRate * 0.3);
        svc._lastScoreSample = h.score;
        svc.hero = h;

        if (svc.allowBackground) svc.updateSplitPill();
        if (svc.tickCounter % 24 === 0) svc.saveState();
    }

    Timer {
        interval: 420
        repeat: true
        running: svc.loaded && svc.shouldTick
        onTriggered: svc.tick()
    }

    Component.onCompleted: svc.loadState()
    Component.onDestruction: {
        svc.saveState();
        if (svc.api && svc.api.clearSplitPill) svc.api.clearSplitPill("shell-quest");
    }
}
