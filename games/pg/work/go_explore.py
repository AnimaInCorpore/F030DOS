#!/usr/bin/env python3
"""Go-Explore pilot for the DOS oracle: archive QEMU cells and return to them.

Cells combine a coarse VGA screenshot with the exact four-byte DOS RNG state;
they are not claims about complete game state. Each snapshot
also stores a raw framebuffer and object-2 hash, checked after every restore.
No Falcon equivalence is claimed until the same input paths can be replayed.
"""
import argparse
import hashlib
import json
import random
import subprocess
import time
from pathlib import Path
import run_qemu

ROOT = Path(__file__).resolve().parents[1]
AUTHORITY = '115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86'

def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()

def coarse_ppm(path):
    raw = Path(path).read_bytes()
    # QEMU emits binary P6 with a whitespace-delimited header.
    header, dimensions, maxval, pixels = raw.split(b'\n', 3)
    width, height = dimensions.split()
    if header != b'P6' or int(maxval) != 255:
        raise RuntimeError('unexpected QEMU PPM header')
    w, h = int(width), int(height)
    if len(pixels) != w*h*3:
        raise RuntimeError('unexpected QEMU PPM extent')
    # Average 16x12 tiles, quantize RGB to 3 bits/channel to suppress small
    # cursor and palette fluctuations; the thumbnail is an intentionally
    # coarse cell, not a validated semantic screen identifier.
    thumb = bytearray()
    for ty in range(12):
        for tx in range(16):
            totals = [0, 0, 0]; count = 0
            for y in range(ty*h//12, (ty+1)*h//12, 4):
                for x in range(tx*w//16, (tx+1)*w//16, 4):
                    o=(y*w+x)*3
                    for c in range(3): totals[c] += pixels[o+c]
                    count += 1
            thumb.extend((v//count)//32 for v in totals)
    return hashlib.sha256(thumb).hexdigest()

def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--hdd',type=Path,required=True)
    ap.add_argument('--out',type=Path,required=True)
    ap.add_argument('--episodes',type=int,default=8)
    ap.add_argument('--seed',type=int,default=11)
    ap.add_argument('--scale',type=float,default=1.3)
    args=ap.parse_args()
    if args.episodes<1 or args.scale<=0: ap.error('episodes and scale must be positive')
    exe=ROOT/'game/EXE/PANZER.EXE'; hdd=args.hdd.resolve(); out=args.out.resolve()
    if sha(exe)!=AUTHORITY: raise ValueError('wrong DOS executable')
    out.mkdir(parents=True,exist_ok=False)
    initial_hdd_hash=sha(hdd)
    overlay=out/'explore.qcow2'
    subprocess.run(['qemu-img','create','-q','-f','qcow2','-F','raw','-b',str(hdd),str(overlay)],check=True)
    cyls,heads,secs,_=run_qemu.geometry(str(hdd)); port=run_qemu.free_port()
    command=[run_qemu.QEMU,'-M','pc','-cpu','486','-m','16',
             '-drive',f'file={overlay},format=qcow2,if=none,id=hd0',
             '-device',f'ide-hd,drive=hd0,bus=ide.0,unit=0,cyls={cyls},heads={heads},secs={secs}',
             '-boot','c','-display','none','-vga','std','-no-reboot',
             '-qmp',f'tcp:127.0.0.1:{port},server=on,wait=off']
    run={'status':'Unproven','exeSha256':AUTHORITY,'hddSha256':initial_hdd_hash,
         'qemuSha256':sha(run_qemu.QEMU),'seed':args.seed,'scale':args.scale,
         'command':command,'toolSha256':sha(__file__),'cells':[],'episodes':[],'restoreAudit':[],'problems':[]}
    rng=random.Random(args.seed); qmp=None
    with (out/'qemu.log').open('w') as log:
        proc=subprocess.Popen(command,stdout=log,stderr=subprocess.STDOUT)
        try:
            qmp=run_qemu.Qmp(port)
            def hmp(cmd):
                result=qmp.hmp(cmd)
                if qmp.dead or any(x in result.lower() for x in ('error:', 'failed', 'not supported', 'unknown command')):
                    raise RuntimeError(f'{cmd}: {result}')
                return result
            def pause(): hmp('stop')
            def resume(): hmp('cont')
            def capture(tag):
                shot=out/(tag+'.ppm'); ram=out/(tag+'.obj2'); vram=out/(tag+'.vram')
                hmp(f'screendump "{shot.as_posix()}"')
                hmp(f'pmemsave 0x1e0000 0x33240 "{ram.as_posix()}"')
                hmp(f'pmemsave 0xfd000000 0x4b000 "{vram.as_posix()}"')
                screen_cell=coarse_ppm(shot)
                seed=ram.read_bytes()[0x74f0:0x74f4]
                cell=hashlib.sha256(bytes.fromhex(screen_cell)+seed).hexdigest()
                return {'cell':cell,'screenCell':screen_cell,'seedHex':seed.hex(),
                        'object2Sha256':sha(ram),'vramSha256':sha(vram),
                        'screenSha256':sha(shot),'shot':shot.name}
            def store(name):
                hmp('savevm '+name)
                if name not in hmp('info snapshots'):
                    raise RuntimeError('snapshot missing from QEMU snapshot list')
            def restore(cell,tag):
                pause();hmp('loadvm '+cell['snapshot']);pause()
                got=capture(tag)
                for k in ('object2Sha256','vramSha256','screenSha256'):
                    if got[k]!=cell['observation'][k]:
                        raise RuntimeError(f'checkpoint restore differs: {cell["snapshot"]} {k}')
                return got
            # Reuse the measured startup timings, stopping before the known
            # main-menu capture; the initial path is stored in every timeline.
            route=json.loads((ROOT/'work/routes/poland-layers.json').read_text())
            t0=time.monotonic(); initial=[]
            for event in route['events']:
                if event['kind']=='capture' and event['name']=='main_menu':
                    delay=event['at']*args.scale-(time.monotonic()-t0)
                    if delay>0: time.sleep(delay)
                    break
                if event['kind']!='key': raise RuntimeError('unexpected startup route action')
                delay=event['at']*args.scale-(time.monotonic()-t0)
                if delay>0: time.sleep(delay)
                hmp('sendkey '+event['key'])
                initial.append({'kind':'key','key':event['key'],'at':event['at']*args.scale})
            pause(); first=capture('cell-000'); store('cell000')
            run['cells'].append({'snapshot':'cell000','observation':first,'visits':0,'timeline':initial})
            actions=[{'kind':'key','key':x} for x in ('up','down','left','right','ret','esc','spc')]
            actions += [{'kind':'move','x':x,'y':y} for x,y in ((48,0),(-48,0),(0,48),(0,-48))]
            actions += [{'kind':'click','button':'left'}]
            for episode in range(args.episodes):
                # Weight rarely visited cells higher while retaining a chance
                # to revisit older cells; exact seed keys tend to create a new
                # cell on every episode and a strict minimum would form a line.
                weights=[1.0/(1+c['visits']) for c in run['cells']]
                source=rng.choices(run['cells'],weights=weights,k=1)[0]
                source['visits']+=1
                restore(source,f'restore-{episode:03}')
                resume(); chosen=[]
                for _ in range(2):
                    action=dict(rng.choice(actions))
                    action['settleSeconds']=0.55
                    if action['kind']=='click': action['pressSeconds']=0.12
                    chosen.append(action)
                    if action['kind']=='key': hmp('sendkey '+action['key'])
                    elif action['kind']=='move':
                        resp=qmp._cmd({'execute':'input-send-event','arguments':{'events':[
                            {'type':'rel','data':{'axis':'x','value':action['x']}},
                            {'type':'rel','data':{'axis':'y','value':action['y']}}]}})
                        if not resp or 'error' in resp: raise RuntimeError(f'move rejected: {resp}')
                    else:
                        for down in (True,False):
                            resp=qmp._cmd({'execute':'input-send-event','arguments':{'events':[
                                {'type':'btn','data':{'button':action['button'],'down':down}}]}})
                            if not resp or 'error' in resp: raise RuntimeError(f'click rejected: {resp}')
                            time.sleep(.12)
                    time.sleep(.55)
                pause(); observation=capture(f'episode-{episode:03}')
                previous=next((c for c in run['cells'] if c['observation']['cell']==observation['cell']),None)
                result={'episode':episode,'source':source['snapshot'],'actions':chosen,
                        'observation':observation,'novel':previous is None}
                if previous is None:
                    name=f'cell{len(run["cells"]):03}';store(name)
                    run['cells'].append({'snapshot':name,'observation':observation,'visits':0,
                                         'timeline':source['timeline']+chosen})
                    result['added']=name
                else: result['matched']=previous['snapshot']
                run['episodes'].append(result)
                print(f'episode {episode}: {source["snapshot"]} -> {result.get("added",result.get("matched"))}',flush=True)
            # A newly discovered last cell may not have been selected yet.
            # Check every archived VM snapshot before accepting the archive.
            for i, cell in enumerate(run['cells']):
                observation=restore(cell,f'audit-{i:03}')
                run['restoreAudit'].append({'snapshot':cell['snapshot'],'observation':observation})
            run['status']='CAPTURED'
        except Exception as e:
            run['problems'].append(str(e)); raise
        finally:
            if qmp: qmp.close()
            proc.terminate()
            try: proc.wait(timeout=5)
            except subprocess.TimeoutExpired: proc.kill();proc.wait()
            run['hddUnchanged']=sha(hdd)==initial_hdd_hash
            if not run['hddUnchanged']: run['status']='Unproven';run['problems'].append('source disk changed')
            (out/'archive.json').write_text(json.dumps(run,indent=2)+'\n')
if __name__=='__main__': main()
