#!/usr/bin/env python3
"""Validate the DOS bitmap captures around selected pre-compositor calls."""
import argparse
import hashlib
import json
from pathlib import Path
import struct

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('route', type=Path)
args = parser.parse_args()
route = json.loads(args.route.read_bytes())
root = Path(__file__).resolve().parents[1]
authority = '115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86'
sha = lambda b: hashlib.sha256(b).hexdigest()
exe = (root/'game/EXE/PANZER.EXE').read_bytes()
if (route['status'] != 'CAPTURED' or route['problems'] or not route['hdd_unchanged']
        or route['exe_sha256'] != authority or sha(exe) != authority):
    raise SystemExit('invalid capture or DOS authority')
events = route['compose_lineage']
if not events or len({e['vaddr'] for e in events}) != len(events):
    raise SystemExit('missing or duplicate lineage observations')
frames = {}
for e in events:
    path = args.route.parent / e['file']
    frame = path.read_bytes()
    if len(frame) != 307200 or sha(frame) != e['sha256'] or e['descriptor'][1:3] != [639, 479]:
        raise SystemExit(f'invalid frame at {e["vaddr"]:x}')
    frames[e['vaddr']] = frame
if 0x163ae not in frames:
    raise SystemExit('selected compositor caller not observed')
calls = route['compose_contracts']
matching = [c for c in calls if c['ret'] - 0x16d000 == 0x163b3]
if len(matching) != 1 or (args.route.parent / matching[0]['beforeFile']).read_bytes() != frames[0x163ae]:
    raise SystemExit('caller boundary and compositor entry differ')
if any(e['at'] > matching[0]['at'] for e in events):
    raise SystemExit('lineage observation occurred after the selected compositor entry')
if 0x1611d not in frames:
    raise SystemExit('selected earlier boundary not observed')
by_address = {e['vaddr']: e for e in events}
if (0x15857 in by_address and
        by_address[0x15857]['registers']['ESP'] - 24 != by_address[0x1611d]['registers']['EBP']):
    raise SystemExit('entry and later boundary are not the same stack frame')
entry_caller = None
entries = [e for e in events if e['vaddr'] == 0x15857 and 'stack' in e]
if entries:
    callsite = entries[0]['stack'][0] - 0x16d000 - 5
    code = exe[callsite + 0x482a4:callsite + 0x482a9]
    if len(code) != 5 or code[0] != 0xe8 or callsite + 5 + struct.unpack('<i', code[1:])[0] != 0x15857:
        raise SystemExit('entry return address is not a direct call to sub_00015857')
    entry_caller = f'{callsite:05x}'
    if callsite in frames and frames[callsite] != frames[0x15857]:
        raise SystemExit('caller and callee entry bitmap differ')
shape_resource = None
draw = by_address.get(0x5349f)
if draw and 'shape' in draw:
    shape = (args.route.parent / draw['shape']['file']).read_bytes()
    shipped = (root/'game/DAT/CAMPMAP.SHP').read_bytes()
    if (len(shape) != draw['shape']['bytes'] or sha(shape) != draw['shape']['sha256']
            or shape != shipped or draw['shapeHeaderHex'] != shape[:64].hex()
            or draw['clip'] != [0x1ec3c4, 0, 0, 639, 479]
            or draw['stack'][0] != 0x1ec61c or draw['stack'][2:5] != [0, 0, 0]):
        raise SystemExit('shape image or arguments do not match selected resource draw')
    shape_resource = {'name': 'CAMPMAP.SHP', 'bytes': len(shape), 'sha256': sha(shape)}
flag_resource = None
flag = by_address.get(0x53701)
if flag and 'sprite' in flag:
    image = (root/'game/DAT/FLAGS.SHP').read_bytes()
    header = bytes.fromhex(flag['shapeHeaderHex'])
    sprite = (args.route.parent/flag['sprite']['file']).read_bytes()
    start = flag['sprite']['offset']
    if (flag['stack'][2:5] != [15, 0xffffffec, 0xffffffdc]
            or flag['clip'] != [0x1ec3c4, 340, 127, 360, 140]
            or image[:len(header)] != header or len(sprite) != flag['sprite']['bytes']
            or sha(sprite) != flag['sprite']['sha256'] or image[start:start+len(sprite)] != sprite
            or frames[0x53701] != frames[0x534a4] or frames[0x53706] != frames[0x14063]):
        raise SystemExit('flag draw resource, arguments, or bitmap lineage differs')
    flag_resource = {'name': 'FLAGS.SHP', 'sha256': sha(image), 'index': 15,
                     'headerBytes': len(header), 'spriteBytes': len(sprite)}
results = []
for before, after in ((0x1404f, 0x14054), (0x1405e, 0x14063), (0x14063, 0x14068),
                      (0x1406d, 0x14072), (0x5349f, 0x534a4), (0x53701, 0x53706),
                      (0x15c71, 0x15c76), (0x15e8d, 0x15e92), (0x15fcc, 0x15fd1),
                      (0x15ff5, 0x15ffa), (0x16001, 0x16006), (0x16010, 0x16015),
                      (0x16028, 0x1602d), (0x160cc, 0x160d1), (0x160d1, 0x160d6),
                      (0x1613e, 0x16143), (0x16178, 0x1617d), (0x16206, 0x1620b),
                      (0x1622f, 0x16234), (0x16276, 0x1627b), (0x162cd, 0x162d2),
                      (0x16305, 0x1630a), (0x1633b, 0x16340), (0x1636f, 0x16374),
                      (0x1639c, 0x163a1)):
    if before not in frames or after not in frames:
        continue
    if by_address[before]['registers']['ESP'] != by_address[after]['registers']['ESP']:
        raise SystemExit(f'call boundary stack mismatch at {before:x}')
    code = exe[before + 0x482a4:before + 0x482a9]
    if len(code) != 5 or code[0] != 0xe8:
        raise SystemExit(f'expected direct call at {before:x}')
    target = before + 5 + struct.unpack('<i', code[1:])[0]
    differences = [i for i, (x, y) in enumerate(zip(frames[before], frames[after])) if x != y]
    box = None
    if differences:
        xs = [i % 640 for i in differences]
        ys = [i // 640 for i in differences]
        box = [min(xs), min(ys), max(xs), max(ys)]
    results.append({'call': f'{before:05x}', 'target': f'{target:05x}',
                    'changedPixels': len(differences), 'box': box})
print(json.dumps({'route': str(args.route), 'observations': len(events), 'pairs': results,
                  'entryCaller': entry_caller,
                  'shapeResource': shape_resource,
                  'flagResource': flag_resource,
                  'changedAfterShape': (sum(x != y for x, y in zip(frames[0x534a4], frames[0x14063]))
                                        if 0x534a4 in frames and 0x14063 in frames else None),
                  'changedFrom14063': (sum(x != y for x, y in zip(frames[0x14063], frames[0x163ae]))
                                       if 0x14063 in frames else None),
                  'changedFrom15857': (sum(x != y for x, y in zip(frames[0x15857], frames[0x163ae]))
                                       if 0x15857 in frames else None),
                  'changedFrom1611d': sum(x != y for x, y in zip(frames[0x1611d], frames[0x163ae])),
                  'callerFrameSha256': sha(frames[0x163ae])}, indent=2))
