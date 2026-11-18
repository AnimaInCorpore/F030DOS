#!/usr/bin/env python3
"""N/A - build/run the native harness of the x86-translated present path sub_000481AB against DOS witnesses.

The harness places the captured DOS data window at its DOS virtual base ($1E0000) on a 14 MB
Falcon030, runs the generated present path (sub_000481AB, sub_0004A485 and the callees they
reach, with the generated shape draws) and serves the display-driver calls through adapters:
export 11 through the validated gfx_copy_rect on a chunky screen model, export 5 as a logged
no-op. It compares the whole window and the screen after the call with DOS and the adapter call
log with the DOS driver-call log.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import zlib

ROOT = Path(__file__).resolve().parents[1]
PRESENT = ['sub_000481AB']              # plus everything it calls directly (--closure)


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--out', type=Path, required=True)
args = parser.parse_args()
out = args.out.resolve()
out.mkdir(parents=True, exist_ok=False)
fixture_path = ROOT / 'tests/fixtures/dos-present.json'
fixture = json.loads(fixture_path.read_text())
blob = zlib.decompress((ROOT / 'tests/fixtures/dos-present.bin.z').read_bytes())
if sha(ROOT / 'game/EXE/PANZER.EXE') != fixture['authority'] or hashlib.sha256(blob).hexdigest() != fixture['binSha256']:
    raise ValueError('wrong DOS build or fixture data')
ids = fixture['ids']
stream = bytearray(struct.pack('>L', len(fixture['cases'])))
expected = bytearray()
for c in fixture['cases']:
    stream += struct.pack('>LL', c['al'], len(c['ignoreWindow']))
    for off, length in c['ignoreWindow']:
        stream += struct.pack('>LL', off, length)
    for key in ('windowBefore', 'screenBefore', 'lowBefore', 'windowAfter', 'screenAfter'):
        stream += blob[c[key]['offset']:c[key]['offset'] + c[key]['bytes']]
    expected += bytes(4 + 64 + 4 + 64)                       # no window or screen mismatch
    expected += struct.pack('<L', len(c['calls']))
    log = bytearray()
    for call in c['calls']:
        log += struct.pack('<L5L', ids[call['target']], *call['args'])
    expected += bytes(log) + bytes(8 * 24 - len(log))
if len(stream) > 0x400000:
    raise ValueError('input exceeds the harness input area')
(out / 'COMPIN.BIN').write_bytes(stream)
(out / 'present-input.inc').write_text(f'NUM_CASES equ {len(fixture["cases"])}\n')
(out / 'expected.bin').write_bytes(expected)
toolroot = ROOT.parents[2] / 'F030Arcade/third_party/chorensha/tools'
vasm = Path(os.environ.get('VASM', toolroot / 'vasmm68k_mot_mac')).resolve()
vlink = Path(os.environ.get('VLINK', toolroot / 'vlink_mac')).resolve()
hatari = Path(shutil.which(os.environ.get('HATARI', 'hatari'))).resolve()
tos = Path(os.environ.get('TOS', ROOT.parents[2] / 'F030Arcade/third_party/tos/tos402.img')).resolve()
subprocess.run([sys.executable, str(ROOT / 'tools/x86x/translate.py'), *PRESENT, '--closure', '--out', str(out / 'present.s'),
                '--report', str(out / 'translate.report.txt')], check=True)
assemble = [str(vasm), str(ROOT / 'src/target/falcon/present-fixture.s'), '-quiet', '-Felf', '-m68000',
            '-I' + str(ROOT / 'src/common'), '-o', str(out / 'present.o'), '-L', str(out / 'present.lst')]
link = [str(vlink), str(out / 'present.o'), '-q', '-Rstd', '-b', 'ataritos', '-tos-flags', '1', '-e', '_main', '-M',
        '-o', str(out / 'PGPRES.TOS')]
subprocess.run(assemble, cwd=out, check=True)
with (out / 'PGPRES.map').open('w') as log:
    subprocess.run(link, cwd=out, check=True, stdout=log, stderr=subprocess.STDOUT)
command = [str(hatari), '--machine', 'falcon', '--cpulevel', '3', '--cpuclock', '16',
           '--cpu-exact', 'true', '--compatible', 'true', '--frameskips', '0', '--fpu', 'none',
           '--memsize', '14', '--tos', str(tos), '--patch-tos', 'true', '--mmu', 'true',
           '--dsp', 'off', '--monitor', 'rgb', '--sound', 'off', '--fast-boot', 'true',
           '--fast-forward', 'true', '--confirm-quit', 'off', '--disable-video', 'on',
           '--run-vbls', '4000', '--alert-level', 'fatal', 'PGPRES.TOS']
sources = [ROOT / 'src/common/x86rt.i', ROOT / 'src/common/draw.s', ROOT / 'tools/x86x/translate.py',
           ROOT / 'src/target/falcon/present-fixture.s', out / 'present.s', fixture_path,
           ROOT / 'tests/fixtures/dos-present.bin.z', Path(__file__)]
record = {'status': 'Unproven', 'implementation': 'x86-translated (no hand-written port exists); display driver exports served '
          'by adapters (export 11 by gfx_copy_rect, export 5 a logged no-op)', 'assemble': assemble, 'link': link,
          'command': command, 'sha256': {str(p): sha(p) for p in [vasm, vlink, hatari, tos, out / 'PGPRES.TOS', *sources]}}
try:
    with (out / 'hatari.log').open('w') as log:
        proc = subprocess.run(command, cwd=out, stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT, timeout=1500)
    record['hatariReturncode'] = proc.returncode
    result = out / 'COMPOUT.BIN'
    actual = result.read_bytes() if result.is_file() else b''
    if proc.returncode or actual != expected:
        lines, size = [], 4 + 64 + 4 + 64 + 4 + 192
        for i in range(len(fixture['cases'])):
            a, e = actual[i * size:(i + 1) * size], expected[i * size:(i + 1) * size]
            if a != e and len(a) == size:
                wc = struct.unpack_from('<L', a, 0)[0]
                sc = struct.unpack_from('<L', a, 68)[0]
                first = [(hex(struct.unpack_from('<L', a, 4 + 8 * k)[0] + 0x1E0000),
                          hex(struct.unpack_from('<L', a, 8 + 8 * k)[0])) for k in range(min(wc, 8))]
                lines.append(f'case {i}: window {wc} bytes differ {first}; screen {sc} differ; '
                             f'calls {struct.unpack_from("<L", a, 136)[0]} (expected {struct.unpack_from("<L", e, 136)[0]})')
        raise RuntimeError(f'translated present path differs from DOS: {len(actual)}/{len(expected)} bytes; '
                           f'hatari returncode {proc.returncode}; ' + ' | '.join(lines) + f'; see {out}')
    record.update(status='Verified present contract fixtures', bytesCompared=len(actual),
                  cases=len(fixture['cases']), resultSha256=sha(result))
    print(f'PASS {len(fixture["cases"])} native present fixtures (x86-translated sub_000481AB path, whole 2.2 MB window and '
          f'screen compared, driver calls logged), Falcon030 14MB, arena at the DOS virtual base')
finally:
    (out / 'result.json').write_text(json.dumps(record, indent=2) + '\n')
