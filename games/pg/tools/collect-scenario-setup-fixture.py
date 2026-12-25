#!/usr/bin/env python3
"""Collect direct DOS scenario-loader setup and successful open boundary."""
import base64,hashlib,json,zlib
from pathlib import Path
import sys
ROOT=Path(__file__).resolve().parents[1]
p=Path(sys.argv[1]);raw=p.read_bytes();r=json.loads(raw);sha=lambda b:hashlib.sha256(b).hexdigest()
if r['status']!='CAPTURED' or r['problems'] or not r['hdd_unchanged'] or r['qemu_returncode'] or sha((ROOT/'game/EXE/PANZER.EXE').read_bytes())!=r['exe_sha256']:
 raise SystemExit('unaccepted DOS capture')
entry=next(e for e in r['loader_state'] if e['functionId']=='sub_00037216' and e['phase']=='entry');header=r['scenario_header'][0]
if header['phase']!='header-entry' or len(r['scenario_open'])!=1:raise SystemExit('missing setup boundaries')
opened=r['scenario_open'][0]
if opened['path'].lower()!='..\\dat\\game001.scn' or opened['mode']!='rb' or not opened['registersAfter']['EAX']:
 raise SystemExit('unexpected scenario open')
def arena(e):
 m=e['arena'];b=(p.parent/m['file']).read_bytes()
 if len(b)!=m['bytes'] or sha(b)!=m['sha256']:raise SystemExit('arena mismatch')
 return b
a,b=arena(entry),arena(header)
frame_base=header['registers']['EBP']-0x6c-0x1e0000
if header['registers']['EBP']!=entry['registers']['ESP']-24 or frame_base<0 or frame_base+0x6c>len(a):raise SystemExit('invalid loader frame')
if int.from_bytes(b[0x21a4:0x21a8],'little')!=opened['registersAfter']['EAX']:raise SystemExit('open return does not reach header')
def pack(x):return base64.b64encode(zlib.compress(x,9)).decode()
print(json.dumps({'authority':r['exe_sha256'],'routeSha256':sha(raw),'hddSha256':r['hdd_sha256'],
 'functionId':'sub_00037216','slice':'37224..373B9',
 'open':opened,'entry':{'registers':entry['registers'],'arenaSha256':sha(a),'arenaZlibBase64':pack(a),'frameHex':a[frame_base:frame_base+0x6c].hex()},
 'exit':{'registers':header['registers'],'arenaSha256':sha(b),'arenaZlibBase64':pack(b),'frameHex':header['frameHex']}},indent=2))
