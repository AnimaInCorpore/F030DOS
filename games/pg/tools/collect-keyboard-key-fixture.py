#!/usr/bin/env python3
"""Retain directly observed ordinary and extended DOS keyboard polls."""
import hashlib,json
from pathlib import Path
import sys
root=Path(__file__).resolve().parents[1];sha=lambda b:hashlib.sha256(b).hexdigest();cases=[];routes=[]
for path in map(Path,sys.argv[1:]):
 raw=path.read_bytes();r=json.loads(raw)
 if r['status']!='CAPTURED' or r['problems'] or not r['hdd_unchanged'] or r['qemu_returncode'] or sha((root/'game/EXE/PANZER.EXE').read_bytes())!=r['exe_sha256']:
  raise SystemExit('unaccepted keyboard capture')
 routes.append(sha(raw))
 for e in r.get('keyboard_key_polls',[]):
  n=e['nested'];kinds=[x['kind'] for x in n]
  if kinds!=['read-exit','rng-entry','rng-exit'] or e['checkStatus']==0:raise SystemExit('unexpected normal-key path')
  cases.append({'branch':'ordinary','checkStatus':e['checkStatus'],'reads':[n[0]['registers']['EAX']],**e})
 for e in r.get('keyboard_extended_polls',[]):
  n=e['nested'];kinds=[x['kind'] for x in n]
  if kinds!=['extended-exit','rng-entry','rng-exit'] or (e['firstRead']&0xffff)!=0:raise SystemExit('unexpected extended-key path')
  # Reaching this call proves the preceding availability test was nonzero;
  # its exact status was not captured in this experiment.
  cases.append({'branch':'extended','checkStatus':None,'reads':[e['firstRead'],n[0]['registers']['EAX']],**e})
if [c['branch'] for c in cases]!=['ordinary','extended']:raise SystemExit('both observed key branches required')
for c in cases:
 n=c['nested'];a=int.from_bytes(bytes.fromhex(c['seedBeforeHex']),'little');b=int.from_bytes(bytes.fromhex(c['seedAfterHex']),'little')
 if n[-2]['seedHex']!=c['seedBeforeHex'] or n[-1]['seedHex']!=c['seedAfterHex'] or (a*0x41c64e6d+0x3039)&0xffffffff!=b:
  raise SystemExit('RNG ordering differs')
 result=c['reads'][0] if len(c['reads'])==1 else (c['reads'][1]<<8)&0xffffffff
 if c['registersAfter']['EAX']!=result:raise SystemExit('key result differs')
 saved=bytes.fromhex(c['savedFrameHex']);restore={'EBP':0,'EDI':4,'ESI':8,'EDX':12,'ECX':16,'EBX':20}
 if any(c['registersAfter'][k]!=int.from_bytes(saved[o:o+4],'little') for k,o in restore.items()):raise SystemExit('saved caller registers differ')
print(json.dumps({'authority':r['exe_sha256'],'routeSha256':routes,'functionId':'sub_00046DD5','cases':cases},indent=2))
