#!/usr/bin/env python3
"""Retain controlled original DOS callback-then-poll witnesses."""
import hashlib,json,subprocess,sys
from pathlib import Path
root=Path(__file__).resolve().parents[1];p=Path(sys.argv[1]);raw=p.read_bytes()
f=json.loads(subprocess.check_output([sys.executable,str(root/'tools/collect-mouse-callback-fixture.py'),str(p)]))
cases=[]
for c in f['cases']:
 if c['kind']!='isolated-dos-body':continue
 poll=c.get('poll')
 if not poll or poll['stateAfter']!=c['output']:raise SystemExit('poll altered callback state')
 a=int.from_bytes(bytes.fromhex(poll['seedBeforeHex']),'little');b=int.from_bytes(bytes.fromhex(poll['seedAfterHex']),'little')
 if (a*0x41c64e6d+0x3039)&0xffffffff!=b or poll['registersAfter']['EAX']!=poll['destination']:raise SystemExit('poll output differs')
 cases.append(c)
if len(cases)!=6:raise SystemExit('missing controlled callback-to-poll cases')
print(json.dumps({'authority':f['authority'],'routeSha256':hashlib.sha256(raw).hexdigest(),
 'functionIds':['sub_00049DD7','sub_00049C59','sub_00046E7D'],'cases':cases},indent=2))
