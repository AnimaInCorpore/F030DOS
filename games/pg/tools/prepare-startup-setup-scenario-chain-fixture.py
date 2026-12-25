#!/usr/bin/env python3
"""Join startup, scenario setup/open and selected scenario native witnesses."""
import base64,hashlib,json,zlib
from pathlib import Path
root=Path(__file__).resolve().parents[1]
read=lambda n:json.loads((root/'tests/fixtures'/n).read_text())
startup=read('dos-startup-producers.json');setup=read('dos-scenario-setup.json');chain=read('dos-startup-scenario-chain-native.json')
if len({startup['exeSha256'],setup['authority'],chain['authority']})!=1:raise SystemExit('DOS authority mismatch')
a=lambda e:zlib.decompress(base64.b64decode(e['arenaZlibBase64']))
entry=a(setup['entry']);out=a(setup['exit']);equipment_before=a(startup['events'][0]);country_before=a(startup['events'][2]);case=chain['cases'][0]
# Preserve the original boot inputs for the two represented tables, while the
# remainder is the independent captured scenario-loader entry, not a boot claim.
for o,n in ((0x13b3,18),(0x24a4,1240)):
 if entry[o:o+n]!=equipment_before[o:o+n]:raise SystemExit('startup source mismatch')
if entry[0x1d34c:0x1d34f]!=equipment_before[0x1d34c:0x1d34f]:raise SystemExit('path prefix mismatch')
case['input']['stateSpans']=[{'offset':0,'hex':entry.hex()},
 {'offset':0x30000,'hex':setup['entry']['frameHex']},
 {'offset':0x179b0,'hex':equipment_before[0x179b0:0x179b0+0x57e4].hex()},
 {'offset':0xf23c,'hex':country_before[0xf23c:0xf23c+672].hex()},
 {'offset':0x1067c,'hex':country_before[0x1067c:0x10694].hex()}]
# Startup contributes 4 calls, then this real scenario open, then 223 reads.
if [c['kind'] for c in case['calls'][:4]]!=['open','read','read','close'] or len(case['calls'])!=227:
 raise SystemExit('unexpected source sequence')
stream=setup['open']['registersAfter']['EAX']
if any(c['stream']!=stream for c in case['calls'][4:]):raise SystemExit('scenario stream identity differs across captures')
case['calls'].insert(4,{'kind':'open','path':setup['open']['path'],'eax':stream})
case['implementationSymbol']='startup_setup_scenario_chain_fixture'
case['output']['stateSpans'].extend({'offset':o,'hex':out[o:o+n].hex()} for o,n in
 ((0x1ddc4,2),(0xf4dc,0xf0),(0x1058c,0xf0),(0xcc28,17),(0x1dd72,20),(0x21a4,4)))
chain['setupFixtureSha256']=hashlib.sha256((root/'tests/fixtures/dos-scenario-setup.json').read_bytes()).hexdigest()
chain['scope']='boot producer fixtures -> scenario setup/open -> header, country, units; captured mixed initial state'
print(json.dumps(chain,separators=(',',':')))
