#!/usr/bin/env python3
"""Collect controlled DOS equipment availability calls."""
import hashlib
import json
from pathlib import Path
import sys

p = Path(sys.argv[1])
raw = p.read_bytes()
r = json.loads(raw)
if (r['status'] != 'CAPTURED' or r['problems'] or not r['hdd_unchanged'] or r['qemu_returncode']
        or r['exe_sha256'] != '115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86'
        or len(r['equipment_date']) != 18):
    raise SystemExit('incomplete or unexpected DOS capture')
for case in r['equipment_date']:
    if not case['interruptsMasked'] or len(bytes.fromhex(case['rowBefore'])) != 50 or len(bytes.fromhex(case['rowAfter'])) != 50:
        raise SystemExit('invalid date case')
print(json.dumps({'functionId': 'sub_00038EC6', 'kind': 'isolated-dos-body',
    'exeSha256': r['exe_sha256'], 'hddSha256': r['hdd_sha256'],
    'routeSha256': hashlib.sha256(raw).hexdigest(),
    'probeSha256': r['equipment_date_probe_sha256'], 'cases': r['equipment_date']}, indent=2))
