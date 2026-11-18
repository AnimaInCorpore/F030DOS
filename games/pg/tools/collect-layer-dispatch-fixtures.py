#!/usr/bin/env python3
"""N/A - retain direct-layer expected outputs solely from completed DOS capture."""
import argparse
import hashlib
import json
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
def sha(data): return hashlib.sha256(data).hexdigest()
p = argparse.ArgumentParser(description=__doc__)
p.add_argument('route', type=Path)
a = p.parse_args()
raw = a.route.read_bytes()
r = json.loads(raw)
if r['status'] != 'CAPTURED' or not r['hdd_unchanged'] or r['qemu_returncode']:
    raise ValueError('completed unchanged route required')
if sha((ROOT/'game/EXE/PANZER.EXE').read_bytes()) != r['exe_sha256']:
    raise ValueError('DOS authority differs')
cases = r['layer_dispatch_contracts']
if len(cases) < 22 or not any(c['kind'] == 'connected-poland' and c['functionId'] == 'sub_000485BE' for c in cases):
    raise ValueError('missing direct-layer witnesses')
for case in cases:
    before, after = case['registersBefore'], case['registersAfter']
    if any(before[k] != after[k] for k in ('ECX','ESI','EDI','EBP')):
        raise ValueError('preservation differs')
f = {'authority':r['exe_sha256'], 'routeSha256':sha(raw),'command':r['command'],
     'probeSha256':r['layer_dispatch_probe_sha256'],'hddSha256':r['hdd_sha256'],'qemuSha256':r['qemu_sha256'],
     'collectorSha256':sha(Path(__file__).read_bytes()),'virtualBase':0x1e0000,'cases':cases}
out = ROOT/'tests/fixtures/dos-layer-dispatch.json'
out.write_text(json.dumps(f,indent=2)+'\n')
print(out)
