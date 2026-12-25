#!/usr/bin/env python3
"""Adapt original DOS callback/poll chains to native fixtures."""
import json
from pathlib import Path
root=Path(__file__).resolve().parents[1];f=json.loads((root/'tests/fixtures/dos-mouse-callback-chain.json').read_text());cases=[]
for c in f['cases']:
 p=c['poll'];b=p['registersBefore'];a=p['registersAfter']
 spans=lambda state:[{'offset':int(k,16),'hex':v} for k,v in state.items() if k!='driverHex']
 cases.append({'functionId':'sub_00049DD7','implementationSymbol':'mouse_callback_poll_fixture',
  'input':{'eax':p['destination'],'edx':b['EDX'],'ebx':b['EBX'],'stateSpans':spans(c['input'])+[
    {'offset':0x74f0,'hex':p['seedBeforeHex']},{'offset':0x30000,'hex':p['destinationBeforeHex']},
    {'offset':0x30040,'hex':c['input']['driverHex']}]},
  'output':{'eax':a['EAX'],'edx':a['EDX'],'ebx':a['EBX'],'stateSpans':spans(p['stateAfter'])+[
    {'offset':0x74f0,'hex':p['seedAfterHex']},{'offset':0x30000,'hex':p['destinationAfterHex']}]},
  'transientSpans':[{'offset':0x30020,'bytes':20}]})
print(json.dumps({'authority':f['authority'],'cases':cases},separators=(',',':')))
