// The recordings of record_flight.py, for check_flight.mjs and check_flight_68k.mjs.
import { readFileSync } from "node:fs";

// places of the fields in the original's thing and in its extension
export const THING = { direction: 0x1e, pitchAngle: 0x20, x: 0x48, y: 0x4a, z: 0x4c, speed: 0x7e };
export const MORE = {
    rollChange: 4, pitchChange: 6, wanted: 0xc, moved: 0xe, aside: 0x10, push: 0x16, pushTo: 0x18, slope: 0x1c,
    pulledBy: 0x13a, roll: 0x147, pitch: 0x149, addX: 0x198, addY: 0x19a, addZ: 0x19c,
};
export const NAMES = [...Object.keys(THING), ...Object.keys(MORE), "keys"];

export function load(path) {
    const all = readFileSync(path), line = all.indexOf(10), head = JSON.parse(all.subarray(0, line)), parts = {};
    let from = line + 1;
    for (const [name, size] of Object.entries(head.parts)) parts[name] = all.subarray(from, from += size);
    const ticks = [];
    for (let i = 0; i < parts.snapshots.length; i += head.stride) {
        const s = parts.snapshots.subarray(i, i + head.stride), kind = s.readInt32LE(4), p = {};
        for (const [n, at] of Object.entries(THING)) p[n] = s.readInt16LE(12 + at);
        for (const [n, at] of Object.entries(MORE)) p[n] = s.readInt16LE(at < 0x20 ? 176 + at : 208 + at - 0x138);
        p.keys = s.readInt32LE(176);
        const v = [...Array(7)].map((_, k) => s.readInt16LE(318 + 2 * k));
        (ticks[s.readInt32LE(0)] ??= [])[kind] = {
            p, view: { x: v[0], y: v[1], z: v[2], direction: v[3], pitch: v[4], roll: v[5] },
            command: { right: s.readInt8(332 + 3), up: s.readInt8(332 + 4), keys: s.readUInt8(332 + 5) },
            turn: s.readUInt32LE(346), off: [s.readInt32LE(350), s.readInt32LE(354)], mouse: [s.readInt16LE(342), s.readInt16LE(344)],
        };
    }
    return { head, parts, ticks };
}
