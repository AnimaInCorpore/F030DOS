#!/usr/bin/env python3
"""Record the player's flight in the running original, tick by tick.

    record_flight.py DOSBOX ISO GAME FOLDER LEVEL [--ticks N] [--seed S] [--walls]
                     [--pictures N]

CARPET.EXE (CD of 1994, see ../analysis/landscape.md) runs in DOSBox Staging.  A small recorder is
put into memory that the program leaves alone, and four of its calls are led through it.  Before each
tick the recorder sets the mouse's place and the arrow keys from a list; it changes nothing else, so
all that is recorded was worked out by the original.  It keeps the player's state before and after

    MC94_1:2a8b0  the commands: changes of roll and pitch, view record
    MC94_1:30e70  the keys: wanted speeds
    MC94_1:2fc00  the move

and how far MC94_1:1f6e0 has moved the eye away from slopes in the picture before.

FOLDER/levelN.flight gets a line of JSON (what, how many, places of the fields), the four maps of the
landscape (height, type, light, flags), the tables and constants and the snapshots.  --walls sets
every seventh cell or so to the type that nothing flies through, which few levels have on the way.
--pictures keeps every Nth picture, the view it was drawn from the things in it and the state of their films instead: FOLDER/levelNpictures.screens.

The recordings hold data of the game: they stay in build/ and are never committed.
"""
import argparse
import hashlib
import http.client
import json
import os
import random
import shutil
import struct
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "bench"))
import land                                                                             # noqa: E402

CAVE, LIST, OUT, END = 0x490000, 0x491000, 0x494000, 0x6fc000
STATE, POSITION, MOUSE, KEYS = 0x274f6c, 0x274fc4, 0x2655dc, 0x2f5e20
CONSTANTS, ARCTANGENT = 0x25b384, 0x2623ec
SINE = land.SINE
# call in the program, what it calls, number of its snapshots, has the thing as its argument
CALLS = ((0x20beae, 0x1ef660, None, False), (0x20beb3, 0x2138b0, 0, False),
         (0x219347, 0x219e70, 2, True), (0x21942d, 0x218c00, 4, True))
EXE = "536447866b0ea94c1214451fce12a582dc96a9da8f60828f0661ef4135f1cd4f"
FIELDS = dict(tick=0, kind=4, thing=8, body=(12, 0xa4), ext0=(176, 0x20), ext1=(208, 0x138, 0x68), place=312,
              view=318, command=332, mouse=342, turn=346, aside=350)
STRIDE = 360
THINGS, THING = 1000, 20                # with a picture: what drawing needs of each thing
FILMS, FILMLIST = 96, 0x274f50          # and how far the films in the loaded pictures are
PICTURE = 28 + 64000 + THINGS * THING + FILMS * 4
ASIDE = 0x25af7c                       # how far the eye is off the player's place, x and y

