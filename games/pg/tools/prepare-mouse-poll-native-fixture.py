#!/usr/bin/env python3
"""Adapt connected and private DOS mouse poll witnesses to native fixtures."""
import json
from pathlib import Path
root=Path(__file__).resolve().parents[1];f=json.loads((root/'tests/fixtures/dos-mouse-poll.json').read_text());cases=[]
for c in f['cases']:
 b,a=c['registersBefore'],c['registersAfter']
 cases.append({'functionId':'sub_00046E7D','sampleHex':''.join(c['sampleWordsHex']),
  'input':{'eax':c['destination'],'edx':b['EDX'],'ebx':b['EBX'],
   'stateSpans':[{'offset':0x74f0,'hex':c['seedBeforeHex']},{'offset':0x30000,'hex':c['destinationBeforeHex']}]},
  'output':{'eax':a['EAX'],'edx':a['EDX'],'ebx':a['EBX'],
   'stateSpans':[{'offset':0x74f0,'hex':c['seedAfterHex']},{'offset':0x30000,'hex':c['destinationAfterHex']}]}})
print(json.dumps({'authority':f['authority'],'cases':cases},separators=(',',':')))
