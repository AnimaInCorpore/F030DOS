"""What the decoder cannot see by itself in UW2's hand-written modules: drawing (unit 3),
the 3D engine (unit 4) and the glue around it (unit 23).

Every address is a file offset.  The targets of a computed jump are read from the tables
the program itself uses; places the program rewrites while it runs are named with what
the translation does instead.  Target artefact: no DOS counterpart.
"""
from collections import defaultdict

GFX = 0x2E00 + 0x372C * 16      # the drawing module's data (segment 0x372C)
WORLD = 0x2E00 + 0x4FCE * 16    # the engine's model data
TOKENS = 0x54FD4                # 0x4FCE:0x24F4, one word for each command of a model
NTOKENS = 111
# commands the engine rewrites in that table, 0xC7F6 to 0xC86D: number -> what it is when the view
# is level, and when it is not
TWOFOLD = {0x43: (0xB065, 0xB0C1), 0x44: (0xAEB8, 0xAF0B), 0x45: (0xB109, 0xB164), 0x48: (0xB322, 0xB20D),
           0x49: (0xB2CF, 0xB1AC), 0x4A: (0xB36A, 0xB26E), 0x4E: (0xAA0F, 0xA90A)}
DISPATCH = 0xA7AB               # the place that stands for every `jmp [bx+0x24F4]`

# code only reached through addresses computed at run time, or (the last two) handed over as
# arguments: steps of the dissolves, pushed at 0x8B0ED to 0x8B130
ENTRIES = (0x3D48, 0x24DE7, 0x24E1A)
# written by hand (rt/): the decoder stops here.  0x3E49 (by way of 0x3ED8) and 0x4BA4 (by 0x4A71
# or 0x4AFA) run code the program makes; 0x954D rewrites itself; the rest is interrupt handlers.  {entry: far or near}
HANDS = {0x3E49: "far", 0x4A71: "near", 0x4AFA: "near", 0x4BA4: "near", 0x954D: "near", 0x243BC: "near", 0x2475E: "near",
         0x24300: "near",       # finds the kind of processor out
         0x2452D: "near",       # reads a joystick
         0x8160F: "far",        # draws a record of an animation: compiled code, but byte by byte with a port each time
         0x91B90: "far", 0x91DCC: "far",        # the tree of the levels' compressor
         0x8D33: "near", 0x8BC8: "near", 0x8AB7: "near",        # rows of a picture into the video memory, a plane at a time
         0x2510D: "near", 0x25134: "near"}  # the last two put the engine's stack away around a call of compiled code

# The sound library's driver (image.py): its functions by number, its place in the file
DRV = 0xA5080
HANDS |= {DRV + 0x19EB: "far",      # register BL of the card becomes CL
          DRV + 0x1A10: "far",      # AIL_detect_device: looks for the card
          DRV + 0x1A73: "far"}      # the same for itself

# its `pushf` and `popf` mean the interrupts, but for these: the comparison
FLAGWORDS = {DRV + x for x in (0x37DA, 0x37F9, 0x3820, 0x383F)}

# `div` that leaves its block when the quotient does not fit: INT 0 goes to the address in
# 0x60D8:0x05A5.  Handlers not named here put a result in place and go on (rt_ovf).
OVERFLOW = {0x9A70: 0x9B58, 0x9A80: 0x9B58, 0xA521: 0xA56B, 0xA530: 0xA56B, 0xA549: 0xA56D, 0xA557: 0xA56D,
            0xABD1: 0xBA3D, 0xABE2: 0xBA3D}

# immediates the program rewrites: instruction -> which operand is a byte, word or long of the code
PATCHED = {a: 1 for a in (0x9A04, 0x9A72, 0xAB72, 0xABD3, 0x9A0F, 0x9A82, 0xAB7E, 0xABE4, 0xC8DD, 0xC8B9, 0xC8ED, 0xC8D1,
                          0xC8E5, 0xC8C5, 0xC8DA, 0xC8B2, 0xDC6C, 0xDC8F, 0xDC4F, 0xE029, 0xE06A)}
