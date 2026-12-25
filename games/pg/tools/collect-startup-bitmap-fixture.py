#!/usr/bin/env python3
"""Collect selected DOS bitmap creation, normalizing its pixel pointer."""
import hashlib,json,sys
from pathlib import Path
p=Path(sys.argv[1]);r=json.loads(p.read_text());sha=lambda b:hashlib.sha256(b).hexdigest()
if r['status']!='CAPTURED' or r['problems'] or not r['hdd_unchanged'] or r['exe_sha256']!='115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86':raise SystemExit('unaccepted route')
e={x['phase']:x for x in r['viewport_prefix']}
def get(n):
 x=e[n];b=(p.parent/x['arena']['file']).read_bytes()
 if len(b)!=x['arena']['bytes'] or sha(b)!=x['arena']['sha256']:raise ValueError('snapshot mismatch')
 return b,x['registers']
a,ra=get('bitmap_call');b,rb=get('bitmap_return');c,rc=get('viewport1_call')
if [ra[k] for k in ('EAX','EDX','EBX','ECX')]!=[20,20,574,445] or [rb[k] for k in ('EAX','EDX','EBX','ECX')]!=[1,1,1,554] or c[0x28ee4]!=1:raise ValueError('unexpected call/store')
regions=[(0xc3c4,600),(0xc874,480),(0xcc64,30)]
if any(b[o:o+n]!=c[o:o+n] for o,n in regions):raise ValueError('bitmap fields changed before store')
pixel=int.from_bytes(b[0xc3d8:0xc3dc],'little')
if pixel!=0x277e90:raise ValueError('unexpected captured pointer')
out=bytearray(b);out[0xc3d8:0xc3dc]=(0x230000).to_bytes(4,'little');out[0x28ee4]=1
def spans(raw,rr):return [{'offset':o,'hex':raw[o:o+n].hex()} for o,n in rr]
case={'functionId':'sub_00012A82','implementationSymbol':'sub_00012A82_bitmap','input':{'eax':ra['EAX'],'edx':ra['EDX'],'ebx':ra['EBX'],'stateSpans':spans(a,regions+[(0x28ee4,1)])},'output':{'eax':rb['EAX'],'edx':rb['EDX'],'ebx':rb['EBX'],'stateSpans':spans(out,regions+[(0x28ee4,1)])},'transientSpans':[{'offset':0,'bytes':0x33240}]}
print(json.dumps({'authority':r['exe_sha256'],'scope':'selected bitmap creation with relocated backing pointer','routeSha256':sha(p.read_bytes()),'capturedPixelPointer':pixel,'targetVirtualPixelPointer':0x230000,'cases':[case]},separators=(',',':')))
