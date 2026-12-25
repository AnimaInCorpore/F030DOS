#!/usr/bin/env python3
"""Compare selected DOS viewport copies through target C2P and active Hatari Videl."""
import argparse,hashlib,json,os,shutil,struct,subprocess
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
p=argparse.ArgumentParser(description=__doc__);p.add_argument('--out',type=Path,required=True);p.add_argument('--monitor',choices=('rgb','vga'),default='rgb');p.add_argument('--restore',action='store_true',help='verify post-run video and palette restoration');a=p.parse_args();out=a.out.resolve();out.mkdir(parents=True,exist_ok=False)
fpath=ROOT/'tests/fixtures/dos-draw.json';f=json.loads(fpath.read_text())
if sha(ROOT/'game/EXE/PANZER.EXE')!=f['authority']:raise ValueError('wrong DOS executable')
cases=[c for c in f['cases'] if c['export']==11]
if len(cases)!=6:raise ValueError('unexpected fixture count')
stream=bytearray();expected=bytearray();first_screen=bytearray(640*480)
for i,c in enumerate(cases):
 x0,y0,x1,y1=c['rect'][1:];sx0,sy0,sx1,sy1=c['args'][1:]
 if c['desc'][1:]!=[639,479,0,0] or [x0,y0,x1,y1]!=[sx0,sy0,sx1,sy1]:raise ValueError('unsupported DOS fixture')
 payload=bytes.fromhex(''.join(c['sourceRows']));result=bytes.fromhex(''.join(c['screenAfter']['rows']))
 stream+=struct.pack('>13L',0,639,479,x0,y0,x1,y1,sx0,sy0,sx1,sy1,len(payload),len(result))+payload+(b'\0' if len(payload)&1 else b'')
 expected+=result
 if i==0:
  w=sx1-sx0+1
  for y in range(sy0,sy1+1):first_screen[y*640+sx0:y*640+sx1+1]=result[(y-sy0)*w:(y-sy0+1)*w]
# Independent host planar encoding of the DOS-derived first screen.
planar=bytearray()
for j in range(0,len(first_screen),16):
 group=first_screen[j:j+16]
 for plane in range(8):
  word=0
  for pixel in group:word=(word<<1)|((pixel>>plane)&1)
  planar+=word.to_bytes(2,'big')
