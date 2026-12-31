// The player's flight on the 68030 (../src/flight.s) against recordings of the original.
//     node check_flight_68k.mjs FOLDER HATARI TOS FOLDER/*.flight
// FOLDER/FLIGHT.TOS (../src/flight_test.s) runs in Hatari, once for each recording; the cases
// are those of check_flight.mjs: every function from the state that the original had, then
// whole flights from the inputs alone.
import { spawn } from "node:child_process";
import { copyFileSync, existsSync, mkdirSync, openSync, readFileSync, rmSync, statSync, writeFileSync } from "node:fs";
import { basename, join, resolve } from "node:path";
import { ARCTANGENT, SINE } from "../jsCarpet/flight.mjs";
import { load } from "./flight_records.mjs";

const FIELDS = ["x", "y", "z", "direction", "pitchAngle", "speed", "rollChange", "pitchChange", "wanted", "moved", "aside",
    "push", "pushTo", "slope", "pulledBy", "roll", "pitch", "addX", "addY", "addZ", "keys"];      // as in flight.s
const VIEW = ["x", "y", "z", "direction", "pitch", "roll"], CASE = 64;
const [folder, hatari, tos, ...paths] = process.argv.slice(2);

function cases({ parts, ticks }) {
    const list = [];
    const add = (which, p, input, want, view) => list[list.push({ which, p, input, want, view }) - 1];
    let last = null;
    ticks.forEach((t, n) => {
        const mouse = t[0]?.mouse ?? [0, 0], c = t[0]?.command, turn = t[1]?.turn ?? 0;
        if (t[0]) add(1, t[0].p, [...mouse, 0, 0], null, null).deflection = [c.right, c.up];
        if (t[0] && t[1]) add(2, t[0].p, [c.right, c.up, c.keys, 0], t[1].p), add(3, t[1].p, [0, 0, 0, turn], t[1].p, t[1].view);
        const next = ticks[n + 1]?.[0];
        if (t[1] && next) {
            const v = t[1].view, off = [...t[1].off], i = (v.x + 128 >> 8) - 1, j = (v.y + 128 >> 8) - 1;
            const same = [[0, 0], [2, 0], [0, 2], [2, 2]].map(([a, b]) => (j + b & 255) << 8 | i + a & 255)
                .every(k => parts.height[k] === parts.heightAfter[k]);              // as in check_flight.mjs
            if (same) add(8, { ...t[1].p, x: v.x, y: v.y }, [...off, 0, 0], null, null).deflection = next.off;
        }
        if (t[2] && t[3]) add(4, t[2].p, [0, 0, 0, 0], t[3].p);
        if (t[4] && t[5] && !t[4].p.pulledBy) add(5, t[4].p, [0, 0, 0, 0], t[5].p);
    });
    ticks.forEach(t => {                       // from outside: begin again from the original's state
        if (![0, 1, 2, 3, 4, 5].every(k => t[k]) || t[4].p.pulledBy) return void (last = null);
        const between = FIELDS.some(k => t[2].p[k] !== t[1].p[k] || t[4].p[k] !== t[3].p[k]);
        if (between) return void (last = null);
        if (!last || FIELDS.some(k => last[k] !== t[0].p[k])) add(7, t[0].p, [0, 0, 0, 0], t[0].p);
        add(6, t[0].p, [...t[0].mouse, t[0].command.keys, t[1].turn], t[5].p, t[1].view);
        last = t[5].p;
    });
    const map = Buffer.alloc(4 * 65536), sine = Buffer.alloc(4 * 2560), arc = Buffer.alloc(2 * 257 + 2);
    for (let i = 0; i < 65536; i++) map[4 * i] = parts.type[i], map[4 * i + 2] = parts.height[i];
    SINE.forEach((v, i) => sine.writeInt32BE(v, 4 * i));
    ARCTANGENT.forEach((v, i) => arc.writeInt16BE(v, 2 * i));
    const head = Buffer.alloc(20), body = Buffer.alloc(CASE * list.length), places = [];
    list.forEach((c, i) => {
        body.writeInt16BE(c.which, CASE * i);
        FIELDS.forEach((k, j) => body.writeInt16BE(c.p[k] << 16 >> 16, CASE * i + 2 + 2 * j));
        c.input.forEach((v, j) => body.writeInt16BE(v << 16 >> 16, CASE * i + 2 + 2 * FIELDS.length + 2 * j));
    });
    let at = head.length + body.length;
    for (const b of [map, sine, arc]) places.push(at), at += b.length;
    head.write("MCF1"), places.forEach((v, i) => head.writeUInt32BE(v, 4 + 4 * i)), head.writeUInt32BE(list.length, 16);
    return { list, file: Buffer.concat([head, body, map, sine, arc]) };
}

