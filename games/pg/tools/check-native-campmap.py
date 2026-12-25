#!/usr/bin/env python3
"""Run the directly captured CAMPMAP draw on Falcon030 Hatari."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--out', type=Path, required=True)
parser.add_argument('--route', type=Path, default=root/'work/qemu_out/compose-lineage-resource-20261027/route.json')
parser.add_argument('--zero-input', action='store_true')
args = parser.parse_args()
subprocess.run([sys.executable, str(root/'tools/check-compose-lineage.py'), str(args.route)],
               check=True, stdout=subprocess.DEVNULL)
route = json.loads(args.route.read_bytes())
events = {e['vaddr']: e for e in route['compose_lineage']}
if 0x5349f not in events or 0x534a4 not in events or 'shape' not in events[0x5349f]:
    raise SystemExit('direct shape resource witness missing')
out = args.out.resolve()
out.mkdir(parents=True, exist_ok=False)
before = (args.route.parent/events[0x5349f]['file']).read_bytes()
after = (args.route.parent/events[0x534a4]['file']).read_bytes()
(out/'PIXELS.IN').write_bytes(bytes(len(before)) if args.zero_input else before)
shutil.copyfile(root/'game/DAT/CAMPMAP.SHP', out/'CAMPMAP.SHP')
toolroot = root.parents[2]/'F030Arcade/third_party/chorensha/tools'
vasm = Path(os.environ.get('VASM', toolroot/'vasmm68k_mot_mac')).resolve()
vlink = Path(os.environ.get('VLINK', toolroot/'vlink_mac')).resolve()
hatari = Path(shutil.which(os.environ.get('HATARI', 'hatari'))).resolve()
tos = Path(os.environ.get('TOS', root.parents[2]/'F030Arcade/third_party/tos/tos402.img')).resolve()
subprocess.run([sys.executable, str(root/'tools/x86x/translate.py'), 'sub_00058AB4', 'sub_00058EB8',
                '--out', str(out/'shape.s'), '--report', str(out/'translate.report.txt')], check=True)
subprocess.run([str(vasm), str(root/'src/target/falcon/campmap-fixture.s'), '-quiet', '-Felf', '-m68000',
                '-I'+str(root/'src/common'), '-o', str(out/'campmap.o')], cwd=out, check=True)
subprocess.run([str(vlink), str(out/'campmap.o'), '-q', '-Rstd', '-b', 'ataritos', '-tos-flags', '1',
                '-e', '_main', '-o', str(out/'PGCAMPM.TOS')], cwd=out, check=True)
cmd = [str(hatari), '--machine', 'falcon', '--cpulevel', '3', '--cpuclock', '16', '--cpu-exact', 'true',
       '--compatible', 'true', '--frameskips', '0', '--fpu', 'none', '--memsize', '4', '--tos', str(tos),
       '--patch-tos', 'true', '--mmu', 'true', '--dsp', 'off', '--monitor', 'rgb', '--sound', 'off',
       '--fast-boot', 'true', '--fast-forward', 'true', '--confirm-quit', 'off', '--disable-video', 'on',
       '--run-vbls', '3000', '--alert-level', 'fatal', 'PGCAMPM.TOS']
with (out/'hatari.log').open('w') as log:
    proc = subprocess.run(cmd, cwd=out, stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT, timeout=180)
actual = (out/'PIXELS.OUT').read_bytes() if (out/'PIXELS.OUT').exists() else b''
diff = sum(x != y for x, y in zip(actual, after)) + abs(len(actual)-len(after))
record = {'status': 'Verified selected draw' if proc.returncode == 0 and diff == 0 else 'Unproven',
          'before': 'zero' if args.zero_input else events[0x5349f]['sha256'], 'changedBytes': diff,
          'actualBytes': len(actual), 'expectedBytes': len(after), 'hatariReturncode': proc.returncode,
          'routeSha256': hashlib.sha256(args.route.read_bytes()).hexdigest(), 'command': cmd}
(out/'result.json').write_text(json.dumps(record, indent=2)+'\n')
if proc.returncode or diff:
    raise SystemExit(f'CAMPMAP draw differs: {diff} bytes; see {out}')
print('PASS CAMPMAP resource draw: 307200 DOS bitmap bytes, Falcon030 4MB')
