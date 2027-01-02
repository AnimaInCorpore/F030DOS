"""What the translation does not contain: the parts of the program that speak to DOS, the PC's
hardware or the sound driver.  The reference runs them in the lockstep, the Falcon has its own
(rt/).  Target artefact: no DOS counterpart."""
import re

from drivers import ENG, FM
from emit import Emit

# hardware and DOS by hand; what `find` turns up in addition is C library start-up and the like
INSNS = re.compile(r"^(int|in|out|cli|sti|iretd|pushal|popal|pushfd|popfd|lss|std|retf|arpl|smsw|sidt|f[a-z0-9]+|outs[bwd]|bsr|int3)$")
SKIP = {0x8B2EE, ENG + 0x2279}                  # the stack check; the engine's data segment, which is everybody's
# the C library's start and end, its exceptions, running another program, the loader of the sound driver
MORE = {0x8B4CB, 0x8B775, 0x8E69E, 0xB451C, 0xB4521, 0xB0BBB, 0xB2284, 0xB6D94, 0xB7340,
        ENG + 0x24DF, FM + 0xD8C,               # the drivers' measurement of the PC's speed with an interrupt of their own,
        FM + 0xE4E, FM + 0xA1A, FM + 0xA89}     # a wait; a register of the Ad Lib, with the waits it needs
OWN = {ENG + 0x2158, ENG + 0x217A}              # the engine's own stack: rt/engine.s, in both builds
NOT = {0xB71E4}                                 # what follows it in memory does, it does not
# On the Falcon only these are written by hand (rt/falcon); the others are translated, and their
# `int 21h`, `in` and `out` call rt/falcon/dos.s and vga.s
HAND = {0x86E7F, 0x86EFC, 0x86F19, 0x88A61, 0x8D520, 0x895B0,       # interrupts: rt/falcon/host.s
        0x8B4CB, 0x8B775, 0xB0BBB, 0xB451C, 0xB4521, 0xB64FF, 0xB6D94, 0xB75AF,
        0x8D220, 0x8D2BC, 0x8ED68, 0x8FA8C, 0x8FE4C, 0xA4280, 0xAFF2D, 0xAFF61, 0xB09C4,
        0x4C168, 0x23E44,                       # load.s, to be faster
        0x8F2A4,                                # dos.s, to be faster
        0xB3584, 0xB3605, 0xB453C, 0x8C3A4, 0x8FEB7, 0x89600,        # draw.s, to be faster
        # sound.s: what the drivers do to the cards, to the interrupts and to a second screen; the mixing
        FM + 0xA1A, FM + 0xA89, FM + 0xD8C, FM + 0xE4E, FM + 0xE80, FM + 0xFA2, FM + 0x100D, FM + 0x101B, FM + 0x1028, FM + 0x1044,
        ENG + 0xB7E, ENG + 0xC67, ENG + 0xC90, ENG + 0xCCD, ENG + 0xE15, ENG + 0xE41, ENG + 0x2222, ENG + 0x228D, ENG + 0x229B,
        ENG + 0x22A8, ENG + 0x22C4, ENG + 0x24DF, ENG + 0x25D3, ENG + 0x7C88, ENG + 0x7CB3, ENG + 0x7CE3, ENG + 0x7D29, ENG + 0x7D79}

# and these are translated as T_xxxxx, called by an F_xxxxx of rt/falcon/vga.s that does something before or after
WRAP = {0x8E185, 0xB2284, ENG + 0x21AB,         # sound.s
        0x877E0, 0x8BA84, 0x8BB34,              # draw.s: what it leaves to the translation
        0xB2928, 0xB2982, 0xB29C8, 0x3FB04, 0x8FA75, 0x6659A, 0x56048, 0x8E34F,
        0x55A60, 0x56574, 0x6258C, 0x626C0, 0x4D9F8, 0x2F1BC, 0x2E870, 0x2E89C, 0x2E978, 0x8BDC4, 0x8C044}        # view.s
# these paint a picture's, a letter's or a line's pixels onto the display while the view is there: each of their
# bytes is noted in `marks` of view.s (translate/seam.py has found who does)
MARK = (0x4C280, 0x4C4B0, 0x4C994, 0x4CEE4, 0x4D37C, 0x4D444, 0x4D5A0, 0x4D6B8, 0x4D79C)

# Faults of the original that end in a crash there; on the Falcon this comes before the instruction, a label.
# 0x2AD90, the goals: a flight without any (the training) has a list of less than no height, di = -9.  "Down" then moves
# it a line below its place, and the next "up" has 0x8FA8C copy nearly 4 GB.  Such a list does not move.
MEND = {0x2BADA: ("tst.w d5", "bpl mended_2bada", "moveq #0,d5")}
# Loops of the translation that draw.s goes through by hand.  This comes before the loop's head, a label, and leaves it
# nothing to do, or goes on behind it: the same colours? a palette's colours to another one, those that are new to the
# display; a line of a picture in another size.
LOOPS = {0x986D3: ("bsr palette_same",), 0x980E8: ("bsr palette_move",), 0x99726: ("bsr palette_new",),
         0xB408B: ("bsr scaled_row", "bra L_b40f1"), 0xB40CA: ("bsr scaled_same", "bra L_b40f1"), 0xB4110: ("bsr scaled_row", "bra L_b413f")}


def find(f, entries):
    """Functions with such instructions: {address: the instructions}"""
    out = {}
    order = sorted(entries)
    ins = sorted(f.insns)
    k = 0
    for n, a in enumerate(order):
        end = order[n + 1] if n + 1 < len(order) else 1 << 32
        while k < len(ins) and ins[k] < a:
            k += 1
        j = k
        while j < len(ins) and ins[j] < end:
            i = f.insns[ins[j]]
            m = i.mnemonic.split()[-1]
            if INSNS.match(m) and not m.startswith("ins") or re.search(r"\bcr0\b", i.op_str) or "cs:" in i.op_str and m != "jmp" and not Emit.data_there(i, ins[j]):
                out.setdefault(a, []).append(m)
            j += 1
    return {a: w for a, w in out.items() if a not in NOT}
