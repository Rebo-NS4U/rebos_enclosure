// Adapted from seg6/dotfiles, Folio Orbit.qml at 32b7e78.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import "PlanetFamilies.js" as Families
import "OrbitColors.js" as OrbitColors
import "OrbitStars.js" as OrbitStars

Item {
    id: orbit
    readonly property real dot: width / 640
    readonly property real centerX: 320
    readonly property real centerY: 176
    readonly property real squash: 0.44
    property color paper: "#000000"
    property color ink: "#f2f2f2"
    property color accent: "#d71921"
    property real orbitSpeed: 1
    property int starCount: 560
    property bool showLabels: true
    property string renderMode: "dither"      // "dither" | "cmyk"
    property real halftoneDotSize: 12
    property string halftoneSampling: "center"  // "center" | "pixel"
    property bool halftoneOverlap: true
    property real halftoneGooeyness: 0
    property real halftoneSmoothing: 1
    property string halftoneStock: "vivid"     // "vivid" | "light" | "dark"
    property real halftoneSoftness: 0.5
    property real halftoneGridNoise: 0
    property real halftoneContrast: 1
    property real halftoneGrain: 0
    property real halftoneGrainOverlay: 0
    property string halftoneInks: "digital"       // "press" | "digital"
    property bool paused: false
    property bool starsOnly: false
    readonly property int frameInterval: 20
    readonly property real labelSize: Math.max(10, 7 * dot)
    required property var planets
    signal workspaceClicked(int desk)
    signal backgroundClicked()
    signal wellClicked()

    onPlanetsChanged: syncPlanets()
    onStarsChanged: {
        activeStars = [];
        nudged = [];
        brightStars = stars.filter(star => star.bright);
        for (const star of stars)
            star.syncScroll = layerScrolls[layerOf(star)];
        restLayers();
        paintEffects();
    }

    // Resting stars live in three cached GPU layers (one per depth band)
    // that only redraw when a star joins or leaves them. The effects canvas
    // only draws stars that are moving, fading, nudged or glinting.
    readonly property var layerDepths: [0.5, 1, 1.55]
    property var layerScrolls: [0, 0, 0]
    property var layerDirty: [false, false, false]
    property var activeStars: []
    property var brightStars: []
    function layerOf(star): int {
        const depth = star.depth ?? 1;
        return depth < 0.75 ? 0 : depth < 1.3 ? 1 : 2;
    }
    function resting(star): bool {
        return !star.busy && !star.nudging && !star.bright;
    }
    function markLayer(star): void {
        layerDirty[layerOf(star)] = true;
    }
    function restLayers(): void {
        layerDirty = [true, true, true];
        flushLayers();
    }
    function flushLayers(): void {
        for (let i = 0; i < 3; i++) {
            if (layerDirty[i]) {
                layerDirty[i] = false;
                starLayers.itemAt(i)?.map.requestPaint();
            }
        }
    }
    // Resting stars are not moved every tick. The field no longer scrolls
    // (layerScrolls stays zero), so a star's home position is its on-screen
    // position and syncing is a no-op.
    function sync(star): void {
        if (star.busy)
            return;
    }
    function release(star): void {
        star.busy = false;
        star.syncScroll = layerScrolls[layerOf(star)];
        markLayer(star);
    }
    // Start an effect on a star: it leaves its resting layer until done.
    function activate(star): void {
        if (star.busy)
            return;
        sync(star);
        star.busy = true;
        markLayer(star);
        activeStars.push(star);
        starEffectsActive = true;
    }
    readonly property real spawnDuration: 1.05
    readonly property real deathDuration: 0.88
    readonly property real driftDuration: 0.82
    property var drifts: ({})
    property var births: ({})
    property var deaths: []

    readonly property real planetRadius: 18
    readonly property int ringCount: new Set(planets.map(body => body.desk)).size

    function ringFor(slot): real {
        return 160 + slot * (68 / Math.max(1, ringCount - 1));
    }

    property var phases: ({})

    function spawnAngle(neighbors, ring): real {
        if (!neighbors.length)
            return 0;
        let bestAngle = 0;
        let bestClearance = -Infinity;
        for (let step = 0; step < 180; step++) {
            const angle = step * Math.PI / 90;
            const x = centerX + ring * Math.cos(angle);
            const y = centerY + ring * Math.sin(angle) * squash;
            let clearance = Infinity;
            for (const body of neighbors)
                clearance = Math.min(clearance, Math.hypot(x - body.x, y - body.y) - body.r);
            if (clearance > bestClearance) {
                bestClearance = clearance;
                bestAngle = angle;
            }
        }
        return bestAngle;
    }

    readonly property real rotationAngle: time * 0.055

    function angleFor(windowId): real {
        return phases[windowId] + rotationAngle;
    }

    function syncPlanets(): void {
        const active = new Set(planets.map(body => body.windowId));
        const previous = new Map(placed.map(body => [body.windowId, body]));
        const neighbors = placed.filter(body => active.has(body.windowId));
        const nextPhases = {};
        const nextBirths = {};
        const nextDrifts = {};
        for (const body of planets) {
            const slot = body.slot;
            const prior = previous.get(body.windowId);
            if (!prior) {
                const ring = ringFor(slot);
                const angle = spawnAngle(neighbors, ring);
                neighbors.push({x: centerX + ring * Math.cos(angle),
                    y: centerY + ring * Math.sin(angle) * squash, r: planetRadius});
                nextPhases[body.windowId] = angle - rotationAngle;
                nextBirths[body.windowId] = pulse;
                continue;
            }
            nextPhases[body.windowId] = phases[body.windowId];
            if (births[body.windowId] !== undefined)
                nextBirths[body.windowId] = births[body.windowId];
            const targetRing = ringFor(slot);
            if (prior.slot !== slot || prior.targetRing !== targetRing) {
                const difference = prior.angle - angleFor(body.windowId);
                nextDrifts[body.windowId] = {
                    started: pulse,
                    radius: prior.ring - targetRing,
                    angle: Math.atan2(Math.sin(difference), Math.cos(difference))
                };
            } else if (drifts[body.windowId]) {
                nextDrifts[body.windowId] = drifts[body.windowId];
            }
        }
        phases = nextPhases;
        drifts = nextDrifts;
        deaths = deaths.filter(body => !active.has(body.windowId)).concat(
            placed.filter(body => !active.has(body.windowId) && body.appearance > 0)
                .map(body => Object.assign({}, body, {lostAt: pulse})));
        births = nextBirths;

        const hoverWindow = placed[hovered]?.windowId;
        const dragWindow = placed[dragging]?.windowId;
        hovered = planets.findIndex(body => body.windowId === hoverWindow);
        dragging = planets.findIndex(body => body.windowId === dragWindow);
        place();
    }

    property var placed: []
    readonly property var drawnRings: {
        const seen = new Set();
        return placed.filter(body => {
            if (seen.has(body.ring))
                return false;
            seen.add(body.ring);
            return true;
        });
    }
    property real time: 0
    property real pulse: 0
    property var hoverLevels: ({})
    function advanceHover(step): void {
        const selected = planets[dragging]?.windowId ?? planets[hovered]?.windowId;
        if (selected !== undefined && !hoverLevels[selected])
            hoverLevels[selected] = 0;
        for (const id of Object.keys(hoverLevels)) {
            const entering = id === String(selected);
            const level = hoverLevels[id] + step * (entering ? 4 : -3);
            if (level <= 0)
                delete hoverLevels[id];
            else
                hoverLevels[id] = Math.min(1, level);
        }
    }
    property int hovered: -1
    property int dragging: -1
    property point hand: Qt.point(0, 0)
    property bool cursorInside: false
    readonly property real ringHitWidth: 6
    readonly property real ringMagnetRange: 12
    readonly property var touchedRing: cursorInside && hovered < 0 && dragging < 0
        ? ringHit(hand.x, hand.y, ringMagnetRange) : null
    property var lastRingContact: null
    property real ringReleaseStrength: 0

    onTouchedRingChanged: {
        if (touchedRing) {
            ringRelease.stop();
            ringReleaseStrength = 1;
            lastRingContact = touchedRing;
        } else if (lastRingContact) {
            ringRelease.start();
        }
        paintEffects();
    }
    onRingReleaseStrengthChanged: paintEffects()

    NumberAnimation {
        id: ringRelease
        target: orbit
        property: "ringReleaseStrength"
        to: 0
        duration: 160
        easing.type: Easing.OutCubic
        onFinished: orbit.lastRingContact = null
    }
    readonly property color visibleAccent: OrbitColors.wellColor(paper, accent)

    readonly property real wellRadius: 55
    readonly property real wellAspect: 0.32
    readonly property bool holeTouched: cursorInside && hovered < 0 && dragging < 0
        && overHole(hand.x, hand.y)
    property real holeCharge: holeTouched ? 1 : 0
    // Each click on the well sends a shockwave {r, born} outward. It runs
    // past the orbit rings, dissolves through the dither and nudges stars.
    property var shocks: []
    readonly property real shockReach: 340
    // Clicking an empty well collapses it: {start, fired}. At collapseRelease
    // the pent-up pull is let go as a shockwave.
    property var collapses: []
    readonly property real collapseDuration: 1.4
    readonly property real collapseRelease: 0.8
    // 0..1 while the well is held down; springs back past zero on release.
    property real wellPress: 0
    onWellPressChanged: paintEffects()
    NumberAnimation {
        id: pressIn
        target: orbit; property: "wellPress"
        to: 1; duration: 140; easing.type: Easing.OutCubic
    }
    NumberAnimation {
        id: pressOut
        target: orbit; property: "wellPress"
        to: 0; duration: 760
        easing.type: Easing.OutElastic; easing.amplitude: 1.3; easing.period: 0.32
    }
    function pressWell(down): void {
        (down ? pressOut : pressIn).stop();
        (down ? pressIn : pressOut).start();
    }
    function addShock(big): void {
        shocks = shocks.concat({r: 0, born: pulse, big: !!big});
    }
    function shockSpeed(radius): real {
        return Math.max(95, 230 - 0.42 * radius);
    }
    // Strength of a shock front as it travels; full inside the rings, then
    // it thins out until it is gone at shockReach.
    function shockStrength(radius): real {
        const solid = Math.max(rippleReach + 28, 140);
        if (radius <= solid)
            return 1;
        return Math.max(0, 1 - (radius - solid) / (shockReach - solid));
    }
    function collapsePull(): real {
        let pull = 0;
        for (const collapse of collapses) {
            const age = pulse - collapse.start;
            if (age < collapseRelease) {
                const t = age / collapseRelease;
                pull += t * t;
            } else {
                const after = age - collapseRelease;
                pull += Math.exp(-after * 8) * Math.cos(after * 19);
            }
        }
        return pull;
    }
    readonly property real rippleReach: drawnRings.reduce((reach, body) => Math.max(reach, body.ring), wellRadius)

    function idleRingRadius(radius): real {
        return radius + 0.75 * wellWave(radius);
    }

    function waveHeight(radius, front): real {
        const gap = (radius - front) / 13;
        return Math.exp(-gap * gap);
    }

    function rippleAt(radius): real {
        let height = 0;
        for (const shock of shocks)
            height = Math.max(height, waveHeight(radius, shock.r) * shockStrength(shock.r));
        return height;
    }
    Behavior on holeCharge {
        NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
    }
    onHoleChargeChanged: paintEffects()

    function overHole(x, y): bool {
        const dx = x - centerX;
        const dy = y - centerY;
        if (Math.hypot(dx, (dy + 7) / wellAspect) <= wellRadius)
            return true;
        const reach = wellOffset(0) - 7;
        const taper = Math.max(0, 1 - dy / reach);
        return dy >= 0 && dy <= reach + 2 && Math.abs(dx) <= 3 + 22 * taper * taper;
    }

    // The well sends out a continuous wave, independent of the number of orbits.
    function wellWave(radius): real {
        return Math.cos(2 * Math.PI * (pulse / 1.8 - radius / 158.4));
    }

    function wellOffset(radius): real {
        const depth = 30 + 11 * holeCharge + 10 * wellPress + 15 * collapsePull();
        const scaledRadius = radius / 13;
        const dip = depth * Math.exp(-scaledRadius * scaledRadius / (0.38 + scaledRadius));
        const idle = 0.55 + 0.75 * wellWave(radius);
        return dip - idle - 5 * rippleAt(radius);
    }
    property real cursorStrength: cursorInside ? 1 : 0
    Behavior on cursorStrength {
        NumberAnimation { duration: 220 }
    }
    onCursorStrengthChanged: paintEffects()

    property real lastPointerTime: 0
    property real pointerPendingX: 0
    property real pointerPendingY: 0
    // A pointer drifting slowly sheds a faint wake; when it comes to rest it
    // settles into a quiet center that breathes out a soft ripple.
    property real pointerIdle: 0
    property real pointerDrift: 0
    property point idleAt: Qt.point(centerX, centerY)
    property real idleRippleAge: -1
    property point idleAnchor: Qt.point(centerX, centerY)
    property var pointerWake: []
    readonly property real idleDelay: 1.4
    readonly property real idleBreath: 2.6
    readonly property real wakeLife: 1.35
    property bool starEffectsActive: false
    property real nextTurnover: 0
    property int turnoverCount: 0

    // Keep the sky alive: a couple of stars at a time quietly fade out and
    // respawn elsewhere, so the field changes without any pointer input.
    function turnOverStars(): void {
        turnoverCount++;
        nextTurnover = pulse + 0.6 + Math.random() * 1.2;
        const wanted = 1 + Math.floor(Math.random() * 2);
        let started = 0;
        for (let attempt = 0; attempt < 32 && started < wanted; attempt++) {
            const star = stars[Math.floor(Math.random() * stars.length)];
            if (!star || star.busy || star.nudging || star.bright)
                continue;
            star.quiet = true;
            star.hitAt = pulse;
            star.quietFade = 0.5 + Math.random() * 0.4;
            star.returnAt = pulse + star.quietFade + 0.3 + Math.random() * 1.1;
            star.returnDuration = 0.8 + Math.random() * 1.0;
            star.relocated = false;
            started++;
            activate(star);
        }
    }

    // Now and then a meteor crosses the sky on its own.
    property var meteors: []
    property real nextMeteor: 6 + Math.random() * 8
    function launchMeteor(): void {
        nextMeteor = pulse + 9 + Math.random() * 16;
        const angle = Math.PI * (0.62 + Math.random() * 0.16);
        const speed = 260 + Math.random() * 200;
        meteors = meteors.concat({
            x: 120 + Math.random() * 480,
            y: -4 + Math.random() * 120,
            vx: Math.cos(angle) * speed,
            vy: Math.sin(angle) * speed,
            born: pulse,
            life: 0.55 + Math.random() * 0.5,
            tail: 22 + Math.random() * 26
        });
    }

    // Pointer samples arrive once per compositor frame, so a crawl can move a
    // fraction of a pixel each time. Accumulate until it becomes a real step;
    // otherwise slow travel never registers and the cursor reads as idle.
    function trackCursor(x, y): void {
        const next = Qt.point(x / dot, y / dot);
        const now = Date.now();
        if (!cursorInside) {
            hand = next;
            pointerPendingX = 0;
            pointerPendingY = 0;
            lastPointerTime = now;
            pointerIdle = 0;
            idleAt = next;
            cursorInside = true;
            paintEffects();
            return;
        }
        pointerPendingX += next.x - hand.x;
        pointerPendingY += next.y - hand.y;
        const pending = Math.hypot(pointerPendingX, pointerPendingY);
        const waited = now - lastPointerTime;
        // 0.35 model units is roughly one screen pixel. The slower fallback
        // catches a crawl that creeps along without reaching that in 140 ms,
        // while still ignoring a stray sub-pixel sensor sample.
        if (pending < 0.35 && (waited < 140 || pending < 0.25))
            return;
        const elapsed = Math.max(8, waited);
        pointerSpeed = waited > 120 ? pending / elapsed
            : pointerSpeed * 0.45 + (pending / elapsed) * 0.55;
        bumpStars(pointerPendingX, pointerPendingY);
        hand = next;
        pointerPendingX = 0;
        pointerPendingY = 0;
        lastPointerTime = now;
        pointerIdle = 0;
        idleAt = next;
        if (pointerSpeed < 0.5)
            addWakePoint(next.x, next.y);
        paintEffects();
    }

    function addWakePoint(x, y): void {
        const last = pointerWake[pointerWake.length - 1];
        if (last && (pulse - last.born < 0.05
                || Math.hypot(x - last.x, y - last.y) < 1.2))
            return;
        pointerWake = pointerWake.concat({x: x, y: y, born: pulse});
        if (pointerWake.length > 24)
            pointerWake = pointerWake.slice(pointerWake.length - 24);
    }

    // Ease the drift wake in while the pointer crawls and out when it stops
    // or speeds up. Idle time counts only real stillness, so slow travel
    // keeps refreshing the resting point instead of triggering a halo.
    function advancePointer(step): void {
        if (cursorInside) {
            const stillFor = (Date.now() - lastPointerTime) / 1000;
            const busy = dragging >= 0 || wellPress > 0.05;
            if (busy)
                pointerIdle = 0;
            else if (stillFor > 0.18)
                pointerIdle += step;
            const slow = stillFor < 0.18 && pointerSpeed < 0.5 && !busy;
            pointerDrift = Math.max(0, Math.min(1,
                pointerDrift + step * (slow ? 2.4 : -2.8)));
            if (stillFor > 0.18)
                pointerSpeed *= Math.max(0, 1 - step * 3);
            pointerWake = pointerWake.filter(point => pulse - point.born < wakeLife);
        } else {
            pointerIdle = 0;
            pointerDrift = Math.max(0, pointerDrift - step * 2.8);
            pointerWake = [];
        }
        // An idle ripple is anchored where it began. Moving away does not cut
        // it short; it finishes in place, and the next one waits for a rest.
        const idleReady = cursorInside && dragging < 0 && wellPress <= 0.05
            && pointerIdle >= idleDelay;
        if (idleRippleAge >= 0) {
            idleRippleAge += step;
            if (idleRippleAge >= idleBreath) {
                idleRippleAge = idleReady ? 0 : -1;
                if (idleReady)
                    idleAnchor = idleAt;
            }
        } else if (idleReady) {
            idleRippleAge = 0;
            idleAnchor = idleAt;
        }
    }

    function proximity(x, y, radius): real {
        return cursorStrength * Math.max(0, 1 - Math.hypot(x - hand.x, y - hand.y) / radius);
    }
    readonly property var stars: OrbitStars.create(starCount)
    // Stars the pointer passed near; the cursor acts like a small mass, so
    // they are drawn into its wake and spring home once it has gone by.
    property var nudged: []
    property real pointerSpeed: 0
    // Reaches follow the average gap between stars, so a sparse sky reacts
    // about as readily as a dense one instead of the cursor missing everything.
    readonly property real starSpacing: Math.sqrt(640 * 360 / Math.max(1, stars.length))
    readonly property real nudgeReach: Math.max(14, 2.4 * starSpacing)

    function bumpStars(dx, dy): void {
        const length = Math.hypot(dx, dy);
        // Ignore sub-pixel pointer jitter; only real movement should touch
        // stars. Stars are only ever displaced, never removed or respawned.
        if (length < 0.6)
            return;
        const ux = dx / length;
        const uy = dy / length;
        const swipe = Math.min(1, pointerSpeed / 1.25);
        // Called before hand moves, so the sweep starts at the old position.
        const fromX = hand.x;
        const fromY = hand.y;
        for (const star of stars) {
            if (star.busy)
                continue;
            sync(star);
            // Sweep the pointer segment so a quick flick cannot skip a star.
            const sx = star.homeX + star.size / 2 - fromX;
            const sy = star.homeY + star.size / 2 - fromY;
            if (Math.abs(sx) > length + nudgeReach || Math.abs(sy) > length + nudgeReach)
                continue;
            const along = Math.max(0, Math.min(length, sx * ux + sy * uy));
            const ox = sx - along * ux;
            const oy = sy - along * uy;
            const separation = Math.hypot(ox, oy);
            if (separation > nudgeReach)
                continue;
            // Pull toward the cursor's path and a little along it, strongest
            // close in. Slow movement gives a gentle lean, a swipe a tug.
            const falloff = 1 - separation / nudgeReach;
            const pull = (14 + 75 * swipe) * Math.pow(falloff, 1.5);
            const inX = separation > 0.01 ? -ox / separation : 0;
            const inY = separation > 0.01 ? -oy / separation : 0;
            star.nvx = (star.nvx ?? 0) + (inX * 0.75 + ux * 0.5) * pull;
            star.nvy = (star.nvy ?? 0) + (inY * 0.75 + uy * 0.5) * pull;
            star.nx = star.nx ?? 0;
            star.ny = star.ny ?? 0;
            // Never let a star be dragged across the cursor's path; stars right
            // under a fast swipe are towed along it instead.
            star.nCap = Math.max(1.5, Math.min(8 + 4 * swipe, 0.5 * separation + 1 + 5 * swipe));
            if (!star.nudging) {
                star.nudging = true;
                markLayer(star);
                nudged.push(star);
            }
        }
    }

    // Slightly underdamped spring, so a brushed star wobbles once and settles.
    function settleNudges(step): void {
        if (!nudged.length)
            return;
        const stiffness = 70;
        const damping = 9;
        const slices = Math.max(1, Math.ceil(step / 0.02));
        const dt = step / slices;
        nudged = nudged.filter(star => {
            if (star.busy) {
                star.nudging = false;
                return false;
            }
            for (let i = 0; i < slices; i++) {
                star.nvx += (-stiffness * star.nx - damping * star.nvx) * dt;
                star.nvy += (-stiffness * star.ny - damping * star.nvy) * dt;
                star.nx += star.nvx * dt;
                star.ny += star.nvy * dt;
            }
            const offset = Math.hypot(star.nx, star.ny);
            const cap = star.nCap ?? 5;
            if (offset > cap) {
                star.nx *= cap / offset;
                star.ny *= cap / offset;
            }
            if (offset < 0.05 && Math.hypot(star.nvx, star.nvy) < 0.4) {
                star.nx = 0; star.ny = 0; star.nvx = 0; star.nvy = 0;
                star.nudging = false;
                markLayer(star);
                return false;
            }
            return true;
        });
    }

    function starEffectActive(star): bool {
        return star.returnAt > 0 && pulse < star.returnAt + star.returnDuration;
    }

    // Give a returning star a fresh home somewhere clear of the others. The
    // four corner blocks stay out of bounds so returns cannot pile up there.
    function relocateStar(star): void {
        for (let attempt = 0; attempt < 32; attempt++) {
            // Offset respawns by the distance the field has scrolled so the
            // clusters move with the rest of the sky instead of staying put.
            const spot = OrbitStars.respawn();
            const depth = spot.depth ?? star.depth ?? 1;
            const layer = depth < 0.75 ? 0 : depth < 1.3 ? 1 : 2;
            let x = Math.round(spot.x + layerScrolls[layer]) % 640;
            if (x < 0)
                x += 640;
            const y = Math.round(spot.y);
            if (x < 1 || x > 638 || y < 1 || y > 358)
                continue;
            if ((x < 96 && y < 66) || (x > 544 && y < 66)
                    || (x < 96 && y > 294) || (x > 544 && y > 294))
                continue;
            let clear = true;
            for (const other of stars) {
                if (other === star)
                    continue;
                sync(other);
                if (Math.abs(other.homeX - x) <= 2 && Math.abs(other.homeY - y) <= 2) {
                    clear = false;
                    break;
                }
            }
            if (!clear)
                continue;
            star.homeX = Math.min(x, 640 - star.size);
            star.homeY = Math.min(y, 360 - star.size);
            if (!star.bright)
                star.depth = depth;
            return;
        }
    }

    function separateNeighbors(step): void {
        const shifts = placed.map(() => 0);
        const pinned = dragging >= 0 ? dragging : hovered;
        for (let i = 0; i < placed.length; i++) {
            const a = placed[i];
            for (let j = i + 1; j < placed.length; j++) {
                const b = placed[j];
                const clearance = a.r + b.r + 10;
                const distance = Math.hypot(a.x - b.x, a.y - b.y);
                if (distance >= clearance)
                    continue;

                const angleA = i === dragging
                    ? Math.atan2((a.y - centerY) / squash, a.x - centerX) : a.angle;
                const angleB = j === dragging
                    ? Math.atan2((b.y - centerY) / squash, b.x - centerX) : b.angle;
                const order = Math.sin(angleA - angleB);
                const sign = Math.abs(order) > 0.00001 ? Math.sign(order)
                    : (a.windowId < b.windowId ? -1 : 1);
                const push = sign * (1 - distance / clearance);
                shifts[i] += push;
                shifts[j] -= push;
            }
        }
        for (let i = 0; i < placed.length; i++) {
            if (i === pinned || !shifts[i])
                continue;
            const body = placed[i];
            const tangent = body.ring * Math.hypot(Math.sin(body.angle), squash * Math.cos(body.angle));
            phases[body.windowId] += Math.max(-1, Math.min(1, shifts[i])) * 22 * step / tangent;
        }
    }

    function place(): void {
        placed = planets.map((d, i) => {
            const targetRing = ringFor(d.slot);
            const drift = drifts[d.windowId];
            const progress = drift ? Math.min(1, (pulse - drift.started) / driftDuration) : 1;
            const remaining = 1 - progress * progress * (3 - 2 * progress);
            const ring = targetRing + (drift?.radius ?? 0) * remaining;
            const angle = angleFor(d.windowId) + (drift?.angle ?? 0) * remaining;
            const held = i === dragging;
            const born = births[d.windowId];
            const appearance = born === undefined ? 1 : Math.min(1, (pulse - born) / spawnDuration);
            return Object.assign({}, d, {
                x: held ? hand.x : centerX + ring * Math.cos(angle),
                y: held ? hand.y : centerY + ring * Math.sin(angle) * squash,
                r: planetRadius,
                ring: ring,
                targetRing: targetRing,
                angle: angle,
                appearance: appearance
            });
        });
        paintEffects();
    }
    function under(x: real, y: real, except: int): int {
        for (let i = 0; i < placed.length; i++) {
            if (i !== except && placed[i].appearance > 0.35 && Math.hypot(placed[i].x - x, placed[i].y - y) < placed[i].r + 4)
                return i;
        }
        return -1;
    }
    Timer {
        interval: orbit.frameInterval
        repeat: true
        running: orbit.visible && !orbit.paused
        property double lastTick: 0
        onRunningChanged: lastTick = running ? Date.now() : 0
        onTriggered: {
            const now = Date.now();
            const step = Math.max(0, Math.min((now - lastTick) / 1000, 0.12));
            lastTick = now;
            if (orbit.hovered === -1 && orbit.dragging === -1)
                orbit.time += step * orbit.orbitSpeed;
            orbit.pulse += step;
            if (orbit.pulse >= orbit.nextTurnover)
                orbit.turnOverStars();
            if (orbit.pulse >= orbit.nextMeteor)
                orbit.launchMeteor();
            if (orbit.meteors.length)
                orbit.meteors = orbit.meteors.filter(meteor => orbit.pulse - meteor.born < meteor.life);
            orbit.settleNudges(step);
            for (const collapse of orbit.collapses) {
                if (!collapse.fired && orbit.pulse - collapse.start >= orbit.collapseRelease) {
                    collapse.fired = true;
                    orbit.addShock(true);
                }
            }
            if (orbit.collapses.length && orbit.pulse - orbit.collapses[0].start >= orbit.collapseDuration)
                orbit.collapses = orbit.collapses.filter(collapse => orbit.pulse - collapse.start < orbit.collapseDuration);
            orbit.advanceHover(step);
            orbit.advancePointer(step);
            if (orbit.shocks.length)
                orbit.shocks = orbit.shocks
                    .map(shock => ({r: shock.r + orbit.shockSpeed(shock.r) * step, born: shock.born, big: shock.big}))
                    .filter(shock => shock.r < orbit.shockReach);
            if (orbit.activeStars.length) {
                orbit.activeStars = orbit.activeStars.filter(star => {
                    if (orbit.starEffectActive(star))
                        return true;
                    orbit.release(star);
                    return false;
                });
                orbit.starEffectsActive = orbit.activeStars.length > 0;
            }
            orbit.flushLayers();
            if (orbit.deaths.length)
                orbit.deaths = orbit.deaths.filter(body => orbit.pulse - body.lostAt < orbit.deathDuration);
            const activeBirths = Object.keys(orbit.births);
            const expired = activeBirths.filter(id => orbit.pulse - orbit.births[id] >= orbit.spawnDuration);
            if (expired.length) {
                const nextBirths = Object.assign({}, orbit.births);
                for (const id of expired)
                    delete nextBirths[id];
                orbit.births = nextBirths;
            }
            const settled = Object.keys(orbit.drifts)
                .filter(id => orbit.pulse - orbit.drifts[id].started >= orbit.driftDuration);
            if (settled.length) {
                const nextDrifts = Object.assign({}, orbit.drifts);
                for (const id of settled)
                    delete nextDrifts[id];
                orbit.drifts = nextDrifts;
            }
            orbit.separateNeighbors(step);
            orbit.place();
        }
    }
    // Pointer events can arrive at the display rate; coalesce their repaints.
    function paintEffects(): void {
        if (!paintThrottle.running)
            paintThrottle.start();
    }
    Timer {
        id: paintThrottle
        interval: 20
        onTriggered: {
            if (sheet.visible)
                sheet.requestPaint();
            else
                well.requestPaint();
        }
    }

    Item {
        id: scene
        width: 640
        height: 360

        Rectangle {
            anchors.fill: parent
            color: "black"
        }

        Repeater {
            id: starLayers
            model: 3

            ShaderEffect {
                id: layer
                required property int index
                readonly property alias map: map
                anchors.fill: parent
                // While a shock is crossing the sky every star is lensed, so
                // the effects canvas draws them all instead.
                visible: !orbit.shocks.length
                property real pulse: orbit.pulse
                // The starfield is static; pin the shader's scroll offset to
                // zero instead of panning the layer.
                property real offset: 0
                property var source: ShaderEffectSource {
                    sourceItem: map
                    hideSource: true
                    smooth: false
                    wrapMode: ShaderEffectSource.Repeat
                }
                fragmentShader: Qt.resolvedUrl("Stars.frag.qsb")

                Canvas {
                    id: map
                    anchors.fill: parent
                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.reset();
                        ctx.clearRect(0, 0, width, height);
                        for (const star of orbit.stars) {
                            if (orbit.layerOf(star) !== layer.index || !orbit.resting(star))
                                continue;
                            const rate = star.twinkleRate
                                ? 0.1 + 0.9 * Math.max(0, Math.min(1, (star.twinkleRate - 0.55) / 0.8)) : 0;
                            ctx.fillStyle = Qt.rgba(star.glow ?? 1, rate, star.phase / (2 * Math.PI), 1);
                            let x = Math.round(star.homeX - star.syncScroll) % 640;
                            if (x < 0)
                                x += 640;
                            const y = Math.round(star.homeY);
                            ctx.fillRect(x, y, star.size, star.size);
                            if (x + star.size > 640)
                                ctx.fillRect(x - 640, y, star.size, star.size);
                        }
                    }
                }
            }
        }

        Repeater {
            model: orbit.starsOnly || sheet.visible ? 0 : orbit.drawnRings.length

            ShaderEffect {
                required property int index
                readonly property var body: orbit.drawnRings[index]
                readonly property real radius: orbit.idleRingRadius(body?.ring ?? 0)
                property vector2d radii: Qt.vector2d(radius, radius * orbit.squash)
                property real stroke: 1.2 + 0.19125 * (0.5 + 0.5 * orbit.wellWave(body?.ring ?? 0))
                width: 2 * (radii.x + 2)
                height: 2 * (radii.y + 2)
                x: orbit.centerX - width / 2
                y: orbit.centerY - height / 2
                opacity: body?.appearance ?? 0
                fragmentShader: Qt.resolvedUrl("Ring.frag.qsb")
            }
        }

        Canvas {
            id: well
            objectName: "gravity-well"
            visible: !orbit.starsOnly && !sheet.visible
            x: orbit.centerX - 58
            y: orbit.centerY - 27
            width: 116
            height: 72
            onVisibleChanged: if (visible) requestPaint()
            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                ctx.clearRect(0, 0, width, height);
                ctx.translate(-x, -y);
                sheet.drawGravityWell(ctx);
            }
        }

        Canvas {
            id: sheet
            objectName: "interaction-effects"
            width: 640
            height: 360
            visible: true
            onVisibleChanged: if (visible) requestPaint()

            function drawStars(ctx) {
                // Shock fronts from well clicks push stars outward as they pass.
                const shocks = orbit.shocks;
                const wellX = orbit.centerX;
                const wellY = orbit.centerY - 7;
                const list = shocks.length ? orbit.stars
                    : orbit.activeStars.concat(orbit.nudged.filter(star => !star.busy),
                                               orbit.brightStars.filter(star => !star.busy && !star.nudging));
                for (const star of list) {
                    orbit.sync(star);
                    let fade = 1;
                    if (star.quiet && orbit.pulse < star.returnAt) {
                        // Ambient turnover: fade out where it was, stay gone
                        // briefly, then fade in at the new spot.
                        const out = Math.min(1, (orbit.pulse - star.hitAt) / star.quietFade);
                        if (out >= 1)
                            continue;
                        fade = 1 - out * out * (3 - 2 * out);
                    } else if (star.returnAt > 0) {
                        // A hit star stays gone until its random return time,
                        // then fades in somewhere new.
                        if (orbit.pulse < star.returnAt)
                            continue;
                        if (!star.relocated) {
                            star.relocated = true;
                            orbit.relocateStar(star);
                        }
                        const settle = Math.min(1, (orbit.pulse - star.returnAt) / star.returnDuration);
                        // Ease in and stay dim until the star has mostly settled,
                        // so the return reads as a quiet glow instead of a flash.
                        fade = settle * settle * (3 - 2 * settle);
                        fade *= 0.45 + 0.55 * fade;
                    }
                    const twinkle = star.twinkleRate && !star.bright
                        ? 0.8 + 0.2 * Math.cos(orbit.pulse * star.twinkleRate + star.phase) : 1;
                    let alpha = fade * twinkle * (star.glow ?? 1);
                    let x = star.homeX;
                    let y = star.homeY;
                    if (star.nudging) {
                        x += star.nx;
                        y += star.ny;
                        alpha = Math.min(1, alpha + 0.12 * Math.hypot(star.nx, star.ny));
                    }
                    if (shocks.length) {
                        const dx = x - wellX;
                        const dy = y - wellY;
                        const distance = Math.hypot(dx, dy / orbit.squash);
                        let push = 0;
                        for (const shock of shocks)
                            push = Math.max(push, orbit.waveHeight(distance, shock.r) * orbit.shockStrength(shock.r));
                        if (push > 0.02) {
                            const span = Math.hypot(dx, dy) || 1;
                            x += dx / span * 4.5 * push;
                            y += dy / span * 4.5 * push;
                            alpha = Math.min(1, alpha + 0.6 * push);
                        }
                    }
                    ctx.globalAlpha = alpha;
                    ctx.fillStyle = orbit.ink;
                    x = Math.round(x);
                    y = Math.round(y);
                    ctx.fillRect(x, y, star.size, star.size);
                    if (star.bright)
                        sheet.drawCross(ctx, star, x, y, fade);
                }
                ctx.globalAlpha = 1;
            }

            // Bright stars wear a small cross that flares into a glint every
            // so often.
            function drawCross(ctx, star, x, y, fade) {
                const cycle = (orbit.pulse + star.phase * 3) % star.glintPeriod;
                const flare = cycle < 0.9 ? Math.sin(Math.PI * cycle / 0.9) : 0;
                ctx.globalAlpha = fade;
                ctx.fillRect(x - 1, y, 1, 1);
                ctx.fillRect(x + 1, y, 1, 1);
                ctx.fillRect(x, y - 1, 1, 1);
                ctx.fillRect(x, y + 1, 1, 1);
                if (flare <= 0.05)
                    return;
                const reach = 1 + Math.round(3 * flare);
                for (let arm = 2; arm <= reach; arm++) {
                    ctx.globalAlpha = fade * flare * (1 - (arm - 2) / 3);
                    ctx.fillRect(x - arm, y, 1, 1);
                    ctx.fillRect(x + arm, y, 1, 1);
                    ctx.fillRect(x, y - arm, 1, 1);
                    ctx.fillRect(x, y + arm, 1, 1);
                }
                if (flare > 0.6) {
                    ctx.globalAlpha = fade * (flare - 0.6) * 1.5;
                    ctx.fillRect(x - 1, y - 1, 1, 1);
                    ctx.fillRect(x + 1, y - 1, 1, 1);
                    ctx.fillRect(x - 1, y + 1, 1, 1);
                    ctx.fillRect(x + 1, y + 1, 1, 1);
                }
            }

            function drawMeteor(ctx, meteor) {
                const age = orbit.pulse - meteor.born;
                const progress = age / meteor.life;
                const alpha = Math.min(1, age * 10) * (1 - progress * progress);
                const speed = Math.hypot(meteor.vx, meteor.vy);
                const x = meteor.x + meteor.vx * age;
                const y = meteor.y + meteor.vy * age;
                const length = Math.min(meteor.tail, speed * age);
                const tailX = x - meteor.vx / speed * length;
                const tailY = y - meteor.vy / speed * length;
                const trail = ctx.createLinearGradient(x, y, tailX, tailY);
                trail.addColorStop(0, "rgba(255,255,255," + alpha.toFixed(3) + ")");
                trail.addColorStop(0.35, "rgba(255,255,255," + (alpha * 0.55).toFixed(3) + ")");
                trail.addColorStop(1, "rgba(255,255,255,0)");
                ctx.strokeStyle = trail;
                ctx.lineWidth = 1;
                ctx.lineCap = "round";
                ctx.beginPath();
                ctx.moveTo(tailX, tailY);
                ctx.lineTo(x, y);
                ctx.stroke();
                ctx.globalAlpha = alpha;
                ctx.fillStyle = "#ffffff";
                ctx.fillRect(Math.round(x) - 0.5, Math.round(y) - 0.5, 2, 2);
                ctx.globalAlpha = 1;
            }

            function accentGradient(ctx, x0, y0, x1, y1) {
                const light = ctx.createLinearGradient(x0, y0, x1, y1);
                light.addColorStop(0, "#ff0000");
                light.addColorStop(0.55, "#dd0000");
                light.addColorStop(1, "#aa0000");
                return light;
            }

            // Pure red stays a solid accent after the dither pass; pure green
            // becomes a dithered accent, so it is used for anything that fades.
            function drawShock(ctx, shock) {
                const radius = shock.r;
                if (radius < orbit.wellRadius)
                    return;
                const strength = orbit.shockStrength(radius);
                const blend = Math.min(1, (radius - orbit.wellRadius) / 44);
                const aspect = orbit.wellAspect + blend * (orbit.squash - orbit.wellAspect);
                const y = orbit.centerY - 7 * (1 - blend);
                const arrive = Math.min(1, blend * 2);
                ctx.save();
                ctx.translate(orbit.centerX, y);
                for (const trail of [22, 10, 0]) {
                    const r = radius - trail;
                    if (r < orbit.wellRadius)
                        continue;
                    const h = r * aspect;
                    ctx.beginPath();
                    ctx.ellipse(-r, -h, 2 * r, 2 * h);
                    if (!trail && strength >= 1) {
                        ctx.strokeStyle = accentGradient(ctx, -r, -h, r, h);
                        ctx.globalAlpha = arrive;
                        ctx.lineWidth = 1.5;
                    } else {
                        ctx.strokeStyle = "#00ff00";
                        ctx.globalAlpha = arrive * strength * (trail === 22 ? 0.4 : trail ? 0.75 : 1);
                        ctx.lineWidth = trail ? 1 : 1.6;
                    }
                    ctx.stroke();
                }
                ctx.restore();
            }

            function drawFlash(ctx, age, size) {
                const t = Math.min(1, age / (0.3 + 0.2 * size));
                if (t >= 1)
                    return;
                ctx.save();
                ctx.translate(orbit.centerX, orbit.centerY - 7 + orbit.wellOffset(0));
                const r = 3 + (14 + 18 * size) * (1 - (1 - t) * (1 - t));
                ctx.globalAlpha = (1 - t) * (1 - t);
                ctx.fillStyle = "#00ff00";
                ctx.beginPath();
                ctx.ellipse(-r, -r * 0.45, 2 * r, 0.9 * r);
                ctx.fill();
                ctx.globalAlpha = 1;
                ctx.fillStyle = "#ff0000";
                ctx.beginPath();
                ctx.arc(0, 0, 1.3 + 2.4 * (1 - t), 0, 2 * Math.PI);
                ctx.fill();
                ctx.restore();
            }

            // Slow movement leaves dim ink motes along the path. A resting
            // pointer breathes one soft ripple outward.
            function drawPointerAura(ctx) {
                if (orbit.cursorInside && orbit.dragging < 0 && orbit.wellPress <= 0.05) {
                    for (let i = 0; i < orbit.pointerWake.length; i++) {
                        const point = orbit.pointerWake[i];
                        const left = 1 - (orbit.pulse - point.born) / orbit.wakeLife;
                        if (left <= 0)
                            continue;
                        ctx.globalAlpha = left * orbit.pointerDrift * 0.8;
                        ctx.fillStyle = "#ffffff";
                        ctx.fillRect(Math.round(point.x), Math.round(point.y), 1, 2);
                        // A hairline thread joins the motes so a slow drift reads
                        // as a single fading wake rather than scattered specks.
                        const next = orbit.pointerWake[i + 1] ?? {x: orbit.hand.x, y: orbit.hand.y};
                        ctx.beginPath();
                        ctx.moveTo(point.x, point.y);
                        ctx.lineTo(next.x, next.y);
                        ctx.strokeStyle = "#ffffff";
                        ctx.lineWidth = 1;
                        ctx.globalAlpha = left * orbit.pointerDrift * 0.22;
                        ctx.stroke();
                    }
                }
                ctx.globalAlpha = 1;
                if (orbit.idleRippleAge < 0)
                    return;
                const phase = Math.min(1, orbit.idleRippleAge / orbit.idleBreath);
                const eased = 1 - (1 - phase) * (1 - phase);
                const x = orbit.idleAnchor.x;
                const y = orbit.idleAnchor.y;
                ctx.strokeStyle = "#00ff00";
                ctx.lineWidth = 1;
                // One soft ripple per breath.
                ctx.globalAlpha = (1 - phase) * 0.6;
                ctx.beginPath();
                ctx.arc(x, y, 9 + 30 * eased, 0, Math.PI * 2);
                ctx.stroke();
                ctx.globalAlpha = 1;
            }

            function drawCollapse(ctx, age) {
                if (age >= orbit.collapseRelease)
                    return;
                ctx.save();
                ctx.translate(orbit.centerX, orbit.centerY - 7);
                const t = age / orbit.collapseRelease;
                function spot(i, at) {
                    const r = 112 * (1 - at * at);
                    const angle = i * Math.PI / 7 + 3.1 * at * at;
                    return [r * Math.cos(angle), r * orbit.wellAspect * Math.sin(angle) + orbit.wellOffset(r)];
                }
                // A faint horizon contracts with the particles.
                const horizon = 112 * (1 - t * t);
                if (horizon > 4) {
                    ctx.globalAlpha = 0.25 + 0.5 * t;
                    ctx.strokeStyle = "#00ff00";
                    ctx.lineWidth = 1;
                    ctx.beginPath();
                    ctx.ellipse(-horizon, orbit.wellOffset(horizon) - horizon * orbit.wellAspect,
                                2 * horizon, 2 * horizon * orbit.wellAspect);
                    ctx.stroke();
                }
                ctx.lineCap = "round";
                for (let i = 0; i < 14; i++) {
                    ctx.globalAlpha = Math.min(1, age * 10);
                    ctx.strokeStyle = "#ff0000";
                    ctx.lineWidth = 0.8 + t;
                    ctx.beginPath();
                    const head = spot(i, t);
                    ctx.moveTo(head[0], head[1]);
                    for (let k = 1; k <= 4; k++) {
                        const p = spot(i, Math.max(0, t - k * 0.05));
                        ctx.lineTo(p[0], p[1]);
                    }
                    ctx.stroke();
                    ctx.fillStyle = "#ff0000";
                    ctx.beginPath();
                    ctx.arc(head[0], head[1], 0.9 + t, 0, 2 * Math.PI);
                    ctx.fill();
                }
                ctx.restore();
            }

            function drawOuterRing(ctx, body, contact) {
                const r = orbit.idleRingRadius(body.ring);
                const h = r * orbit.squash;
                ctx.save();
                ctx.translate(orbit.centerX, orbit.centerY);
                ctx.globalAlpha = body.appearance;
                ctx.beginPath();
                const pressure = contact && contact.radius === body.ring
                    ? orbit.ringReleaseStrength * (1 - Math.abs(contact.distance) / orbit.ringMagnetRange)
                    : 0;
                if (pressure > 0) {
                    const pull = contact.radialOffset * Math.min(orbit.ringReleaseStrength, 2 * pressure);
                    const pullX = pull * contact.cosine;
                    const pullY = pull * contact.sine * orbit.squash;
                    const segments = Math.ceil(2 * Math.PI * r / 3);
                    for (let i = 0; i < segments; i++) {
                        const angle = 2 * Math.PI * i / segments;
                        const x = Math.cos(angle);
                        const y = Math.sin(angle);
                        const gap = Math.hypot(r * (x - contact.cosine), h * (y - contact.sine));
                        const weight = Math.exp(-Math.pow(gap / 16, 2));
                        const pointX = r * x + pullX * weight;
                        const pointY = h * y + pullY * weight;
                        if (i === 0)
                            ctx.moveTo(pointX, pointY);
                        else
                            ctx.lineTo(pointX, pointY);
                    }
                    ctx.closePath();
                } else {
                    ctx.ellipse(-r, -h, 2 * r, 2 * h);
                }
                ctx.strokeStyle = accentGradient(ctx, -r, -h, r, h);
                const wave = orbit.rippleAt(r);
                if (pressure > 0 || wave > 0.03) {
                    const highlight = Math.min(1, pressure * 2);
                    const emphasis = Math.max(highlight, Math.min(1, wave / 0.03));
                    ctx.lineWidth = 1.2 + 0.8 * highlight + 2.2 * wave;
                    ctx.globalAlpha = body.appearance * (0.52 * emphasis + 0.24 * wave);
                    ctx.stroke();
                    ctx.globalAlpha = body.appearance;
                }
                ctx.lineWidth = 1.2 + 0.19125 * (0.5 + 0.5 * orbit.wellWave(body.ring));
                ctx.stroke();
                ctx.restore();
            }

            function drawGravityWell(ctx) {
                ctx.save();
                ctx.translate(orbit.centerX, orbit.centerY - 7);

                const rim = orbit.wellRadius;
                // Project each contour and meridian onto the same potential surface.
                const radii = [rim, 44, 34, 26, 20, 15, 11, 7.5, 4.5, 2];
                const heights = radii.map(radius => orbit.wellOffset(radius));
                const aspect = orbit.wellAspect;
                ctx.fillStyle = "#000000";
                ctx.beginPath();
                ctx.ellipse(-rim, heights[0] - rim * aspect, 2 * rim, 2 * rim * aspect);
                ctx.fill();

                // The shader maps red strokes to the gravity well and alert color.
                for (const angle of [0, Math.PI / 3, Math.PI / 2, 2 * Math.PI / 3, Math.PI]) {
                    const dx = Math.cos(angle);
                    const dy = Math.sin(angle) * aspect;
                    ctx.strokeStyle = "#dd0000";
                    ctx.lineWidth = 0.85;
                    ctx.beginPath();
                    for (let i = 0; i < radii.length; i++) {
                        const x = dx * radii[i];
                        const y = heights[i] + dy * radii[i];
                        if (i === 0) ctx.moveTo(x, y);
                        else ctx.lineTo(x, y);
                    }
                    ctx.stroke();
                }

                ctx.strokeStyle = accentGradient(ctx, -rim, -12, rim, 18);
                for (const i of [0, 2, 4, 5, 7]) {
                    const r = radii[i];
                    const top = heights[i] - r * aspect;
                    const crest = 0.5 + 0.5 * orbit.wellWave(r);
                    ctx.lineWidth = (i === 0 ? 1.2 : 0.9) + 0.19125 * crest;
                    ctx.beginPath();
                    ctx.ellipse(-r, top, 2 * r, 2 * r * aspect);
                    ctx.stroke();
                }

                ctx.fillStyle = "#ff0000";
                ctx.beginPath();
                ctx.arc(0, orbit.wellOffset(0), 1.3 + orbit.holeCharge * 0.5, 0, 2 * Math.PI);
                ctx.fill();
                ctx.restore();
            }

            function drawAccessories(ctx, family, roll, tilt, bearing, front) {
                const moonCount = family === 8 ? 2 : family === 3 ? 1 : 0;
                function oval(x, y, w, h, color) {
                    ctx.beginPath();
                    ctx.ellipse(x-w, y-h, 2*w, 2*h);
                    ctx.fillStyle = color;
                    ctx.fill();
                }
                // Project both halves in the same plane. The globe masks the far half.
                function ring(front) {
                    const phase = orbit.pulse * 0.26 + tilt * 7;
                    const roll = 0.065 * Math.sin(phase);
                    const opening = 0.40 + 0.035 * Math.cos(phase);
                    const start = front ? 0 : Math.PI;
                    const end = start + Math.PI;
                    ctx.save();
                    ctx.rotate(roll);
                    ctx.scale(1, opening);
                    const light = bearing - roll;
                    const dx = Math.cos(light) * 25, dy = Math.sin(light) * 25;
                    const dust = ctx.createLinearGradient(-dx, -dy, dx, dy);
                    dust.addColorStop(0, "#696969");
                    dust.addColorStop(0.55, "#aaaaaa");
                    dust.addColorStop(1, "#ededed");
                    ctx.lineCap = "butt";
                    function band(r, width, color) {
                        ctx.beginPath();
                        ctx.arc(0, 0, r, start, end);
                        ctx.lineWidth = width;
                        ctx.strokeStyle = color;
                        ctx.stroke();
                    }
                    // A broad inner belt and a thin outer strand enclose a clear division.
                    band(20, 4.4, dust);
                    band(24.8, 1.8, "#a8a8a8");
                    ctx.restore();
                }

                function drawMoons(front) {
                    for (let i = 0; i < moonCount; i++) {
                        const phase = orbit.pulse * (i === 0 ? 0.82 : 0.56) + roll * 2 * Math.PI + i * Math.PI;
                        const depth = Math.sin(phase);
                        if ((depth >= 0) !== front)
                            continue;
                        const distance = i === 0 ? 22 : 27;
                        const size = i === 0 ? 3 : 2;
                        oval(distance * Math.cos(phase), distance * depth * 0.48,
                             size, size, i === 0 ? "#aaaaaa" : "#ffffff");
                    }
                }

                ctx.save();
                ctx.rotate(tilt);
                if (family === 5)
                    ring(front);
                drawMoons(front);
                ctx.restore();
            }

            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                ctx.clearRect(0, 0, width, height);
                sheet.drawStars(ctx);
                if (orbit.starsOnly)
                    return;
                for (const meteor of orbit.meteors)
                    sheet.drawMeteor(ctx, meteor);
                for (const shock of orbit.shocks)
                    sheet.drawShock(ctx, shock);
                const contact = orbit.lastRingContact;
                for (const body of orbit.drawnRings)
                    sheet.drawOuterRing(ctx, body, contact);
                sheet.drawGravityWell(ctx);
                sheet.drawPointerAura(ctx);
                for (const collapse of orbit.collapses)
                    sheet.drawCollapse(ctx, orbit.pulse - collapse.start);
                for (const shock of orbit.shocks)
                    sheet.drawFlash(ctx, orbit.pulse - shock.born, shock.big ? 1 : 0);
            }
        }

        Repeater {
            model: orbit.starsOnly ? 0 : orbit.placed.length

            Item {
                id: planet
                required property int index
                readonly property var body: orbit.placed[index]
                readonly property real progress: body?.appearance ?? 0
                // Ease-out-back: the planet condenses, overshoots slightly, settles.
                readonly property real settle: progress >= 1 ? 1
                    : 1 + 2.2 * Math.pow(Math.min(1, progress * 1.15) - 1, 3) + 1.2 * Math.pow(Math.min(1, progress * 1.15) - 1, 2)
                readonly property real growth: progress >= 1 ? 1 : Math.max(0, settle)
                readonly property real hoverLevel: orbit.hoverLevels[body?.windowId] ?? 0
                readonly property real focusLevel: hoverLevel * hoverLevel * (3 - 2 * hoverLevel)
                x: body?.x ?? 0
                y: body?.y ?? 0
                z: 1 + Math.atan(y) / Math.PI
                opacity: Math.min(1, progress * 4)
                scale: (0.1 + 0.9 * growth) * (1 + 0.22 * focusLevel)

                readonly property int seed: (body?.planetSeed ?? 0) | 0
                readonly property int family: Families.familyFor(seed)
                readonly property real roll: (Families.advance(seed) >>> 0) / 4294967296
                readonly property int tiltSeed: Families.advance(Families.advance(seed))
                readonly property real axialTilt: ((tiltSeed >>> 0) / 4294967296 - 0.5) * 1.35
                readonly property real surfaceRadius: [14, 16, 13, 15, 11, 16, 13, 12, 17][family]
                    + (Families.advance(tiltSeed) >>> 0) / 4294967296
                readonly property real lightBearing: Math.atan2(orbit.centerY - y, orbit.centerX - x) - axialTilt
                readonly property bool hasAccessories: family === 3 || family === 5 || family === 8

                ShaderEffect {
                    objectName: "planet-surface"
                    width: 2 * planet.surfaceRadius
                    height: width
                    anchors.centerIn: parent
                    rotation: planet.axialTilt * 180 / Math.PI
                    property real family: planet.family
                    property real spin: (orbit.pulse * (0.48 + 0.36 * planet.roll) + planet.roll * 6.28) % (2 * Math.PI)
                    property real bearing: planet.lightBearing
                    property real highlight: planet.focusLevel
                    property real printMode: orbit.renderMode === "cmyk" ? 1 : 0
                    property color accent: orbit.accent
                    // Print mode writes its marker alpha directly (see Planet.frag).
                    blending: printMode < 0.5
                    // Larger globes give the halftone dots room for gradients.
                    scale: printMode > 0.5 ? 1.4 : 1
                    fragmentShader: Qt.resolvedUrl("Planet.frag.qsb")
                }

                Repeater {
                    model: planet.hasAccessories ? [false, true] : []

                    Canvas {
                        required property bool modelData
                        width: 72
                        height: width
                        anchors.centerIn: parent
                        z: modelData ? 1 : -1
                        readonly property real accessoryFrame: orbit.pulse
                        readonly property int seed: planet.seed
                        onAccessoryFrameChanged: requestPaint()
                        onSeedChanged: requestPaint()
                        onPaint: {
                            const ctx = getContext("2d");
                            ctx.reset();
                            ctx.clearRect(0, 0, width, height);
                            ctx.translate(width / 2, height / 2);
                            sheet.drawAccessories(ctx, planet.family, planet.roll, planet.axialTilt,
                                planet.lightBearing, modelData);
                        }
                    }
                }

                // Hover halo: an expanding ripple plus two rotating comet arcs around the
                // planet. Exists only while hovered, and reuses the shared pulse clock.
                Item {
                    id: halo
                    objectName: "hover-halo"
                    anchors.centerIn: parent
                    // Cancel the parent's scale so the halo keeps true pixel size.
                    scale: 1 / Math.max(0.05, planet.scale)
                    z: 2
                    visible: planet.hoverLevel > 0
                    readonly property real edge: planet.surfaceRadius * (1 + 0.22 * planet.focusLevel)

                    Rectangle {
                        anchors.centerIn: parent
                        width: 2 * (parent.edge + 5 + 16 * planet.focusLevel)
                        height: width
                        radius: width / 2
                        color: "transparent"
                        border.color: orbit.visibleAccent
                        border.width: 1
                        opacity: 0.55 * (1 - planet.focusLevel)
                    }

                    Rectangle {
                        anchors.centerIn: parent
                        width: 2 * (parent.edge + 7)
                        height: width
                        radius: width / 2
                        color: "transparent"
                        border.color: orbit.visibleAccent
                        border.width: 1
                        opacity: 0.35 * planet.focusLevel
                    }

                    // Two counter-rotating arc sweeps with a fading comet tail. The
                    // paths are static; rotation is a GPU transform, so nothing repaints.
                    Repeater {
                        model: [{r: 7, spin: 90, lead: 0.9, width: 1.6}, {r: 12, spin: -55, lead: 0.5, width: 1}]

                        Shape {
                            id: sweep
                            required property var modelData
                            required property int index
                            readonly property real reach: halo.edge + modelData.r
                            width: 2 * reach + 4
                            height: width
                            x: -width / 2
                            y: -height / 2
                            rotation: orbit.pulse * modelData.spin + planet.roll * 360 + index * 120
                            opacity: planet.focusLevel * modelData.lead
                            preferredRendererType: Shape.CurveRenderer

                            // Tail first (dim, long), head on top (bright, short).
                            ShapePath {
                                strokeColor: Qt.alpha(orbit.visibleAccent, 0.35)
                                strokeWidth: sweep.modelData.width
                                fillColor: "transparent"
                                capStyle: ShapePath.RoundCap
                                PathAngleArc {
                                    centerX: sweep.width / 2; centerY: sweep.height / 2
                                    radiusX: sweep.reach; radiusY: sweep.reach
                                    startAngle: -110; sweepAngle: 80
                                }
                            }
                            ShapePath {
                                strokeColor: orbit.visibleAccent
                                strokeWidth: sweep.modelData.width
                                fillColor: "transparent"
                                capStyle: ShapePath.RoundCap
                                PathAngleArc {
                                    centerX: sweep.width / 2; centerY: sweep.height / 2
                                    radiusX: sweep.reach; radiusY: sweep.reach
                                    startAngle: -30; sweepAngle: 36
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: 46 + Math.sin(orbit.pulse * 3) * 1.6
                    height: width
                    radius: width / 2
                    visible: !!planet.body?.urgent
                    color: "transparent"
                    border.color: "#ff0000"
                    border.width: 2
                }

                Canvas {
                    objectName: "spawn-burst"
                    width: 120
                    height: 120
                    anchors.centerIn: parent
                    // Cancel the parent's growth scale so the burst keeps true size.
                    scale: 1 / Math.max(0.05, planet.scale)
                    z: 2
                    visible: planet.progress > 0 && planet.progress < 1
                    readonly property real frame: visible ? planet.progress : 0
                    onFrameChanged: if (visible) requestPaint()
                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.reset();
                        ctx.clearRect(0, 0, width, height);
                        ctx.translate(width / 2, height / 2);
                        const p = planet.progress;
                        ctx.fillStyle = "#ffffff";
                        ctx.strokeStyle = "#ffffff";
                        // Motes spiral in and accrete into the forming planet.
                        const gather = Math.min(1, p / 0.5);
                        if (gather < 1) {
                            for (let i = 0; i < 22; i++) {
                                const start = 44 + (i % 5) * 4;
                                const swirl = i * 2.399 + gather * 1.6;
                                const r = start * Math.pow(1 - gather, 1.6) + 4;
                                ctx.globalAlpha = Math.sin(Math.PI * gather) * 0.9;
                                ctx.beginPath();
                                ctx.arc(r * Math.cos(swirl), r * Math.sin(swirl), 1.1 + (i % 3) * 0.4, 0, 2 * Math.PI);
                                ctx.fill();
                            }
                        }
                        // Ignition flash as the mass collapses.
                        const flash = (p - 0.4) / 0.35;
                        if (flash > 0 && flash < 1) {
                            const glow = ctx.createRadialGradient(0, 0, 0, 0, 0, 12 + 22 * flash);
                            ctx.globalAlpha = Math.sin(Math.PI * flash);
                            glow.addColorStop(0, "rgba(255,255,255,0.95)");
                            glow.addColorStop(1, "rgba(255,255,255,0)");
                            ctx.fillStyle = glow;
                            ctx.beginPath();
                            ctx.arc(0, 0, 12 + 22 * flash, 0, 2 * Math.PI);
                            ctx.fill();
                        }
                        // Two staggered shockwaves roll outward after ignition.
                        for (let ring = 0; ring < 2; ring++) {
                            const q = (p - 0.45 - ring * 0.14) / 0.5;
                            if (q <= 0 || q >= 1)
                                continue;
                            const e = 1 - Math.pow(1 - q, 3);
                            ctx.globalAlpha = Math.pow(1 - q, 2) * (ring ? 0.45 : 0.85);
                            ctx.lineWidth = ring ? 1 : 1.6;
                            ctx.beginPath();
                            ctx.arc(0, 0, 16 + (ring ? 30 : 38) * e, 0, 2 * Math.PI);
                            ctx.stroke();
                        }
                    }
                }
            }
        }

        Canvas {
            id: debris
            anchors.fill: parent
            z: 2
            visible: !orbit.starsOnly && orbit.deaths.length > 0
            readonly property real frame: visible ? orbit.pulse : 0
            onFrameChanged: if (visible) requestPaint()
            onVisibleChanged: if (visible) requestPaint()
            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                ctx.clearRect(0, 0, width, height);
                for (const body of orbit.deaths) {
                    const progress = (orbit.pulse - body.lostAt) / orbit.deathDuration;
                    ctx.save();
                    ctx.globalAlpha = body.appearance * (1 - progress) * (1 - progress);
                    ctx.fillStyle = body.urgent ? "#ff0000" : "#ffffff";
                    for (let particle = 0; particle < 34; particle++) {
                        const angle = particle * 2.399;
                        const distance = body.r * (0.18 + (particle % 7) / 9)
                            + progress * (12 + (particle % 11) * 2.8);
                        const x = Math.round(body.x + Math.cos(angle) * distance);
                        const y = Math.round(body.y + Math.sin(angle) * distance);
                        const size = particle % 4 === 0 && progress < 0.5 ? 2 : 1;
                        ctx.fillRect(x, y, size, size);
                    }
                    ctx.restore();
                }
            }
        }
    }

    // Post-process pass: 1-bit ordered dither, or a CMYK print halftone.
    Loader {
        anchors.fill: parent
        active: orbit.visible && orbit.renderMode !== "cmyk"
        sourceComponent: ShaderEffect {
            property var source: ShaderEffectSource {
                sourceItem: scene
                hideSource: true
                smooth: false
                textureSize: Qt.size(640, 360)
            }
            property size size: Qt.size(640, 360)
            property color ink: orbit.ink
            property color paper: orbit.paper
            property color signal: orbit.visibleAccent
            property color railAccent: orbit.accent
            // Dither once per wallpaper pixel, then scale the result with nearest sampling.
            layer.enabled: true
            layer.textureSize: Qt.size(640, 360)
            layer.smooth: false
            fragmentShader: Qt.resolvedUrl("Dither.frag.qsb")
        }
    }
    Loader {
        anchors.fill: parent
        active: orbit.visible && orbit.renderMode === "cmyk"
        sourceComponent: Item {
            // Pass 1: decode the colour-coded scene into the palette image.
            ShaderEffect {
                id: decoded
                width: 1280
                height: 720
                visible: false
                property var source: ShaderEffectSource {
                    sourceItem: scene
                    hideSource: true
                    smooth: true
                    textureSize: Qt.size(1280, 720)
                }
                property real lightStock: orbit.halftoneStock === "light" ? 1 : 0
                property real vividStock: orbit.halftoneStock === "vivid" ? 1 : 0
                property color ink: orbit.ink
                property color paper: orbit.paper
                property color signal: orbit.visibleAccent
                property color railAccent: orbit.accent
                // Alpha is data (planet weight), not coverage.
                blending: false
                fragmentShader: Qt.resolvedUrl("Decode.frag.qsb")
            }
            // Pass 2: four rotated CMYK dot screens over the softened image.
            ShaderEffect {
                objectName: "orbit-halftone"
                anchors.fill: parent
                // Print at up to 1600 px wide; the GPU cost scales with this area.
                readonly property real printScale: Math.min(1, 1600 / Math.max(1, width))
                property var source: ShaderEffectSource {
                    sourceItem: decoded
                    smooth: true
                    mipmap: true
                    textureSize: Qt.size(1280, 720)
                }
                property size size: Qt.size(Math.round(width * printScale), Math.round(height * printScale))
                property real cellSize: orbit.halftoneDotSize * printScale
                // Mip level near one dot cell, scaled by the smoothing setting.
                property real toneLod: orbit.halftoneSmoothing
                    * Math.log2(Math.max(1, cellSize * 1280 / Math.max(1, size.width)))
                property real sampling: orbit.halftoneSampling === "pixel" ? 1 : 0
                property real overlap: orbit.halftoneOverlap ? 1 : 0
                property real gooeyness: orbit.halftoneGooeyness
                property real softness: orbit.halftoneSoftness
                property real contrast: orbit.halftoneContrast
                property real gridNoise: orbit.halftoneGridNoise
                property real grainMixer: orbit.halftoneGrain
                property real grainOverlay: orbit.halftoneGrainOverlay
                property real grainSize: 0.5
                // Clean separations: no per-ink gain or flood tint.
                property vector4d gains: Qt.vector4d(0, 0, 0, 0)
                property vector4d floods: Qt.vector4d(0, 0, 0, 0)
                readonly property bool press: orbit.halftoneInks !== "digital"
                property color inkC: press ? "#00b3ff" : "#00ffff"
                property color inkM: press ? "#fc4f9d" : "#ff00ff"
                property color inkY: press ? "#ffd900" : "#ffff00"
                property color inkK: press ? "#231f20" : "#000000"
                property color printPaper: press ? "#fbfaf4" : "#ffffff"
                layer.enabled: printScale < 1
                layer.textureSize: size
                layer.smooth: true
                fragmentShader: Qt.resolvedUrl("Halftone.frag.qsb")
            }
        }
    }
    FontLoader {
        id: labelFont
        source: "DepartureMono-Regular.otf"
    }

    Repeater {
        id: labels
        model: orbit.starsOnly ? 0 : orbit.placed.length
        Rectangle {
            id: tag
            required property int index
            readonly property var body: orbit.placed[index]
            readonly property real offset: body ? body.r + (body.urgent ? 8 : 6) : 0
            x: body ? (body.x + offset) * orbit.dot : 0
            y: body ? body.y * orbit.dot - height / 2 : 0
            width: words.implicitWidth + 2 * orbit.dot
            height: words.implicitHeight + 2 * orbit.dot
            visible: orbit.showLabels && orbit.hovered === tag.index && words.text.length > 0
            opacity: body?.appearance ?? 0
            color: orbit.paper

            Text {
                id: words
                anchors.centerIn: parent
                horizontalAlignment: Text.AlignLeft
                color: tag.body?.urgent ? orbit.accent : orbit.ink
                font.family: labelFont.name
                font.pixelSize: orbit.labelSize
                textFormat: Text.PlainText
                text: tag.body?.titles ?? ""
            }

        }
    }

    function hitTest(x, y) {
        for (let i = 0; i < labels.count; i++) {
            const tag = labels.itemAt(i);
            if (tag && tag.visible && tag.opacity > 0.35 && x >= tag.x && x <= tag.x + tag.width && y >= tag.y && y <= tag.y + tag.height)
                return i;
        }
        return under(x / dot, y / dot, -1);
    }

    function ringAt(x: real, y: real): var {
        return ringHit(x / dot, y / dot, ringHitWidth)?.desk ?? null;
    }

    function ringHit(x: real, y: real, maxDistance: real): var {
        const dx = x - centerX;
        const dy = (y - centerY) / squash;
        const radius = Math.hypot(dx, dy);
        if (radius === 0)
            return null;

        // Measure the signed error along the ellipse's local normal.
        const radialScale = radius / Math.hypot(dx, dy / squash);
        let nearest = null;
        let distance = maxDistance;
        for (const body of drawnRings) {
            const radialOffset = radius - idleRingRadius(body.ring);
            const candidate = radialOffset * radialScale;
            if (body.appearance > 0 && Math.abs(candidate) < distance) {
                nearest = {desk: body.desk, radius: body.ring, distance: candidate, radialOffset,
                    cosine: dx / radius, sine: dy / radius};
                distance = Math.abs(candidate);
            }
        }
        return nearest;
    }

    MouseArea {
        id: pointer
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: orbit.dragging >= 0 ? Qt.ClosedHandCursor
            : orbit.hovered >= 0 || orbit.holeTouched
                || (containsMouse && orbit.ringAt(mouseX, mouseY) !== null)
                ? Qt.PointingHandCursor : Qt.ArrowCursor
        property var pressedWindow: null
        property var pressedRing: null
        property bool pressedHole: false
        property point pressPosition
        property bool moved: false

        onEntered: {
            orbit.trackCursor(mouseX, mouseY);
            orbit.hovered = orbit.hitTest(mouseX, mouseY);
        }
        onPositionChanged: event => {
            orbit.trackCursor(event.x, event.y);
            if (pressed && Math.hypot(event.x - pressPosition.x, event.y - pressPosition.y) > 8) {
                moved = true;
                orbit.dragging = pressedWindow === null ? -1
                    : orbit.placed.findIndex(body => body.windowId === pressedWindow);
            }
            orbit.hovered = orbit.dragging < 0 ? orbit.hitTest(event.x, event.y)
                : orbit.under(orbit.hand.x, orbit.hand.y, orbit.dragging);
            orbit.place();
        }
        onPressed: event => {
            const index = orbit.hitTest(event.x, event.y);
            orbit.hovered = index;
            pressedWindow = orbit.placed[index]?.windowId ?? null;
            pressedHole = index < 0
                && orbit.overHole(event.x / orbit.dot, event.y / orbit.dot);
            pressedRing = index < 0 && !pressedHole ? orbit.ringAt(event.x, event.y) : null;
            if (pressedHole)
                orbit.pressWell(true);
            pressPosition = Qt.point(event.x, event.y);
            moved = false;
        }
        onReleased: event => {
            const index = orbit.hitTest(event.x, event.y);
            const releasedWindow = orbit.placed[index]?.windowId ?? null;
            if (!moved && releasedWindow === pressedWindow) {
                const releasedHole = index < 0
                    && orbit.overHole(event.x / orbit.dot, event.y / orbit.dot);
                const releasedRing = index < 0 && !releasedHole ? orbit.ringAt(event.x, event.y) : null;
                if (pressedHole && releasedHole) {
                    orbit.wellClicked();
                } else if (releasedWindow !== null)
                    orbit.workspaceClicked(orbit.placed[index].desk);
                else if (!pressedHole && !releasedHole && releasedRing === pressedRing) {
                    if (releasedRing !== null)
                        orbit.workspaceClicked(releasedRing);
                    else
                        orbit.backgroundClicked();
                }
            }
            if (pressedHole)
                orbit.pressWell(false);
            pressedHole = false;
            orbit.dragging = -1;
            orbit.place();
        }
        onCanceled: {
            if (pressedHole)
                orbit.pressWell(false);
            pressedHole = false;
            orbit.dragging = -1;
            orbit.hovered = -1;
            orbit.place();
        }
        onExited: {
            orbit.cursorInside = false;
            orbit.pointerIdle = 0;
            orbit.pointerDrift = 0;
            orbit.pointerWake = [];
            orbit.hovered = -1;
        }
    }

    Component.onCompleted: syncPlanets()
}
