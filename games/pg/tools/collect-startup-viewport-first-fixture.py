#!/usr/bin/env python3
"""Collect the first of two selected startup bitmap-to-viewport calls."""
import hashlib,json,sys
from pathlib import Path
p=Path(sys.argv[1]);route=json.loads(p.read_text());sha=lambda b:hashlib.sha256(b).hexdigest()
if route['status']!='CAPTURED' or route['problems'] or not route['hdd_unchanged'] or route['exe_sha256']!='115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86':raise SystemExit('unaccepted route')
by={e['phase']:e for e in route['viewport_prefix']}
def get(name):
 e=by[name];b=(p.parent/e['arena']['file']).read_bytes()
 if len(b)!=e['arena']['bytes'] or sha(b)!=e['arena']['sha256']:raise ValueError('capture mismatch')
 return b,e['registers']
a,ra=get('viewport1_call');b,rb=get('viewport1_return');c,rc=get('viewport2_call')
if ra['EAX']!=1 or rb['EAX']!=5 or c[0xccb6]!=5 or any(ra[k]!=rb[k] for k in ('EBX','EDX','ESP')):raise ValueError('unexpected call/store')
regions=[(0xc3c4,600),(0xc61c,600),(0xcc46,30)]
if any(b[o:o+n]!=c[o:o+n] for o,n in regions):raise ValueError('subsequent draw changed compared fields')
def spans(raw,r):return [{'offset':o,'hex':raw[o:o+n].hex()} for o,n in r]
out=bytearray(b);out[0xccb6]=c[0xccb6]
case={'functionId':'sub_00012A82','implementationSymbol':'sub_00012A82_viewport_first','input':{'eax':ra['EAX'],'edx':ra['EDX'],'ebx':ra['EBX'],'stateSpans':spans(a,regions+[(0xccb6,1)])},'output':{'eax':rb['EAX'],'edx':rb['EDX'],'ebx':rb['EBX'],'stateSpans':spans(out,regions+[(0xccb6,1)])},'transientSpans':[{'offset':0,'bytes':0x33240}]}
print(json.dumps({'authority':route['exe_sha256'],'scope':'first selected viewport call and store','routeSha256':sha(p.read_bytes()),'cases':[case]},separators=(',',':')))
