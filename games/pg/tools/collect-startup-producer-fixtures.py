#!/usr/bin/env python3
"""Validate and retain direct DOS boot producer boundaries and stream calls."""
import base64
import hashlib
import json
from pathlib import Path
import sys
import zlib

ROOT = Path(__file__).resolve().parents[1]
p = Path(sys.argv[1])
raw = p.read_bytes()
r = json.loads(raw)
sha = lambda b: hashlib.sha256(b).hexdigest()
if (r['status'] != 'CAPTURED' or r['problems'] or not r['hdd_unchanged'] or r['qemu_returncode']
        or r['exe_sha256'] != '115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86'):
    raise SystemExit('incomplete or unexpected DOS capture')
events = r['startup_producers']
if [(e['functionId'], e['phase']) for e in events] != [('sub_000382DC', 'entry'), ('sub_000382DC', 'exit'), ('sub_000370CE', 'entry'), ('sub_000370CE', 'exit')]:
    raise SystemExit('unexpected startup producer order')
def data(meta):
    b = (p.parent / meta['file']).read_bytes()
    if len(b) != meta['bytes'] or sha(b) != meta['sha256']:
        raise SystemExit('capture file mismatch')
    return b
arenas = [data(e['arena']) for e in events]
if any(len(a) != 0x33240 for a in arenas):
    raise SystemExit('unexpected arena size')
calls = r['startup_producer_calls']
if [c['kind'] for c in calls] != ['fill', 'open', 'read-count', 'read-rows', 'close']:
    raise SystemExit('unexpected producer call order')
fill, opened, count, rows, closed = calls
if (fill['registersBefore']['EAX'] != 0x1f79b0 or fill['registersBefore']['EBX'] != 0x57e4
        or fill['registersBefore']['EDX'] != 0 or opened['path'].lower() != '..\\dat\\panzequp.eqp'
        or not opened['registersAfter']['EAX']):
    raise SystemExit('unexpected fill or open')
stream = opened['registersAfter']['EAX']
if (count['registersBefore']['ECX'] != stream or rows['registersBefore']['ECX'] != stream
        or closed['registersBefore']['EAX'] != stream or closed['registersAfter']['EAX'] != 0
        or count['registersBefore']['EDX'] != 2 or count['registersBefore']['EBX'] != 1
        or count['registersAfter']['EAX'] != 1 or rows['registersBefore']['EDX'] != 50):
    raise SystemExit('unexpected stream or read contract')
count_data, row_data = data(count['data']), data(rows['data'])
n = int.from_bytes(count_data, 'little')
if (rows['registersBefore']['EBX'] != n or rows['registersAfter']['EAX'] != n
        or rows['registersBefore']['EAX'] != 0x1f79b0 or len(row_data) != n * 50):
    raise SystemExit('unexpected equipment read')
resource = (ROOT / 'game/DAT/PANZEQUP.EQP').read_bytes()
if count_data + row_data != resource or n * 50 > 0x57e4:
    raise SystemExit('read bytes differ from shipped equipment resource')
expected = bytearray(0x57e4)
expected[:len(row_data)] = row_data
for i in range(n):
    o = i * 50
    if expected[o + 20] > 10 and expected[o + 20] != 15:
        expected[o + 40] = 1
if expected != arenas[1][0x179b0:0x179b0+0x57e4]:
    raise SystemExit('direct equipment output differs')
source, output = arenas[2], arenas[3]
mapping = bytes.fromhex('00050c00000006040d080b0002050003000a000700000109')
if output[0x1067c:0x10694] != mapping:
    raise SystemExit('direct country mapping differs')
pos, starts = 0, []
while True:
    if pos >= 8192:
        raise SystemExit('country stream exceeds bound')
    word = int.from_bytes(source[0x24a4+pos*2:0x24a6+pos*2], 'little')
    if word == 0xfffe:
        break
    starts.append(0x1e0000 + 0x24a4 + pos*2)
    while word != 0xffff:
        pos += 1
        if pos >= 8192:
            raise SystemExit('unterminated country stream')
        word = int.from_bytes(source[0x24a4+pos*2:0x24a6+pos*2], 'little')
    pos += 1
pointers = [int.from_bytes(output[0xf23c+4*i:0xf240+4*i], 'little') for i in range(len(starts))]
if len(starts) != 168 or pointers != starts:
    raise SystemExit('direct country pointers differ')
packed = []
for e, a in zip(events, arenas):
    packed.append({**{k: e[k] for k in ('functionId', 'phase', 'at', 'registers')},
        'arenaSha256': sha(a), 'arenaZlibBase64': base64.b64encode(zlib.compress(a, 9)).decode()})
fixture_calls = []
for call in calls:
    item = {k: v for k, v in call.items() if k != 'data'}
    if 'data' in call:
        item['dataHex'] = data(call['data']).hex()
    fixture_calls.append(item)
result = {'exeSha256': r['exe_sha256'], 'hddSha256': r['hdd_sha256'], 'routeSha256': sha(raw),
          'probeSha256': r['startup_producers_probe_sha256'], 'resourceSha256': sha(resource),
          'equipmentCount': n, 'countryListCount': len(starts), 'events': packed, 'calls': fixture_calls}
print(json.dumps(result, indent=2))
