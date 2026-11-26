.pragma library

const meshes = [];
const grayscale = [];
const accent = [];

function makeMesh(family) {
    const rows = 16, columns = 36;
    const points = [], faces = [];
    const phase = family * 1.83;
    for (let row = 0; row <= rows; row++) {
        const lat = Math.PI * (row / rows - 0.5);
        for (let col = 0; col < columns; col++) {
            const lon = 2 * Math.PI * (col + (row % 2) * 0.5) / columns;
            const x = Math.cos(lat) * Math.sin(lon);
            const y = Math.sin(lat);
            const z = Math.cos(lat) * Math.cos(lon);
            points.push([x, y, z]);
        }
    }
    function triangle(a, b, c) {
        const p = points[a], q = points[b], r = points[c];
        const x = (p[0]+q[0]+r[0])/3, y = (p[1]+q[1]+r[1])/3;
        const z = (p[2]+q[2]+r[2])/3;
        const lon = Math.atan2(x,z) + phase;
        let tone, accented = false;
        if (family === 0) {
            // Broad fault valleys, a colored seam, and bright shelves of ice.
            const fault = Math.abs(Math.sin(2*lon + 2.8*y + 0.65*Math.sin(5*y)) *
                                   Math.cos(3*y - x));
            accented = fault < 0.12;
            tone = accented ? 210 : fault < 0.34 ? 24 : 220 + 32*Math.sin(4*x+3*z+phase);
        } else if (family === 1) {
            const storm = Math.hypot(1.9*Math.sin(lon/2), 2.6*(y-0.22));
            const band = Math.sin(10*y + 0.85*Math.sin(2*lon+4*y));
            accented = storm < 0.34 || (storm > 0.62 && band < -0.90);
            if (storm < 0.62)
                tone = storm < 0.34 ? 230 : storm < 0.46 ? 30 : 250;
            else
                tone = accented ? 198 : band < -0.32 ? 35 : band > 0.2 ? 242 : 145;
        } else if (family === 2) {
            // Basalt plains broken by bright lava veins.
            const vein = Math.abs(Math.sin(4*lon + 5*y + Math.sin(7*y)));
            accented = vein < 0.27;
            tone = accented ? 255 : vein < 0.48 ? 138 : 40 + 26*Math.cos(7*y - 3*lon);
        } else if (family === 3) {
            // Dark oceans frame irregular continents and polar caps.
            const land = Math.cos(2*lon - 2*y) + 0.6*Math.sin(5*lon + 8*y);
            accented = land < 0.36 && Math.abs(y) < 0.77;
            tone = Math.abs(y) > 0.77 ? 248 : accented ? 102 : 186 + 49*Math.sin(8*y - lon);
        } else if (family === 4) {
            // A bare moon with circular impact basins and bright rims.
            const basin = Math.min(Math.hypot(x - 0.45, y + 0.38, z - 0.81),
                                   Math.hypot(x + 0.61, y - 0.26, z - 0.75),
                                   Math.hypot(x - 0.50, y - 0.46, z + 0.73));
            tone = basin < 0.27 ? 48 : basin < 0.39 ? 245 : 140 + 36*Math.sin(17*y + 6*lon);
        } else if (family === 5) {
            // A ringed giant with fine, uninterrupted cloud belts.
            const belt = Math.sin(21*y + 0.21*Math.sin(3*lon));
            accented = belt < -0.75;
            tone = accented ? 218 : 170 + 76*belt;
        } else if (family === 6) {
            // Bright dunes with narrow ridges and shadowed slopes.
            const dune = Math.sin(15*lon + 8*y + 4*Math.sin(5*y));
            tone = dune > 0.45 ? 252 : dune < -0.32 ? 80 : 175;
        } else if (family === 7) {
            // A dark carbon planet with bright staggered plates.
            const row = Math.floor((y + 1) * 4);
            const plate = Math.abs(Math.sin(6*lon + (row % 2)*Math.PI/2));
            const seam = Math.abs(Math.sin(4*Math.PI*(y + 1)));
            accented = plate > 0.58 && seam > 0.35;
            tone = accented ? 220 : 35;
        } else {
            // A bright cloud world with two large spiral systems.
            const dx = Math.sin(lon), dy = y - 0.23*Math.cos(lon);
            const distance = Math.hypot(dx, dy);
            const spiral = Math.cos(2*Math.atan2(dy, dx) + 14*distance);
            tone = spiral > 0.15 ? 255 : spiral < -0.55 ? 63 : 158;
        }
        faces.push([a,b,c,tone,accented]);
    }
    for (let row=0; row<rows; row++) {
        for (let col=0; col<columns; col++) {
            const a=row*columns+col, b=row*columns+(col+1)%columns;
            const c=a+columns, d=b+columns;
            if (row%2) { triangle(a,c,d); triangle(a,d,b); }
            else { triangle(a,c,b); triangle(b,c,d); }
        }
    }
    return {points, faces, projected: new Float64Array(points.length * 3)};
}

function draw(ctx, family, spin, radius, lx, ly) {
    const mesh = meshes[family] || (meshes[family] = makeMesh(family));
    const ca=Math.cos(spin), sa=Math.sin(spin);
    const points = mesh.projected;
    for (let i = 0; i < mesh.points.length; i++) {
        const [x, y, z] = mesh.points[i];
        const rotatedZ = z * ca - x * sa;
        const offset = i * 3;
        points[offset] = x * ca + z * sa;
        points[offset + 1] = 0.96 * y - 0.28 * rotatedZ;
        points[offset + 2] = 0.28 * y + 0.96 * rotatedZ;
    }
    for (const face of mesh.faces) {
        const a = face[0] * 3, b = face[1] * 3, c = face[2] * 3;
        const ax = points[a], bx = points[b], cx = points[c];
        const ay = points[a + 1], by = points[b + 1], cy = points[c + 1];
        if ((bx - ax) * (cy - ay) - (by - ay) * (cx - ax) >= 0)
            continue;
        const diffuse = ((ax + bx + cx) * lx * 0.8 + (ay + by + cy) * ly * 0.8 +
                         (points[a + 2] + points[b + 2] + points[c + 2]) * 0.6) / 3;
        const v=Math.min(255,Math.round(face[3]*(0.48+0.64*Math.max(0,diffuse))));
        // The wallpaper shader maps green-biased faces to the configured accent ink.
        const palette = face[4] ? accent : grayscale;
        const green = v / 255;
        const redBlue = face[4] ? v / 510 : green;
        ctx.fillStyle = palette[v] ?? (palette[v] = Qt.rgba(redBlue, green, redBlue, 1));
        ctx.beginPath();
        ctx.moveTo(radius * ax, radius * ay);
        ctx.lineTo(radius * bx, radius * by);
        ctx.lineTo(radius * cx, radius * cy);
        ctx.closePath();
        ctx.fill();
    }
}