expected+=planar
# Palette is reconstructed from the DOS screenshot; unused indices are unproven.
frame_meta_path=ROOT/'tests/fixtures/dos-frame-poland_tactical.json'
frame_meta=json.loads(frame_meta_path.read_text())
frame_pixels_path=ROOT/'tests/fixtures/dos-frame-poland_tactical.pixels'
palette_path=ROOT/'tests/fixtures/dos-frame-poland_tactical.palette'
frame_pixels=frame_pixels_path.read_bytes();palette=palette_path.read_bytes()
if frame_meta['authority']!=f['authority'] or sha(frame_pixels_path)!=frame_meta['pixelsSha256'] or len(palette)!=768:raise ValueError('invalid DOS palette provenance')
if not set(first_screen).issubset(set(frame_pixels)):raise ValueError('first-screen index not covered by DOS palette capture')
(out/'frame.palette.bin').write_bytes(b''.join(struct.pack('>I',palette[3*i]<<16|palette[3*i+1]<<8|palette[3*i+2]) for i in range(256)))
(out/'draw-input.bin').write_bytes(stream);(out/'draw-input.inc').write_text(f'NUM_CASES equ {len(cases)}\nRESULT_LEN equ {len(expected)}\nRESTORE_CHECK equ {int(a.restore)}\n');(out/'expected.bin').write_bytes(expected)
toolroot=ROOT.parents[2]/'F030Arcade/third_party/chorensha/tools';vasm=Path(os.environ.get('VASM',toolroot/'vasmm68k_mot_mac')).resolve();vlink=Path(os.environ.get('VLINK',toolroot/'vlink_mac')).resolve();hatari=Path(shutil.which(os.environ.get('HATARI','hatari'))).resolve();tos=Path(os.environ.get('TOS',ROOT.parents[2]/'F030Arcade/third_party/tos/tos402.img')).resolve()
source=ROOT/'src/target/falcon/viewport-videl-fixture.s'
assemble=[str(vasm),str(source),'-quiet','-Felf','-m68000','-I'+str(ROOT/'src/common'),'-I'+str(ROOT/'src/target/falcon'),'-o',str(out/'present.o'),'-L',str(out/'present.lst')]
link=[str(vlink),str(out/'present.o'),'-q','-Rstd','-b','ataritos','-tos-flags','1','-e','_main','-o',str(out/'PGDRAW.TOS')]
subprocess.run(assemble,cwd=out,check=True);subprocess.run(link,cwd=out,check=True)
(out/'dbg.ini').write_text('logfile dbg.txt\nb VBL = 1500 :once :file grab.ini\n')
(out/'grab.ini').write_text('\n'.join(['m $ffff9800 1024','m $ffff8201 1','m $ffff8203 1','m $ffff820d 1','quit'])+'\n')
cmd=[str(hatari),'--machine','falcon','--cpulevel','3','--cpuclock','16','--cpu-exact','true','--compatible','true','--frameskips','0','--fpu','none','--memsize','4','--tos',str(tos),'--patch-tos','true','--mmu','true','--dsp','off','--monitor',a.monitor,'--sound','off','--fast-boot','true','--fast-forward','true','--confirm-quit','off','--disable-video','on','--run-vbls','3000','--alert-level','fatal',*([] if a.restore else ['--parse','dbg.ini']),'PGDRAW.TOS']
sources=[source,ROOT/'src/target/falcon/viewport-present.s',ROOT/'src/target/falcon/startup-bitmap.s',ROOT/'src/common/draw.s',ROOT/'src/common/c2p.s',ROOT/'src/common/geometry.s',ROOT/'src/common/startup-viewport.s',ROOT/'src/common/graphics-boot.s',ROOT/'src/target/falcon/videl-adapter.s',frame_meta_path,frame_pixels_path,palette_path,fpath,Path(__file__)]
record={'status':'Unproven','command':cmd,'sha256':{str(x):sha(x) for x in [vasm,vlink,hatari,tos,out/'PGDRAW.TOS',*sources]}}
try:
 with (out/'hatari.log').open('w') as log:proc=subprocess.run(cmd,cwd=out,stdin=subprocess.DEVNULL,stdout=log,stderr=subprocess.STDOUT,timeout=120)
 result=out/'PGDRAW.OUT';actual=result.read_bytes() if result.is_file() else b''
 if proc.returncode or actual!=expected:
  mismatch=next((i for i,(x,y) in enumerate(zip(actual,expected)) if x!=y),None)
  raise RuntimeError(f'viewport/C2P mismatch: {len(actual)}/{len(expected)} first={mismatch}; see {out}')
 video=out/'PGVIDEL.OUT';v=video.read_bytes() if video.is_file() else b''
 if len(v)!=8+len(planar):raise RuntimeError(f'no complete Videl buffer: {len(v)} bytes; see {out}')
 phys,mode,monitor=struct.unpack('>IHH',v[:8]);want_mode={'vga':0x1b,'rgb':0x12b}[a.monitor];want_mon={'vga':2,'rgb':1}[a.monitor];mask=0x1df if a.monitor=='vga' else 0x1ff
 if (mode&mask)!=(want_mode&mask) or monitor!=want_mon or phys&255 or v[8:]!=planar:raise RuntimeError(f'Videl buffer or mode mismatch: {phys:#x} {mode:#x} {monitor}; see {out}')
 if a.restore:
  restored=out/'PGREST.OUT';q=restored.read_bytes() if restored.is_file() else b''
  if len(q)!=2068:raise RuntimeError(f'missing restoration record: {len(q)} bytes')
  oldmode,newmode,oldphys,newphys,oldlog,newlog=struct.unpack('>HHIIII',q[:20])
  if oldmode!=newmode or oldphys!=newphys or oldlog!=newlog or q[20:1044]!=q[1044:2068]:raise RuntimeError('mode, screen base or palette did not restore')
  record.update(restoredMode=oldmode,restoredPhysical=oldphys,restoredLogical=oldlog,restoredPaletteSha256=hashlib.sha256(q[20:1044]).hexdigest())
 else:
  dump={}
  for line in (out/'dbg.txt').read_text(errors='replace').splitlines():
   address,_,rest=line.partition(': ')
   if len(address)==8 and rest:dump[int(address,16)]=bytes.fromhex(''.join(rest[:48].split()))
  vals=b''.join(dump.get(x,b'') for x in (0xffff8201,0xffff8203,0xffff820d))
  base=(vals[0]<<16|vals[1]<<8|vals[2]) if len(vals)==3 else None
  if base!=phys:raise RuntimeError(f'Videl base {base} differs from {phys:#x}')
  hw=b''.join(dump[0xffff9800+16*i] for i in range(64))
  for i in range(256):
   want=bytes([palette[3*i]&0xfc,palette[3*i+1]&0xfc,0,palette[3*i+2]&0xfc])
   if hw[4*i:4*i+4]!=want:raise RuntimeError(f'palette mismatch at {i}')
 record.update(status='PASS',cases=len(cases),screenBytesCompared=len(expected)-len(planar),planarBytesCompared=len(planar),physbase=phys,mode=mode,monitor=monitor,paletteEntries=256,restorationChecked=a.restore,resultSha256=sha(result),videoSha256=sha(video));print(f'PASS {len(cases)} DOS viewport copies and {a.monitor} Videl: {len(planar)} planar bytes; '+('mode, bases and palette restored' if a.restore else 'base and supplied palette checked'))
finally:(out/'result.json').write_text(json.dumps(record,indent=2)+'\n')
