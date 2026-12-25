#!/usr/bin/env python3
"""Validate the watched original write between CAMPMAP and function return."""
import json
from pathlib import Path
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
route_path = Path(sys.argv[1])
subprocess.run([sys.executable, str(root/'tools/check-compose-lineage.py'), str(route_path)],
               check=True, stdout=subprocess.DEVNULL)
route = json.loads(route_path.read_bytes())
events = {e['vaddr']: e for e in route['compose_lineage']}
hits = route['compose_pixel_writes']
if len(hits) != 1 or hits[0]['before'] != 193 or hits[0]['after'] != 22:
    raise SystemExit('unexpected watched pixel writes')
hit = hits[0]
address = events[0x534a4]['descriptor'][0] + 133*640 + 350
if (hit['address'] != address or hit['registers']['EIP'] - 0x16d000 != 0x58f4a
        or 0x53706 not in [ret - 0x16d000 for ret in hit['ebpChain']]
        or not events[0x534a4]['at'] <= hit['at'] <= events[0x14063]['at']):
    raise SystemExit('write address, caller, or interval differs')
before = (route_path.parent/events[0x534a4]['file']).read_bytes()
after = (route_path.parent/events[0x14063]['file']).read_bytes()
index = 133*640 + 350
if (before[index], after[index]) != (hit['before'], hit['after']):
    raise SystemExit('watch does not match whole-frame boundaries')
print('PASS original pixel write: (350,133), 193 -> 22, row copy vaddr 58F4A, caller return 53706')
