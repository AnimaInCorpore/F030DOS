#!/usr/bin/env python3
"""Audit a completed DOS Go-Explore pilot and its archived VM snapshots."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'work'))
from go_explore import coarse_ppm
p=Path(sys.argv[1]); r=json.loads(p.read_text()); out=p.parent
sha=lambda path:hashlib.sha256(Path(path).read_bytes()).hexdigest()
if r['status']!='CAPTURED' or r['problems'] or not r['hddUnchanged']:
    raise SystemExit('archive run incomplete')
info=json.loads(subprocess.check_output(['qemu-img','info','--output=json',str(out/'explore.qcow2')]))
backing=Path(info.get('full-backing-filename',info.get('backing-filename','')))
if r['exeSha256']!=sha(ROOT/'game/EXE/PANZER.EXE') or not backing.is_file() or r['hddSha256']!=sha(backing):
    raise SystemExit('oracle build or source disk differs')
names={s['name'] for s in info['snapshots']}
cells={c['snapshot']:c for c in r['cells']}
if names!=set(cells) or not cells or not r['episodes']:
    raise SystemExit('archive cells or QEMU snapshots missing')
if {x['snapshot'] for x in r['restoreAudit']}!=names:
    raise SystemExit('not every archived snapshot was restore-audited')
for audit in r['restoreAudit']:
    saved=cells[audit['snapshot']]['observation']; got=audit['observation']
    for field in ('cell','object2Sha256','vramSha256','screenSha256'):
        if got[field]!=saved[field]: raise SystemExit(f'restored {field} differs')
for cell in cells.values():
    o=cell['observation']; shot=out/o['shot']
    screen=coarse_ppm(shot)
    if sha(shot)!=o['screenSha256'] or screen!=o.get('screenCell',o['cell']):
        raise SystemExit('cell image or fingerprint differs')
    if 'seedHex' in o:
        ram=(out/o['shot'].replace('.ppm','.obj2')).read_bytes()
        if sha(out/o['shot'].replace('.ppm','.obj2'))!=o['object2Sha256'] or ram[0x74f0:0x74f4].hex()!=o['seedHex']:
            raise SystemExit('cell RNG state differs')
        if hashlib.sha256(bytes.fromhex(screen)+bytes.fromhex(o['seedHex'])).hexdigest()!=o['cell']:
            raise SystemExit('RNG-aware cell key differs')
for e in r['episodes']:
    if e['source'] not in cells or e.get('added',e.get('matched')) not in cells:
        raise SystemExit('episode refers to missing cell')
    if len(e['actions'])!=2 or any(a.get('settleSeconds')!=0.55 for a in e['actions']):
        raise SystemExit('missing exploration timing metadata')
anchor=ROOT/'work/qemu_out/country-dispatch-20261026/main_menu.ppm'
if coarse_ppm(anchor)!=r['cells'][0]['observation'].get('screenCell',r['cells'][0]['observation']['cell']):
    raise SystemExit('initial cell differs from measured main-menu checkpoint')
print(f'PASS {len(cells)} snapshot cells, {len(r["episodes"])} episodes, {len(r["restoreAudit"])} exact restore audits; source disk unchanged')