SOURCE = """
.intel_syntax noprefix
.code32
start:  .long 0, {ticks}, {out}                 # COUNT, TICKS, NEXT
        .long input-start, command-start, keys-start, move-start
        .long {every}, 0                        # EVERY so many ticks the picture, 0: snapshots instead
        .set COUNT, {cave}
        .set TICKS, {cave}+4
        .set NEXT, {cave}+8
        .set EVERY, {cave}+28
        .set LAST, {cave}+32

input:  pushad                                  # before the keys and the mouse are looked at
        mov eax, ds:[COUNT]
        mov ecx, ds:[EVERY]
        test ecx, ecx
        jz 3f
        cmp eax, ds:[LAST]
        je 3f
        mov ds:[LAST], eax
        xor edx, edx
        div ecx
        test edx, edx
        jnz 3f
        mov edi, ds:[NEXT]                      # what the last tick has drawn: its view record,
        cmp edi, {end}-{picture}
        ja 3f
        cld
        mov edx, ds:[{state}]
        movsx eax, word ptr [edx+8]
        imul ecx, eax, 0x801
        lea ebx, [ecx+edx+0x340b]
        movzx esi, word ptr [ebx+0x10]
        dec esi
        imul esi, esi, 14
        lea esi, [esi+ebx+0x24a]
        movsd
        movsd
        movsd
        movsw
        xor eax, eax
        stosw
        mov eax, [ebx+0x12]                     # the tick counter,
        stosd
        mov esi, {aside}                        # how far the eye was off
        movsd
        movsd
        mov esi, 0xa0000                        # and the screen
        mov ecx, 16000
        rep movsd
        lea ebx, [edx+0x7463]                   # and the things as they were drawn
        mov ecx, {things}
4:      lea esi, [ebx+0x10]                     # flags, next and previous one in the cell
        movsd
        movsd
        lea esi, [ebx+0x48]                     # x, y, z
        movsd
        movsw
        mov ax, [ebx+0x56]                      # kind of picture
        stosw
        mov ax, [ebx+0x1e]                      # direction
        stosw
        movzx eax, byte ptr [ebx+0x58]          # which picture of a sequence
        stosw
        add ebx, 0xa4
        dec ecx
        jnz 4b
        mov ebx, ds:[{filmlist}]                # the films: number of the picture, step
        movzx ecx, word ptr [ebx]
        mov ebx, [ebx+2]
        mov edx, {films}
5:      cmp dword ptr [ebx], 0
        je 6f
        mov ax, [ebx+0x1a]
        stosw
        mov ax, [ebx+0x16]
        stosw
        dec edx
        jz 7f
6:      add ebx, 0x1c
        dec ecx
        jnz 5b
7:      mov ecx, edx
        xor eax, eax
        rep stosd
        mov ds:[NEXT], edi
3:      mov eax, ds:[COUNT]
        cmp eax, ds:[TICKS]
        jae 1f
        lea esi, [eax*8+{list}]
        mov eax, [esi]
        mov ds:[{mouse}], eax                   # x and y
        mov al, [esi+4]
        mov ds:[{keys}+0x48], al                # forward
        mov al, [esi+5]
        mov ds:[{keys}+0x50], al                # back
        mov al, [esi+6]
        mov ds:[{keys}+0x4b], al                # to the left
        mov al, [esi+7]
        mov ds:[{keys}+0x4d], al                # to the right
1:      popad
        push {input_to}
        ret

command:
        call player
        push eax
        xor ecx, ecx
        call snap
        mov eax, {command_to}
        call eax
        pop edx
        push eax
        mov eax, edx
        mov ecx, 1
        call snap
        inc dword ptr ds:[COUNT]
        pop eax
        ret

keys:   push dword ptr [esp+4]
        mov eax, [esp]
        mov ecx, 2
        call snap
        mov eax, {keys_to}
        call eax
        xchg eax, [esp]
        mov ecx, 3
        call snap
        ret_with_thing

move:   push dword ptr [esp+4]
        mov eax, [esp]
        mov ecx, 4
        call snap
        mov eax, {move_to}
        call eax
        xchg eax, [esp]
        mov ecx, 5
        call snap
        ret_with_thing

player: push edx                                # eax = the player's thing
        mov eax, ds:[{state}]
        movsx edx, word ptr [eax+8]
        imul edx, edx, 0x801
        movzx edx, word ptr [eax+edx+0x3415]
        imul edx, edx, 0xa4
        lea eax, [eax+edx+0x7463]
        pop edx
        ret

snap:   pushad                                  # ecx = which, eax = thing: only the player's
        mov ebx, eax
        cmp dword ptr ds:[EVERY], 0
        jne 2f
        call player
        cmp eax, ebx
        jne 2f
        mov eax, ds:[COUNT]
        cmp ecx, 1                              # the tick is counted between its commands and its move
        jbe 1f
        dec eax
        js 2f
1:      cmp eax, ds:[TICKS]
        jae 2f
        mov edi, ds:[NEXT]
        cmp edi, {end}
        ja 2f
        cld
        stosd
        mov eax, ecx
        stosd
        mov eax, ebx
        stosd
        mov esi, ebx
        mov ecx, 0xa4/4
        rep movsd
        mov esi, [ebx+0xa0]
        mov ecx, 0x20/4
        rep movsd
        mov esi, [ebx+0xa0]
        add esi, 0x138
        mov ecx, 0x68/4
        rep movsd
        mov esi, {position}
        movsd
        movsw
        mov edx, ds:[{state}]
        movsx eax, word ptr [edx+8]
        imul ecx, eax, 0x801
        lea ecx, [ecx+edx+0x340b]
        movzx esi, word ptr [ecx+0x10]          # the view record that was written last
        dec esi
        imul esi, esi, 14
        lea esi, [esi+ecx+0x24a]
        movsd
        movsd
        movsd
        movsw
        imul eax, eax, 10
        lea esi, [eax+edx+0x7413]
        movsd
        movsd
        movsw
        mov esi, {mouse}
        movsd
        mov eax, [ecx+0x12]                     # the tick counter, player block +0x341d
        stosd
        mov esi, {aside}
        movsd
        movsd
        add dword ptr ds:[NEXT], {stride}
2:      popad
        ret
""".replace("ret_with_thing", "pop eax\n        ret")


