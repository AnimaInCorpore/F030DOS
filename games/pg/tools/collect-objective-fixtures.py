#!/usr/bin/env python3
"""N/A - derive sparse fixtures from measured original DOS objective state."""
import argparse
import hashlib
import json
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
def sha(b):return hashlib.sha256(b).hexdigest()
p=argparse.ArgumentParser(description=__doc__);p.add_argument('route',type=Path);a=p.parse_args()
raw=a.route.read_bytes();r=json.loads(raw)
if r['status']!='CAPTURED' or not r['hdd_unchanged'] or r['qemu_returncode']:raise ValueError('completed unchanged route required')
if sha((ROOT/'game/EXE/PANZER.EXE').read_bytes())!=r['exe_sha256']:raise ValueError('DOS build differs')
cases=r['objective_contracts']
if len(cases)!=6 or cases[0]['kind']!='connected-poland':raise ValueError('objective witnesses missing')
cases[0]['layerCalls']=[dict(input={k.lower():e['registersBefore'][k] for k in ('EAX','EDX','EBX')},output={k.lower():e['registersAfter'][k] for k in ('EAX','EDX','EBX')},callVaddr=e['callVaddr']) for e in r['objective_layer_calls']]
for c in cases:
    before,after=c['registersBefore'],c['registersAfter']
    if any(before[k]!=after[k] for k in ('EBX','ECX','EDX','ESI','EDI','EBP')):raise ValueError('preservation differs')
    allspans=c['input']['stateSpans'];arena=bytes.fromhex(allspans[0]['hex'])
    ranges=[(0xCC8E,4),(0x21BE,17),(0xCCA1,15),(0xCBA0,60),(0xCBEC,60),(0xBE04,64),(0x11B3C,80)]
    ranges += [(s['offset'],len(bytes.fromhex(s['hex']))) for s in c['output']['stateSpans']]
    c['input']['stateSpans']=[dict(offset=o,hex=arena[o:o+n].hex()) for o,n in ranges]+allspans[1:]
f=dict(authority=r['exe_sha256'],routeSha256=sha(raw),command=r['command'],probeSha256=r['objective_probe_sha256'],collectorSha256=sha(Path(__file__).read_bytes()),hddSha256=r['hdd_sha256'],qemuSha256=r['qemu_sha256'],virtualBase=0x1E0000,cases=cases)
out=ROOT/'tests/fixtures/dos-objectives.json';out.write_text(json.dumps(f,indent=2)+'\n');print(out)
