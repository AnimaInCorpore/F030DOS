#!/usr/bin/env python3
"""Compare selected DOS driver viewport copies through target LE adapter and C2P."""
import argparse,hashlib,json,os,shutil,struct,subprocess
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
p=argparse.ArgumentParser(description=__doc__);p.add_argument('--out',type=Path,required=True);a=p.parse_args();out=a.out.resolve();out.mkdir(parents=True,exist_ok=False)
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
(out/'draw-input.bin').write_bytes(stream);(out/'draw-input.inc').write_text(f'NUM_CASES equ {len(cases)}\nRESULT_LEN equ {len(expected)}\n');(out/'expected.bin').write_bytes(expected)
toolroot=ROOT.parents[2]/'F030Arcade/third_party/chorensha/tools';vasm=Path(os.environ.get('VASM',toolroot/'vasmm68k_mot_mac')).resolve();vlink=Path(os.environ.get('VLINK',toolroot/'vlink_mac')).resolve();hatari=Path(shutil.which(os.environ.get('HATARI','hatari'))).resolve();tos=Path(os.environ.get('TOS',ROOT.parents[2]/'F030Arcade/third_party/tos/tos402.img')).resolve()
source=ROOT/'src/target/falcon/viewport-present-fixture.s'
assemble=[str(vasm),str(source),'-quiet','-Felf','-m68000','-I'+str(ROOT/'src/common'),'-I'+str(ROOT/'src/target/falcon'),'-o',str(out/'present.o'),'-L',str(out/'present.lst')]
link=[str(vlink),str(out/'present.o'),'-q','-Rstd','-b','ataritos','-tos-flags','1','-e','_main','-o',str(out/'PGDRAW.TOS')]
subprocess.run(assemble,cwd=out,check=True);subprocess.run(link,cwd=out,check=True)
cmd=[str(hatari),'--machine','falcon','--cpulevel','3','--cpuclock','16','--cpu-exact','true','--compatible','true','--frameskips','0','--fpu','none','--memsize','4','--tos',str(tos),'--patch-tos','true','--mmu','true','--dsp','off','--monitor','rgb','--sound','off','--fast-boot','true','--fast-forward','true','--confirm-quit','off','--disable-video','on','--run-vbls','3000','--alert-level','fatal','PGDRAW.TOS']
sources=[source,ROOT/'src/target/falcon/viewport-present.s',ROOT/'src/target/falcon/startup-bitmap.s',ROOT/'src/common/draw.s',ROOT/'src/common/c2p.s',ROOT/'src/common/geometry.s',ROOT/'src/common/startup-viewport.s',ROOT/'src/common/graphics-boot.s',fpath,Path(__file__)]
record={'status':'Unproven','command':cmd,'sha256':{str(x):sha(x) for x in [vasm,vlink,hatari,tos,out/'PGDRAW.TOS',*sources]}}
try:
 with (out/'hatari.log').open('w') as log:proc=subprocess.run(cmd,cwd=out,stdin=subprocess.DEVNULL,stdout=log,stderr=subprocess.STDOUT,timeout=120)
 result=out/'PGDRAW.OUT';actual=result.read_bytes() if result.is_file() else b''
 if proc.returncode or actual!=expected:
  mismatch=next((i for i,(x,y) in enumerate(zip(actual,expected)) if x!=y),None)
  raise RuntimeError(f'viewport/C2P mismatch: {len(actual)}/{len(expected)} first={mismatch}; see {out}')
 record.update(status='PASS',cases=len(cases),screenBytesCompared=len(expected)-len(planar),planarBytesCompared=len(planar),resultSha256=sha(result));print(f'PASS {len(cases)} DOS viewport copies and {len(planar)} host-encoded planar bytes on Falcon030 Hatari')
finally:(out/'result.json').write_text(json.dumps(record,indent=2)+'\n')
