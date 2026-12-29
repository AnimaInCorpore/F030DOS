/*
 * Run browser/uw2-opening.js against recordings of UW2.EXE in DOS, or of the
 * Falcon program (--falcon, work/falcon_opening.py).
 *
 * A recording (work/dos_tap.py) lists every drawing, palette and script call
 * of a scene with its arguments, the palette in use at every palette change,
 * and the VGA's memory and registers whenever a picture was finished.  The
 * reference must make the same calls in the same order with the same
 * arguments, palettes and pictures.  Time is the recording's: DOS's own speed
 * is not in the reference, so a deadline that both sides reached within SLACK
 * ticks is decided the way DOS decided it.
 *
 * The Falcon's recording is the same, but a picture in it is what the display
 * shows, 64000 bytes in eight planes with the colours of its registers: both
 * have to be those that the reference shows on its VGA.
 * It also says at which ticks a frame or a pause was over and the palettes that
 * change into others were moved on: the reference does it at the same ones.
 *
 * The scene `input` is the menu with keys and a mouse: what the game read of
 * them is in the recording, and the reference reads it there.
 *
 *     node work/opening_check.mjs [--falcon] [title cs000 cs001 cs012 menu input]
 */
import { readFileSync, existsSync, readdirSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import vm from "node:vm";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
vm.runInThisContext(readFileSync(join(root, "browser/uw2-opening.js"), "utf8"), "uw2-opening.js");
const { Opening } = globalThis.UW2Opening;

const FIRST = { title: 9, cs000: 0, cs001: 1, cs012: 10, menu: 3, input: 3 };
const SLACK = 6;
const WORK = process.argv.includes("--falcon") ? 40 : SLACK;    // the longest the calls between two waits take
const NAMES = {
  0: "picture_show", 1: "palette_load", 2: "fade_out", 3: "fade_in", 4: "dac_set", 5: "page_show",
  6: "page_flip", 7: "pan", 8: "split", 9: "event_pump", 10: "cutscene_play", 11: "cutscene_run",
  12: "chunk_play", 13: "page_play", 14: "subtitle_draw", 15: "lback_load", 16: "delta_draw",
  17: "blit", 18: "fatal_error", 19: "main_menu", 20: "buttons_draw", 21: "menu_choose",
  22: "music_track", 23: "font_load", 24: "rect", 25: "rect2", 26: "page_copy", 27: "clip", 28: "text"
};
for (let i = 0; i < 28; i += 1) {
  NAMES[32 + i] = "cmd" + i;
}
/* Not calls: what the game read of the mouse and the keyboard, and what only the Falcon tells. */
const TIMES = Object.assign({ 31: "mouse", 60: "key" },
  process.argv.includes("--falcon") ? { 30: "buttons", 61: "pause", 62: "frame", 63: "service" } : {});
Object.assign(NAMES, TIMES);
const DRAWS = new Set(["page_show", "pan", "split", "subtitle_draw", "lback_load", "delta_draw", "blit",
  "buttons_draw", "rect", "rect2", "page_copy", "text"]);

const falcon = process.argv.includes("--falcon"), other = falcon ? "the Falcon" : "DOS";
const disks = join(root, "work/extracted");
const cache = new Map();
function read(path) {
  if (!cache.has(path)) {
    const at = readdirSync(disks).map(d => join(disks, d, ...path.split("\\"))).find(existsSync);
    cache.set(path, at ? new Uint8Array(readFileSync(at)) : null);
  }
  return cache.get(path);
}

function records(name) {
  const d = readFileSync(join(root, falcon ? "build/falcon/opening" : "build/dos", name, "C/TAP.LOG"));
  const out = [];
  if (falcon) {                         // big-endian numbers
    for (let o = 0; o + 48 <= d.length;) {
      const n = d.readUInt32BE(o + 40);
      d.subarray(o + 4, o + 8).swap32();
      d.subarray(o + 20, o + 36).swap16();
      d.subarray(o + 40, o + 48).swap32();
      o += 48 + n;
    }
  }
  for (let o = 0; o + 48 <= d.length;) {
    const n = d.readUInt32LE(o + 40), args = [];
    for (let i = 0; i < 8; i += 1) {
      args.push(d.readUInt16LE(o + 20 + i * 2));
    }
    const label = NAMES[d[o + 2]];
    if (label) {
      const time = d[o + 2] in TIMES, exact = time && d[o + 2] > 60, tick = d.readUInt32LE(o + 4);
      out.push({ name: label, time, tick: exact ? tick - (tick - args[0] & 0xFFFF) : tick, args, seq: d.readUInt32LE(o + 44),
        data: d.subarray(o + 48, o + 48 + n) });
    }
    o += 48 + n;
  }
  return out;
}

/* The picture of a screen record: work/dos_screen.py has the same reading. */
function scan(d, out) {
  let row = d[0] << 8 | d[1], shift = (d[6] & 7) >> 1;
  const stride = d[2] * 2, compare = d[3] | (d[4] >> 4 & 1) << 8 | (d[5] >> 6 & 1) << 9;
  const size = (d.length - 776) / 4;
  for (let y = 0; y < 200; y += 1) {
    for (let x = 0; x < 320; x += 1) {
      const at = row * 4 + shift + x;
      out[y * 320 + x] = d[776 + (at & 3) * size + (at >> 2)];
    }
    row += stride;
    if (y * 2 === compare || y * 2 + 1 === compare) {
      row = shift = 0;
    }
  }
}

/* The Falcon's picture: sixteen pixels in eight words, the lowest bit first. */
function planes(d, out) {
  for (let i = 0; i < 64000; i += 1) {
    const at = (i & ~15) + (i >> 3 & 1), bit = 7 - (i & 7);
    let v = 0;
    for (let p = 0; p < 8; p += 1) {
      v |= (d[at + p * 2] >> bit & 1) << p;
    }
    out[i] = v;
  }
}

class Done extends Error {}
class Differs extends Error {}

function check(name) {
  const log = records(name), count = { calls: 0, palettes: 0, pictures: 0, close: 0 };
  const seen = new Uint8Array(64000), want = new Uint8Array(64000);
  let at = 0, clock = log[0].tick, dirty = false, late = 0, lateAt = "", idle = 0, up = -1, buttons = 0;
  const fail = why => { throw new Differs(`record ${log[at]?.seq} (${log[at]?.name}) at tick ${clock}: ${why}`); };
  const next = () => {                  // the next call; what the Falcon only counted is not one
    for (let i = at; i < log.length; i += 1) {
      if (!log[i].time) {
        return log[i];
      }
    }
    throw new Done();
  };

  const io = {
    read,
    key() {
      if (up >= 0) {                    // what the game does not ask for is not recorded: let go of it
        const code = up | 0x80;
        up = -1;
        return code;
      }
      const r = log[at];
      if (r?.name !== "key" || clock < r.tick - SLACK) {
        return -1;
      }
      clock = Math.max(clock, r.tick);
      at += 1;
      idle = 0;
      return up = r.args[0] & 0x7F;
    },
    motion() {
      const r = log[at];
      if (r?.name !== "mouse" || clock < r.tick - SLACK) {
        return { x: 0, y: 0 };
      }
      clock = Math.max(clock, r.tick);
      at += 1;
      idle = 0;
      buttons = r.args[2];
      return { x: r.args[0] << 16 >> 16, y: r.args[1] << 16 >> 16 };
    },
    buttons() {
      if (log[at]?.name === "buttons" && clock >= log[at].tick - SLACK) {
        clock = Math.max(clock, log[at].tick);
        buttons = log[at].args[0];
        at += 1;
        idle = 0;
      }
      return buttons;
    },
    tick(what) {
      if (log[at]?.time && log[at].name === what) {
        clock = log[at].tick;
      }
      return clock;
    },
    due(what, gone, ticks, record, turn) {
      if (falcon && Object.values(TIMES).includes(what)) {
        const r = log[at];
        if (r?.name !== what) {
          return false;
        }
        if (gone < ticks - SLACK) {
          fail(`${gone} ticks after the last, not ${ticks}`);
        }
        at += 1;
        idle = 0;
        return true;
      }
      const early = log[at]?.time;      // the Falcon did not find this due yet
      const r = next(), wait = r.tick - clock;
      const palette = r.name === "dac_set", cycle = palette && r.args[0] < 0x100;
      /* What DOS had on its stack there: the record of the page it was at. */
      const index = cycle ? r.args[2] : r.name === "event_pump" ? r.args[0] : -1;
      let yes = gone >= ticks;
      if (what === "cycle" && index === record && r.args[0] === turn.hi - turn.lo + 1 && r.args[1] === turn.lo ||
          what === "service" && palette && !cycle || what === "fade") {
        /* This one is next.  The work before it may have taken time that is not in the clock here. */
        const work = wait <= WORK ? Math.max(wait, 0) : 0;
        yes = !early && gone + work >= ticks - (wait <= WORK ? SLACK : 0);
        clock += yes ? work : 0;
      } else if (Math.abs(gone - ticks) < SLACK && what !== "pause") {
        yes = !early && what === "frame" &&
          (index >= 0 ? index !== record && yes : !palette && (wait <= SLACK ? wait <= 0 : yes));
      }
      count.close += yes !== gone >= ticks ? 1 : 0;
      return yes;
    },
    event(label, args, payload) {
      const r = next();
      if (label === "event_pump") {
        if (!dirty) {
          return;
        }
        dirty = false;
      }
      if (log[at].time) {
        fail(`the reference calls ${label} without it`);
      }
      if (r.name !== label) {
        fail(`the reference calls ${label}(${args.map(v => v?.toString(16))})`);
      }
      args.forEach((v, i) => {
        if (v !== null && (v & 0xFFFF) !== r.args[i]) {
          fail(`argument ${i} is ${(v & 0xFFFF).toString(16)}, ${other} has ${r.args[i].toString(16)}`);
        }
      });
      if (clock > r.tick) {
        if (clock - r.tick > late && r.tick >= (log[at - 1]?.tick ?? 0) && at > 25) {
          late = clock - r.tick;
          lateAt = `${label} ${r.seq}`;
        }
      }
      clock = r.tick;
      if (payload) {
        for (let i = 0; i < 768; i += 1) {
          if (payload[i] !== r.data[i]) {
            fail(`palette entry ${i / 3 | 0}.${i % 3} is ${payload[i]}, ${other} has ${r.data[i]}`);
          }
        }
        count.palettes += 1;
      }
      if (label === "event_pump") {
        if (falcon) {
          planes(r.data.subarray(768), want);
          for (let i = 0; i < 768; i += 1) {
            if (opening.vga.dac[i] !== r.data[i]) {
              fail(`colour ${i / 3 | 0}.${i % 3} is ${opening.vga.dac[i]}, the display has ${r.data[i]}`);
            }
          }
        } else {
          scan(r.data, want);
        }
        opening.vga.scan(seen);
        let bad = 0, first = -1;
        for (let i = 0; i < 64000; i += 1) {
          if (seen[i] !== want[i]) {
            bad += 1;
            first = first < 0 ? i : first;
          }
        }
        if (bad) {
          if (process.env.SHOW) {
            for (let y = (first / 320 | 0) - 3; y < (first / 320 | 0) + 14; y += 1) {
              const line = p => [...p.subarray(y * 320 + first % 320 - 6, y * 320 + first % 320 + 10)].map(v => v.toString(16).padStart(2, "0")).join(" ");
              console.log(line(seen), "  |  ", line(want));
            }
          }
          fail(`${bad} pixels differ, the first at ${first % 320},${first / 320 | 0}: ` +
            `${seen[first]}, ${other} has ${want[first]}`);
        }
        count.pictures += 1;
      }
      dirty ||= DRAWS.has(label);
      count.calls += 1;
      at += 1;
      idle = 0;
    }
  };
  const opening = new Opening(io);
  try {
    for (const wait of opening.main(FIRST[name], name === "menu" || name === "input" ? 0 : 1)) {
      next();
      const r = log[at];
      if (wait === "retrace") {
        clock = Math.max(clock, Math.min(clock + 2, r.tick));
      } else if (clock < r.tick) {
        clock += 1;
      } else if ((idle += 1) > 4) {
        clock += 1;
        if (clock > r.tick + 40) {
          fail("the reference goes on waiting");
        }
      }
    }
    fail("the reference ended");
  } catch (e) {
    if (e instanceof Done) {
      console.log(`${name}: agrees to the end: ${count.calls} calls, ${count.palettes} palettes, ` +
        `${count.pictures} pictures; ${count.close} close deadlines taken from ${other}, latest ${late} ticks at ${lateAt}`);
      return true;
    }
    if (!(e instanceof Differs)) {
      throw e;
    }
    console.log(`${name}: ${count.calls} of ${log.filter(r => !r.time).length} calls agree, then ${e.message}`);
    return false;
  }
}

const names = process.argv.slice(2).filter(v => v !== "--falcon");
const good = (names.length ? names : Object.keys(FIRST)).map(check);
process.exit(good.every(Boolean) ? 0 : 1);
