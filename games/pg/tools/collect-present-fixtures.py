#!/usr/bin/env python3
"""N/A - retain checked DOS witnesses of the present function sub_000481AB; no generated expected values.

Writes tests/fixtures/dos-present.json (metadata, driver call logs) and dos-present.bin.z
(zlib). Each case's data window (0x1E0000..0x400000) and screen are stored as sparse deltas:
the state before the call against the previous case's state after it (the first against zero)
and the state after the call against the state before it. The native harness applies the same
chain, so it never needs more than one copy of each.
"""
import argparse
import hashlib
import json
import struct
import zlib
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
GAP = 16                      # merge changed ranges closer than this
IDS = {'driver11': 11, 'driver5': 5, 'driver6': 6}
DRIVER_BASE, DRIVER_BYTES = 0x218AED, 16468
STACK_DEPTH = 0x400           # dead DOS stack frames ignored below the entry esp (measured depth: 0x1E0)


def delta(old, new):
    """Sparse delta old -> new: b'<count><off len bytes(even)>...' (big-endian longs)."""
    a, b = np.frombuffer(old, np.uint8), np.frombuffer(new, np.uint8)
    idx = np.flatnonzero(a != b)
    ranges = []
    if idx.size:
        breaks = np.flatnonzero(np.diff(idx) > GAP)
        starts = np.concatenate(([idx[0]], idx[breaks + 1]))
        ends = np.concatenate((idx[breaks], [idx[-1]]))
        ranges = [(int(s), int(e - s + 1)) for s, e in zip(starts, ends)]
    out = bytearray(struct.pack('>L', len(ranges)))
    for off, length in ranges:
        out += struct.pack('>LL', off, length) + new[off:off + length] + (b'\0' if length & 1 else b'')
    return bytes(out), len(ranges), int(idx.size)


parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('routes', type=Path, nargs='+')
args = parser.parse_args()
blob, cases, provenance = bytearray(), [], []


def put(data):
    entry = {'offset': len(blob), 'bytes': len(data), 'sha256': hashlib.sha256(data).hexdigest()}
    blob.extend(data)
    return entry


previous_w = previous_s = previous_l = None
for route_path in args.routes:
    raw = route_path.read_bytes()
    route = json.loads(raw)
    if route['status'] != 'CAPTURED' or not route['hdd_unchanged'] or route['qemu_returncode']:
        raise ValueError('completed unchanged DOS route required')
    if hashlib.sha256((ROOT / 'game/EXE/PANZER.EXE').read_bytes()).hexdigest() != route['exe_sha256']:
        raise ValueError('wrong DOS build')
    provenance.append({'route': route_path.name, 'routeSha256': hashlib.sha256(raw).hexdigest(),
                       'probeSha256': route['present_probe_sha256'], 'hddSha256': route['hdd_sha256'],
                       'qemuSha256': route['qemu_sha256'], 'command': route['command']})
    folder = route_path.parent
    for c in route['present_contracts']:
        wb = (folder / c['windowBeforeFile']).read_bytes()
        wa = (folder / c['windowAfterFile']).read_bytes()
        sb = (folder / c['screenBeforeFile']).read_bytes()
        sa = (folder / c['screenAfterFile']).read_bytes()
        lb = (folder / c['lowBeforeFile']).read_bytes()
        if previous_w is None:
            previous_w, previous_s, previous_l = bytes(len(wb)), bytes(len(sb)), bytes(len(lb))
        entry = {'functionId': c['functionId'], 'kind': c['kind'], 'route': route_path.name, 'at': c['at'], 'al': c['al'],
                 'pointers': c['pointers'], 'eax': c['eax'], 'esp': c['esp'],
                 # the DOS stack below the entry stack pointer holds the call's own dead frames; the translated
                 # code runs on the native stack, so these window bytes are not compared (evidence: every
                 # differing byte of the 8 witnesses outside the real state lies within 0x1E0 below esp)
                 # the display driver's own image (code and its writable data, e.g. the bank-cache variables the
                 # adapter does not model) is not game state: 0x218AED, 16,468 bytes (VESA480.DLL, analysis/display-driver.md)
                 'ignoreWindow': [[c['esp'] - STACK_DEPTH - 0x1E0000, STACK_DEPTH], [DRIVER_BASE - 0x1E0000, DRIVER_BYTES]],
                 'calls': [{'target': x['target'], 'args': x['args'] if x['target'] == 'driver11' else [0] * 5} for x in c['calls']]}
        for name, (old, new) in {'windowBefore': (previous_w, wb), 'screenBefore': (previous_s, sb),
                                 'windowAfter': (wb, wa), 'screenAfter': (sb, sa), 'lowBefore': (previous_l, lb)}.items():
            data, ranges, changed = delta(old, new)
            entry[name] = {**put(data), 'ranges': ranges, 'changedBytes': changed}
        cases.append(entry)
        previous_w, previous_s, previous_l = wa, sa, lb
if not cases:
    raise ValueError('no present witness')
fixture = {'authority': hashlib.sha256((ROOT / 'game/EXE/PANZER.EXE').read_bytes()).hexdigest(), 'routes': provenance,
           'windowBase': 0x1E0000, 'windowBytes': 0x220000, 'lowBytes': 0x1000, 'screenBytes': 640 * 480, 'ids': IDS,
           'binSha256': hashlib.sha256(blob).hexdigest(), 'cases': cases}
(ROOT / 'tests/fixtures/dos-present.bin.z').write_bytes(zlib.compress(bytes(blob), 9))
(ROOT / 'tests/fixtures/dos-present.json').write_text(json.dumps(fixture, indent=1) + '\n')
print(f'{len(cases)} DOS present witnesses retained ({len(blob)} bytes of deltas, {len(zlib.compress(bytes(blob), 9))} compressed)')
for c in cases:
    print(' al', c['al'], [(k, c[k]['ranges'], c[k]['changedBytes']) for k in ('windowBefore', 'windowAfter', 'screenAfter')],
          [(x['target'], x['args'][1:]) for x in c['calls']])
