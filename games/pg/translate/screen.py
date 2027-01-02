"""The copy to the Falcon's screen (rt/falcon/video.s) against a model, on Musashi's 68030.

    python translate/screen.py [N [SEED]]       N times three random rectangles and the vertical blank's refresh
    python translate/screen.py map [N [SEED]]   the map, of which only what is marked is copied (rt/panes.s)
    python translate/screen.py errors [N [SEED]] does that see a mistake?  One bit of the code for it is turned at a time
                                                VIDEO=file: another video.s, to see whether a mistake would be found

What they leave in `shown` must be the rectangles, one over the other, and after refresh the eight planes must be that
picture.  In two of three rounds another copy comes as an interrupt after any number of instructions, in the copy or in
refresh, as the pointer's does.  In half of them the screen's lines are a television's.
The map's bitmap is drawn on, marked, and copied by the driver's functions as a whole or in part, with other pictures
over it, also stretched ones and as an interrupt, and now and then it moves on the screen: each time `shown` has to be
as if all of it were copied.  Target artefact: no DOS counterpart.
"""
import ctypes as C
import os
import random
import re
import subprocess
import sys

import numpy as np

import lock
import pcrun
from build import VASM
from pcrun import HERE

OUT = pcrun.OUT
ORG, SCREEN, FROM, STACK = 0x10000, 0x200000, 0x300000, 0x8000
W, H = 640, 480
C_ = r"""
#include <string.h>
#include "m68k.h"
typedef unsigned char u8; typedef unsigned u32;
u8 ram[0x800000]; static u32 stop; u32 strayed, longest; static int over;
unsigned m68k_read_memory_8(unsigned a) { if (a >= sizeof ram) { strayed = a; return 0; } return ram[a]; }
unsigned m68k_read_memory_16(unsigned a) { return m68k_read_memory_8(a) << 8 | m68k_read_memory_8(a + 1); }
unsigned m68k_read_memory_32(unsigned a) { return m68k_read_memory_16(a) << 16 | m68k_read_memory_16(a + 2); }
unsigned m68k_read_disassembler_8(unsigned a) { return m68k_read_memory_8(a); }
unsigned m68k_read_disassembler_16(unsigned a) { return m68k_read_memory_16(a); }
unsigned m68k_read_disassembler_32(unsigned a) { return m68k_read_memory_32(a); }
void m68k_write_memory_8(unsigned a, unsigned v) { if (a >= sizeof ram) strayed = a; else ram[a] = v; }
void m68k_write_memory_16(unsigned a, unsigned v) { m68k_write_memory_8(a, v >> 8); m68k_write_memory_8(a + 1, v); }
void m68k_write_memory_32(unsigned a, unsigned v) { m68k_write_memory_16(a, v >> 16); m68k_write_memory_16(a + 2, v); }
static u32 left, at, regs[2][15], sp0; static int inside;
static void put(u32 pc, const u32 *r, u32 sp) {
    for (int k = 0; k < 15; k++) m68k_set_reg(k, r[k]);
    sp -= 4; m68k_write_memory_32(sp, stop); m68k_set_reg(M68K_REG_SP, sp); m68k_set_reg(M68K_REG_PC, pc);
}
static u8 saved[65536]; static u32 pcs[2];
void lock_hook(unsigned pc) {           /* before each instruction */
    if (over) return;
    if (pc == stop) { if (inside) { m68k_set_context(saved); inside = 0; } else { over = 1; m68k_end_timeslice(); } return; }
    if (!inside) { longest++; if (left && !--left) { m68k_get_context(saved); inside = 1; put(pcs[1], regs[1], m68k_get_reg(0, M68K_REG_SP) - 64); m68k_end_timeslice(); } }
}
void lock_exit(int n) { strayed = 0xFFFFFFFF; }
/* pc with the registers r; after n instructions, if n is not 0, pc2 with r2 as an interrupt */
int call(u32 pc, const u32 *r, u32 n, u32 pc2, const u32 *r2, u32 sp) {
    static int init; if (!init) { m68k_init(); m68k_set_cpu_type(M68K_CPU_TYPE_68030); init = 1; }
    stop = 0x100; ram[0x100] = ram[0x102] = 0x4E; ram[0x101] = ram[0x103] = 0x71; ram[0x104] = 0x60; ram[0x105] = 0xFA;
    m68k_write_memory_32(0, sp); m68k_write_memory_32(4, pc); m68k_pulse_reset(); m68k_execute(1);
    memcpy(regs[0], r, 60); memcpy(regs[1], r2, 60); pcs[1] = pc2; left = n; inside = over = 0; longest = strayed = 0;
    put(pc, r, sp);
    for (int k = 0; !over && !strayed && k < 200000; k++) m68k_execute(2000);
    return over && !strayed ? 0 : 1;
}
"""


