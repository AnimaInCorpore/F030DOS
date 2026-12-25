#!/usr/bin/env python3
"""Validate original flag viewport allocation at its caller boundaries."""
import hashlib
import json
from pathlib import Path
import struct
import subprocess
import sys
import zlib

root = Path(__file__).resolve().parents[1]
route_path = Path(sys.argv[1])
subprocess.run([sys.executable, str(root/'tools/check-compose-lineage.py'), str(route_path)],
               check=True, stdout=subprocess.DEVNULL)
route = json.loads(route_path.read_bytes())
events = {e['vaddr']: e for e in route['compose_lineage']}
entry, exit = events[0x536dd], events[0x536e2]
sha = lambda b: hashlib.sha256(b).hexdigest()
arenas = []
for event in (entry, exit):
    a = (route_path.parent/event['arena']['file']).read_bytes()
    if len(a) != 0x33240 or sha(a) != event['arena']['sha256']:
        raise SystemExit('DOS arena digest mismatch')
    arenas.append(a)
before, after = arenas
r0, r1 = entry['registers'], exit['registers']
if ([r0[x] for x in ('EAX','EDX','EBX','ECX')] != [340,127,360,140]
        or entry['stack'][0] != 0 or r1['EAX'] != 8 or r1['ESP'] != r0['ESP']+4):
    raise SystemExit('unexpected original viewport inputs or return')
exe = (root/'game/EXE/PANZER.EXE').read_bytes()
call = exe[0x536dd+0x482a4:0x536e2+0x482a4]
if len(call) != 5 or call[0] != 0xe8 or 0x536e2+struct.unpack('<i',call[1:])[0] != 0x47fa4:
    raise SystemExit('original viewport call differs')
if (struct.unpack_from('<5I', after, 0xc6bc) != (0x1ec3c4,340,127,360,140)
        or before[0xc6bc:0xc6c0] != bytes(4) or before[0xcc4e] != 255 or after[0xcc4e] != 0):
    raise SystemExit('unexpected original viewport row or ownership')
allowed = set(range(0xc6bc,0xc6d0)) | {0xcc4e}
if any(before[i] != after[i] for i in range(0x32d00) if i not in allowed):
    raise SystemExit('unexpected non-stack arena change')
fixture = json.loads((root/'tests/fixtures/dos-compose.json').read_bytes())
blob = zlib.decompress((root/'tests/fixtures/dos-compose.bin.z').read_bytes())
w = fixture['cases'][0]['windowsBefore'][0]
window = blob[w['data']['offset']:w['data']['offset']+w['data']['bytes']]
def part(offset, n): return window[offset-w['offset']:offset-w['offset']+n]
if before[0xc61c:0xc6bc] != part(0xc61c,160) or before[0xcc46:0xcc4e] != part(0xcc46,8):
    raise SystemExit('captured occupied rows differ from viewport-entry state')
print(json.dumps({'authority': route['exe_sha256'], 'routeSha256': sha(route_path.read_bytes()),
                  'entrySha256': sha(before), 'exitSha256': sha(after),
                  'entryRowsHex': before[0xc61c:0xc6d0].hex(),
                  'entryOwnersHex': before[0xcc46:0xcc4f].hex(),
                  'entryRegisters': {k:r0[k] for k in ('EAX','EDX','EBX','ECX','ESP')},
                  'exitRegisters': {k:r1[k] for k in ('EAX','EDX','EBX','ECX','ESP')},
                  'recordHex': (after[0xc6bc:0xc6d0] + after[0xcc4e:0xcc4f]).hex(),
                  'returnRow': r1['EAX']}, indent=2))
