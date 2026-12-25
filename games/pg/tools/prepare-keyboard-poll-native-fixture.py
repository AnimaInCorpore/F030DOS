#!/usr/bin/env python3
"""Adapt measured DOS no-key polls to the native fixture harness."""
import json
from pathlib import Path
root=Path(__file__).resolve().parents[1];f=json.loads((root/'tests/fixtures/dos-keyboard-poll.json').read_text())
cases=[]
for c in f['cases']:
 b,a=c['registersBefore'],c['registersAfter']
 cases.append({'functionId':'sub_00046DD5','implementationSymbol':'sub_00046DD5_no_key',
  'input':{'eax':b['EAX'],'edx':b['EDX'],'ebx':b['EBX'],'stateSpans':[{'offset':0x74f0,'hex':c['seedBeforeHex']}]},
  'output':{'eax':a['EAX'],'edx':a['EDX'],'ebx':a['EBX'],'stateSpans':[{'offset':0x74f0,'hex':c['seedAfterHex']}]}})
print(json.dumps({'authority':f['authority'],'cases':cases},separators=(',',':')))
