"""mkdsp.py SOURCE MODEL_INC OUT: F030TREX's DSP program for a film, with textures in perspective.
Resolves the source's IFs for this film, then puts the routines of persp_dsp.inc in the place of its own.
Target artefact: no DOS counterpart."""
import re,sys,os
src,model,out=sys.argv[1:4]
read=lambda p: open(p,encoding='latin-1').read().replace('\r\n','\n')
sym={}
for m in re.finditer(r'(?m)^(\w+)\s+equ\s+(\d+)',read(model)): sym[m[1]]=int(m[2])
W=sym['SCREEN_W']; assert W<=256 and not sym['LIVE'] and not sym['SMALL']
sym.update(WIDE=0,BIG=0,HIRES=0,STEPS=1,WINDOW=0,COLS=(W+23)//24)
flat=[]; state=[]
for l in read(src).split('\n'):
    t=l.split(';')[0].split()
    if t and t[0].upper()=='IF' and l[0] in ' \t':
        state.append(bool(eval(t[1],{},sym))); continue
    if t and t[0].upper()=='ELSE' and l[0] in ' \t': state[-1]=not state[-1]; continue
    if t and t[0].upper()=='ENDIF' and l[0] in ' \t': state.pop(); continue
    if all(state): flat.append(l)
s='\n'.join(flat)+'\n'
def sub(a,b):
    global s
    assert s.count(a)==1,(a,s.count(a)); s=s.replace(a,b)
def routine(first,last,new):
    """new instead of everything from label first up to label last"""
    global s
    a,b='\n%s\n'%first,'\n%s\n'%last; assert s.count(a)==1 and s.count(b)==1,(first,s.count(a),last,s.count(b))
    i=s.index(a)+1; j=s.index(b)+1; assert i<j,(first,last); s=s[:i]+new+s[j:]
def drop(line,after):
    global s
    i=s.index(line,s.index(after)); s=s[:i]+s[i+len(line):]
s=re.sub(r'(?m)^(\w+)[ \t]+;.*$',r'\1',s)     # labels alone on their lines
inc=read(os.path.join(os.path.dirname(os.path.abspath(__file__)),'persp_dsp.inc'))
part={m[1]:m[2] for m in re.finditer(r'(?ms)^;;; (\w+)\n(.*?)(?=^;;; |\Z)',inc)}
s=re.sub(r'(?m)^MARGIN\s+equ.*$','MARGIN\t\tequ\t256\nPLEN\t\tequ\t16\t\t; pixels between two divisions\nROWS\t\tequ\t7\t\t; half of the units a row of a quick triangle takes at most',s)
s=re.sub(r'(?m)^ROOM\s+equ.*$','ROOM\t\tequ\tPIECE*2*ROWS+8',s)
assert s.count('#>SHORT/2+2,y0')==1 or s.count('#>SHORT/2+2,y0')==2; s=s.replace('#>SHORT/2+2,y0','#>ROWS,y0')
for name,value in ('C_ROW','C_CODES'),('C_END','C_ROW+14'),('C_TRI','C_END+2'): s,n=re.subn(r'(?m)^%s\s+equ.*$'%name,'%s\t\tequ\t%s'%(name,value),s); assert n==1,(name,n)
rest=W-(sym['COLS']-1)*24     # the source counts on 16 columns in the last word: others would let triangles past the right edge
sub('; the last word has 16 pixels\n\tmove\t#COLS,n2\n\tmove\t#>$ffff00,x0\n','; the last word has %d pixels\n\tmove\t#COLS,n2\n\tmove\t#>$%06x,x0\n'%(rest,0x1000000-(1<<24-rest)))
s=s.replace('C_ROW\t\tequ\tC_CODES','C_CODES\t\tequ\t160\nC_ROW\t\tequ\tC_CODES')
s=re.sub(r'(?m)^(C_STEP|C_LONG|C_STEPS)\s+equ.*\n','',s)
s=re.sub(r'(?m)^xgrad\s+equ.*$','ptabs\t\tequ\t$0100\t\t; 4 * 256: see persp_tables in draw_persp.s',s)
s,n=re.subn(r'(?m)^dudx\s+ds.*\n(.*\n)*?sumg\s+ds.*$','pstate\t\tds\t7',s); assert n==1
for l in '\tmove\ty:<savr5,r5\n\tmove\ty:<savr6,r6\n',: assert s.count(l)==2; s=s.replace(l,'')
sub('\ttfr\ty0,b\tr5,y:<savr5\n\ttst\tb\tr6,y:<savr6\n','\ttfr\ty0,b\n\ttst\tb\n')
sub('\tsub\ty0,a\t(r6)+n6\n','\tsub\ty0,a\n'); sub('\tadd\tx0,a\t(r5)+n5\n','\tadd\tx0,a\n'); sub('\tmove\tx0,y:<us\n\tmove\ty0,x:<sx\n','\tmove\ty0,x:<sx\n')
i=s.index('\nwl_left\n'); j=s.index('\tjmp\t<wl_go\n',i); s=s[:i]+'\nwl_left\n\tadd\ty0,a\t#>0,y0\n\tjle\t<wl_empty\n'+s[j:]
i=s.index('\nwl_part\n')+9; j=s.index('\tmove\tx:<cn,x0\n',i); s=s[:i]+s[j:]
s=re.sub(r'(?m)^(efx\s+ds\s+1.*)$',part['variables'].replace('\\','\\\\')+r'\1',s)
drop('\tjsr\t<chain_upper\n','\nlook\n'); drop('\tjsr\t<chain_lower\n','\nrows_lower\n')
routine('rows_out','newrow',part['rows']+part['prun'])
routine('steps_out','build',part['planes'])
routine('run_room','edges_odd',part['run_out'])
routine('chain_skip','shade','chain_skip\nchain_upper\nchain_lower\n\trts\n')
routine('left_attr','level','left_attr\n\trts\n')
i=s.index('\nshade\n'); j=s.index('\tmove\ty:<c0+1,y0\n',i); k=s.index('\nedge\n',j)+1
s=s[:j]+'\tjmp\t<planes\n'+s[k:]
i=s.index('\nshade_words\n'); a='\tmove\tx:<kff00,y0\n'; i=s.index(a,i); s=s[:i]+'\tjsr\t<planes_q\n'+s[i:]
i=s.index('\ngrad_u\n')+1; j=s.index('\nlarge\n')+1; s=s[:i]+s[j:]
i=s.index('\nwl_whole\n')+1; j=s.index('\nwl_next\n',i)+1
s=s[:i]+part['wl_whole']+s[j:]
open(out,'w',encoding='latin-1',newline='\r\n').write(s)
print('flat',len(flat),'lines, written',s.count('\n'))
