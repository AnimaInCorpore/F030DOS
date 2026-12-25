#!/usr/bin/env python3
"""Compare hash-verified object-2 bytes from an archive and fresh replay audit."""
import argparse, hashlib, json
from pathlib import Path

p=argparse.ArgumentParser(description=__doc__)
p.add_argument('archive',type=Path);p.add_argument('audit',type=Path);a=p.parse_args()
def sha(path):return hashlib.sha256(path.read_bytes()).hexdigest()
archive=json.loads(a.archive.read_text());audit=json.loads(a.audit.read_text())
if archive['status']!='CAPTURED' or not archive['hddUnchanged'] or archive['problems'] or audit['status'] not in ('MATCH','DIFFERENT') or not audit['hddUnchanged'] or audit['problems'] or sha(a.archive)!=audit['archiveSha256']:
    raise SystemExit('unaccepted or mismatched archive/replay')
cells={c['snapshot']:c for c in archive['cells']};checks=[]
for c in audit['checks']:
    original=cells[c['expectedSnapshot']]['observation']
    src=a.archive.parent/Path(original['shot']).with_suffix('.obj2')
    dst=a.audit.parent/(c['checkpoint']+'.obj2')
    if sha(src)!=original['object2Sha256'] or sha(dst)!=c['observed']['object2Sha256']:raise SystemExit('object capture hash mismatch')
    x,y=src.read_bytes(),dst.read_bytes()
    if len(x)!=0x33240 or len(y)!=len(x):raise SystemExit('unexpected object extent')
    ranges=[];start=None
    for i,(u,v) in enumerate(zip(x,y)):
        if u!=v and start is None:start=i
        if u==v and start is not None:ranges.append((start,i));start=None
    if start is not None:ranges.append((start,len(x)))
    def word(o):return {'archive':int.from_bytes(x[o:o+4],'little'),'replay':int.from_bytes(y[o:o+4],'little')}
    checks.append({'checkpoint':c['checkpoint'],'snapshot':c['expectedSnapshot'],'differentBytes':sum(e-s for s,e in ranges),'ranges':[{'start':s,'endExclusive':e,'archiveHex':x[s:e].hex(),'replayHex':y[s:e].hex()} for s,e in ranges], 'timerDword':word(0x21ba),'rngSeedDword':word(0x74f0)})
print(json.dumps({'archiveSha256':sha(a.archive),'auditSha256':sha(a.audit),'checks':checks},indent=2))
