.pragma library

// Deterministic mulberry32 stream so the star field is stable across restarts.
function random(seed) {
    let state = seed >>> 0;
    return function() {
        state = (state + 0x6D2B79F5) >>> 0;
        let value = Math.imul(state ^ (state >>> 15), state | 1);
        value ^= value + Math.imul(value ^ (value >>> 7), value | 61);
        return ((value ^ (value >>> 14)) >>> 0) / 4294967296;
    };
}

// Bridson Poisson-disk sampling, used to spread the cluster cores apart.
function sample(radius, rand) {
    const cell = radius / Math.SQRT2;
    const columns = Math.ceil(640 / cell);
    const rows = Math.ceil(360 / cell);
    const grid = new Array(columns * rows).fill(-1);
    const points = [];
    const active = [];

    function place(x, y) {
        points.push({x, y});
        active.push(points.length - 1);
        grid[Math.floor(y / cell) * columns + Math.floor(x / cell)] = points.length - 1;
    }

    function crowded(x, y) {
        const fromX = Math.max(0, Math.floor(x / cell) - 2);
        const toX = Math.min(columns - 1, Math.floor(x / cell) + 2);
        const fromY = Math.max(0, Math.floor(y / cell) - 2);
        const toY = Math.min(rows - 1, Math.floor(y / cell) + 2);
        for (let row = fromY; row <= toY; row++) {
            for (let column = fromX; column <= toX; column++) {
                const index = grid[row * columns + column];
                if (index >= 0 && Math.hypot(x - points[index].x, y - points[index].y) < radius)
                    return true;
            }
        }
        return false;
    }

    place(rand() * 640, rand() * 360);
    while (active.length) {
        const slot = Math.floor(rand() * active.length);
        const origin = points[active[slot]];
        let placed = false;
        for (let attempt = 0; attempt < 24; attempt++) {
            const angle = rand() * Math.PI * 2;
            const distance = radius * (1 + rand());
            const x = origin.x + Math.cos(angle) * distance;
            const y = origin.y + Math.sin(angle) * distance;
            if (x < 0 || x >= 640 || y < 0 || y >= 360 || crowded(x, y))
                continue;
            place(x, y);
            placed = true;
            break;
        }
        if (!placed)
            active.splice(slot, 1);
    }
    return points;
}

// Reused by the live wallpaper to give returning stars a location drawn from
// the same clustered distribution, so the sky keeps its character over time.
let spawnPoint = null;

function respawn() {
    if (spawnPoint)
        return spawnPoint();
    return {x: Math.random() * 640, y: Math.random() * 360, depth: fieldDepth(Math.random)};
}

// Parallax layers: far stars scroll slowly and sit dimmer, near ones move
// faster and burn steady. Most of the sky is far away.
const depths = [0.5, 1, 1.55];
function fieldDepth(rand) {
    const roll = rand();
    return roll < 0.55 ? depths[0] : roll < 0.88 ? depths[1] : depths[2];
}
function depthGlow(depth, rand) {
    if (depth >= depths[2])
        return 1;
    if (depth >= depths[1])
        return 0.86 + rand() * 0.14;
    return 0.66 + rand() * 0.16;
}