async function check(path) {
    const name = basename(path, ".flight"), run = join(folder, "68k-" + name), result = join(run, "RESULT.BIN");
    const { list, file } = cases(load(path)), size = 16 + CASE * list.length;
    rmSync(run, { recursive: true, force: true });
    mkdirSync(run, { recursive: true });
    copyFileSync(join(folder, "FLIGHT.TOS"), join(run, "FLIGHT.TOS"));
    writeFileSync(join(run, "CASES.BIN"), file);
    const log = openSync(join(run, "hatari.log"), "w");
    const p = spawn(resolve(hatari), ["--machine", "falcon", "--cpulevel", "3", "--cpuclock", "16", "--cpu-exact", "true",
        "--mmu", "false", "--videl-contention", "true", "--dsp", "emu", "--memsize", "4", "--ttram", "0", "--monitor", "rgb",
        "--tos", resolve(tos), "--fast-boot", "true", "--patch-tos", "true", "--confirm-quit", "off", "--harddrive", ".",
        "--auto", "C:\\FLIGHT.TOS", "--log-level", "warn", "--alert-level", "fatal", "--sound", "off", "--benchmark",
        "--run-vbls", "4000"],
        { cwd: run, env: { ...process.env, SDL_VIDEODRIVER: "dummy", SDL_AUDIODRIVER: "dummy" }, stdio: ["ignore", log, log] });
    const ended = new Promise(done => p.on("exit", done));
    let over = false;
    ended.then(() => over = true);
    while (!over && !(existsSync(result) && statSync(result).size === size)) await new Promise(r => setTimeout(r, 200));
    p.kill();
    await ended;
    if (!existsSync(result) || statSync(result).size !== size) return `${name}: no result from Hatari, see ${run}/hatari.log`;
    const got = readFileSync(result), report = {}, names = ["", "5590 mouse", "2a8b0 command", "2e080 view", "30e70 speeds",
        "2fc00 move", "whole ticks, on their own", "", "1f6e0 eye"];
    list.forEach((c, i) => {
        if (c.which === 7) return;
        const at = 16 + CASE * i, off = [], end = at + 2 * FIELDS.length;
        const look = (k, place, want) => { const v = got.readInt16BE(place); if (v !== want) off.push(`${k} ${v}, DOS ${want}`); };
        if (c.want) FIELDS.forEach((k, j) => look(k, at + 2 * j, c.want[k] << 16 >> 16));
        if (c.view) VIEW.forEach((k, j) => look("view " + k, end + 2 * j, c.view[k]));
        if (c.deflection) c.deflection.forEach((v, j) => look("result", end + 2 * VIEW.length + 2 * j, v));
        const r = report[names[c.which]] ??= { right: 0, wrong: [] };
        if (off.length) r.wrong.push(`case ${i}: ${off.join("; ")}`); else r.right++;
    });
    const open = got.readUInt32BE(4), ticks = got.readUInt32BE(8), time = got.readUInt32BE(12) / 38.4;
    let bad = open, text = `${name}: a tick takes ${(time / ticks).toFixed(3)} ms (${ticks} ticks)\n`;
    for (const [k, r] of Object.entries(report)) {
        text += `  ${k}: ${r.right} right, ${r.wrong.length} wrong\n` + r.wrong.slice(0, 4).map(w => `      ${w}\n`).join("");
        bad += r.wrong.length;
    }
    if (bad) process.exitCode = 1;
    return text + (open ? `  ${open} calls needed what is not recovered yet` : bad ? "" : "  all the same");
}

(await Promise.all(paths.map(check))).forEach(t => console.log(t));
