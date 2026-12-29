.pragma library

var RACES = ["Arch User", "Kernel Elf", "Docker Gnome", "Vim Monk", "Rustacean", "Debian Paladin"];
var CLASSES = ["Sysadmin", "Bug Hunter", "Regex Wizard", "Cron Knight", "Packet Rogue", "Shell Bard"];
var NAMES = ["sudo", "grep", "awk", "sed", "tmux", "chmod", "rsync", "patch", "cargo", "pipe"];

var MONSTERS = [
    "Wild Segfault",
    "Rogue Zombie Process",
    "Memory Leak Slime",
    "Recursive Bash Goblin",
    "Unclosed Quote Mimic",
    "Merge Conflict Hydra",
    "Corrupted Lockfile",
    "Out-Of-Memory Golem",
    "YAML Indentation Fiend",
    "Deprecated Dependency"
];

var LOOT = [
    "Rusty Semicolon",
    "Spare Keycap",
    "Torn Manpage",
    "Glowing Dotfile",
    "Orphaned PID",
    "Compressed Tarball",
    "Symlink Shard",
    "Golden Exit Code 0",
    "Vintage USB-A Cable",
    "Cached Thumbnail"
];

var QUESTS = [
    "Defragment the /tmp dungeon",
    "Exterminate stray node_modules",
    "Negotiate peace with systemd",
    "Recover the lost stash@{0}",
    "Pacify the haunted cron job",
    "Seal the open port 8080",
    "Translate an ancient Perl scroll",
    "Cleanse the cursed Makefile"
];

var GEAR_TIERS = [
    { name: "Rubber Duck Wand", slot: "Weapon" },
    { name: "Mechanical Dagger", slot: "Weapon" },
    { name: "Blazing Keyboard", slot: "Weapon" },
    { name: "Sudoers Halberd", slot: "Weapon" },
    { name: "Hoodie of Focus", slot: "Armor" },
    { name: "Noise-Cancel Helm", slot: "Armor" },
    { name: "Firewall Aegis", slot: "Armor" },
    { name: "Kernel Mail", slot: "Armor" }
];

var SHOP_ITEMS = [
    { id: "pickaxe", name: "Iron Pickaxe", desc: "+25% Mining XP & gold", baseCost: 35, effect: "mining" },
    { id: "anvil", name: "Hot Anvil", desc: "+25% Forging XP & score", baseCost: 45, effect: "forging" },
    { id: "bow", name: "Fiber Bow", desc: "+25% Hunting XP & loot", baseCost: 50, effect: "hunting" },
    { id: "lens", name: "Focus Lens", desc: "+0.15x Score Multiplier", baseCost: 75, effect: "mult" }
];

var MAP_ZONES = [
    { id: "town", label: "Town", shortTag: "TWN", col: 0, row: 0, skill: "" },
    { id: "mine", label: "Iron Mine", shortTag: "MIN", col: 2, row: 0, skill: "mining" },
    { id: "forge", label: "Great Forge", shortTag: "FRG", col: 4, row: 0, skill: "forging" },
    { id: "forest", label: "Cron Woods", shortTag: "WDS", col: 1, row: 2, skill: "hunting" },
    { id: "dungeon", label: "/tmp Crypt", shortTag: "CRY", col: 3, row: 2, skill: "" },
    { id: "boss", label: "Kernel Spire", shortTag: "KRN", col: 4, row: 3, skill: "" }
];

var MAP_EDGES = [
    ["town", "mine"],
    ["mine", "forge"],
    ["town", "forest"],
    ["forest", "dungeon"],
    ["mine", "dungeon"],
    ["dungeon", "boss"]
];

