#!/usr/bin/env python3
"""Join the witnessed setup/unit chain to its selected DOS map consumer."""
import hashlib,json
from pathlib import Path
root=Path(__file__).resolve().parents[1]
read=lambda n:json.loads((root/'tests/fixtures'/n).read_text())
chain=read('dos-startup-setup-scenario-chain.json');tail=read('dos-scenario-tail.json');loader=read('dos-loader.json')
if len({chain['authority'],tail['authority'],loader['authority']})!=1:raise SystemExit('authority mismatch')
case=chain['cases'][0];case['implementationSymbol']='startup_to_map_fixture'
for s in loader['output']['stateSpans']:case['output']['stateSpans'].append(s)
for a in loader['output']['arrays']:case['output']['stateSpans'].append({'offset':a['address']-loader['virtualBase'],'hex':a['hex']})
case['output']['stateSpans'].append({'offset':0x30080,'hex':loader['output']['eax'].to_bytes(4,'little').hex()})
# Captured 2B81=10 supplies 28ED9 at the intervening DOS boundary.
case['output']['stateSpans'].append({'offset':0x28ed9,'hex':'0a'})
# Only compare DOS-observed output spans; sparse arena padding is synthetic.
end=max(s['offset']+len(bytes.fromhex(s['hex'])) for s in case['output']['stateSpans'])
case['transientSpans']=[{'offset':0,'bytes':(max(0x33240,end)+3)&~3}]
chain['tailFixtureSha256']=hashlib.sha256((root/'tests/fixtures/dos-scenario-tail.json').read_bytes()).hexdigest()
chain['mapFixtureSha256']=hashlib.sha256((root/'tests/fixtures/dos-loader.json').read_bytes()).hexdigest()
chain['scope']='startup and scenario through map loader; captured initial state and preallocated buffers remain seams'
print(json.dumps(chain,separators=(',',':')))
