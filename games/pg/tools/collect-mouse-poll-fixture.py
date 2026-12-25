#!/usr/bin/env python3
"""Retain DOS mouse sample/format/RNG boot and private witnesses."""
import hashlib,json
from pathlib import Path
import sys
root=Path(__file__).resolve().parents[1];p=Path(sys.argv[1]);raw=p.read_bytes();r=json.loads(raw);sha=lambda b:hashlib.sha256(b).hexdigest()
if r['status']!='CAPTURED' or r['problems'] or not r['hdd_unchanged'] or r['qemu_returncode'] or sha((root/'game/EXE/PANZER.EXE').read_bytes())!=r['exe_sha256']:
 raise SystemExit('unaccepted DOS route')
cases=r['mouse_boot_polls']
if len(cases)!=14 or sum(c.get('kind')=='isolated-dos-body' for c in cases)!=6:raise SystemExit('mouse cases incomplete')
for c in cases:
 words=[int.from_bytes(bytes.fromhex(x),'little') for x in c['sampleWordsHex']]
 if len(words)!=5:raise SystemExit('sample shape differs')
 expected=bytes([(words[2]+2*words[3])&255,words[0]&255,(words[0]>>8)&255,words[1]&255,(words[1]>>8)&255])
 if bytes.fromhex(c['destinationAfterHex'])!=expected:raise SystemExit('mouse format differs')
 a=int.from_bytes(bytes.fromhex(c['seedBeforeHex']),'little');b=int.from_bytes(bytes.fromhex(c['seedAfterHex']),'little')
 if (a*0x41c64e6d+0x3039)&0xffffffff!=b:raise SystemExit('mouse RNG transition differs')
 before,after=c['registersBefore'],c['registersAfter']
 if after['EAX']!=c['destination'] or any(before[k]!=after[k] for k in ('EBX','ECX','EDX','EDI','EBP')):raise SystemExit('mouse return differs')
 if c.get('kind')=='isolated-dos-body':
  if not c['interruptsMasked'] or after['ESP']!=before['ESP']+4:raise SystemExit('private call safety differs')
 else:
  nested=c['nested']
  if [x['kind'] for x in nested]!=['sample-entry','sample-exit','rng-entry','rng-exit'] or before['ESP']!=after['ESP']:
   raise SystemExit('connected sample ordering differs')
  if nested[2]['seedHex']!=c['seedBeforeHex'] or nested[3]['seedHex']!=c['seedAfterHex']:raise SystemExit('connected RNG boundary differs')
print(json.dumps({'authority':r['exe_sha256'],'routeSha256':sha(raw),'hddSha256':r['hdd_sha256'],
 'probeSha256':r['mouse_poll_probe_sha256'],'functionId':'sub_00046E7D','cases':cases},indent=2))
