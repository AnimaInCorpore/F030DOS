#!/usr/bin/env python3
"""The ranges and hashes in a function record against the original's file: check_records.py CARPET.EXE RECORD.md ...

A record's table has a line for each function: | `MC94_1:start` | `start-end` | SHA-256 of the range in the file |.
"""
import hashlib
import re
import sys

PROGRAM = "536447866b0ea94c1214451fce12a582dc96a9da8f60828f0661ef4135f1cd4f"
IN_FILE = 0x4a454                       # of the code object's first byte (../analysis/landscape.md)

with open(sys.argv[1], "rb") as f:
    exe = f.read()
if hashlib.sha256(exe).hexdigest() != PROGRAM:
    raise SystemExit("%s is another program" % sys.argv[1])
bad = 0
for path in sys.argv[2:]:
    with open(path) as f:
        rows = re.findall(r"^\| `MC94_1:([0-9a-f]+)` \| `([0-9a-f]+)-([0-9a-f]+)` \| `([0-9a-f]{64})` \|", f.read(), re.M)
    wrong = [n for n, a, b, h in rows
             if int(n, 16) != int(a, 16) or hashlib.sha256(exe[IN_FILE + int(a, 16):IN_FILE + int(b, 16)]).hexdigest() != h]
    print("%s: %d functions%s" % (path, len(rows), ", WRONG: " + " ".join(wrong) if wrong else ", all as in the file"))
    bad += len(wrong) + (not rows)
sys.exit(bad > 0)
