#!/usr/bin/env python3
"""Adapt captured direct boot boundaries to the native sparse contract harness."""
import base64
import json
from pathlib import Path
import zlib
root = Path(__file__).resolve().parents[1]
f = json.loads((root/'tests/fixtures/dos-startup-producers.json').read_text())
def arena(e):
    return zlib.decompress(base64.b64decode(e['arenaZlibBase64']))
cases=[]
for index, spans in ((0,[(0x179b0,0x57e4),(0xcc28,18),(0x1dd72,40),(0x21a4,4)]),
                     (2,[(0x1067c,24),(0xf23c,168*4)])):
    entry, end=f['events'][index:index+2]
    before, after=arena(entry),arena(end)
    calls=[]
    if index==0:
        for c in f['calls'][1:]:
            kind=c['kind'].split('-')[0]; b=c['registersBefore']; a=c['registersAfter']
            call={'kind':kind,'eax':a['EAX']}
            if kind=='open':call['path']=c['path']
            if kind=='read':call.update(size=b['EDX'],count=b['EBX'],stream=b['ECX'],hex=c['dataHex'])
            if kind=='close':call['stream']=b['EAX']
            calls.append(call)
    cases.append({'functionId':entry['functionId'],
        'input':{'eax':entry['registers']['EAX'],'edx':entry['registers']['EDX'],'ebx':entry['registers']['EBX'],
                 'stateSpans':[{'offset':0,'hex':before.hex()}]},
        'output':{'eax':end['registers']['EAX'],'edx':end['registers']['EDX'],'ebx':end['registers']['EBX'],
                  'stateSpans':[{'offset':o,'hex':after[o:o+n].hex()} for o,n in spans]},
        'transientSpans':[{'offset':0,'bytes':len(before)}], 'calls':calls})
print(json.dumps({'authority':f['exeSha256'],'scope':'selected successful producer-owned spans and registers','cases':cases},separators=(',',':')))