JCC = (0x6C00, 0x6C0E, 0x9287, 0x9296)      # jg or jl
ADDSUB = 0x994C                             # add or sub, and the address of its operand
VARIANT = 0xC8F4                            # 84 bytes copied over it from one of these
VARIANTS = (0xC947, 0xC99A)
VARIED = 0xC8FD, 0xC5                       # a byte that tells them apart, and what the second has there

# Code that leaves by its caller's return: where it does -> the calls it takes with it
DROPS = {0x6961: (0x6971,), 0x6A64: (0x69BE, 0x6A6E), 0x6BDC: (0x6B6D, 0x6B82, 0x6BC1, 0x6BD6), 0x6BDD: (0x7167, 0x5AEC),
         0x9263: (0x91F3, 0x9208, 0x9248, 0x925D), 0x9264: (0x8FA0,), 0x11341: (0x1128E,),
         0xDAA5: (0xDA7B, 0xDA86, 0xDA91, 0xDA9C)}
DROPPOP = {0x6961, 0x6A64, 0x6BDC, 0x6BDD, 0x9263, 0x9264}      # `pop ax` that takes a return address
DROPWORD = {0x11341}                        # the caller had put a word on the stack; it goes, too
JUMP = {0xDA6D: 0xDAA5}                     # SP is noted, and taken back from deeper inside
SAVED = ((0x5FDE, 0x14A0), (0x5FDE, 0x14A2), (0x5FDE, 0xC880))  # where the engine keeps SS and SP

# Loads that run on into a page of expanded memory that does not belong to what is copied:
# the byte has to come from the page that is mapped there
PAGED = {0x8A12, 0x8A44, 0x8A76, 0x8AA8}

VGASEG = 0xA000
NEWSTACK = {0x25177: 0x210C}                # `mov sp` to a small stack in the middle of the engine's data
OTHER_SS = (0x8907,)    # a near function of the drawing module that runs on the engine's stack, too: it does not look at it
OTHER_DS = ()       # near functions of the drawing module that are called with another DS than its own


COMPILED = {0x8160F: 0x820C9, 0x91B90: 0x91DCC, 0x91DCC: 0x91FD0}  # those of HANDS that keep to the compiler's convention, and where they end

# hand-written loops of rt/fast.s, rt/spans.s and rt/pictures.s, called at the head of these blocks; the places in the
# translated code they go on at; functions they do without calling, which lock.py cannot wait for
SHORTCUTS = (0x1E272, 0x1E76B, 0x1F367, 0x8B00F, 0x8B052, 0x2FD68, 0x3D32, 0xE345, 0x3D48, 0x3D79, 0x4019, 0x404C, 0x4263, 0x436E, 0x3DB4, 0x3DD8, 0x92059, 0x925E7, 0x22BDD, 0x8A12, 0x8A44, 0x8A76, 0x8AA8, 0x8AFB5, 0x8AEB6, 0xEE84, 0xDCE5, 0xFB36, 0xFC75,
             0x1120E, 0x1145F, 0x1129E, 0x9499, 0x94DC, 0x8FA6, 0x8FAC,
             0x233B1, 0x23426, 0x22D09, 0x23A7A, 0x23BEE, 0x23E92, 0x2C2F9, 0x2C3AC, 0x2C4C2, 0x3257E, 0x32A64, 0x30CD3, 0x30D16, 0x301DA,
             0x33BFA, 0x2A8F0, 0x2B287, 0x2B3A1, 0x15DF5)
# commands of the engine done entirely by hand, in rt/engine.s
WHOLE = (0xA89D, 0xB109, 0xB065, 0xAEB8, 0xB702, 0xA796, 0xAAF3, 0xD178, 0xD170, 0xD282, 0xD27A, 0xD26F, 0xD0EA, 0xD106, 0x110FE)
READS_DS = (0x22BDD, 0x8A12, 0x8A44, 0x8A76, 0x8AA8)       # of these: that ask for the segment's number in g_ds, not only for its base
GOON = (0xF027, 0xFC16, 0x22BF6, 0xAB2C, 0xD303, 0x23BEE, 0x23C8A, 0x23C6C, 0x23F1F, 0x32BF3, 0x2B34C, 0x2B3DA)
UNSEEN = (0xF09F, 0xDCE5, 0xFC75, 0xFC26, 0xE570, 0xCE48, 0xC8B2, 0xD337,
          0x23A39, 0x3265B, 0x22D09, 0x2C2F9, 0x2C3AC, 0x2C4C2, 0x3257E, 0x301DA, 0x3018E, 0x301B4, 0x2506F, 0x24BA8,
          0x33BFA, 0x2A782, 0x2A579, 0x2A83A, 0x132EA, 0x132C2, 0x14BDD)


