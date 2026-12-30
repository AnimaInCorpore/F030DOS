"""Places where UW2.EXE's machine code is rewritten before it is translated.

Each replaces a trick that needs the return address or the stack pointer as data by
x86 code that does the same without it; the program's own bytes at every address are
checked first.  Target artefact: no DOS counterpart.
"""

# Unit 1 (seg 0x4b, the list of off-screen areas) has functions with two entries: one
# for C with the arguments on the stack, one for assembler with them in registers.
# A flag in the code segment says how to leave.  Here the C entry calls the other one.
P = []


def c_entry(flag, core, tail):
    d = core - (flag + 4)
    code = b"\x0e\xe8" + (d & 0xFFFF).to_bytes(2, "little") + tail
    P.append((flag, bytes.fromhex("2ec7060a000100"), code.ljust(7, b"\x90")))


def leave(at, jne):
    P.append((at, bytes.fromhex("2e833e0a0001"), b"\x90" * 6))
    P.append((jne, b"\x75", b"\xeb"))


c_entry(0x3333, 0x333A, bytes.fromhex("5dcb"))
c_entry(0x33EB, 0x33F2, bytes.fromhex("5dcb"))
c_entry(0x34C8, 0x34CF, bytes.fromhex("5e5dcb"))
c_entry(0x3541, 0x3548, bytes.fromhex("5dcb"))
leave(0x33D2, 0x33D8)
leave(0x34A2, 0x34A8)
leave(0x3527, 0x352D)
leave(0x359E, 0x35A4)

# Borland's helpers that turn a near call into a far one: pop the return offset, push
# CS and the offset again.  The translation keeps return addresses on its own stack.
for a, code in ((0x14A42, "590e51"), (0x14A49, "590e51"), (0x14A51, "590e51"), (0x14A59, "590e51"),
                (0x14B52, "070e06"), (0x14B81, "070e06"), (0x14BB2, "070e06"), (0x14BDA, "070e06")):
    P.append((a, bytes.fromhex(code), b"\x90\x90\x90"))

# Borland's far heap borrows SS as a third segment register to link a free block in.
P.append((0x14750, bytes.fromhex("8cd3fa8ed0368e060600368c1e06008c1604008ed3fb268c1e04008c060600c3"),
          bytes.fromhex("8ec0268b1e0600268c1e06008c0604008ec3268c1e04008c060600c3").ljust(32, b"\x90")))


# Where the engine's INT 0 handler goes on after a quotient that does not fit: the frame of
# the interrupt is thrown away there (`sti`, `add sp,6`).  The translation jumps without one.
for a in (0x9B58, 0xA56D, 0xBA3D):
    P.append((a, bytes.fromhex("fb83c406"), b"\x90" * 4))

# The engine copies one of two versions of this function over it.  Here it is a jump to one
# of the two (emit.py, near).
P.append((0xC8F4, bytes.fromhex("8bc3f72eb2"), bytes.fromhex("2eff263435")))


def driver(v):
    """The sound driver's macros.  `popf` as a call of an IRET that is the middle byte of
    `or bh,0`, and `push imm` by way of a word on the stack that is changed there."""
    d = bytearray(v)
    n = 0
    for a in range(0x501, 0x42A0):
        if d[a:a + 7] == bytes.fromhex("80cf000ee8faff"):
            d[a:a + 7] = b"\x9d" + b"\x90" * 6
            n += 1
        elif d[a:a + 7] == bytes.fromhex("50558becc74602") and d[a + 9] == 0x5D:
            d[a:a + 10] = b"\x68" + d[a + 7:a + 9] + b"\x90" * 7
            n += 1
    assert n == 105, n
    return bytes(d)


def apply(data):
    d = bytearray(data)
    for a, old, new in P:
        assert d[a:a + len(old)] == old and len(old) == len(new), hex(a)
        d[a:a + len(new)] = new
    return bytes(d)
