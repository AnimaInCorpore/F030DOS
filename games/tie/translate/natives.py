"""What the translation does not contain: the parts of the program that speak to DOS, the PC's
hardware or the sound driver.  The reference runs them in the lockstep, the Falcon has its own
(rt/).  Target artefact: no DOS counterpart."""
import re

from emit import Emit

# hardware and DOS by hand; what `find` turns up in addition is C library start-up and the like
INSNS = re.compile(r"^(int|in|out|cli|sti|iretd|pushal|popal|pushfd|popfd|lss|std|retf|arpl|smsw|sidt|f[a-z0-9]+|outs[bwd]|bsr|int3)$")
SKIP = {0x8B2EE}                                # the stack check
# the C library's start and end, its exceptions, running another program, the loader of the sound driver
MORE = {0x8B4CB, 0x8B775, 0x8E69E, 0xB451C, 0xB4521, 0xB0BBB, 0xB2284, 0xB6D94, 0xB7340}
NOT = {0xB71E4}                                 # what follows it in memory does, it does not
# On the Falcon only these are written by hand (rt/falcon); the others are translated, and their
# `int 21h`, `in` and `out` call rt/falcon/dos.s and vga.s
HAND = {0x86E7F, 0x86EFC, 0x86F19, 0x88A61, 0x8D520, 0x895B0,       # interrupts: rt/falcon/host.s
        0x8B4CB, 0x8B775, 0xB0BBB, 0xB2284, 0xB451C, 0xB4521, 0xB64FF, 0xB6D94, 0xB75AF,
        0x8D220, 0x8D2BC, 0x8ED68, 0x8FA8C, 0x8FE4C, 0xA4280, 0xAFF2D, 0xAFF61, 0xB09C4,
        0x4C168, 0x23E44}                       # load.s, to be faster

# and these are translated as T_xxxxx, called by an F_xxxxx of rt/falcon/vga.s that does something before or after
WRAP = {0xB2928, 0xB2982, 0xB29C8, 0x3FB04, 0x8FA75, 0x6659A, 0x56048, 0x8E34F,
        0x55A60, 0x56574, 0x6258C, 0x626C0, 0x4D9F8, 0x2F1BC, 0x2E870, 0x2E89C, 0x2E978, 0x8BDC4, 0x8C044}        # view.s
# these paint a picture's, a letter's or a line's pixels onto the display while the view is there: each of their
# bytes is noted in `marks` of view.s (translate/seam.py has found who does)
MARK = (0x4C280, 0x4C4B0, 0x4C994, 0x4CEE4, 0x4D37C, 0x4D444, 0x4D5A0, 0x4D6B8, 0x4D79C)

# Faults of the original that end in a crash there; on the Falcon this comes before the instruction, a label.
# 0x2AD90, the goals: a flight without any (the training) has a list of less than no height, di = -9.  "Down" then moves
# it a line below its place, and the next "up" has 0x8FA8C copy nearly 4 GB.  Such a list does not move.
MEND = {0x2BADA: ("tst.w d5", "bpl mended_2bada", "moveq #0,d5")}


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
