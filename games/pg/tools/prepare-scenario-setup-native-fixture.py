#!/usr/bin/env python3
"""Adapt the captured normal DOS setup/open to the native fixture harness."""
import base64,json,zlib
from pathlib import Path
root=Path(__file__).resolve().parents[1]
f=json.loads((root/'tests/fixtures/dos-scenario-setup.json').read_text())
a=lambda x:zlib.decompress(base64.b64decode(x['arenaZlibBase64']))
before,after=a(f['entry']),a(f['exit']);frame=bytes.fromhex(f['exit']['frameHex']);b=f['entry']['registers']
spans=[(0x1ddc4,2),(0xf4dc,0xf0),(0x1058c,0xf0),(0x11c54,0x4c90),(0xcc28,17),(0x1dd72,20),(0x21a4,4)]
out=[{'offset':o,'hex':after[o:o+n].hex()} for o,n in spans]
out.extend({'offset':0x30000+o,'hex':frame[o:o+n].hex()} for o,n in ((0x38,2),(0x64,1),(0x60,1)))
case={'functionId':'sub_00037216','implementationSymbol':'sub_00037216_setup',
 'input':{'eax':b['EAX'],'edx':b['EDX'],'ebx':b['EBX'],'stateSpans':[{'offset':0,'hex':before.hex()},{'offset':0x30000,'hex':f['entry']['frameHex']}]},
 'output':{'stateSpans':out},'transientSpans':[{'offset':0,'bytes':len(before)}],
 'calls':[{'kind':'open','path':f['open']['path'],'eax':f['open']['registersAfter']['EAX']}]}
print(json.dumps({'authority':f['authority'],'cases':[case]},separators=(',',':')))
