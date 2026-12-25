#!/usr/bin/env python3
"""Adapt observed ordinary and extended DOS key polls to native fixtures."""
import json
from pathlib import Path
root=Path(__file__).resolve().parents[1];f=json.loads((root/'tests/fixtures/dos-keyboard-key.json').read_text());cases=[]
for c in f['cases']:
 a=c['registersAfter'];cases.append({'functionId':'sub_00046DD5','implementationSymbol':'sub_00046DD5','keyReads':c['reads'],
  'input':{'eax':0,'edx':a['EDX'],'ebx':a['EBX'],'stateSpans':[{'offset':0x74f0,'hex':c['seedBeforeHex']}]},
  'output':{'eax':a['EAX'],'edx':a['EDX'],'ebx':a['EBX'],'stateSpans':[{'offset':0x74f0,'hex':c['seedAfterHex']}]}})
print(json.dumps({'authority':f['authority'],'cases':cases},separators=(',',':')))
