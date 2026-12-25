#!/usr/bin/env python3
"""Chain captured DOS globals through mouse sampling and formatting."""
import json
from pathlib import Path
root=Path(__file__).resolve().parents[1];f=json.loads((root/'tests/fixtures/dos-mouse-sampler.json').read_text());cases=[]
for c in f['cases']:
 b,a=c['registersBefore'],c['registersAfter']
 spans=[{'offset':0x74f0,'hex':c['seedBeforeHex']},{'offset':0x30000,'hex':c['destinationBeforeHex']},
        {'offset':0xf04c,'hex':c['sampleLockBeforeHex']}]
 spans += [{'offset':o,'hex':v} for o,v in zip((0xf05c,0xf060,0xf044,0xf08c,0xf048),c['sourceGlobalsHex'])]
 cases.append({'functionId':'sub_00046E7D',
  'input':{'eax':c['destination'],'edx':b['EDX'],'ebx':b['EBX'],'stateSpans':spans},
  'output':{'eax':a['EAX'],'edx':a['EDX'],'ebx':a['EBX'],'stateSpans':[
   {'offset':0x74f0,'hex':c['seedAfterHex']},{'offset':0x30000,'hex':c['destinationAfterHex']},
   {'offset':0x30020,'hex':''.join(c['sampleWordsHex'])},{'offset':0xf04c,'hex':c['sampleLockAfterHex']}]}})
print(json.dumps({'authority':f['authority'],'cases':cases},separators=(',',':')))
