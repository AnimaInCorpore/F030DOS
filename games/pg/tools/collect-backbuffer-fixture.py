#!/usr/bin/env python3
"""Collect selected DOS back-buffer/viewport boot outputs, normalize pointer."""
import hashlib,json,sys
from pathlib import Path
p=Path(sys.argv[1]);r=json.loads(p.read_text());sha=lambda b:hashlib.sha256(b).hexdigest()
if r['status']!='CAPTURED' or r['problems'] or not r['hdd_unchanged'] or r['exe_sha256']!='115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86':raise SystemExit('unaccepted route')
e={x['phase']:x for x in r['backbuffer_boot']}
def get(n):
 x=e[n];b=(p.parent/x['arena']['file']).read_bytes()
 if len(b)!=x['arena']['bytes'] or sha(b)!=x['arena']['sha256']:raise ValueError('capture mismatch')
 return b,x['registers']
a,ra=get('bitmap_call');b,rb=get('map_bitmap_call')
if [ra[k] for k in ('EAX','EDX','EBX','ECX')]!=[0,0,639,479]:raise ValueError('wrong bitmap call')
for i,n in enumerate(('full_view_return','bottom_return','left_return','top_return','right_return')):
 if e[n]['registers']['EAX']!=i:raise ValueError('unexpected viewport allocation')
pixel=int.from_bytes(b[0xc3c4:0xc3c8],'little')
if pixel!=0x21cb5d:raise ValueError('unexpected DOS back-buffer address')
out=bytearray(b);out[0xc3c4:0xc3c8]=(0x270000).to_bytes(4,'little')
regions=[(0xc3c4,20),(0xc61c,100),(0xc874,16),(0xcc46,5),(0xcc64,1),(0xccb7,2),(0xccbc,1),(0x28ee6,2),(0x28eea,1)]
def spans(raw,rr):return [{'offset':o,'hex':raw[o:o+n].hex()} for o,n in rr]
case={'functionId':'sub_0001039E','implementationSymbol':'sub_0001039E_graphics','input':{'eax':0,'edx':0,'ebx':0,'stateSpans':spans(a,[(0xc3c4,600),(0xc61c,600),(0xcc46,60)])},'output':{'stateSpans':spans(out,regions)},'transientSpans':[{'offset':0,'bytes':0x33240}]}
print(json.dumps({'authority':r['exe_sha256'],'scope':'selected back-buffer and five viewports; drawing omitted, pointer normalized','routeSha256':sha(p.read_bytes()),'capturedPixelPointer':pixel,'targetVirtualPixelPointer':0x270000,'cases':[case]},separators=(',',':')))