def program():
    lock.library()                                          # Musashi's objects
    c, dll = OUT / "screen.c", OUT / "screen.dll"
    objs = [OUT / f"{x}.o" for x in ("m68kcpu", "m68kops", "softfloat")]
    if not c.exists() or c.read_text() != C_ or not dll.exists():
        c.write_text(C_)
        pcrun.compile_(dll, [c, *objs], ["-shared", "-static-libgcc", "-I", str(lock.MUS)])
    macros = "XBIOS macro\n endm\nGEMDOS macro\n endm\n"
    s = OUT / f"screen-{os.getpid()}.s"
    s.write_text("\n".join(["        mc68030", "B equ $700000", f"        org ${ORG:x}", macros, open(os.environ.get("VIDEO", HERE / "rt/falcon/video.s")).read(), *(f"SH_{x} equ 0" for x in "X0 Y0 X1 Y1 LEFT TOP RIGHT BOTTOM".split()), (HERE / "rt/panes.s").read_text(), "vbls: ds.l 1", "last:"]))
    r = subprocess.run([str(VASM), "-m68030", "-Fbin", "-quiet", "-nowarn=62", "-L", str(s.with_suffix(".lst")), "-Lnf", "-o", str(s.with_suffix(".bin")), str(s)], capture_output=True, text=True)
    assert not r.returncode, r.stderr[:2000]
    sym = {m[2]: int(m[1], 16) for m in re.finditer(r"^([0-9A-F]{8}) (\w+)\s*$", s.with_suffix(".lst").read_text(), re.M)}
    code = s.with_suffix(".bin").read_bytes()
    for x in ".s", ".lst", ".bin":
        s.with_suffix(x).unlink()
    return C.CDLL(str(dll)), code, sym


def planes(px):
    """A picture a byte a pixel -> the Falcon's eight planes."""
    x = px.reshape(-1, 16)
    w = np.zeros((len(x), 8), ">u2")
    for p in range(8):
        w[:, p] = ((x >> p & 1) << np.arange(15, -1, -1)).sum(1)
    return w.tobytes()


