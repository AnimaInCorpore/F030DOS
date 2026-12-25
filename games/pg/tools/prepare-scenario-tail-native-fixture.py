#!/usr/bin/env python3
"""Adapt DOS scenario-close/map-name boundaries to the native harness."""
import base64,json,zlib
from pathlib import Path
root=Path(__file__).resolve().parents[1];f=json.loads((root/'tests/fixtures/dos-scenario-tail.json').read_text())
a=lambda e:zlib.decompress(base64.b64decode(e['arenaZlibBase64']))
entry,end=f['events'];before,after=a(entry),a(end);frame=bytes.fromhex(end['frameHex']);b=entry['registers']
case={'functionId':'sub_00037216','implementationSymbol':'sub_00037216_map_setup',
 'input':{'eax':b['EAX'],'edx':b['EDX'],'ebx':b['EBX'],'stateSpans':[{'offset':0,'hex':before.hex()},{'offset':0x30000,'hex':entry['frameHex']}]},
 'output':{'stateSpans':[{'offset':0xcc28,'hex':after[0xcc28:0xcc28+15].hex()},{'offset':0x28ed9,'hex':after[0x28ed9:0x28eda].hex()},{'offset':0x30060,'hex':frame[0x60:0x61].hex()}]},
 'transientSpans':[{'offset':0,'bytes':len(before)}],
 'calls':[{'kind':'close','stream':f['close']['registersBefore']['EAX'],'eax':f['close']['registersAfter']['EAX']}]}
print(json.dumps({'authority':f['authority'],'cases':[case]},separators=(',',':')))
