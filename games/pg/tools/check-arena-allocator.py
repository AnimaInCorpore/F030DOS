#!/usr/bin/env python3
"""Exercise target arena allocation, reuse, isolation and failure guards in Hatari."""
import argparse,hashlib,json,os,shutil,subprocess
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser(description=__doc__);p.add_argument('--out',type=Path,required=True);a=p.parse_args();out=a.out.resolve();out.mkdir(parents=True,exist_ok=False)
toolroot=ROOT.parents[2]/'F030Arcade/third_party/chorensha/tools'
vasm=Path(os.environ.get('VASM',toolroot/'vasmm68k_mot_mac')).resolve();vlink=Path(os.environ.get('VLINK',toolroot/'vlink_mac')).resolve();hatari=Path(shutil.which(os.environ.get('HATARI','hatari'))).resolve();tos=Path(os.environ.get('TOS',ROOT.parents[2]/'F030Arcade/third_party/tos/tos402.img')).resolve()
sha=lambda p:hashlib.sha256(Path(p).read_bytes()).hexdigest()
cases={
'reuse':('''
        moveq #16,d0
        moveq #1,d1
        bsr pg_table_alloc
        cmpi.l #$220000,d0
        bne failed
        lea state+$40000,a0
        move.b #$7a,(a0)
        moveq #8,d0
        moveq #1,d1
        bsr pg_table_alloc
        cmpi.l #$220010,d0
        bne failed
        lea state+$40010,a0
        move.b #$5a,(a0)
        move.l #$220000,d0
        bsr pg_table_free
        moveq #4,d0
        moveq #1,d1
        bsr pg_table_alloc
        cmpi.l #$220000,d0
        bne failed
        lea state+$40000,a0
        tst.l (a0)
        bne failed
        lea state+$40010,a0
        cmpi.b #$5a,(a0)
        bne failed
        move.l #$220010,d0
        bsr pg_table_free
        moveq #7,d0
        moveq #1,d1
        bsr pg_table_alloc
        cmpi.l #$220010,d0
        bne failed
        lea state+$40010,a0
        tst.l (a0)
        bne failed
        cmpi.l #24,pg_pool_top
        bne failed
        cmpi.l #2,pg_pool_count
        bne failed
        bra passed
''',False),
'invalid-free':('        move.l #$220001,d0\n        bsr pg_table_free\n        bra failed\n',True),
'double-free':('        moveq #16,d0\n        moveq #1,d1\n        bsr pg_table_alloc\n        move.l #$220000,d0\n        bsr pg_table_free\n        move.l #$220000,d0\n        bsr pg_table_free\n        bra failed\n',True),
'oversize':('        move.l #65535,d0\n        moveq #2,d1\n        bsr pg_table_alloc\n        bra failed\n',True),
'exhaustion':('        move.l #65535,d0\n        moveq #1,d1\n        bsr pg_table_alloc\n        moveq #1,d0\n        moveq #1,d1\n        bsr pg_table_alloc\n        bra failed\n',True)}
def run(item):
 name,(body,negative)=item;d=out/name;d.mkdir();source='''
        section text,code
        xdef _main
_main:
        lea stack_end,sp
        lea state,a0
        bsr pg_pool_init
'''+body+'''
passed:
        clr.w -(sp)
        pea marker
        move.w #$3c,-(sp)
        trap #1
        addq.l #8,sp
        tst.l d0
        bmi failed
        move.w d0,-(sp)
        move.w #$3e,-(sp)
        trap #1
        addq.l #4,sp
        clr.w -(sp)
        move.w #$4c,-(sp)
        trap #1
failed:
        move.w #1,-(sp)
        move.w #$4c,-(sp)
        trap #1
pg_resource_error:
        bra '''+('passed' if negative else 'failed')+'''
        include "arena-allocator.s"
        section data,data
marker: dc.b "PASS.OK",0
        even
        section bss,bss
        even
state: ds.b $50000
stack: ds.b 8192
stack_end:
'''
 (d/'case.s').write_text(source)
 ass=[str(vasm),str(d/'case.s'),'-quiet','-Felf','-m68000','-I'+str(ROOT/'src/target/falcon'),'-o',str(d/'case.o'),'-L',str(d/'case.lst')]
 subprocess.run(ass,cwd=d,check=True,stdout=subprocess.PIPE,stderr=subprocess.STDOUT)
 link=[str(vlink),str(d/'case.o'),'-q','-Rstd','-b','ataritos','-tos-flags','1','-e','_main','-o',str(d/'ALLOC.TOS')]
 subprocess.run(link,cwd=d,check=True,stdout=subprocess.PIPE,stderr=subprocess.STDOUT)
 cmd=[str(hatari),'--machine','falcon','--cpulevel','3','--cpuclock','16','--cpu-exact','true','--compatible','true','--fpu','none','--memsize','4','--tos',str(tos),'--patch-tos','true','--mmu','true','--dsp','off','--monitor','rgb','--sound','off','--fast-boot','true','--fast-forward','true','--confirm-quit','off','--disable-video','on','--run-vbls','900','--alert-level','fatal','ALLOC.TOS']
 with (d/'hatari.log').open('w') as log:r=subprocess.run(cmd,cwd=d,stdin=subprocess.DEVNULL,stdout=log,stderr=subprocess.STDOUT,timeout=60)
 if r.returncode or not (d/'PASS.OK').is_file():raise RuntimeError(f'{name} failed; inspect {d}')
 return {'case':name,'negative':negative,'programSha256':sha(d/'ALLOC.TOS'),'sourceSha256':sha(d/'case.s'),'command':cmd}
result={'status':'Unproven','toolSha256':{str(q):sha(q) for q in (vasm,vlink,hatari,tos,ROOT/'src/target/falcon/arena-allocator.s',Path(__file__))},'cases':[]}
try:
 with ThreadPoolExecutor(max_workers=2) as pool:result['cases']=list(pool.map(run,cases.items()))
 result['status']='PASS';print(f"PASS {len(result['cases'])} target allocator cases: reuse, isolation and four rejected operations")
finally:(out/'result.json').write_text(json.dumps(result,indent=2)+'\n')
