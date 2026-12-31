// The player's flight in Magic Carpet, step for step as CARPET.EXE (CD of 1994) does it.
// Records: ../analysis/functions/flight.md.  Checked by ../tools/check_flight.mjs against
// recordings of the original; nothing here reads a file or knows a screen.
//
// Words are kept as the original keeps them: 16 bits, wrapped where it stores them.

export const word = v => v << 16 >> 16;
const divide = (a, b) => Math.trunc(a / b);                     // idiv
const shifted = (v, n) => (v + (v >> 31 & (1 << n) - 1)) >> n;  // shl/sbb/sar: a power of two, towards 0
const sign = v => Math.sign(v);

/** 2048 directions a circle and a quarter more, 16.16.  The original's table at 0x25f7ec. */
export const SINE = Int32Array.from({ length: 2560 }, (_, i) => Math.floor(65536 * Math.sin(Math.PI * i / 1024) + .5));
/** Of 0/256 to 256/256.  The original's table at 0x2623ec. */
export const ARCTANGENT = Int16Array.from({ length: 257 }, (_, i) => Math.trunc(Math.atan(i / 256) * 1024 / Math.PI));

/** Numbers of the program: its longs from 0x25b384 on, and the player's kind of thing at 0x25daf0 (+0xc, +0xa). */
export const FASTER = 16, SLOWEST = -80, FASTEST = 80, FADING = -4;
export const ASIDE = 16, FAR_LEFT = -80, FAR_RIGHT = 80, SETTLING = -4;
export const LOW = 128, HIGH = 1024;
/** The type of cell that nothing flies through: the only one of class 0x100 in MC94_1:00480. */
export const WALL = 8;

/** A player at a place, at rest.  Beside each field its place in the original: thing or, with +, its extension. */
export const player = at => ({
    x: 0, y: 0, z: 0,                   // 48, 4a, 4c
    direction: 0, pitchAngle: 0,        // 1e, 20
    speed: 0,                           // 7e
    keys: 0,                            // +0
    rollChange: 0, pitchChange: 0,      // +4, +6
    wanted: 0, moved: 0, aside: 0,      // +c, +e, +10
    push: 0, pushTo: 0, slope: 0,       // +16, +18, +1c
    pulledBy: 0,                        // +13a
    roll: 0, pitch: 0,                  // +147, +149
    addX: 0, addY: 0, addZ: 0,          // +198, +19a, +19c
    ...at,
});

// DOS: MC94_1:05590; record: analysis/functions/flight.md#5590
/** The mouse's place (0 to 639, 0 to 399) as deflections, -127 to 127, to the right and up. */
export function deflection(x, y) {
    const limit = v => Math.max(-127, Math.min(127, v));
    return [limit(divide(x * 128 - 0xa000, 320)), limit(divide(-(y * 128 - 0x6400), 200))];
}

// DOS: MC94_1:2a8b0, part 2b9d1-2ba60; record: analysis/functions/flight.md#2a8b0
/** The tick's command: roll and pitch go a quarter of the way to twice the deflection. */
export function command(p, right, up, keys) {
    p.rollChange = word(shifted(2 * right - p.roll, 2));
    p.pitchChange = word(shifted(2 * up - p.pitch, 2));
    p.keys = keys;
}

// DOS: MC94_1:2e080; record: analysis/functions/flight.md#2e080
/** What the picture is drawn from.  turn: the tick counter; a push shakes the view at every second tick. */
export function view(p, turn) {
    return {
        x: p.x, y: p.y, z: p.z, direction: p.direction,
        pitch: word((turn & 1) * shifted(p.push, 4) + shifted(p.pitch, 1) - shifted(p.push, 3)), roll: p.roll,
    };
}

