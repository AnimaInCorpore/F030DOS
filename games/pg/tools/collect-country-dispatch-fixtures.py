#!/usr/bin/env python3
"""Retain bounded DOS observations of the two Poland country dispatch calls."""
import hashlib
import json
import sys
from pathlib import Path

route_path = Path(sys.argv[1])
route = json.loads(route_path.read_text())
if (route['status'] != 'CAPTURED' or route['problems'] or not route['hdd_unchanged']
        or route['exe_sha256'] != '115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86'):
    raise SystemExit('route is not an accepted unchanged-disk capture')
events = route['country_dispatch']
if [(e['side'], e['phase']) for e in events] != [(0, 'country-entry'), (0, 'country-exit'), (1, 'country-entry'), (1, 'country-exit')]:
    raise SystemExit('country dispatch boundaries are incomplete or out of order')

def arena(event):
    meta = event['arena']
    data = (route_path.parent / meta['file']).read_bytes()
    if len(data) != meta['bytes'] or hashlib.sha256(data).hexdigest() != meta['sha256']:
        raise SystemExit('arena digest mismatch')
    return data

cases = []
for side in range(2):
    entry, end = events[side * 2:side * 2 + 2]
    before, after = arena(entry), arena(end)
    if entry['registers']['EAX'] != side or entry['registers']['EDX'] != 0:
        raise SystemExit('unexpected call arguments')
    rows = []
    seen = set()
    for item in entry['lists']:
        raw = bytes.fromhex(item['hex'])
        if len(raw) < 2 or len(raw) % 2 or raw[-2:] != b'\xff\xff':
            raise SystemExit('invalid equipment list')
        for pos in range(0, len(raw) - 2, 2):
            index = int.from_bytes(raw[pos:pos + 2], 'little')
            if index in seen:
                raise SystemExit('overlapping lists require per-call snapshots')
            seen.add(index)
            offset = 0x179b0 + index * 50
            if offset + 50 > 0x32d90:
                raise SystemExit('equipment row out of scope')
            rows.append({'index': index, 'before': before[offset:offset + 50].hex(),
                         'after': after[offset:offset + 50].hex()})
    changed = {i for i, (a, b) in enumerate(zip(before[:0x32d90], after[:0x32d90])) if a != b}
    expected = {0x179b0 + index * 50 + 40 for index in seen}
    if changed != expected:
        raise SystemExit('unexpected non-stack changes or unchanged selected row')
    cases.append({'side': side, 'dateBytes': before[0x2b82:0x2b85].hex(),
                  'pointerBefore': before[0x178fc:0x17900].hex(),
                  'pointerAfter': after[0x178fc:0x17900].hex(),
                  'lists': entry['lists'], 'rows': rows})
result = {'scope': 'Poland connected no-dialog calls; observed rows only',
          'exeSha256': route['exe_sha256'], 'hddSha256': route['hdd_sha256'],
          'probeSha256': route['loader_state_probe_sha256'], 'cases': cases}
print(json.dumps(result, indent=2))
