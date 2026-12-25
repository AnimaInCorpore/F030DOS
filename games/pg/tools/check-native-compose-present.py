#!/usr/bin/env python3
"""N/A - run the resource-backed compositor through selected DOS-observed viewport copies.

The harness places the captured DOS state at its DOS virtual addresses (arena at $1E0000, so
the pointers DOS stored in memory are valid native addresses) on a 4 MB Falcon030 and compares
the arena windows, destination bitmap, four complete screen snapshots and
present-call arguments with DOS. The selected boundary invokes the target
viewport copy adapter; the full DOS present function is not translated here.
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


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--out', type=Path, required=True)
parser.add_argument('--resource-dir',type=Path,default=ROOT/'game/DAT')
args = parser.parse_args()
out = args.out.resolve()
out.mkdir(parents=True, exist_ok=False)
fixture_path = ROOT / 'tests/fixtures/dos-compose.json'
fixture = json.loads(fixture_path.read_text())
blob = zlib.decompress((ROOT / 'tests/fixtures/dos-compose.bin.z').read_bytes())
if sha(ROOT / 'game/EXE/PANZER.EXE') != fixture['authority'] or hashlib.sha256(blob).hexdigest() != fixture['binSha256']:
    raise ValueError('wrong DOS build or fixture data')
ARENA = 0x1E0000


def data(entry):
    return blob[entry['offset']:entry['offset'] + entry['bytes']]


def even(b):
    return b + (b'\0' if len(b) & 1 else b'')


records, expected = bytearray(), bytearray()
for c in fixture['cases']:
    body = bytearray(struct.pack('>L', len(c['windowsBefore'])))
    for w in c['windowsBefore']:
        body += struct.pack('>LL', w['offset'], w['bytes']) + even(data(w['data']))
    names=('RIGHT.SHP','TOP.SHP','LEFT.SHP','BOTTOM.SHP')
    if len(c['shapeDraws'])!=len(names):raise ValueError('unexpected shape sequence')
    body += struct.pack('>L',len(names))
    for name,d in zip(names,c['shapeDraws']):
        original=(ROOT/'game/DAT'/name).read_bytes()
        head,sprite=data(d['head']),data(d['sprite'])
        portion=original[d['spriteOffset']:d['spriteOffset']+len(sprite)]
        if original[:len(head)]!=head or sprite[:len(portion)]!=portion or not portion:
            raise ValueError(f'DOS shape bytes differ from shipped resource {name}')
        body += struct.pack('>LL',d['args'][1],len(original))
    stride = c['desc'][1] + 1
    rx0, ry0, rx1, ry1 = c['region']
    width, height = rx1 - rx0 + 1, ry1 - ry0 + 1
    rows = data(c['bitmapBefore'])
    assert len(rows) == width * height
    body += struct.pack('>LLLLL', c['desc'][0], stride, ry0 * stride + rx0, width, height) + even(rows)
    records += struct.pack('>L', len(body)) + body
    for w in c['windowsAfter']:
        expected += data(w['data'])
    expected += data(c['bitmapAfter'])
    expected += bytes(c['present']) + bytes(8 - len(c['present'])) + struct.pack('<L', len(c['present']))
input_bytes=struct.pack('>L',len(fixture['cases']))+records
if len(input_bytes)>0x60000 or len(expected)>0x60000:raise ValueError('fixture exceeds bounded input/output memory')
for c in fixture['cases']:
    if c['desc'][0]+(c['desc'][1]+1)*(c['desc'][2]+1)>0x310000:raise ValueError('bitmap exceeds fixture arena')
    for name,d in zip(('RIGHT.SHP','TOP.SHP','LEFT.SHP','BOTTOM.SHP'),c['shapeDraws']):
        if d['args'][1]+(ROOT/'game/DAT'/name).stat().st_size>0x310000:raise ValueError('shape exceeds fixture arena')
(out / 'COMPIN.BIN').write_bytes(input_bytes)
(out / 'compose-input.inc').write_text(f'NUM_CASES equ {len(fixture["cases"])}\n')
(out / 'expected.bin').write_bytes(expected)
# Reconstruct the first four complete DOS present snapshots and require an
# exact cross-run state lineage before composing these independent captures.
present_path=ROOT/'tests/fixtures/dos-present.json';present=json.loads(present_path.read_text())
present_blob=zlib.decompress((ROOT/'tests/fixtures/dos-present.bin.z').read_bytes())
if present['authority']!=fixture['authority'] or hashlib.sha256(present_blob).hexdigest()!=present['binSha256'] or len(fixture['cases'])!=1 or len(present['cases'])<4:raise ValueError('present authority mismatch')
def apply_delta(dst,entry):
    raw=present_blob[entry['offset']:entry['offset']+entry['bytes']]
    if hashlib.sha256(raw).hexdigest()!=entry['sha256']:raise ValueError('present delta hash mismatch')
    n=struct.unpack_from('>L',raw)[0];pos=4
    for _ in range(n):
        offset,length=struct.unpack_from('>LL',raw,pos);pos+=8
        if offset+length>len(dst):raise ValueError('delta out of range')
        dst[offset:offset+length]=raw[pos:pos+length];pos+=length+(length&1)
    if pos!=len(raw):raise ValueError('malformed delta')
window=bytearray(present['windowBytes']);screen=bytearray(present['screenBytes']);low=bytearray(present['lowBytes'])
compose=fixture['cases'][0];bitmap_after=data(compose['bitmapAfter']);bitmap_offset=compose['desc'][0]-0x1e0000
screen_before=None
screen_after=[]
for i,c in enumerate(present['cases'][:4]):
    previous=bytes(screen)
    apply_delta(window,c['windowBefore']);apply_delta(screen,c['screenBefore']);apply_delta(low,c['lowBefore'])
    if i and bytes(screen)!=previous:raise ValueError('intervening screen change')
    if c['al']!=compose['present'][i] or len(c['calls'])!=1 or c['calls'][0]['target']!='driver11':raise ValueError('present call sequence differs')
    record=compose['records'][i];offset=record[0]-0x1e0000
    if list(struct.unpack_from('<5I',window,0xc61c+c['al']*20))!=record or list(struct.unpack_from('<5I',window,offset))!=compose['desc']:raise ValueError('cross-run viewport/descriptor differs')
    if bytes(window[bitmap_offset:bitmap_offset+len(bitmap_after)])!=bitmap_after:raise ValueError('cross-run back buffer differs')
    if c['calls'][0]['args'][1:]!=record[1:]:raise ValueError('destination differs from viewport')
    if i==0:screen_before=bytes(screen)
    modeled=bytearray(screen);x0,y0,x1,y1=record[1:]
    for y in range(y0,y1+1):modeled[y*640+x0:y*640+x1+1]=bitmap_after[y*640+x0:y*640+x1+1]
    apply_delta(window,c['windowAfter']);apply_delta(screen,c['screenAfter'])
    if modeled!=screen:raise ValueError('present screen differs from captured copy')
    screen_after.append(bytes(screen))
if screen_before is None:raise ValueError('no present snapshots')
(out/'SCRIN.BIN').write_bytes(screen_before)
(out/'expected-screen.bin').write_bytes(screen)
if not (compose['desc'][0]+len(bitmap_after)<=0x280000 and 0x280000+307200<=min(d['args'][1] for d in compose['shapeDraws'])):raise ValueError('screen overlaps bitmap or shapes')

toolroot = ROOT.parents[2] / 'F030Arcade/third_party/chorensha/tools'
vasm = Path(os.environ.get('VASM', toolroot / 'vasmm68k_mot_mac')).resolve()
vlink = Path(os.environ.get('VLINK', toolroot / 'vlink_mac')).resolve()
hatari = Path(shutil.which(os.environ.get('HATARI', 'hatari'))).resolve()
tos = Path(os.environ.get('TOS', ROOT.parents[2] / 'F030Arcade/third_party/tos/tos402.img')).resolve()
translate = [sys.executable, str(ROOT / 'tools/x86x/translate.py'), 'sub_00014BF6', 'sub_00058AB4', 'sub_00058EB8',
             '--boundary', 'sub_000481AB', '--out', str(out / 'compose.s'), '--report', str(out / 'translate.report.txt')]
subprocess.run(translate, check=True)
assemble = [str(vasm), str(ROOT / 'src/target/falcon/compose-present-fixture.s'), '-quiet', '-Felf', '-m68000',
            '-I' + str(ROOT / 'src/common'), '-o', str(out / 'compose.o'), '-L', str(out / 'compose.lst')]
link = [str(vlink), str(out / 'compose.o'), '-q', '-Rstd', '-b', 'ataritos', '-tos-flags', '1', '-e', '_main', '-M',
        '-o', str(out / 'PGCOMP.TOS')]
subprocess.run(assemble, cwd=out, check=True)
with (out / 'PGCOMP.map').open('w') as log:
    subprocess.run(link, cwd=out, check=True, stdout=log, stderr=subprocess.STDOUT)
command = [str(hatari), '--machine', 'falcon', '--cpulevel', '3', '--cpuclock', '16',
           '--cpu-exact', 'true', '--compatible', 'true', '--frameskips', '0', '--fpu', 'none',
           '--memsize', '4', '--tos', str(tos), '--patch-tos', 'true', '--mmu', 'true',
           '--dsp', 'off', '--monitor', 'rgb', '--sound', 'off', '--fast-boot', 'true',
           '--fast-forward', 'true', '--confirm-quit', 'off', '--disable-video', 'on',
           '--run-vbls', '6000', '--alert-level', 'fatal', 'PGCOMP.TOS']
(out/'dat').mkdir()
for name in ('RIGHT.SHP','TOP.SHP','LEFT.SHP','BOTTOM.SHP'):
    shutil.copyfile(args.resource_dir/name,out/'dat'/name.lower())
sources = [*(out/'dat'/n for n in ('right.shp','top.shp','left.shp','bottom.shp')), ROOT / 'src/common/x86rt.i', ROOT / 'tools/x86x/translate.py',
           ROOT.parents[1] / 'method/validation/flags.py', ROOT / 'src/target/falcon/compose-present-fixture.s',
           out / 'compose.s', ROOT/'src/common/draw.s', ROOT/'src/target/falcon/viewport-present.s', present_path, ROOT/'tests/fixtures/dos-present.bin.z', fixture_path, ROOT / 'tests/fixtures/dos-compose.bin.z', Path(__file__)]
record = {'status': 'Unproven', 'implementation': 'x86-translated (no hand-written port exists); '
          'selected sub_000481AB boundary uses viewport copy adapter; GEMDOS reads shipped shapes', 'assemble': assemble, 'link': link, 'command': command,
          'sha256': {str(p): sha(p) for p in [vasm, vlink, hatari, tos, out / 'PGCOMP.TOS', *sources]}}
try:
    with (out / 'hatari.log').open('w') as log:
        proc = subprocess.run(command, cwd=out, stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT, timeout=300)
    record['hatariReturncode'] = proc.returncode
    result = out / 'COMPOUT.BIN'
    actual = result.read_bytes() if result.is_file() else b''
    if proc.returncode or actual != expected:
        diff = sum(a != b for a, b in zip(actual, expected)) + abs(len(actual) - len(expected))
        raise RuntimeError(f'translated compositor differs from DOS: {len(actual)}/{len(expected)} bytes, {diff} differ; '
                           f'hatari returncode {proc.returncode}; see {out}')
    for i,expected_screen in enumerate(screen_after,1):
        step=out/f'SCN{i}.OUT';actual_step=step.read_bytes() if step.is_file() else b''
        if actual_step!=expected_screen:
            diff=sum(x!=y for x,y in zip(actual_step,expected_screen))+abs(len(actual_step)-len(expected_screen))
            raise RuntimeError(f'present step {i} differs from DOS: {len(actual_step)}/{len(expected_screen)} bytes, {diff} differ; see {out}')
    record['screenStepsCompared']=len(screen_after)
    record['screenStepBytesCompared']=sum(map(len,screen_after))
    record['screenStepSha256']=[sha(out/f'SCN{i}.OUT') for i in range(1,len(screen_after)+1)]
    screen_file=out/'SCREEN.OUT';actual_screen=screen_file.read_bytes() if screen_file.is_file() else b''
    if actual_screen!=screen:
        diff=sum(x!=y for x,y in zip(actual_screen,screen))+abs(len(actual_screen)-len(screen))
        raise RuntimeError(f'connected screen differs from DOS: {len(actual_screen)}/{len(screen)} bytes, {diff} differ; see {out}')
    record.update(screenBytesCompared=len(screen),screenSha256=sha(screen_file))
    record.update(status='Verified selected compositor and viewport-copy fixtures', bytesCompared=len(actual),
                  cases=len(fixture['cases']), resultSha256=sha(result))
    print(f'PASS {len(fixture["cases"])} native compositor fixture(s) (x86-translated sub_00014BF6 + shape draws, '
          f'selected present boundary uses target viewport adapter), {len(actual)} compositor bytes and {len(screen)} DOS screen bytes, Falcon030 4MB, arena at the DOS virtual base')
finally:
    (out / 'result.json').write_text(json.dumps(record, indent=2) + '\n')