// DOS: MC94_1:30e70, part 30e70-3104c; record: analysis/functions/flight.md#30e70
/** The arrow keys (1 forward, 2 back, 4 left, 8 right) as wanted speeds ahead and aside. */
export function steer(p) {
    p.moved = 0;
    let way = p.keys & 1 && p.wanted < FASTEST ? 1 : 0;
    if (p.keys & 2 && p.wanted > SLOWEST) way = -1;
    if (way) {
        p.wanted = word(p.wanted + way * FASTER);
        p.wanted = Math.min(FASTEST, Math.max(SLOWEST, p.wanted));
        p.moved = 1;
    }
    way = p.keys & 8 ? 1 : p.keys & 4 ? -1 : 0;
    if (way) p.aside = word(p.aside + way * ASIDE);
    else {
        const before = sign(p.aside);
        p.aside = word(p.aside + SETTLING * before);
        if (sign(p.aside) !== before) p.aside = 0;
    }
    p.aside = Math.min(FAR_RIGHT, Math.max(FAR_LEFT, p.aside));
}

// DOS: MC94_1:61e00 (called through MC94_1:00bc0); record: analysis/functions/flight.md#61e00
/** Height of the ground at a place, on the triangle that is drawn there.  height: 65536 bytes, y << 8 | x. */
export function ground(height, { x, y }) {
    const column = x >> 8 & 255, row = y >> 8 & 255, u = x & 255, v = y & 255;
    const at = (i, j) => height[(row + j & 255) << 8 | column + i & 255];
    let first = at(0, 0), rise;
    if (column + row & 1) {
        if (u + v < 256) rise = (at(1, 0) - first) * u + (at(0, 1) - first) * v;
        else {                          // from the corner below, and one short of the edge
            first = at(0, 1);
            rise = (at(1, 1) - first) * u + (at(1, 0) - at(1, 1)) * (255 - v);
        }
    } else if (u > v) rise = (at(1, 0) - first) * u + (at(1, 1) - at(1, 0)) * v;
    else rise = (at(1, 1) - at(0, 1)) * u + (at(0, 1) - first) * v;
    return word(first * 32 + (rise >> 3));
}

// DOS: MC94_1:2e420; record: analysis/functions/flight.md#2e420
/** Moves a place by a distance: direction 0 is towards smaller y, a positive slope leads down. */
export function travel(at, direction, slope, distance) {
    if (!distance) return;
    if (slope &= 0x7ff) {
        at.z = word(at.z - (SINE[slope] * distance >> 16));
        distance = word(SINE[slope + 512] * distance >> 16);
    }
    direction &= 0x7ff;
    at.x = word(at.x + (SINE[direction] * distance >> 16));
    at.y = word(at.y - (SINE[direction + 512] * distance >> 16));
}

// DOS: MC94_1:3cc33; record: analysis/functions/flight.md#3cc33
/** Direction of a step, 0 to 0x800. */
export function towards(x, y) {
    if (!x && !y) return 0;
    const wide = Math.abs(x), long = Math.abs(y);
    const part = wide >= long ? ARCTANGENT[Math.trunc(long * 256 / wide)] : ARCTANGENT[Math.trunc(wide * 256 / long)];
    if (x >= 0) {
        if (y >= 0) return wide >= long ? 0x200 + part : 0x400 - part;
        return wide >= long ? 0x200 - part : part;
    }
    if (y >= 0) return wide >= long ? 0x600 - part : 0x400 + part;
    return wide >= long ? 0x600 + part : 0x800 - part;
}

// DOS: MC94_1:3cd7a; record: analysis/functions/flight.md#3cd7a
/** Square root, cut off. */
export const root = v => Math.floor(Math.sqrt(v));

// DOS: MC94_1:2e770; record: analysis/functions/flight.md#2e770
/** Angle between two directions, 0 to 0x400. */
export function between(a, b) {
    const d = Math.abs((a & 0x7ff) - (b & 0x7ff));
    return d > 0x400 ? 0x800 - d : d;
}

// DOS: MC94_1:2fa40 (with MC94_1:2e6b0, 2e6e0, 2e8a0, 00480); record: analysis/functions/flight.md#2fa40
/** Keeps the new place out of walls and off the ground.  False: there is no way on.
 *  At a wall the step is tried along the two axes beside it, shorter the more it is turned. */