def main(n=400, seed=1):
    L, code, sym = program()
    ram = np.ctypeslib.as_array((C.c_uint8 * 0x800000).in_dll(L, "ram"))
    long = lambda a, v, size=4: ram.__setitem__(slice(a, a + size), np.frombuffer(v.to_bytes(size, "big"), np.uint8))
    R = random.Random(seed)
    rs = np.random.RandomState(seed)
    model = np.zeros((H, W), np.uint8)
    far = 0
    for k in range(n):
        line = R.choice((640, 768))
        ram[ORG:ORG + len(code)] = np.frombuffer(code, np.uint8)
        shown = slice(sym["shown"], sym["shown"] + W * H)
        ram[shown] = model.reshape(-1)[::-1]
        long(sym["scr_base"], SCREEN)
        long(sym["scr_line"], line, 2)
        scr = np.full((H, line), 0xAA, np.uint8)
        scr[:, :W] = np.frombuffer(planes(model), np.uint8).reshape(H, W)
        ram[SCREEN:SCREEN + H * line] = scr.reshape(-1)

        def copy(place, over=None):
            """Registers for a copy of a random rectangle, one that covers a place of `over` if that is given, and its doing in the model."""
            w, h = (R.randint(16, 64), R.randint(4, 40)) if over else (R.choice((R.randint(1, 48), R.randint(1, W))), R.choice((R.randint(1, 4), R.randint(1, 60))))
            x, y = R.randint(0, W - w), R.randint(0, H - h)
            if over:
                x, y = (min(max(R.randrange(o.start, o.stop) - R.randrange(n), 0), m - n) for o, n, m in ((over[1], w, W), (over[0], h, H)))
            if R.random() < .3:
                x &= ~15
            step = R.choice((w, w + R.randint(0, 50)))
            # mostly what is there already, with some changes: as the game draws
            px = model[y:y + h, x:x + w].copy()
            kind = R.random() / (2 if over else 1)
            if kind < .3:
                px[:] = rs.randint(0, 256, px.shape)
            elif kind < .9:
                for _ in range(R.randint(1, 6)):
                    a, b = R.randrange(h), R.randrange(w)
                    px[a:a + R.randint(1, 9), b:b + R.randint(1, 20)] = R.randrange(256)
            buf = np.full((h, step), 0x55, np.uint8)
            buf[:, :w] = px
            odd = R.randint(0, 3)
            end = place + 0x40000 - odd
            ram[end - buf.size:end] = buf.reshape(-1)[::-1]
            r = [0] * 15
            r[0], r[1], r[2], r[3], r[6], r[8] = x, y, 0xABCD0000 | h - 1, w, step, end
            return r, (slice(y, y + h), slice(x, x + w)), px

        def run(pc, r, irq):        # irq: after how many instructions at most
            nonlocal far
            r2, where, px = copy(FROM + 0x80000, last) if irq else ([0] * 15, None, None)
            args = (C.c_uint32 * 15)(*r), R.randint(1, irq) if irq else 0, sym["blit"], (C.c_uint32 * 15)(*r2), STACK
            bad = L.call(pc, *args)
            n = C.c_uint32.in_dll(L, "longest").value
            assert not bad, f"round {k}: strayed to {C.c_uint32.in_dll(L, 'strayed').value:x}"
            far = max(far, n)
            return n, (where, px) if irq and args[1] <= n else None

        last = None
        for _ in range(3):
            r, where, px = copy(FROM)
            last = where
            before = model.copy()
            _, second = run(sym["blit"], r, R.choice((0, 300, 3000, 20000)))
            got = ram[shown][::-1].reshape(H, W)
            model[where] = px
            if second:                  # in any order, pixel by pixel
                other = model.copy()
                other[second[0]] = second[1]
                ok = (got == model) | (got == other)
            else:
                ok = got == model
            assert ok.all(), f"round {k}: {(~ok).sum()} pixels of shown are wrong, the first at {np.argwhere(~ok)[0]}; x {r[0]} y {r[1]} w {r[3]} h {(r[2] & 0xFFFF) + 1}, interrupted {bool(second)}"
            model = got.copy()
        x = R.choice((last[1].start, last[1].stop - 1))         # where refresh has something to do
        last = last[0], slice(max(0, x - 3), min(W, x + 4))
        for turn in range(2):           # what an interrupt marks while refresh is at work is the next one's
            _, second = run(sym["refresh"], [0] * 15, 0 if turn else R.choice((0, 3000, 6000, 9000)))
            if second:
                model[second[0]] = second[1]
        got = ram[shown][::-1].reshape(H, W)
        assert (got == model).all(), f"round {k}: refresh changed shown"
        s = ram[SCREEN:SCREEN + H * line].reshape(H, line)
        want = np.frombuffer(planes(model), np.uint8).reshape(H, W)
        d = np.argwhere(s[:, :W] != want)
        assert not len(d), f"round {k}: {len(d)} bytes of the screen are wrong, the first in line {d[0][0]}, group {d[0][1] // 16}"
        assert (s[:, W:] == 0xAA).all(), f"round {k}: something beside the picture"
        assert not int.from_bytes(bytes(ram[sym["drawing"]:sym["drawing"] + 2]), "big"), "drawing is left set"
    print(f"{n} rounds, no difference; up to {far} instructions a call")