def inputs(ticks, seed):
    """Mouse x, y (0-639, 0-399) and forward, back, left, right of each tick."""
    r, out = random.Random(seed), []
    x, y = 320, 200

    def hold(n, x, y, *keys):
        out.extend([(x, y) + tuple(keys)] * n)
    hold(10, 320, 200, 0, 0, 0, 0)                              # each control alone, both ways
    hold(30, 320, 200, 1, 0, 0, 0)
    for place in ((560, 200), (80, 200), (320, 60), (320, 340)):
        hold(30, *place, 1, 0, 0, 0)
        hold(12, 320, 200, 0, 0, 0, 0)
    hold(25, 320, 200, 0, 0, 1, 0)
    hold(25, 320, 200, 0, 0, 0, 1)
    hold(12, 320, 200, 0, 0, 1, 1)
    hold(40, 320, 200, 0, 1, 0, 0)
    hold(20, 320, 30, 0, 1, 0, 0)
    hold(20, 320, 370, 0, 1, 0, 0)
    hold(15, 0, 0, 1, 0, 0, 0)
    hold(15, 639, 399, 1, 0, 0, 0)
    keys = [1, 0, 0, 0]
    while len(out) < ticks:                                     # then anything
        if r.random() < .3:
            x, y = r.randrange(640), r.randrange(400)
        if r.random() < .3:
            keys = [r.random() < p for p in (.75, .12, .2, .2)]
        for _ in range(r.randrange(2, 16)):
            x, y = min(639, max(0, x + r.randrange(-25, 26))), min(399, max(0, y + r.randrange(-25, 26)))
            out.append((x, y) + tuple(map(int, keys)))
    return out[:ticks]


def assemble(ticks, every=0):
    """The recorder's code and the places of its four entries; clang only assembles."""
    names = dict(things=THINGS, films=FILMS, filmlist=FILMLIST, aside=ASIDE, cave=CAVE, ticks=ticks, every=every, picture=PICTURE, out=OUT, list=LIST, mouse=MOUSE, keys=KEYS, state=STATE, position=POSITION,
                 stride=STRIDE, end=END - STRIDE, input_to=CALLS[0][1], command_to=CALLS[1][1], keys_to=CALLS[2][1],
                 move_to=CALLS[3][1])
    with tempfile.TemporaryDirectory() as t:
        source, made = os.path.join(t, "r.s"), os.path.join(t, "r.o")
        with open(source, "w") as f:
            f.write(SOURCE.format(**names))
        subprocess.run(["clang", "-target", "i386-pc-linux-gnu", "-c", source, "-o", made], check=True)
        with open(made, "rb") as f:
            elf = f.read()
    table, = struct.unpack_from("<I", elf, 32)
    size, count = struct.unpack_from("<2H", elf, 46)
    parts = [struct.unpack_from("<10I", elf, table + i * size) for i in range(count)]
    code = [elf[q[4]:q[4] + q[5]] for q in parts if q[1] == 1 and q[2] & 4]
    assert len(code) == 1 and not any(q[1] in (4, 9) for q in parts), "the code must need no linking"
    return code[0], [CAVE + n for n in struct.unpack_from("<4I", code[0], 12)]