export function allowed(p, at, { height, type }) {
    const wall = () => type[(at.y >> 8 & 255) << 8 | at.x >> 8 & 255] === WALL;
    let free = true;
    if (wall()) {
        const x = word(at.x - p.x), y = word(at.y - p.y), z = word(at.z - p.z);
        const direction = towards(x, y), slope = towards(word(p.z - at.z), word(-root(x * x + y * y)));
        const distance = root(x * x + y * y + z * z) & 0xffff;
        const along = axis => {
            Object.assign(at, { x: p.x, y: p.y, z: p.z });
            travel(at, axis, slope, word(shifted((512 - between(direction, axis)) * distance, 9)));
        };
        along(direction & ~511);
        if (wall()) {
            along((direction & ~511) + 512 & 0x7ff);
            free = !wall();
        }
    }
    at.z = Math.max(at.z, word(ground(height, at) + LOW));
    return free;
}

// DOS: MC94_1:2fc00; record: analysis/functions/flight.md#2fc00
/** The player's move of a tick. */
export function move(p, map) {
    if (p.pulledBy) throw new Error("MC94_1:2ff48-300a1, pulled by another thing: not recovered as a contract yet");
    const at = { x: p.x, y: p.y, z: p.z };
    p.roll = word(p.roll + p.rollChange);
    p.pitch = word(p.pitch + p.pitchChange);
    p.direction = shifted(p.roll, 3) + p.direction & 0x7ff;
    p.speed = word(p.speed + FASTER * sign(p.wanted - p.speed));

    const floor = ground(map.height, at);
    const above = Math.max(-256, Math.min(256, divide((at.z - floor - HIGH) * 1024 | 0, HIGH)));
    p.pitchAngle = p.pitch & 0x7ff;
    const nose = p.pitchAngle > 0x400 ? p.pitchAngle - 0x800 : p.pitchAngle;    // up is negative
    if (p.speed && nose && p.speed < 0 === nose > 0)            // climbing: less so towards HIGH, and down above it
        p.slope = shifted(-above * nose, 8);
    else if (p.speed && nose)
        p.slope = p.pitch;
    else if (!p.speed && floor + HIGH < at.z)
        at.z = word(at.z - 8);
    p.slope &= 0x7ff;

    travel(at, p.direction, p.slope, p.speed);
    if (p.aside) travel(at, p.direction + 512, 0, p.aside);
    if (p.push) {
        p.push = Math.min(p.push, 128);
        travel(at, p.pushTo, 0, p.push);
        p.push = word(p.push + FADING * sign(p.push));
        if (Math.abs(p.push) < 4) p.push = 0;
    }
    at.x = word(at.x + p.addX);
    at.y = word(at.y + p.addY);
    at.z = word(at.z + p.addZ);
    p.addX = p.addY = p.addZ = 0;
    if (allowed(p, at, map)) Object.assign(p, at);
}

// DOS: MC94_1:1f6e0, part 1f6e0-1f7de; record: analysis/functions/flight.md#1f6e0
/** The eye keeps away from slopes: off = [x, y] goes an eighth of the way a picture. */
export function keepOff(off, view, height) {
    const column = (view.x >> 8) - ((view.x & 255) < 128), row = (view.y >> 8) - ((view.y & 255) < 128);
    const at = (i, j) => height[(row + j & 255) << 8 | column + i & 255];
    const limit = v => Math.max(-100, Math.min(100, 2 * v));
    const [a, b, c, d] = [at(0, 0), at(2, 0), at(0, 2), at(2, 2)];
    off[0] += limit(a - b + c - d) - off[0] >> 3;
    off[1] += limit(a + b - c - d) - off[1] >> 3;
}

/** N/A - platform replacement: one tick of the route, in the original's order (MC94_1:22e80). */
export function tick(p, map, { right, up, keys, turn }) {
    command(p, right, up, keys);
    const seen = view(p, turn);               // drawn after the tick, from the place before its move
    steer(p);
    move(p, map);
    return seen;
}
