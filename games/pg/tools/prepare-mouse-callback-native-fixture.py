#!/usr/bin/env python3
"""Adapt captured bounded DOS mouse callbacks to native fixtures."""
import json
from pathlib import Path
root=Path(__file__).resolve().parents[1];f=json.loads((root/'tests/fixtures/dos-mouse-callback.json').read_text());cases=[]
for c in f['cases']:
 before=c['registersBefore'];spans=lambda d:[{'offset':int(k,16),'hex':v} for k,v in d.items() if k!='driverHex']
 cases.append({'functionId':'sub_00049DD7','implementationSymbol':'sub_00049DD7_bounded',
  'input':{'eax':before['EAX'],'edx':before['EDX'],'ebx':before['EBX'],
   'stateSpans':spans(c['input'])+[{'offset':0x30000,'hex':c['input']['driverHex']}]},
  'output':{'stateSpans':spans(c['output'])}})
print(json.dumps({'authority':f['authority'],'cases':cases},separators=(',',':')))
