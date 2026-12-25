#!/usr/bin/env python3
"""N/A - run target-produced graphics state through the resource compositor and active Videl.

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
parser.add_argument('--monitor',choices=('rgb','vga'),default='rgb')
args = parser.parse_args()
out = args.out.resolve()
out.mkdir(parents=True, exist_ok=False)
fixture_path = ROOT / 'tests/fixtures/dos-compose.json'
fixture = json.loads(fixture_path.read_text())
blob = zlib.decompress((ROOT / 'tests/fixtures/dos-compose.bin.z').read_bytes())
if sha(ROOT / 'game/EXE/PANZER.EXE') != fixture['authority'] or hashlib.sha256(blob).hexdigest() != fixture['binSha256']:
    raise ValueError('wrong DOS build or fixture data')
ARENA = 0x1E0000
lineage_path = ROOT/'work/qemu_out/compose-residual-shape-20261027/route.json'
subprocess.run([sys.executable, str(ROOT/'tools/check-compose-lineage.py'), str(lineage_path)],
               check=True, stdout=subprocess.DEVNULL)
lineage = json.loads(lineage_path.read_bytes())
events = {e['vaddr']: e for e in lineage['compose_lineage']}
viewport_route = ROOT/'work/qemu_out/flag-viewport-20261027/route.json'
viewport = json.loads(subprocess.check_output([sys.executable, str(ROOT/'tools/check-flag-viewport.py'),
                                               str(viewport_route)]))
if viewport != json.loads((ROOT/'tests/fixtures/dos-flag-viewport.json').read_bytes()):
    raise ValueError('retained flag viewport fixture differs from direct DOS capture')
if 'shape' not in events[0x5349f] or 'sprite' not in events[0x53701]:
    raise ValueError('DOS campaign or flag shape witness missing')
campaign_after = (lineage_path.parent/events[0x534a4]['file']).read_bytes()
campaign_final = (lineage_path.parent/events[0x14063]['file']).read_bytes()


def data(entry):
    return blob[entry['offset']:entry['offset'] + entry['bytes']]


def even(b):
    return b + (b'\0' if len(b) & 1 else b'')


# Poison every selected producer-owned byte in the captured input windows.
# The target startup routine must supply these bytes before the compositor runs.
generated_ranges = ((0xc3c4, 20), (0xc61c, 100), (0x28ee6, 2),
                    (0x28eea, 1), (0xccbc, 1))
records, expected = bytearray(), bytearray()
for c in fixture['cases']:
    body = bytearray(struct.pack('>L', len(c['windowsBefore'])))
    poisoned = 0
    for w in c['windowsBefore']:
        window = bytearray(data(w['data']))
        for start, size in generated_ranges:
            lo = max(start, w['offset'])
            hi = min(start + size, w['offset'] + len(window))
            if lo < hi:
                window[lo-w['offset']:hi-w['offset']] = b'\xa5' * (hi-lo)
                poisoned += hi-lo
        body += struct.pack('>LL', w['offset'], w['bytes']) + even(window)
    if poisoned != sum(size for _, size in generated_ranges):
        raise ValueError('producer-owned input bytes are missing or overlap')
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
    if (rx0, ry0, width, height, stride) != (0, 0, 640, 480, 640) or rows != campaign_final:
        raise ValueError('campaign draw lineage does not match compositor input')
    changes = sum(old != value for old, value in zip(campaign_after, rows))
    if changes != 258:
        raise ValueError('unexpected later DOS pixel changes')
    body += struct.pack('>LLLLL', c['desc'][0], stride, ry0 * stride + rx0, width, height)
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
boot_fixture=json.loads((ROOT/'tests/fixtures/dos-backbuffer-native.json').read_text())
if boot_fixture['authority']!=fixture['authority']:raise ValueError('graphics boot authority mismatch')
boot_spans={x['offset']:bytes.fromhex(x['hex']) for x in boot_fixture['cases'][0]['output']['stateSpans']}
boot_rows=boot_spans[0xc61c]
for row,record in enumerate(compose['records']):
    index=compose['present'][row]
    if list(struct.unpack_from('<5I',boot_rows,index*20))!=record:raise ValueError('target boot viewport differs from DOS compositor')
boot_desc=boot_spans[0xc3c4]
if int.from_bytes(boot_desc[4:8],'little')!=compose['desc'][1] or int.from_bytes(boot_desc[8:12],'little')!=compose['desc'][2]:raise ValueError('target boot bitmap dimensions differ')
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
# Palette observations are sampled from eight same-run present entry PPMs.
palette_path=ROOT/'tests/fixtures/dos-present-palette.json'
palette_fixture=json.loads(palette_path.read_text())
palette_route=ROOT/'work/qemu_out/present-palette-20261027/route.json'
verified_palette=subprocess.check_output([sys.executable,str(ROOT/'tools/collect-present-palette.py'),str(palette_route)])
if verified_palette!=palette_path.read_bytes() or palette_fixture['authority']!=fixture['authority']:raise ValueError('present palette provenance mismatch')
known={int(i):bytes.fromhex(v) for i,v in palette_fixture['knownColors'].items()}
used=set().union(*(set(frame) for frame in screen_after))
if not used.issubset(known):raise ValueError('composed screen uses unobserved palette indices')
palette=bytearray(768)
for i,color in known.items():palette[3*i:3*i+3]=color
(out/'palette.bin').write_bytes(b''.join(struct.pack('>I',palette[3*i]<<16|palette[3*i+1]<<8|palette[3*i+2]) for i in range(256)))
def to_planar(pixels):
    output=bytearray()
    for j in range(0,len(pixels),16):
        group=pixels[j:j+16]
        for plane in range(8):
            word=0
            for pixel in group:word=(word<<1)|((pixel>>plane)&1)
            output+=word.to_bytes(2,'big')
    return bytes(output)
expected_planar=[to_planar(frame) for frame in screen_after]

if not (compose['desc'][0]+len(bitmap_after)<=0x280000 and 0x280000+307200<=min(d['args'][1] for d in compose['shapeDraws'])):raise ValueError('screen overlaps bitmap or shapes')

toolroot = ROOT.parents[2] / 'F030Arcade/third_party/chorensha/tools'
vasm = Path(os.environ.get('VASM', toolroot / 'vasmm68k_mot_mac')).resolve()
vlink = Path(os.environ.get('VLINK', toolroot / 'vlink_mac')).resolve()
hatari = Path(shutil.which(os.environ.get('HATARI', 'hatari'))).resolve()
tos = Path(os.environ.get('TOS', ROOT.parents[2] / 'F030Arcade/third_party/tos/tos402.img')).resolve()
translate = [sys.executable, str(ROOT / 'tools/x86x/translate.py'), 'sub_00014BF6', 'sub_00058AB4', 'sub_00058EB8',
             '--boundary', 'sub_000481AB', '--out', str(out / 'compose.s'), '--report', str(out / 'translate.report.txt')]
subprocess.run(translate, check=True)
assemble = [str(vasm), str(ROOT / 'src/target/falcon/compose-viewport-campaign-fixture.s'), '-quiet', '-Felf', '-m68000',
            '-I' + str(ROOT / 'src/common'), '-I' + str(ROOT / 'src/target/falcon'), '-o', str(out / 'compose.o'), '-L', str(out / 'compose.lst')]
link = [str(vlink), str(out / 'compose.o'), '-q', '-Rstd', '-b', 'ataritos', '-tos-flags', '1', '-e', '_main', '-M',
        '-o', str(out / 'PGCOMP.TOS')]
subprocess.run(assemble, cwd=out, check=True)
with (out / 'PGCOMP.map').open('w') as log:
    subprocess.run(link, cwd=out, check=True, stdout=log, stderr=subprocess.STDOUT)
(out/'dbg.ini').write_text('logfile dbg.txt\nb VBL = 7000 :once :file grab.ini\n')
(out/'grab.ini').write_text('\n'.join(['m $ffff9800 1024','m $ffff8201 1','m $ffff8203 1','m $ffff820d 1','quit'])+'\n')
command = [str(hatari), '--machine', 'falcon', '--cpulevel', '3', '--cpuclock', '16',
           '--cpu-exact', 'true', '--compatible', 'true', '--frameskips', '0', '--fpu', 'none',
           '--memsize', '4', '--tos', str(tos), '--patch-tos', 'true', '--mmu', 'true',
           '--dsp', 'off', '--monitor', args.monitor, '--sound', 'off', '--fast-boot', 'true',
           '--fast-forward', 'true', '--confirm-quit', 'off', '--disable-video', 'on',
           '--run-vbls', '8500', '--alert-level', 'fatal', '--parse', 'dbg.ini', 'PGCOMP.TOS']
(out/'dat').mkdir()
for name in ('RIGHT.SHP','TOP.SHP','LEFT.SHP','BOTTOM.SHP','CAMPMAP.SHP','FLAGS.SHP'):
    shutil.copyfile(args.resource_dir/name,out/'dat'/name.lower())
sources = [*(out/'dat'/n for n in ('right.shp','top.shp','left.shp','bottom.shp','campmap.shp','flags.shp')),
           lineage_path, lineage_path.parent/events[0x534a4]['file'], lineage_path.parent/events[0x14063]['file'],
           lineage_path.parent/events[0x53701]['sprite']['file'],
           viewport_route, ROOT/'tools/check-flag-viewport.py', ROOT/'tests/fixtures/dos-flag-viewport.json',
           ROOT/'tools/check-compose-lineage.py', ROOT / 'src/common/x86rt.i', ROOT / 'tools/x86x/translate.py',
           ROOT.parents[1] / 'method/validation/flags.py', ROOT / 'src/target/falcon/compose-viewport-campaign-fixture.s',
           out / 'compose.s', ROOT/'src/common/draw.s', ROOT/'src/common/c2p.s', ROOT/'src/common/geometry.s', ROOT/'src/common/startup-viewport.s', ROOT/'src/common/graphics-boot.s', ROOT/'src/target/falcon/videl-adapter.s', palette_path, ROOT/'tools/collect-present-palette.py', ROOT/'src/target/falcon/viewport-present.s', ROOT/'tests/fixtures/dos-backbuffer-native.json', present_path, ROOT/'tests/fixtures/dos-present.bin.z', fixture_path, ROOT / 'tests/fixtures/dos-compose.bin.z', Path(__file__)]
record = {'status': 'Unproven', 'implementation': 'x86-translated (no hand-written port exists); '
          'selected sub_000481AB boundary uses viewport copy adapter; GEMDOS reads shipped shapes', 'assemble': assemble, 'link': link, 'command': command,
          'sha256': {str(p): sha(p) for p in [vasm, vlink, hatari, tos, out / 'PGCOMP.TOS', *sources]}}
try:
    with (out / 'hatari.log').open('w') as log:
        proc = subprocess.run(command, cwd=out, stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT, timeout=300)
    record['hatariReturncode'] = proc.returncode
    flag_file = out/'FLAGREC.OUT'
    if not flag_file.is_file() or flag_file.read_bytes() != bytes.fromhex(viewport['recordHex']):
        raise RuntimeError('target flag viewport record differs from original DOS return')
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
    video_hashes=[]
    for i,want in enumerate(expected_planar,1):
        path=out/f'VPL{i}.OUT';got=path.read_bytes() if path.is_file() else b''
        if got!=want:
            diff=sum(x!=y for x,y in zip(got,want))+abs(len(got)-len(want))
            raise RuntimeError(f'Videl step {i} differs: {len(got)}/{len(want)} bytes, {diff} differ; see {out}')
        video_hashes.append(sha(path))
    header=(out/'VIDHDR.OUT').read_bytes()
    if len(header)!=8:raise RuntimeError('missing active Videl header')
    phys,mode,monitor=struct.unpack('>IHH',header)
    wanted_mode={'rgb':0x12b,'vga':0x1b}[args.monitor];wanted_monitor={'rgb':1,'vga':2}[args.monitor];mask=0x1ff if args.monitor=='rgb' else 0x1df
    if (mode&mask)!=(wanted_mode&mask) or monitor!=wanted_monitor or phys&255 or phys+307200>0x1e0000:raise RuntimeError(f'bad Videl mode or framebuffer placement: {phys:#x}, {mode:#x}, {monitor}')
    dump={}
    for line in (out/'dbg.txt').read_text(errors='replace').splitlines():
        address,_,rest=line.partition(': ')
        if len(address)==8 and rest:dump[int(address,16)]=bytes.fromhex(''.join(rest[:48].split()))
    vals=b''.join(dump.get(x,b'') for x in (0xffff8201,0xffff8203,0xffff820d))
    actual_base=(vals[0]<<16|vals[1]<<8|vals[2]) if len(vals)==3 else None
    if actual_base!=phys:raise RuntimeError('active Videl base differs from XBIOS Physbase')
    hw=b''.join(dump[0xffff9800+16*i] for i in range(64))
    for i in range(256):
        want=bytes([palette[3*i]&0xfc,palette[3*i+1]&0xfc,0,palette[3*i+2]&0xfc])
        if hw[i*4:i*4+4]!=want:raise RuntimeError(f'active Videl palette differs at {i}')
    record.update(videlStepsCompared=len(expected_planar),videlBytesCompared=sum(map(len,expected_planar)),videlStepSha256=video_hashes,physbase=phys,mode=mode,monitor=monitor,knownPaletteIndices=len(known),screenPaletteIndices=len(used))

    record.update(status='Verified target-produced graphics state, selected compositor and active Videl', bytesCompared=len(actual),
                  cases=len(fixture['cases']), resultSha256=sha(result))
    print(f'PASS {len(fixture["cases"])} native compositor fixture(s) (x86-translated sub_00014BF6 + shape draws, '
          f'selected present boundary uses target viewport adapter), {len(actual)} compositor bytes, four DOS screens and four planar Videl frames, Falcon030 4MB, arena at the DOS virtual base')
finally:
    (out / 'result.json').write_text(json.dumps(record, indent=2) + '\n')
