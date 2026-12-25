#!/usr/bin/env python3
"""Retain DOS callback state boundaries and private driver inputs."""
import hashlib,json
from pathlib import Path
import sys
root=Path(__file__).resolve().parents[1];p=Path(sys.argv[1]);raw=p.read_bytes();r=json.loads(raw);sha=lambda b:hashlib.sha256(b).hexdigest()
if r['status']!='CAPTURED' or r['problems'] or not r['hdd_unchanged'] or r['qemu_returncode'] or sha((root/'game/EXE/PANZER.EXE').read_bytes())!=r['exe_sha256']:
 raise SystemExit('unaccepted DOS route')
cases=r['mouse_callback']
if len(cases)!=8 or sum(c['kind']=='connected' for c in cases)!=2:raise SystemExit('callback cases incomplete')
for c in cases:
 if c['input']['driverHex']!=c['output']['driverHex']:raise SystemExit('driver memory changed')
 x=int.from_bytes(bytes.fromhex(c['input']['21ba']),'little');y=int.from_bytes(bytes.fromhex(c['output']['21ba']),'little')
 if y!=(x+1)&0xffffffff:raise SystemExit('timer increment differs')
 a,b=c['registersBefore'],c['registersAfter']
 if any(a[k]!=b[k] for k in ('ESI','EDI','EBP')):raise SystemExit('callback preserved registers differ')
 if c['kind']=='isolated-dos-body':
  if not c['interruptsMasked'] or b['ESP']!=a['ESP']+4:raise SystemExit('private return differs')
 elif b['ESP']!=a['ESP']:raise SystemExit('connected return differs')
print(json.dumps({'authority':r['exe_sha256'],'routeSha256':sha(raw),'hddSha256':r['hdd_sha256'],
 'probeSha256':r['mouse_callback_probe_sha256'],'functionId':'sub_00049DD7','cases':cases},indent=2))
