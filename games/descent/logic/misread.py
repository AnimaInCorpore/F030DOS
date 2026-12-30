"""GCC 15.2 for the 68000s merges `*(to + i) = *(from + i)` into
move.b (a2)+,(d8,a2,d0.l) and means A2 before the increment; the 68030 uses it
after.  Says which objects have that: compile them with -fno-auto-inc-dec.

usage: python3 misread.py OBJDUMP OBJECT...
"""
import os
import re
import subprocess
import sys

bad = 0
for path in sys.argv[2:]:
    text = subprocess.run([sys.argv[1], "-d", "-m", "m68k:68030", path], capture_output=True, text=True, check=True).stdout
    where = ""
    for line in text.splitlines():
        if line.endswith(">:"):
            where = line.split("<")[1][:-2]
        p = line.split("\t")
        m = re.match(r"\w+ (%\w+)@\+,(.*)", p[2]) if len(p) > 2 else None
        if m and re.search(re.escape(m.group(1)) + r"@(?!\+)", m.group(2)):
            print("%s: %s: %s" % (os.path.basename(path), where, p[2]))
            bad = 1
sys.exit(bad)
