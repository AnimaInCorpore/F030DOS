#!/usr/bin/env python3
"""Measure RNG distinctions hidden by a Go-Explore screen-only archive."""
import hashlib,json
from pathlib import Path
import sys
p=Path(sys.argv[1]);r=json.loads(p.read_text());root=p.parent
if r['status']!='CAPTURED' or not r['hddUnchanged'] or r['problems']:raise SystemExit('unaccepted archive')
cells={c['snapshot']:c for c in r['cells']}
def seed(observation):
 f=root/observation['shot'].replace('.ppm','.obj2');b=f.read_bytes()
 if hashlib.sha256(b).hexdigest()!=observation['object2Sha256']:raise SystemExit('snapshot object mismatch')
 return int.from_bytes(b[0x74f0:0x74f4],'little')
def distance(x,y):
 n=0;a=0x41c64e6d;c=0x3039;mask=0xffffffff
 for bit in range(32):
  if (x^y)&(1<<bit):x=(a*x+c)&mask;n|=1<<bit
  c=c*(a+1)&mask;a=a*a&mask
 if x!=y:raise SystemExit('LCG inverse mismatch')
 return n
results=[]
for e in r['episodes']:
 source=cells[e['source']]['observation'];dest=e['observation'];x,y=seed(source),seed(dest)
 # Older pilots use screenshot-only keys; newer runs retain screenCell.
 same=source.get('screenCell',source['cell'])==dest.get('screenCell',dest['cell'])
 results.append({'episode':e['episode'],'sameCoarseScreen':same,'sourceSeed':x,'destinationSeed':y,
                 'equivalentTransitions':distance(x,y)})
print(json.dumps({'archiveSha256':hashlib.sha256(p.read_bytes()).hexdigest(),'episodes':results},indent=2))