def errors(n=40, seed=1):
    """Turns single bits of what the driver does with the map and prints those that the_map does not notice."""
    made = program()
    sym, R, missed = made[2], random.Random(seed), 0
    parts = [(sym[a], min(x for x in sym.values() if x > sym[b])) for a, b in (("to_screen", "to_screen"), ("over_map", "over_map"), ("mark_begin", "mark_clip"), ("mark_screen", "mark_screen"))]
    for k in range(n):
        a, b = R.choice(parts)
        w, bit = R.randrange(a, b) - ORG, 1 << R.randrange(8)
        code = bytearray(made[1])
        code[w] ^= bit
        print(f"try {w + ORG:x} ^ {bit:x}", flush=True)
        for many in 12, 60:
            try:
                the_map(many, seed + k, (made[0], bytes(code), sym), False)
            except Exception:
                break
        else:
            missed += 1
            print(f"not seen: {w + ORG:x} ({max((v, x) for x, v in sym.items() if v <= w + ORG)[1]}) ^ {bit:x}", flush=True)
    print(f"{n} errors, {n - missed} seen")


def the_map(n=300, seed=1, made=None, loud=True):
    L, code, sym = made or program()
    ram = np.ctypeslib.as_array((C.c_uint8 * 0x800000).in_dll(L, "ram"))
    R = random.Random(seed)
    rs = np.random.RandomState(seed)
    B, ARGS = 0x700000, 0x680000                            # the PC's address 0; its stack is at ARGS
    long = lambda a, v: ram.__setitem__(slice(a, a + 4), np.frombuffer((v & 0xFFFFFFFF).to_bytes(4, "big"), np.uint8))
    get = lambda a: int.from_bytes(bytes(ram[a:a + 4]), "big")
    bitmap = lambda at, a, w, h: [long(B - at - 4 * k - 4, x) for k, x in enumerate((a, w - 1, h - 1))]
    ram[ORG:ORG + len(code)] = np.frombuffer(code, np.uint8)
    shown = slice(sym["shown"], sym["shown"] + W * H)
    model = np.zeros((H, W), np.uint8)
    long(sym["scr_base"], SCREEN)
    ram[sym["scr_line"]:sym["scr_line"] + 2] = 640 >> 8, 640 & 255

    def call(name, *regs, irq=0, second=None):
        r = (C.c_uint32 * 15)(*regs)
        r2 = (C.c_uint32 * 15)(*(second[1] if second else ()))
        bad = L.call(sym[name], r, irq, sym[second[0]] if second else 0, r2, STACK)
        assert not bad, f"step {k}: {name} strayed to {C.c_uint32.in_dll(L, 'strayed').value:x}"
        return C.c_uint32.in_dll(L, "longest").value

    def regs(at):
        r = [0] * 15
        r[13], r[14] = B, at
        return r

    def arguments(at, *v):
        for j, x in enumerate(v):
            long(at - 4 * j - 4, x)
        return regs(at)

    def fresh(new):
        """The map's bitmap, w x h pixels at the PC's a."""
        nonlocal a, w, h, pic, place
        if new:
            w, h = R.choice(((555, 426), (555, 426), (R.randint(1, 640), R.randint(1, 480))))
            a = 0x100000 + R.randrange(4)
            place = R.randint(0, W - w), R.randint(0, H - h)
            pic = rs.randint(0, 256, (h, w)).astype(np.uint8)
            write(0, 0, w, h)
        bitmap(0x1000, a, w, h)
        r = [0] * 15
        r[0], r[1], r[2] = a, w - 1, h - 1
        r[13] = B
        call("mark_begin", *r)

    def write(x, y, dx, dy):
        for j in range(y, y + dy):
            e = B - a - j * w - x
            ram[e - dx:e] = pic[j, x:x + dx][::-1]

    def other(at, arg, over=None):
        """A picture of its own somewhere, as it is or in another size -> registers, and its doing."""
        dx, dy = R.randint(1, 90), R.randint(1, 60)
        x, y = R.randint(-20, W - 1), R.randint(-20, H - 1)
        if over:
            x, y = place[0] + R.randrange(w) - dx // 2, place[1] + R.randrange(h) - dy // 2
        sx, sy = (dx, dy) if over or R.random() < .7 else (R.randint(1, 90), R.randint(1, 60))
        q = rs.randint(0, 256, (sy, sx)).astype(np.uint8)
        pa = 0x180000 + at * 0x10000
        ram[B - pa - sx * sy:B - pa] = q.reshape(-1)[::-1]
        bitmap(0x1100 + 0x100 * at, pa, sx, sy)
        def doing(m):
            x0, y0, x1, y1 = max(x, 0), max(y, 0), min(x + dx, W), min(y + dy, H)
            if (sx, sy) == (dx, dy):
                m[y0:y1, x0:x1] = q[y0 - y:y1 - y, x0 - x:x1 - x]
        # a rectangle that the screen cuts is another size: what the driver then does is not this test's
        whole = x >= 0 and y >= 0 and x + dx <= W and y + dy <= H and (sx, sy) == (dx, dy)
        return arguments(arg, 0x1100 + 0x100 * at, x, y, x + dx - 1, y + dy - 1), doing if whole else None

    a = w = h = 0
    pic = place = None
    k, parts, copied = -1, 0, [0, 0]
    fresh(True)
    for k in range(n):
        q = R.random()
        if q < .04:
            fresh(True)
        elif q < .1:
            place = R.randint(0, W - w), R.randint(0, H - h)
        for _ in range(R.choice((0, 1, 1, 2, 5))):          # units move
            dx, dy = R.randint(1, min(w, 70)), R.randint(1, min(h, 50))
            x, y = R.randint(0, w - dx), R.randint(0, h - dy)
            pic[y:y + dy, x:x + dx] = rs.randint(0, 256, (dy, dx)) if R.random() < .7 else R.randrange(256)
            write(x, y, dx, dy)
            r = [0] * 15
            r[6], r[7], r[4], r[5] = x, y, x + dx - 1, y + dy - 1
            call("mark_box", *r)
            if R.random() < .3:                             # a part of the map to the screen, mostly to where it belongs
                px, py = place if R.random() < .8 else (R.randint(0, W - w), R.randint(0, H - h))
                # DOS: export 11 takes a pane
                for j, v in enumerate((0x1000, x, y, x + dx - 1, y + dy - 1)):
                    long(B - 0x1400 - 4 * j - 4, v)
                call("drv_11", *arguments(ARGS, 0x1400, px + x, py + y, px + x + dx - 1, py + y + dy - 1))
                model[py + y:py + y + dy, px + x:px + x + dx] = pic[y:y + dy, x:x + dx]
                parts += 1
        while R.random() < .4:                              # a window
            r, doing = other(0, ARGS)
            call("drv_6", *r)
            if doing:
                doing(model)
            else:
                model = ram[shown][::-1].reshape(H, W).copy()
        r = arguments(ARGS, 0x1000, *place, place[0] + w - 1, place[1] + h - 1)
        second = doing = None
        if R.random() < .5:                                 # the pointer, at any time meanwhile
            r2, doing = other(1, ARGS + 0x1000, True)
            second = "drv_6", r2
        irq = R.choice((R.randint(1, 300), R.randint(1, 3000), R.randint(1, 60000))) if doing else 0
        steps = call("drv_6", *r, irq=irq, second=second if doing else None)
        copied[bool(irq)] += steps
        model[place[1]:place[1] + h, place[0]:place[0] + w] = pic
        got = ram[shown][::-1].reshape(H, W)
        if irq and irq <= steps:                            # its pixels or the map's
            over = model.copy()
            doing(over)
            ok = (got == model) | (got == over)
            assert ok.all(), f"map {k}: {(~ok).sum()} pixels are wrong, the first at {np.argwhere(~ok)[0]}, interrupted after {irq} of {steps}"
            call("drv_6", *r)                               # and the next copy takes the pointer away
            got = ram[shown][::-1].reshape(H, W)
            model = over
            model[place[1]:place[1] + h, place[0]:place[0] + w] = pic
        ok = got == model
        assert ok.all(), f"map {k}: {(~ok).sum()} pixels are wrong, the first at {np.argwhere(~ok)[0]}; the map {w} x {h} at {place}"
    if loud:
        print(f"{n} maps and {parts} parts of them, no difference; {copied[0] // n} instructions a map")


if __name__ == "__main__":
    a = sys.argv[1:]
    what = {"map": the_map, "errors": errors}.get(a[0] if a else "")
    (what or main)(*map(int, a[bool(what):]))
