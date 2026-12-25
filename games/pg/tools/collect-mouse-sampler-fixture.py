#!/usr/bin/env python3
"""Validate captured DOS sampler source globals, sampled words and lock."""
import json,subprocess,sys
from pathlib import Path
root=Path(__file__).resolve().parents[1]
f=json.loads(subprocess.check_output([sys.executable,str(root/'tools/collect-mouse-poll-fixture.py'),sys.argv[1]]))
for c in f['cases']:
 if c['sourceGlobalsHex']!=c['sampleWordsHex'] or c['sampleLockBeforeHex']!=c['sampleLockAfterHex']:
  raise SystemExit('sample globals or lock changed across boundary')
private=[c for c in f['cases'] if c.get('kind')=='isolated-dos-body']
locks={int.from_bytes(bytes.fromhex(c['sampleLockBeforeHex']),'little') for c in private}
if locks!={0,0xff,0xffff,0xffffff,0xffffffff,0x12345678}:
 raise SystemExit('missing controlled lock boundaries')
print(json.dumps(f,indent=2))