def main():
    a = argparse.ArgumentParser()
    a.add_argument("dosbox"), a.add_argument("iso"), a.add_argument("game"), a.add_argument("folder")
    a.add_argument("level", type=int), a.add_argument("--ticks", type=int, default=1160)
    a.add_argument("--seed", type=int, default=1), a.add_argument("--walls", action="store_true")
    a.add_argument("--pictures", type=int, default=0, metavar="N", help="instead: every Nth picture with its view")
    a = a.parse_args()
    with open(os.path.join(a.game, "CARPET.EXE"), "rb") as f:
        assert hashlib.sha256(f.read()).hexdigest() == EXE, "another build of CARPET.EXE"
    name = "level%d%s" % (a.level, "walls" if a.walls else "")
    run = os.path.join(a.folder, "run-" + name)
    c = os.path.join(run, "C")
    shutil.rmtree(c, ignore_errors=True)
    shutil.copytree(a.game, os.path.join(c, "CARPET"))
    port, conf = 8400 + a.level + 100 * a.walls + 200 * (a.pictures > 0), os.path.join(run, "dosbox.conf")
    with open(conf, "w") as f:
        f.write(land.CONF.format(port=port, c=os.path.abspath(c), cd=os.path.abspath(a.iso), level=a.level))
    if a.pictures:
        a.ticks, name = min(a.ticks, (END - OUT) // PICTURE * a.pictures), name + "pictures"
    assert (a.pictures or OUT + a.ticks * 6 * STRIDE < END) and a.ticks * 8 <= OUT - LIST, "too many ticks"
    p = subprocess.Popen([a.dosbox, "--noprimaryconf", "--nolocalconf", "--conf", conf],
                         env=dict(os.environ, SDL_VIDEODRIVER="dummy", SDL_AUDIODRIVER="dummy"),
                         stdout=open(os.path.join(run, "dosbox.log"), "w"), stderr=subprocess.STDOUT)

    def ask(kind, path, body=None):
        line = http.client.HTTPConnection("127.0.0.1", port, timeout=20)
        line.request(kind, "/api/v1/memory/" + path, body=body,
                     headers={"Content-Type": "application/octet-stream"} if body else {})
        r = line.getresponse()
        got = r.read()
        line.close()
        if r.status >= 300:
            raise OSError(r.status, got[:200])
        return got

    def read(at, n):
        return b"".join(ask("GET", "%#x/%#x" % (at + i, min(1 << 20, n - i))) for i in range(0, n, 1 << 20))

    def write(at, body):
        for i in range(0, len(body), 4096):
            ask("PUT", "%#x" % (at + i), body[i:i + 4096])
        assert read(at, len(body)) == body

    try:
        end = time.time() + 90
        while True:
            if time.time() > end or p.poll() is not None:
                raise SystemExit("the original did not reach level %d" % a.level)
            time.sleep(1)
            try:
                if read(0x449, 1)[0] == 0x13 and any(read(land.EYE_X, 2)) and any(read(land.HEIGHT, 65536)):
                    break
            except (OSError, http.client.HTTPException):
                pass
        time.sleep(4)
        assert not any(read(CAVE, END - CAVE)), "the recorder's memory is in use"
        if a.walls:                             # set up, not the level's own
            r, kinds = random.Random(a.seed), bytearray(read(land.TYPE, 65536))
            here = [struct.unpack("<H", read(e, 2))[0] >> 8 for e in (land.EYE_X, land.EYE_Y)]
            for i in range(65536):
                if r.random() < .15 and max((i & 255) - here[0] + 1 & 255, (i >> 8) - here[1] + 1 & 255) > 2:
                    kinds[i] = 8
            write(land.TYPE, bytes(kinds))
        code, places = assemble(a.ticks, a.pictures)
        orders = b"".join(struct.pack("<2H4B", *i) for i in inputs(a.ticks, a.seed))
        write(LIST, orders)
        write(CAVE, code)
        maps = [read(m, 65536) for m in (land.HEIGHT, land.TYPE, land.SHADE, land.ANGLE)]
        for (at, to, _, _), new in reversed(list(zip(CALLS, places))):
            assert read(at, 5) == b"\xe8" + struct.pack("<i", to - at - 5), hex(at)
            write(at + 1, struct.pack("<i", new - at - 5))
        began, done = time.time(), 0
        while done < a.ticks:
            assert p.poll() is None and time.time() - began < 240, "stopped at tick %d" % done
            time.sleep(.5)
            done = struct.unpack("<I", read(CAVE, 4))[0]
        time.sleep(.5)
        took = time.time() - began
        used = struct.unpack("<I", read(CAVE + 8, 4))[0] - OUT
        shots = read(OUT, used)
        after = [read(m, 65536) for m in (land.HEIGHT, land.TYPE, land.SHADE, land.ANGLE)]
        tables = read(SINE, 2560 * 4), read(ARCTANGENT, 257 * 2), read(CONSTANTS, 48)
        config = read(struct.unpack("<I", read(0x274f74, 4))[0], 0x100)
        thing = 0 if a.pictures else struct.unpack_from("<I", shots, 8)[0]
        kind = read(struct.unpack("<I", read(thing + 0x9c, 4))[0], 16) if thing else b""
        screen = read(0xa0000, 64000)
        assert read(CAVE + 12, 16) == code[12:28] and read(CAVE + 36, len(code) - 36) == code[36:] and read(LIST, len(orders)) == orders, "overwritten"
    finally:
        p.terminate()
        p.wait()
        shutil.rmtree(c, ignore_errors=True)
    parts = dict(height=maps[0], type=maps[1], shade=maps[2], angle=maps[3], sine=tables[0], arctangent=tables[1],
                 constants=tables[2], config=config, kind=kind, screen=screen, heightAfter=after[0],
                 snapshots=shots)
    head = dict(exe=EXE, level=a.level, ticks=a.ticks, seed=a.seed, walls=a.walls, stride=STRIDE, fields=FIELDS,
                parts={k: len(v) for k, v in parts.items()},
                changed=[k for k, x, y in zip(("height", "type", "shade", "angle"), maps, after) if x != y])
    if a.pictures:
        head.update(stride=PICTURE, fields=dict(view=0, turn=16, aside=20, screen=28, things=64028, films=64028 + THINGS * THING))
    with open(os.path.join(a.folder, name + (".screens" if a.pictures else ".flight")), "wb") as f:
        f.write(json.dumps(head).encode() + b"\n" + b"".join(parts.values()))
    print("%s: %d %s of %d ticks, %.1f ticks a second, maps changed meanwhile: %s"
          % (name, used // head["stride"], "pictures" if a.pictures else "snapshots", a.ticks, a.ticks / took, ", ".join(head["changed"]) or "none"))


if __name__ == "__main__":
    main()