function generateMapZones() {
    var slots = [];
    for (var r = 0; r < 4; r++) {
        for (var c = 0; c < 5; c++) {
            slots.push({ col: c, row: r });
        }
    }
    // Fisher-Yates shuffle slots
    for (var i = slots.length - 1; i > 0; i--) {
        var j = Math.floor(Math.random() * (i + 1));
        var tmp = slots[i];
        slots[i] = slots[j];
        slots[j] = tmp;
    }
    var out = [];
    for (var k = 0; k < MAP_ZONES.length; k++) {
        var base = MAP_ZONES[k];
        var pick = slots[k];
        out.push({
            id: base.id,
            label: base.label,
            shortTag: base.shortTag,
            col: pick.col,
            row: pick.row,
            skill: base.skill
        });
    }
    return out;
}

function formatScore(n) {
    var val = Math.max(0, Math.floor(Number(n || 0)));
    var str = String(val);
    while (str.length < 7) str = "0" + str;
    return str.replace(/\B(?=(\d{3})+(?!\d))/g, ",");
}

// Cubic Bezier curve helper (P0 = (0, 0.15), P3 = (1, 0.85), user bends P1 & P2)
function bezierY(t, p1y, p2y) {
    var u = 1 - t;
    var y0 = 0.15;
    var y3 = 0.85;
    return u * u * u * y0 + 3 * u * u * t * p1y + 3 * u * t * t * p2y + t * t * t * y3;
}

function createCurveTarget() {
    function r(min, max) {
        return Number((min + Math.random() * (max - min)).toFixed(2));
    }
    return {
        p1x: r(0.18, 0.42),
        p1y: r(0.12, 0.90),
        p2x: r(0.58, 0.82),
        p2y: r(0.12, 0.90)
    };
}

function curveAccuracy(userPts, targetPts) {
    if (!userPts || !targetPts) return 0;
    var errSum = 0;
    var samples = 24;
    for (var i = 0; i <= samples; i++) {
        var t = i / samples;
        var uy = bezierY(t, userPts.p1y, userPts.p2y);
        var ty = bezierY(t, targetPts.p1y, targetPts.p2y);
        errSum += Math.abs(uy - ty);
    }
    var avgErr = errSum / (samples + 1);
    var xPenalty = (Math.abs(userPts.p1x - targetPts.p1x) + Math.abs(userPts.p2x - targetPts.p2x)) * 0.25;
    var totalErr = avgErr + xPenalty;
    return Math.max(0, Math.min(100, Math.round((1 - totalErr * 2.1) * 100)));
}

function pick(arr) {
    return arr[Math.floor(Math.random() * arr.length)];
}

function randInt(min, max) {
    return min + Math.floor(Math.random() * (max - min + 1));
}

function createSkills() {
    return [
        { id: "mining", name: "Mining", level: 1, xp: 0, xpNeeded: 60 },
        { id: "forging", name: "Forging", level: 1, xp: 0, xpNeeded: 60 },
        { id: "hunting", name: "Hunting", level: 1, xp: 0, xpNeeded: 60 }
    ];
}

function createShopCounts() {
    return { pickaxe: 0, anvil: 0, bow: 0, lens: 0 };
}

function itemCost(item, count) {
    return Math.round(item.baseCost * Math.pow(1.45, count || 0));
}

function createChallenge(hero) {
    var m = hero.skills[0].level;
    var f = hero.skills[1].level;
    var h = hero.skills[2].level;
    var l = hero.level;
    var g = hero.gold;

    var templates = [
        {
            prompt: "Optimize ore batch: (m * 4) + (f * 2)",
            hint: "Variables: m=" + m + ", f=" + f,
            target: m * 4 + f * 2
        },
        {
            prompt: "Balanced hunt yield: (h * 3) + (l * 5) - f",
            hint: "Variables: h=" + h + ", l=" + l + ", f=" + f,
            target: h * 3 + l * 5 - f
        },
        {
            prompt: "Efficiency ratio: (m + f + h) * l",
            hint: "Variables: m=" + m + ", f=" + f + ", h=" + h + ", l=" + l,
            target: (m + f + h) * l
        },
        {
            prompt: "Craft budget: (g / 10) + (f * 3)",
            hint: "Variables: g=" + g + ", f=" + f,
            target: (g / 10) + (f * 3)
        },
        {
            prompt: "Peak route: (m + h) * 2 + l",
            hint: "Variables: m=" + m + ", h=" + h + ", l=" + l,
            target: (m + h) * 2 + l
        }
    ];
    return pick(templates);
}

