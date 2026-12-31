// The player's flight in JavaScript against recordings of the original (record_flight.py).
//     node check_flight.mjs FOLDER/*.flight
// Every function is started from the state that the original had before it and must leave the
// same; then whole flights run on their own from the first tick, with nothing but the inputs.
import { basename } from "node:path";
import * as f from "../jsCarpet/flight.mjs";
import { NAMES, load } from "./flight_records.mjs";

function same(what, got, want, names, tick, report) {
    const off = names.filter(n => got[n] !== want[n]);
    const r = report[what] ??= { right: 0, wrong: [] };
    if (off.length) r.wrong.push(`tick ${tick}: ` + off.map(n => `${n} ${got[n]}, DOS ${want[n]}`).join("; "));
    else r.right++;
}

function check(path) {
    const { head, parts, ticks } = load(path), report = {}, map = { height: parts.height, type: parts.type };
    const cases = {}, count = (what, yes) => cases[what] = (cases[what] ?? 0) + !!yes;
    const sine = new Int32Array(parts.sine.buffer.slice(parts.sine.byteOffset, parts.sine.byteOffset + 10240));
    const arc = new Int16Array(parts.arctangent.buffer.slice(parts.arctangent.byteOffset, parts.arctangent.byteOffset + 514));
    const numbers = [0, 1, 2, 3, 8, 9, 10, 11].map(i => parts.constants.readInt32LE(4 * i));
    const own = [f.FASTER, f.SLOWEST, f.FASTEST, f.FADING, f.ASIDE, f.FAR_LEFT, f.FAR_RIGHT, f.SETTLING];
    if (f.SINE.some((v, i) => v !== sine[i]) || f.ARCTANGENT.some((v, i) => v !== arc[i]) || own.some((v, i) => v !== numbers[i])
        || parts.kind.readInt16LE(0xc) !== f.LOW || parts.kind.readInt16LE(0xa) !== f.HIGH) throw new Error("tables differ");
    ticks.forEach((t, n) => {
        if (t[0]) {
            const [right, up] = f.deflection(...t[0].mouse), want = t[0].command;
            same("5590 mouse", { right, up }, want, ["right", "up"], n, report);
        }
        if (t[0] && t[1]) {
            const p = { ...t[0].p };
            f.command(p, t[0].command.right, t[0].command.up, t[0].command.keys);
            same("2a8b0 command", p, t[1].p, NAMES, n, report);
            same("2e080 view", f.view(p, t[1].turn), t[1].view, Object.keys(t[1].view), n, report);
        }
        const next = ticks[n + 1]?.[0];                 // the picture of the tick has been drawn by then
        if (t[1] && next) {
            const off = [...t[1].off];
            f.keepOff(off, t[1].view, map.height);
            const v = t[1].view, i = (v.x + 128 >> 8) - 1, j = (v.y + 128 >> 8) - 1;
            const ground = [[0, 0], [2, 0], [0, 2], [2, 2]].map(([a, b]) => (j + b & 255) << 8 | i + a & 255);
            if (ground.some(k => parts.height[k] !== parts.heightAfter[k]))         // spells build and dig: when, is not recorded
                count("eye over ground that changed, left out", 1);
            else same("1f6e0 eye", { x: off[0], y: off[1] }, { x: next.off[0], y: next.off[1] }, ["x", "y"], n, report);
        }
        if (t[2] && t[3]) {
            const p = { ...t[2].p };
            f.steer(p);
            same("30e70 speeds", p, t[3].p, NAMES, n, report);
        }
        if (t[4] && t[5]) {
            const p = { ...t[4].p }, a = t[4].p, b = t[5].p;
            if (p.pulledBy) return count("pulled, left out", 1);
            f.move(p, map);
            same("2fc00 move", p, b, NAMES, n, report);
            const free = { ...a }, open = { ...map, type: new Uint8Array(65536) };      // which ways the flight takes
            f.move(free, open);
            const wall = map.type[(free.y >> 8 & 255) << 8 | free.x >> 8 & 255] === f.WALL;
            count("ahead", b.speed > 0), count("back", b.speed < 0), count("standing", !b.speed);
            count("aside", a.aside), count("pushed", a.push), count("carried", a.addX || a.addY || a.addZ);
            count("on the ground", b.z === f.ground(map.height, b) + f.LOW);
            count("above the limit", a.z > f.ground(map.height, a) + f.HIGH);
            count("into a wall", wall), count("along it", wall && (a.x !== b.x || a.y !== b.y));
        }
    });
    // on its own: only what comes from outside between two moves is taken over, and counted
    let p = null, alone = 0, outside = {}, longest = 0, run = 0, off = null;
    ticks.forEach((t, n) => {
        if (off || ![0, 1, 2, 3, 4, 5].every(k => t[k])) return;
        if (!p) p = { ...t[0].p };
        const before = n && ticks[n - 1][5]?.p, given = {};
        if (before) for (const k of NAMES) if (t[0].p[k] !== before[k]) given[k] = t[0].p[k];
        for (const k of NAMES) if (t[2].p[k] !== t[1].p[k]) given[k] = t[2].p[k];
        for (const k of NAMES) if (t[4].p[k] !== t[3].p[k]) given[k] = t[4].p[k];
        for (const k of Object.keys(given)) outside[k] = (outside[k] ?? 0) + 1;
        if (Object.keys(given).length) { Object.assign(p, given); run = 0; }
        if (p.pulledBy) return void (off = n);
        const [right, up] = f.deflection(...t[0].mouse);
        f.tick(p, map, { right, up, keys: t[0].command.keys, turn: t[1].turn });
        if (NAMES.some(k => p[k] !== t[5].p[k])) off = n;
        else { alone++; longest = Math.max(longest, ++run); }
    });
    console.log(`${basename(path)}: ${ticks.length} ticks${head.changed.length ? "; map changed: " + head.changed.join(", ") : ""}`);
    let bad = 0;
    for (const [what, r] of Object.entries(report)) {
        console.log(`  ${what}: ${r.right} right, ${r.wrong.length} wrong`);
        for (const w of r.wrong.slice(0, 4)) console.log(`      ${w}`);
        bad += r.wrong.length;
    }
    console.log("  ways: " + Object.entries(cases).map(([k, v]) => `${k} ${v}`).join(", "));
    console.log(`  on its own: ${alone} ticks the same, longest ${longest}` + (off === null ? "" : `, off at tick ${off}`)
        + "; from outside: " + (Object.entries(outside).map(([k, v]) => `${k} ${v}`).join(", ") || "nothing"));
    return bad + (off !== null);
}

let bad = 0;
for (const path of process.argv.slice(2)) bad += check(path);
console.log(bad ? `${bad} WRONG` : "all the same");
process.exitCode = bad ? 1 : 0;
