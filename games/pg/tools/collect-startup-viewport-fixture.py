#!/usr/bin/env python3
"""Collect the selected original startup viewport call and surrounding store."""
import hashlib,json,sys
from pathlib import Path
root=Path(__file__).resolve().parents[1];route_path=Path(sys.argv[1]);route=json.loads(route_path.read_text())
sha=lambda b:hashlib.sha256(b).hexdigest()
if route['status']!='CAPTURED' or route['problems'] or not route['hdd_unchanged'] or route['exe_sha256']!='115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86':raise SystemExit('unaccepted route')
events=route['viewport_boot']
if [e['phase'] for e in events]!=['call','return','stored']:raise SystemExit('bad viewport phases')
def arena(e):
 b=(route_path.parent/e['arena']['file']).read_bytes()
 if len(b)!=e['arena']['bytes'] or sha(b)!=e['arena']['sha256']:raise ValueError('arena mismatch')
 return b
before,after,stored=map(arena,events);r0,r1,r2=(e['registers'] for e in events)
if r0['EAX']!=1 or r1['EAX']!=6 or r2['EAX']!=6 or any(r0[k]!=r1[k] or r1[k]!=r2[k] for k in ('EBX','EDX','ESP')):raise ValueError('unexpected registers')
if before[0x28ee8]!=0 or after[0x28ee8]!=0 or stored[0x28ee8]!=6:raise ValueError('unexpected store')
for lo,n in ((0xc3c4,600),(0xc61c,600),(0xcc46,30)):
 if after[lo:lo+n]!=stored[lo:lo+n]:raise ValueError('post-return state changed')
def spans(b,regions):return [{'offset':o,'hex':b[o:o+n].hex()} for o,n in regions]
input_regions=[(0xc3c4,600),(0xc61c,600),(0xcc46,30),(0x28ee8,1)]
output_regions=[(0xc3c4,600),(0xc61c,600),(0xcc46,30),(0x28ee8,1)]
case={'functionId':'sub_00012A82','implementationSymbol':'sub_00012A82_viewport','input':{'eax':r0['EAX'],'edx':r0['EDX'],'ebx':r0['EBX'],'stateSpans':spans(before,input_regions)},'output':{'eax':r2['EAX'],'edx':r2['EDX'],'ebx':r2['EBX'],'stateSpans':spans(stored,output_regions)},'transientSpans':[{'offset':0,'bytes':0x33240}]}
print(json.dumps({'authority':route['exe_sha256'],'scope':'selected boot viewport call and store','routeSha256':sha(route_path.read_bytes()),'snapshotSha256':[e['arena']['sha256'] for e in events],'cases':[case]},separators=(',',':')))