// Safe recursive-descent arithmetic evaluator (no eval / no Function constructor)
function evalFormula(expr, vars) {
    if (!expr || typeof expr !== "string") return { ok: false, error: "Empty expression" };
    var s = expr.replace(/\s+/g, "").toLowerCase();
    if (s.length === 0) return { ok: false, error: "Empty expression" };
    if (!/^[0-9a-z+\-*/().]+$/.test(s)) return { ok: false, error: "Invalid character" };

    var pos = 0;

    function peek() {
        return pos < s.length ? s.charAt(pos) : "";
    }

    function parseExpression() {
        var val = parseTerm();
        while (peek() === "+" || peek() === "-") {
            var op = s.charAt(pos++);
            var rhs = parseTerm();
            val = op === "+" ? val + rhs : val - rhs;
        }
        return val;
    }

    function parseTerm() {
        var val = parseFactor();
        while (peek() === "*" || peek() === "/") {
            var op = s.charAt(pos++);
            var rhs = parseFactor();
            if (op === "/") {
                if (Math.abs(rhs) < 1e-9) throw new Error("Division by zero");
                val = val / rhs;
            } else {
                val = val * rhs;
            }
        }
        return val;
    }

    function parseFactor() {
        if (peek() === "+") {
            pos++;
            return parseFactor();
        }
        if (peek() === "-") {
            pos++;
            return -parseFactor();
        }
        if (peek() === "(") {
            pos++;
            var inner = parseExpression();
            if (peek() !== ")") throw new Error("Missing ')'");
            pos++;
            return inner;
        }
        var ch = peek();
        if (ch >= "a" && ch <= "z") {
            pos++;
            if (vars && vars[ch] !== undefined) return Number(vars[ch]);
            throw new Error("Unknown variable '" + ch + "'");
        }
        var start = pos;
        while ((peek() >= "0" && peek() <= "9") || peek() === ".") pos++;
        if (start === pos) throw new Error("Expected number");
        var num = Number(s.slice(start, pos));
        if (!isFinite(num)) throw new Error("Invalid number");
        return num;
    }

    try {
        var result = parseExpression();
        if (pos !== s.length) return { ok: false, error: "Unexpected token" };
        if (!isFinite(result)) return { ok: false, error: "Invalid result" };
        return { ok: true, value: result };
    } catch (e) {
        return { ok: false, error: e.message || "Parse error" };
    }
}

function createHero() {
    var hero = {
        name: pick(NAMES) + "_" + randInt(10, 99),
        race: pick(RACES),
        heroClass: pick(CLASSES),
        level: 1,
        xp: 0,
        xpNeeded: 100,
        gold: 25,
        str: randInt(8, 14),
        dex: randInt(8, 14),
        intStat: randInt(8, 14),
        weapon: "Cardboard Keyboard",
        armor: "Conference T-Shirt",
        encumbrance: 0,
        maxEncumbrance: 10,
        questName: pick(QUESTS),
        questProgress: 0,
        questTarget: 100,
        actionText: "Booting into realm...",
        actionProgress: 0,
        actionTarget: 100,
        skills: createSkills(),
        activeSkill: "mining",
        zoneId: "mine",
        heroCol: 2,
        heroRow: 0,
        shop: createShopCounts(),
        score: 0,
        highScore: 0,
        multiplier: 1.0,
        accuracy: 100,
        challengeCount: 0,
        accuracySum: 0,
        curveTarget: createCurveTarget(),
        logs: ["Welcome to Shell Quest. Explore the map, train skills, and bend curves."]
    };
    hero.challenge = createChallenge(hero);
    return hero;
}
