#!/usr/bin/env python3
"""Audit one Go-Explore timeline from a fresh DOS boot; never infer Falcon parity."""
import argparse, hashlib, json, subprocess, time
from pathlib import Path
import go_explore as ge
import run_qemu

p=argparse.ArgumentParser(description=__doc__)
p.add_argument('--archive',type=Path,required=True)
p.add_argument('--hdd',type=Path,required=True)
p.add_argument('--cell',required=True)
p.add_argument('--out',type=Path,required=True)
a=p.parse_args(); archive_path=a.archive.resolve(); archive=json.loads(archive_path.read_text()); hdd=a.hdd.resolve(); out=a.out.resolve()
if archive['status']!='CAPTURED' or not archive['hddUnchanged'] or ge.sha(hdd)!=archive['hddSha256'] or ge.sha(ge.ROOT/'game/EXE/PANZER.EXE')!=ge.AUTHORITY or archive['exeSha256']!=ge.AUTHORITY:
    raise ValueError('archive, disk or executable identity mismatch')
cell=next(c for c in archive['cells'] if c['snapshot']==a.cell)
initial=archive['cells'][0]; timeline=cell['timeline']; prefix=initial['timeline']
if timeline[:len(prefix)]!=prefix or any(x['kind']!='key' or 'at' not in x for x in prefix):
    raise ValueError('unsupported startup timeline')
actions=timeline[len(prefix):]
out.mkdir(parents=True,exist_ok=False); overlay=out/'replay.qcow2'
subprocess.run(['qemu-img','create','-q','-f','qcow2','-F','raw','-b',str(hdd),str(overlay)],check=True)
cyls,heads,secs,_=run_qemu.geometry(str(hdd));port=run_qemu.free_port()
cmd=[run_qemu.QEMU,'-M','pc','-cpu','486','-m','16','-drive',f'file={overlay},format=qcow2,if=none,id=hd0','-device',f'ide-hd,drive=hd0,bus=ide.0,unit=0,cyls={cyls},heads={heads},secs={secs}','-boot','c','-display','none','-vga','std','-no-reboot','-qmp',f'tcp:127.0.0.1:{port},server=on,wait=off']
result={'status':'Unproven','archiveSha256':ge.sha(archive_path),'sourceCell':a.cell,'exeSha256':ge.AUTHORITY,'hddSha256':ge.sha(hdd),'qemuSha256':ge.sha(run_qemu.QEMU),'toolSha256':ge.sha(__file__),'command':cmd,'timeline':timeline,'checks':[],'problems':[]}
qmp=None
with (out/'qemu.log').open('w') as log:
    proc=subprocess.Popen(cmd,stdout=log,stderr=subprocess.STDOUT)
    try:
        qmp=run_qemu.Qmp(port)
        def hmp(s):
            r=qmp.hmp(s)
            if qmp.dead or any(x in r.lower() for x in ('error:','failed','not supported','unknown command')): raise RuntimeError(f'{s}: {r}')
            return r
        def event(e):
            r=qmp._cmd({'execute':'input-send-event','arguments':{'events':e}})
            if not r or 'error' in r: raise RuntimeError(f'input rejected: {r}')
        def capture(name,expected):
            hmp('stop'); shot=out/(name+'.ppm'); ram=out/(name+'.obj2'); vram=out/(name+'.vram')
            for addr,size,path in [('0x1e0000','0x33240',ram),('0xfd000000','0x4b000',vram)]: hmp(f'pmemsave {addr} {size} "{path.as_posix()}"')
            hmp(f'screendump "{shot.as_posix()}"')
            screen=ge.coarse_ppm(shot); seed=ram.read_bytes()[0x74f0:0x74f4].hex()
            obs={'screenCell':screen,'seedHex':seed,'cell':hashlib.sha256(bytes.fromhex(screen)+bytes.fromhex(seed)).hexdigest(),'object2Sha256':ge.sha(ram),'vramSha256':ge.sha(vram),'screenSha256':ge.sha(shot)}
            result['checks'].append({'checkpoint':name,'expectedSnapshot':expected['snapshot'],'observed':obs,'matches':{k:obs[k]==expected['observation'][k] for k in obs}})
        route=json.loads((ge.ROOT/'work/routes/poland-layers.json').read_text())
        checkpoint=next(e['at'] for e in route['events'] if e['kind']=='capture' and e['name']=='main_menu')*archive['scale']
        t0=time.monotonic()
        for e in prefix:
            delay=e['at']-(time.monotonic()-t0)
            if delay>0: time.sleep(delay)
            hmp('sendkey '+e['key'])
        delay=checkpoint-(time.monotonic()-t0)
        if delay>0: time.sleep(delay)
        capture('initial',initial)
        if actions:
            hmp('cont')
            for e in actions:
                if e['kind']=='key': hmp('sendkey '+e['key'])
                elif e['kind']=='move': event([{'type':'rel','data':{'axis':axis,'value':e[axis]}} for axis in ('x','y')])
                elif e['kind']=='click':
                    for down in (True,False):
                        event([{'type':'btn','data':{'button':e['button'],'down':down}}]);time.sleep(e['pressSeconds'])
                else: raise ValueError(f'unsupported action {e}')
                time.sleep(e['settleSeconds'])
            capture('destination',cell)
        result['status']='MATCH' if all(all(c['matches'].values()) for c in result['checks']) else 'DIFFERENT'
    except Exception as exc:
        result['problems'].append(str(exc));raise
    finally:
        if qmp:qmp.close()
        proc.terminate()
        try:proc.wait(timeout=5)
        except subprocess.TimeoutExpired:proc.kill();proc.wait()
        result['hddUnchanged']=ge.sha(hdd)==result['hddSha256']
        if not result['hddUnchanged']:result['status']='Unproven';result['problems'].append('source disk changed')
        (out/'audit.json').write_text(json.dumps(result,indent=2)+'\n')
print(result['status'],[(c['checkpoint'],c['matches']) for c in result['checks']],flush=True)
