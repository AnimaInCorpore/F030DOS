#!/usr/bin/env python3
"""Compare static producer reconstruction to a downstream DOS arena snapshot."""
import hashlib
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
route_path = Path(sys.argv[1])
route = json.loads(route_path.read_text())
if (route['status'] != 'CAPTURED' or route['problems'] or not route['hdd_unchanged']
        or route['exe_sha256'] != '115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86'):
    raise SystemExit('route is not an accepted unchanged-disk capture')
e = next(x for x in route['loader_state'] if x['functionId'] == 'sub_00037216' and x['phase'] == 'entry')
a = (route_path.parent / e['arena']['file']).read_bytes()
sha = lambda b: hashlib.sha256(b).hexdigest()
if len(a) != e['arena']['bytes'] or sha(a) != e['arena']['sha256']:
    raise SystemExit('arena digest mismatch')
r = (ROOT / 'game/DAT/PANZEQUP.EQP').read_bytes()
count = int.from_bytes(r[:2], 'little')
if len(r) != 2 + count * 50 or count * 50 > 0x57e4:
    raise SystemExit('resource lies outside the selected successful case')
equipment = bytearray(0x57e4)
equipment[:count * 50] = r[2:]
for index in range(count):
    row = index * 50
    if equipment[row + 20] > 10 and equipment[row + 20] != 15:
        equipment[row + 40] = 1
if equipment != a[0x179b0:0x179b0 + len(equipment)]:
    raise SystemExit('DOS equipment arena does not match reconstruction')
expected_mapping = bytes([0,5,12,0,0,0,6,4,13,8,11,0,2,5,0,3,0,10,0,7,0,0,1,9])
if a[0x1067c:0x10694] != expected_mapping:
    raise SystemExit('DOS country mapping differs')
word_base, pos, starts = 0x24a4, 0, []
while True:
    if pos >= 8192:
        raise SystemExit('country list stream exceeds bounded scope')
    word = int.from_bytes(a[word_base + pos * 2:word_base + pos * 2 + 2], 'little')
    if word == 0xfffe:
        break
    starts.append(word_base + pos * 2)
    while word != 0xffff:
        pos += 1
        if pos >= 8192:
            raise SystemExit('unterminated country list')
        word = int.from_bytes(a[word_base + pos * 2:word_base + pos * 2 + 2], 'little')
    pos += 1
sys.path.insert(0, str(ROOT / 'work'))
import le_map
file_offset = le_map.page_off(le_map.objs[1][3]) + word_base
if le_map.d[file_offset:file_offset + 2*(pos+1)] != a[word_base:word_base + 2*(pos+1)]:
    raise SystemExit('country stream differs from executable initialized object data')
if len(starts) != 168:
    raise SystemExit('unexpected list count')
actual = [int.from_bytes(a[0xf23c + 4*i:0xf240 + 4*i], 'little') for i in range(len(starts))]
if actual != [0x1e0000 + x for x in starts]:
    raise SystemExit('DOS country pointers do not match stream traversal')
print(json.dumps({'executableSha256': route['exe_sha256'], 'arenaSha256': e['arena']['sha256'],
    'equipmentResourceSha256': sha(r), 'equipmentCount': count, 'equipmentOutputSha256': sha(equipment),
    'mappingHex': expected_mapping.hex(), 'listCount': len(starts), 'listStreamSha256': sha(a[word_base:word_base + 2*(pos+1)]),
    'pointerTableSha256': sha(a[0xf23c:0xf23c+4*len(starts)])}, indent=2))
