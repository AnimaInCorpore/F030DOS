#!/usr/bin/env python3
"""Retain captured no-dialog dispatcher entry and selected return state."""
import hashlib
import json
from pathlib import Path
import sys
p=Path(sys.argv[1]); raw=p.read_bytes(); r=json.loads(raw)
if r['status']!='CAPTURED' or r['problems'] or not r['hdd_unchanged'] or r['exe_sha256']!='115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86':
    raise SystemExit('unaccepted DOS route')
events=r['country_dispatch']
if [(e['side'],e['phase']) for e in events]!=[(0,'country-entry'),(0,'country-exit'),(1,'country-entry'),(1,'country-exit')]:
    raise SystemExit('incomplete dispatcher boundaries')
def arena(e):
    m=e['arena']; b=(p.parent/m['file']).read_bytes()
    if len(b)!=m['bytes'] or hashlib.sha256(b).hexdigest()!=m['sha256']:raise SystemExit('arena digest mismatch')
    return b
cases=[]
for side in range(2):
    entry,end=events[2*side:2*side+2];a,b=arena(entry),arena(end)
    before,after=entry['registers'],end['registers']
    if before['EAX']!=side or before['EDX']!=0:raise SystemExit('unexpected call arguments')
    cases.append({'functionId':'sub_00038FB1','implementationSymbol':'sub_00038FB1_no_dialog',
      'input':{'eax':before['EAX'],'edx':before['EDX'],'ebx':before['EBX'],'stateSpans':[{'offset':0,'hex':a.hex()}]},
      'output':{'eax':after['EAX'],'edx':after['EDX'],'ebx':after['EBX'],'stateSpans':[{'offset':0,'hex':b[:0x32d90].hex()}]},
      'transientSpans':[{'offset':0x32d90,'bytes':len(a)-0x32d90}]})
print(json.dumps({'authority':r['exe_sha256'],'routeSha256':hashlib.sha256(raw).hexdigest(),'cases':cases},separators=(',',':')))