def targets(im):
    """Computed jumps and calls: site -> list of targets."""
    u3, u4 = im.units[3], im.units[4]

    def table(at, n, u, base):
        t = []
        for k in n if not isinstance(n, int) else range(n):
            x = u.base + im.u16(base + at + 2 * k)
            if u.lo <= x < u.hi and x != u.base and x not in t:
                t.append(x)
        return t

    T = {}
    tokens = table(0, NTOKENS, u4, TOKENS)
    # words the engine itself puts into the table: 0xC802 to 0xC86D
    tokens += [x for p in TWOFOLD.values() for x in p if x not in tokens]
    T[DISPATCH] = tokens
    rows = [0x8BC8, 0x8CDB, 0x8D33, 0x89C2, 0x8AB7, 0x8E6B, 0x8EBD, 0x3D48, 0x3D79, 0x40CF]        # written at 0x582B to 0x58C5
    for a in (0x5AD7, 0x59BB, 0x5A87):
        T[a] = rows
    poly = table(0xAF2, 10, u3, GFX) + table(0x2CEE, 10, u3, GFX) + [0x891C]
    for a in (0x5E88, 0x692E, 0x69B2, 0x6ACA, 0x6B0E, 0x6E01, 0x6FA8):
        T[a] = poly
    for a in (0x6C34, 0x6C47, 0x6C51):
        T[a] = [0x6C5D, 0x6C61, 0x6C98, 0x6C9C]
    for a in (0x92D2, 0x92DC):
        T[a] = [0x92E8, 0x92EC, 0x933C, 0x9340]
    T[0x4409] = [0x4AFA]
    T[0x44A4] = [0x49FB, 0x4A49]
    T[0x71D3] = [0x7875]
    T[0x71DA] = [0x72B1]
    T[0x895E] = T[0x897A] = T[0x89A1] = [0x3696, 0x5AEC, 0x715D, 0x8934, 0x8F96, 0x8FA6]
    T[0x58E4] = [0x59C3, 0x5A8F]
    T[0x6828] = [0x6836]
    T[0x6C13] = table(0x448A, 12, u3, GFX)
    T[0x929B] = table(0x5E76, 4, u3, GFX)
    T[0x703C] = T[0x704D] = table(0x49C4, 33, u3, GFX)
    T[0x6D6A] = table(0x44A6, 16, u3, GFX)
    T[0x6E57] = T[0x6E68] = table(0x498A, 17, u3, GFX)
    n = 0
    while 0x7311 < u3.base + im.u16(GFX + 0x4C8E + 2 * n) <= 0x77D5:
        n += 1
    T[0x730D] = table(0x4C8E, range(1, n), u3, GFX)
    n = 1
    while 0x791A <= u3.base + im.u16(u3.base + 0x43A3 + 2 * n) < 0x79F3:
        n += 1
    T[0x7916] = table(0x43A3, range(1, n), u3, u3.base)
    T[0x4296] = [0x4217, 0x4242]
    T[0x42DE] = [0x42E3, 0x4329]
    T[0xA1EE] = T[0xACAE] = table(0x15C, 6, u4, WORLD)
    T[0xEF8B] = T[0xF08E] = [0x4925 + 0x93C0, 0x4CBA + 0x93C0, 0x46F0 + 0x93C0, 0x4B30 + 0x93C0]    # 0xF105 to 0xF120
    T[VARIANT] = list(VARIANTS)
    for a in (0x11225, 0x112CC, 0x1148A):
        T[a] = table(0x6D30, 6, u4, u4.base)
    return T
