#!/usr/bin/env python3
"""Check the direct DOS compositor caller and its linkage to the fixture."""
import hashlib
import json
from pathlib import Path
import struct
import zlib

root = Path(__file__).resolve().parents[1]
route_path = root / 'work/qemu_out/compose-caller-20261027/route.json'
raw = route_path.read_bytes()
sha = lambda data: hashlib.sha256(data).hexdigest()
if sha(raw) != '18110e90e77d7481e8c3bb5df85a91c4a126ccea82a50b18538a8f9d4451c1ef':
    raise SystemExit('DOS route identity differs')
route = json.loads(raw)
fixture = json.loads((root / 'tests/fixtures/dos-compose.json').read_text())
exe = (root / 'game/EXE/PANZER.EXE').read_bytes()
blob = zlib.decompress((root / 'tests/fixtures/dos-compose.bin.z').read_bytes())
if (route['status'] != 'CAPTURED' or route['problems'] or not route['hdd_unchanged']
        or route['exe_sha256'] != fixture['authority'] or sha(exe) != fixture['authority']
        or sha(blob) != fixture['binSha256']):
    raise SystemExit('DOS authority or capture invalid')
calls = route['compose_contracts']
if len(calls) != 2 or [c['ret'] - 0x16d000 for c in calls] != [0x163b3, 0x14baf]:
    raise SystemExit('unexpected observed callers')
for call in calls:
    site = call['ret'] - 0x16d000 - 5
    code = exe[site + 0x482a4:site + 0x482a4 + 5]
    if len(code) != 5 or code[0] != 0xe8 or site + 5 + struct.unpack('<i', code[1:])[0] != 0x14bf6:
        raise SystemExit('caller does not encode the compositor call')
    if [p['al'] for p in call['present']] != [4, 3, 2, 1]:
        raise SystemExit('unexpected present sequence')
case = fixture['cases'][0]
entry = case['bitmapBefore']
expected = blob[entry['offset']:entry['offset'] + entry['bytes']]
observed = (route_path.parent / calls[0]['beforeFile']).read_bytes()
if (len(observed) != 307200 or observed != expected
        or sha(observed) != 'becafd9c63acbe03d2d7751978635f20bfd4a4f33127fc637145d41150b5d65d'):
    raise SystemExit('first caller bitmap does not match selected fixture')
print('PASS two direct DOS caller sites; first pre-compose bitmap matches 307200 fixture bytes')