function create(count) {
    const list = [];
    if (!count || count < 1)
        return list;

    const rand = random(0x51f3a7);
    const spacing = 2.2;
    const occupied = new Map();
    const gridColumns = Math.ceil(640 / spacing);
    const gridRows = Math.ceil(360 / spacing);

    function cellFor(x, y) {
        const column = Math.min(gridColumns - 1, Math.max(0, Math.floor(x / spacing)));
        const row = Math.min(gridRows - 1, Math.max(0, Math.floor(y / spacing)));
        return row * gridColumns + column;
    }

    function free(x, y) {
        const column = Math.floor(x / spacing);
        const row = Math.floor(y / spacing);
        for (let dy = -1; dy <= 1; dy++) {
            for (let dx = -1; dx <= 1; dx++) {
                const neighbours = occupied.get((row + dy) * gridColumns + column + dx);
                if (!neighbours)
                    continue;
                for (const point of neighbours) {
                    if (Math.hypot(x - point[0], y - point[1]) < spacing)
                        return false;
                }
            }
        }
        return true;
    }

    function reserve(x, y) {
        const key = cellFor(x, y);
        if (!occupied.has(key))
            occupied.set(key, []);
        occupied.get(key).push([x, y]);
    }

    // Loose groups on top of an ambient field. Tight groups give a few open
    // clusters; the wider ones give soft patches of extra density.
    const clusterCount = Math.max(2, Math.round(count / 48));
    const cores = sample(Math.max(42, Math.sqrt(230400 / clusterCount) * 0.9), random(0x2545f491));
    for (let i = cores.length - 1; i > 0; i--) {
        const j = Math.floor(rand() * (i + 1));
        const swap = cores[i];
        cores[i] = cores[j];
        cores[j] = swap;
    }

    const clusters = [];
    let totalWeight = 0;
    // Keep group centres inside the frame so clusters do not bunch into the
    // corners when their cores land right on an edge.
    const insetX = 56;
    const insetY = 34;
    for (let i = 0; i < clusterCount; i++) {
        const tight = i % 4 !== 0;
        const weight = tight ? 0.5 + rand() * 0.8 : 1.6 + rand() * 1.6;
        totalWeight += weight;
        const core = cores[i % cores.length];
        clusters.push({
            x: insetX + core.x / 640 * (640 - 2 * insetX),
            y: insetY + core.y / 360 * (360 - 2 * insetY),
            sigma: tight ? 5 + rand() * 8 : 26 + rand() * 22,
            // A cluster shares one depth so it keeps its shape while drifting.
            depth: tight ? depths[1 + (i % 3 === 1 ? 1 : 0)] : depths[i % 2],
            weight: totalWeight
        });
    }

    function pickCluster() {
        const roll = rand() * totalWeight;
        for (const cluster of clusters) {
            if (roll <= cluster.weight)
                return cluster;
        }
        return clusters[clusters.length - 1];
    }

    spawnPoint = function() {
        if (Math.random() < 0.58) {
            const roll = Math.random() * totalWeight;
            for (const cluster of clusters) {
                if (roll <= cluster.weight) {
                    const distance = cluster.sigma * Math.sqrt(-2 * Math.log(1 - Math.random()));
                    const angle = Math.random() * Math.PI * 2;
                    return {
                        x: cluster.x + Math.cos(angle) * distance,
                        y: cluster.y + Math.sin(angle) * distance,
                        depth: cluster.depth
                    };
                }
            }
        }
        return {x: Math.random() * 640, y: Math.random() * 360, depth: fieldDepth(Math.random)};
    };

    function placeStar() {
        for (let attempt = 0; attempt < 32; attempt++) {
            let x;
            let y;
            let depth;
            if (rand() < 0.58) {
                const cluster = pickCluster();
                const distance = cluster.sigma * Math.sqrt(-2 * Math.log(1 - rand()));
                const angle = rand() * Math.PI * 2;
                x = cluster.x + Math.cos(angle) * distance;
                y = cluster.y + Math.sin(angle) * distance;
                depth = cluster.depth;
            } else {
                x = rand() * 640;
                y = rand() * 360;
                depth = fieldDepth(rand);
            }
            if (x < 1 || x > 638 || y < 1 || y > 358 || !free(x, y))
                continue;
            reserve(x, y);
            return {x, y, depth};
        }
        // Last resort: a plain field point, still respecting the spacing.
        for (let attempt = 0; attempt < 256; attempt++) {
            const x = 1 + rand() * 637;
            const y = 1 + rand() * 357;
            if (!free(x, y))
                continue;
            reserve(x, y);
            return {x, y, depth: fieldDepth(rand)};
        }
        return {x: 320, y: 180, depth: depths[0]};
    }

    for (let i = 0; i < count; i++) {
        const point = placeStar();
        // A handful of near, bright stars carry a small cross and glint now
        // and then; a few more are plain 2px stars.
        const roll = rand();
        const bright = roll < 1 / 115;
        const size = !bright && roll < 1 / 31 ? 2 : 1;
        const depth = bright ? depths[2] : point.depth;
        list.push({
            homeX: Math.min(Math.round(point.x), 640 - size),
            homeY: Math.min(Math.round(point.y), 360 - size),
            vx: 0,
            vy: 0,
            hitAt: -Infinity,
            size,
            depth,
            glow: bright ? 1 : depthGlow(depth, rand),
            bright,
            glintPeriod: 7 + rand() * 9,
            twinkleRate: rand() < 0.22 ? 0 : 0.55 + rand() * 0.8,
            phase: rand() * 2 * Math.PI
        });
    }
    return list;
}
