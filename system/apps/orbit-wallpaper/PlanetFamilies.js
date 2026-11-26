const count = 9;

function familyFor(seed) {
    return Math.floor((advance(seed) >>> 0) / 4294967296 * count);
}

function advance(seed) {
    seed ^= seed << 13;
    seed ^= seed >>> 17;
    return seed ^ (seed << 5);
}

function assign(incoming, previous) {
    const seeds = new Map(previous.map(window => [window.id, window.planetSeed]));
    const usage = Array(count).fill(0);
    for (const window of incoming) {
        if (seeds.has(window.id))
            usage[familyFor(seeds.get(window.id))]++;
    }

    return incoming.map(window => {
        let planetSeed = seeds.get(window.id);
        if (planetSeed === undefined) {
            const leastUsed = Math.min(...usage);
            do {
                planetSeed = 1 + Math.floor(Math.random() * 4294967295);
            } while (usage[familyFor(planetSeed)] !== leastUsed);
            usage[familyFor(planetSeed)]++;
        }
        return Object.assign({}, window, {planetSeed});
    });
}
