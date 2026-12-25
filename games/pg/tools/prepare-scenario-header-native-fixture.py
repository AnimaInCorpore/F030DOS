#!/usr/bin/env python3
"""Adapt the direct inline DOS header fixture to the 68000 sparse harness."""
import base64,json,zlib
from pathlib import Path
root=Path(__file__).resolve().parents[1]
f=json.loads((root/'tests/fixtures/dos-scenario-header.json').read_text())
entry,end=f['events'];decode=lambda e:zlib.decompress(base64.b64decode(e['arenaZlibBase64']))
before,after=decode(entry),decode(end)
spans=[(0x1dd68,10),(0x179a8,4),(0x1ddbc,8),(0x2ad9,1),(0x2adf,4),(0x2b81,4),(0x28ef3,1),(0x28ef5,2),(0x1d29c,4),(0x1ddca,2),(0x11b3c,80),(0x108bc,4),(0x2b2d,4),(0xf15c,8),(0x178cc,4)]
frame=bytes.fromhex(end['frameHex'])
out=[{'offset':o,'hex':after[o:o+n].hex()} for o,n in spans]
out += [{'offset':0x30000+0x6c-off,'hex':frame[0x6c-off:0x6c-off+n].hex()} for off,n in [(0x14,2),(0x10,2),(0x18,2),(0x24,4)]]
calls=[{'kind':'read','size':c['itemSize'],'count':c['itemCount'],'stream':c['stream'],'eax':c['returnedItems'],'hex':c['hex']} for c in f['calls']]
b=entry['registers']; case={'functionId':'sub_00037216','implementationSymbol':'sub_00037216_header',
 'input':{'eax':b['EAX'],'edx':b['EDX'],'ebx':b['EBX'],'stateSpans':[{'offset':0,'hex':before.hex()},{'offset':0x30000,'hex':entry['frameHex']}]},
 'output':{'stateSpans':out},'transientSpans':[{'offset':0,'bytes':len(before)}],'calls':calls}
print(json.dumps({'authority':f['authority'],'cases':[case]},separators=(',',':')))
