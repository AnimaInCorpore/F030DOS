#!/usr/bin/env python3
"""Retain connected original DOS no-key poll and nested RNG witnesses."""
import hashlib,json
from pathlib import Path
import sys
root=Path(__file__).resolve().parents[1];p=Path(sys.argv[1]);raw=p.read_bytes();r=json.loads(raw);sha=lambda b:hashlib.sha256(b).hexdigest()
if r['status']!='CAPTURED' or r['problems'] or not r['hdd_unchanged'] or r['qemu_returncode'] or sha((root/'game/EXE/PANZER.EXE').read_bytes())!=r['exe_sha256']:
 raise SystemExit('unaccepted DOS route')
cases=r['keyboard_boot_polls']
if len(cases)!=8:raise SystemExit('missing DOS poll calls')
for c in cases:
 n=c['nested'];before=c['registersBefore'];after=c['registersAfter']
 if [e['kind'] for e in n]!=['check-entry','check-exit','rng-entry','rng-exit'] or n[1]['registers']['EAX']!=0 or after['EAX']!=0:
  raise SystemExit('unexpected poll branch')
 if c['seedBeforeHex']!=n[2]['seedHex'] or c['seedAfterHex']!=n[3]['seedHex']:
  raise SystemExit('unexpected RNG seed ordering')
 a=int.from_bytes(bytes.fromhex(c['seedBeforeHex']),'little');b=int.from_bytes(bytes.fromhex(c['seedAfterHex']),'little')
 if (a*0x41c64e6d+0x3039)&0xffffffff!=b or n[3]['registers']['EAX']!=(b>>16)&0x7fff:
  raise SystemExit('unexpected RNG result')
 if any(before[k]!=after[k] for k in ('ESP','EBX','ECX','EDX','ESI','EDI','EBP')):raise SystemExit('poll register preservation differs')
print(json.dumps({'authority':r['exe_sha256'],'routeSha256':sha(raw),'probeSha256':r['keyboard_poll_probe_sha256'],
 'hddSha256':r['hdd_sha256'],'functionId':'sub_00046DD5','branch':'no-key','cases':cases},indent=2))
