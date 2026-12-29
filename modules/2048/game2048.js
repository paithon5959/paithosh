.pragma library

var SIZE = 4;
var _nextId = 1;

function allocId() {
    return _nextId++;
}

function emptyGrid() {
    var g = [];
    for (var i = 0; i < SIZE * SIZE; i++) g.push(0);
    return g;
}

function cloneTiles(tiles) {
    var out = [];
    for (var i = 0; i < tiles.length; i++) {
        var t = tiles[i];
        out.push({ id: t.id, value: t.value, row: t.row, col: t.col, merged: false, isNew: false });
    }
    return out;
}

function tilesToGrid(tiles) {
    var g = emptyGrid();
    for (var i = 0; i < tiles.length; i++) {
        var t = tiles[i];
        if (!t.removing) g[t.row * SIZE + t.col] = t.value;
    }
    return g;
}

function spawnTile(tiles) {
    var occupied = {};
    for (var i = 0; i < tiles.length; i++) {
        var t = tiles[i];
        occupied[t.row * SIZE + t.col] = true;
    }
    var empties = [];
    for (var idx = 0; idx < SIZE * SIZE; idx++) {
        if (!occupied[idx]) empties.push(idx);
    }
    if (empties.length === 0) return null;
    var pick = empties[Math.floor(Math.random() * empties.length)];
    return {
        id: allocId(),
        value: Math.random() < 0.9 ? 2 : 4,
        row: Math.floor(pick / SIZE),
        col: pick % SIZE,
        merged: false,
        isNew: true
    };
}

function newGame() {
    _nextId = 1;
    var tiles = [];
    var t1 = spawnTile(tiles);
    if (t1) tiles.push(t1);
    var t2 = spawnTile(tiles);
    if (t2) tiles.push(t2);
    return {
        tiles: tiles,
        score: 0,
        won: false,
        over: false
    };
}

function canMoveTiles(tiles) {
    var g = tilesToGrid(tiles);
    for (var r = 0; r < SIZE; r++) {
        for (var c = 0; c < SIZE; c++) {
            var v = g[r * SIZE + c];
            if (v === 0) return true;
            if (c + 1 < SIZE && g[r * SIZE + c + 1] === v) return true;
            if (r + 1 < SIZE && g[(r + 1) * SIZE + c] === v) return true;
        }
    }
    return false;
}

// Moves tiles with stable IDs so QML can smoothly slide every tile
// and slide consumed merge sources right into their destination.
function move(tiles, dir) {
    var map = {};
    for (var i = 0; i < tiles.length; i++) {
        var t = tiles[i];
        map[t.row * SIZE + t.col] = { id: t.id, value: t.value, row: t.row, col: t.col };
    }

    var nextTiles = [];
    var removedIds = [];
    var gained = 0;
    var changed = false;

    for (var line = 0; line < SIZE; line++) {
        var items = [];
        for (var step = 0; step < SIZE; step++) {
            var r = (dir === "left" || dir === "right") ? line : (dir === "up" ? step : SIZE - 1 - step);
            var c = (dir === "up" || dir === "down") ? line : (dir === "left" ? step : SIZE - 1 - step);
            var found = map[r * SIZE + c];
            if (found) items.push(found);
        }

        var writePos = 0;
        for (var k = 0; k < items.length; k++) {
            var dstR = (dir === "left" || dir === "right") ? line : (dir === "up" ? writePos : SIZE - 1 - writePos);
            var dstC = (dir === "up" || dir === "down") ? line : (dir === "left" ? writePos : SIZE - 1 - writePos);

            var cur = items[k];
            if (k + 1 < items.length && cur.value === items[k + 1].value) {
                var nxt = items[k + 1];
                var mergedVal = cur.value * 2;
                gained += mergedVal;
                changed = true;

                // Slide both into (dstR, dstC); keep nxt as merged winner, fade out cur
                nextTiles.push({
                    id: cur.id,
                    value: cur.value,
                    row: dstR,
                    col: dstC,
                    merged: false,
                    isNew: false,
                    removing: true
                });
                removedIds.push(cur.id);

                nextTiles.push({
                    id: nxt.id,
                    value: mergedVal,
                    row: dstR,
                    col: dstC,
                    merged: true,
                    isNew: false,
                    removing: false
                });
                k++;
            } else {
                if (cur.row !== dstR || cur.col !== dstC) changed = true;
                nextTiles.push({
                    id: cur.id,
                    value: cur.value,
                    row: dstR,
                    col: dstC,
                    merged: false,
                    isNew: false,
                    removing: false
                });
            }
            writePos++;
        }
    }

    if (!changed) {
        return {
            tiles: cloneTiles(tiles),
            removedIds: [],
            moved: false,
            gained: 0,
            won: false,
            over: !canMoveTiles(tiles)
        };
    }

    var activeOnly = [];
    var won = false;
    for (var m = 0; m < nextTiles.length; m++) {
        if (!nextTiles[m].removing) {
            activeOnly.push(nextTiles[m]);
            if (nextTiles[m].value >= 2048) won = true;
        }
    }

    var spawned = spawnTile(activeOnly);
    if (spawned) {
        spawned.removing = false;
        nextTiles.push(spawned);
        activeOnly.push(spawned);
    }

    return {
        tiles: nextTiles,
        removedIds: removedIds,
        moved: true,
        gained: gained,
        won: won,
        over: !canMoveTiles(activeOnly)
    };
}
