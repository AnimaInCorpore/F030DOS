#!/usr/bin/env python3
"""Collect isolated original viewport fills with normalized private addresses."""
import hashlib,json,struct,sys
from pathlib import Path
p=Path(sys.argv[1]);r=json.loads(p.read_text());sha=lambda b:hashlib.sha256(b).hexdigest()
if r['status']!='CAPTURED' or r['problems'] or not r['hdd_unchanged'] or r['exe_sha256']!='115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86':raise SystemExit('unaccepted route')
entries=r['startup_fill_private']
if len(entries)!=4:raise ValueError('private case count')
cases=[]
for e in entries:
 b=bytes.fromhex(e['beforeHex']);out=bytes.fromhex(e['afterHex']);regs=e['registersAfter']
 if len(b)!=56 or len(out)!=56 or not e['interruptsMasked']:raise ValueError('invalid private capture')
 descriptor=struct.pack('<5I',0x230000,7,6,0,0);row=struct.pack('<I4i',0x1ec3d8,*e['bounds'])
 cases.append({'functionId':'sub_00048174','implementationSymbol':'startup_fill_fixture',
 'input':{'eax':29,'edx':e['color'],'ebx':regs['EBX'],'stateSpans':[{'offset':0xc3d8,'hex':descriptor.hex()},{'offset':0xc61c+29*20,'hex':row.hex()},{'offset':0x30000,'hex':b.hex()}]},
 'output':{'eax':regs['EAX'],'edx':regs['EDX'],'ebx':regs['EBX'],'stateSpans':[{'offset':0x30000,'hex':out.hex()}]},'transientSpans':[{'offset':0,'bytes':0x33240}]})
print(json.dumps({'authority':r['exe_sha256'],'routeSha256':sha(p.read_bytes()),'scope':'four restored DOS body fills with normalized private pointers','cases':cases},separators=(',',':')))
