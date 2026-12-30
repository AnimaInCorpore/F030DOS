"""Disassemble a file range of UW2.EXE: python translate/show.py 24700 80 [24800 40 ...].  Target artefact."""
import sys
from capstone import CS_ARCH_X86, CS_MODE_16, Cs
from image import EXE
d = EXE.read_bytes()
cs = Cs(CS_ARCH_X86, CS_MODE_16)
for a, n in zip(sys.argv[1::2], sys.argv[2::2]):
    a, n = int(a, 16), int(n, 16)
    p = a
    while p < a + n:
        for i in cs.disasm(d[p:a + n + 16], p):
            if p >= a + n:
                break
            print(f"{i.address:05x} {i.bytes.hex():14s} {i.mnemonic} {i.op_str}")
            p += i.size
        else:
            print(f"{p:05x} {d[p]:02x} db")
            p += 1
    print()
