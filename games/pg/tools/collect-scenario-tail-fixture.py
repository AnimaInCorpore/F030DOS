#!/usr/bin/env python3
"""Retain DOS scenario close and map-name inline boundary evidence."""
import base64,hashlib,json,zlib
from pathlib import Path
import sys
ROOT=Path(__file__).resolve().parents[1]
p=Path(sys.argv[1]);raw=p.read_bytes();r=json.loads(raw);sha=lambda b:hashlib.sha256(b).hexdigest()
if r['status']!='CAPTURED' or r['problems'] or not r['hdd_unchanged'] or r['qemu_returncode'] or sha((ROOT/'game/EXE/PANZER.EXE').read_bytes())!=r['exe_sha256']:raise SystemExit('unaccepted route')
e=r['scenario_tail'];close=r['scenario_close']
if [x['phase'] for x in e]!=['entry','exit'] or len(close)!=1:raise SystemExit('missing tail boundaries')
def arena(x):
 m=x['arena'];b=(p.parent/m['file']).read_bytes()
 if len(b)!=m['bytes'] or sha(b)!=m['sha256']:raise SystemExit('arena mismatch')
 return b
a,b=map(arena,e);s=close[0]
if s['registersBefore']['EAX']!=int.from_bytes(a[0x21a4:0x21a8],'little') or s['registersAfter']['EAX']!=0:raise SystemExit('scenario close mismatch')
mapentry=next(x for x in r['loader_state'] if x['functionId']=='sub_00037E75' and x['phase']=='entry'); m=arena(mapentry)
fixture=json.loads((ROOT/'tests/fixtures/dos-loader.json').read_text())
if fixture['authority']!=r['exe_sha256']:raise SystemExit('map fixture authority mismatch')
for span in fixture['input']['stateSpans']:
 o=span['offset'];blob=bytes.fromhex(span['hex'])
 if b[o:o+len(blob)]!=blob or m[o:o+len(blob)]!=blob:raise SystemExit(f'map consumer differs at {o:x}')
def pack(b):return base64.b64encode(zlib.compress(b,9)).decode()
print(json.dumps({'authority':r['exe_sha256'],'routeSha256':sha(raw),'hddSha256':r['hdd_sha256'],
 'mapFixtureSha256':sha((ROOT/'tests/fixtures/dos-loader.json').read_bytes()),'functionId':'sub_00037216','slice':'37C50..37CB3',
 'close':s,'events':[{'phase':x['phase'],'registers':x['registers'],'frameHex':x['frameHex'],'arenaSha256':sha(y),'arenaZlibBase64':pack(y)} for x,y in zip(e,(a,b))]},indent=2))
