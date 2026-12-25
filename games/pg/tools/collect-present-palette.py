#!/usr/bin/env python3
"""Recover observed palette indices from simultaneous DOS present-entry captures."""
import hashlib,json,sys
from pathlib import Path
p=Path(sys.argv[1]);r=json.loads(p.read_text());sha=lambda b:hashlib.sha256(b).hexdigest()
if r['status']!='CAPTURED' or r['problems'] or not r['hdd_unchanged'] or r.get('qemu_returncode') or r['exe_sha256']!='115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86':raise ValueError('unaccepted DOS route')
events=r['present_contracts']
if [e['al'] for e in events]!=[4,3,2,1,4,3,2,1]:raise ValueError('unexpected present sequence')
colors={};captures=[]
for e in events:
 ppm=(p.parent/e['screenBeforePpm']['file']).read_bytes();pixels=(p.parent/e['screenBeforeFile']).read_bytes()
 if sha(ppm)!=e['screenBeforePpm']['sha256']:raise ValueError('screenshot hash mismatch')
 parts=ppm.split(b'\n',3)
 if len(parts)!=4 or parts[:3]!=[b'P6',b'640 480',b'255'] or len(parts[3])!=921600 or len(pixels)!=307200:raise ValueError('capture shape mismatch')
 seen={};rgb=parts[3]
 for i,index in enumerate(pixels):
  color=rgb[3*i:3*i+3]
  if index in seen and seen[index]!=color:raise ValueError('palette mapping inconsistent within capture')
  seen[index]=color
 for index,color in seen.items():
  if index in colors and colors[index]!=color:raise ValueError('palette changed across present captures')
  colors[index]=color
 captures.append({'al':e['al'],'at':e['at'],'pixelsSha256':sha(pixels),'ppmSha256':sha(ppm),'indices':len(seen)})
print(json.dumps({'authority':r['exe_sha256'],'routeSha256':sha(p.read_bytes()),'presentProbeSha256':r['present_probe_sha256'],'captures':captures,'knownColors':{str(i):v.hex() for i,v in sorted(colors.items())},'scope':'observed present-entry screen indices; other palette indices unproven'},separators=(',',':')))
