#!/usr/bin/env python3
"""Translate isolated original DOS calls to the native sparse arena harness."""
import json
from pathlib import Path
root=Path(__file__).resolve().parents[1]
f=json.loads((root/'tests/fixtures/dos-equipment-date.json').read_text())
cases=[]
for c in f['cases']:
    before,after=c['registersBefore'],c['registersAfter']
    cases.append({'functionId':'sub_00038EC6',
      'input':{'eax':before['EAX'],'edx':before['EDX'],'ebx':before['EBX'],
        'stateSpans':[{'offset':0x2b82,'hex':c['dateHex']}, {'offset':0x179b0+50,'hex':c['rowBefore']}]},
      'output':{'eax':after['EAX'],'edx':after['EDX'],'ebx':after['EBX'],
        'stateSpans':[{'offset':0x179b0+50,'hex':c['rowAfter']}]}})
print(json.dumps({'authority':f['exeSha256'],'cases':cases},separators=(',',':')))
