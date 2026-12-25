#!/usr/bin/env python3
"""Collect the connected DOS GAME001 inline header boundary and raw reads."""
import base64
import hashlib
import json
from pathlib import Path
import sys
import zlib
ROOT=Path(__file__).resolve().parents[1]
p=Path(sys.argv[1]); raw=p.read_bytes(); r=json.loads(raw)
sha=lambda b:hashlib.sha256(b).hexdigest()
if r['status']!='CAPTURED' or r['problems'] or not r['hdd_unchanged'] or r['qemu_returncode'] or sha((ROOT/'game/EXE/PANZER.EXE').read_bytes())!=r['exe_sha256']:
    raise SystemExit('unaccepted DOS capture')
events=r['scenario_header']
if [e['phase'] for e in events]!=['header-entry','header-exit']:raise SystemExit('header boundaries missing')
def arena(e):
    m=e['arena'];b=(p.parent/m['file']).read_bytes()
    if len(b)!=m['bytes'] or sha(b)!=m['sha256']:raise SystemExit('arena digest mismatch')
    return b
calls=[]; payload=bytearray();resource=(ROOT/'game/DAT/GAME001.SCN').read_bytes()
for e in r['loader_reads']:
    if e['functionId']!='sub_00037216' or not 0x373ce<=e['callVaddr']<=0x376b9:continue
    m=e['data'];data=(p.parent/m['file']).read_bytes()
    if sha(data)!=m['sha256'] or len(data)!=m['bytes'] or e['fileOffset']!=len(payload) or e['returnedItems']!=e['itemCount']:
        raise SystemExit('invalid or incomplete header read')
    payload.extend(data)
    calls.append({k:e[k] for k in ('callVaddr','stream','fileOffset','itemSize','itemCount','returnedItems')}|{'hex':data.hex()})
if len(calls)!=25 or payload!=resource[:139]:raise SystemExit('header reads do not match GAME001 prefix')
if any(c['stream']!=calls[0]['stream'] for c in calls):raise SystemExit('multiple header streams')
packed=[]
for e in events:
    b=arena(e)
    packed.append({'phase':e['phase'],'registers':e['registers'],'frameHex':e['frameHex'],
        'arenaSha256':sha(b),'arenaZlibBase64':base64.b64encode(zlib.compress(b,9)).decode()})
print(json.dumps({'functionId':'sub_00037216','slice':'373B9..37700','authority':r['exe_sha256'],
    'routeSha256':sha(raw),'hddSha256':r['hdd_sha256'],'resourceSha256':sha(resource),'calls':calls,'events':packed},indent=2))
