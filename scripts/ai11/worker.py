# one emulator process: reads match jobs (json lines) on stdin, writes results on fd 3
import sys, os, json, re, time
from emu import *
ROM=sys.argv[1]; SYMS=sys.argv[2]; RUN=sys.argv[3]
sym={}
for line in open(SYMS):
    p=line.split()
    if len(p)==2: sym[p[1]]=int(p[0],16)
out=os.fdopen(int(os.environ['OUTFD']),'w')
e=Emu(ROM,RUN)
VS=0x800A4D08
job=None; st={}
def read_job():
    line=sys.stdin.readline()
    return json.loads(line) if line else None
def fighters(e):
    p=e.r32(0x80130D84); res={}; n=0
    while p and n<4:
        res.setdefault(e.r8(p+0xD),p); p=e.r32(p); n+=1
    return res
def setup(e,j):
    e.w8(VS+0,1); e.w8(VS+1,j.get('stage',0x10)); e.w8(VS+2,0); e.w8(VS+3,2); e.w8(VS+4,0); e.w8(VS+5,2)
    e.w8(VS+6,100); e.w8(VS+7,9); e.w8(VS+8,0); e.w8(VS+0x1C,0)
    for p in range(4):
        b=VS+0x20+0x74*p
        cpu=p<2
        e.w8(b+0,j['lvl'][p] if cpu else 9); e.w8(b+1,9); e.w8(b+2,1 if cpu else 2)
        e.w8(b+3,j['chars'][p] if cpu else 0); e.w8(b+4,p); e.w8(b+5,p); e.w8(b+6,0); e.w8(b+0xB,9)
    for name,vals in j.get('poke',{}).items():
        a=sym[name]
        for off,v in vals: e.w8(a+off,v)
    e.w8(0x800A4AD1,e.r8(0x800A4AD0) if e.r8(0x800A4AD0)!=0x16 else 0x15); e.w8(0x800A4AD0,0x16); e.w32(0x800465D0,1)
def f(e):
    global job
    if e.frame<900:
        e.keys[0]=0x10 if (e.frame>600 and e.frame%60<5 and e.frame<800) else 0
        return
    e.keys[0]=0
    if job is None:
        job=read_job()
        if job is None: return False
        st.clear(); st.update(wait=0,n=0,prep=0,dmg=[0,0],last=[0,0],deaths=[0,0])
        if e.r8(0x800A4AD0)==0x16:   # leave the finished battle first
            e.w8(0x800A4AD1,0x16); e.w8(0x800A4AD0,0x07); e.w32(0x800465D0,1)
        return
    if st['prep']<40:
        st['prep']+=1
        if st['prep']==40: setup(e,job)
        return
    fs=fighters(e)
    if st['n']==0:
        # wait for the new scene, then fix the random seed
        st['wait']+=1
        if st['wait']>3 and 0 in fs and 1 in fs and e.r32(0x8003B6E4)<30 and e.r8(fs[0]+0x14)==9:
            e.w32(e.r32(0x8003B944),job['seed']); st['n']=1
            for k in range(16): e.w32(sym['AI11.stats']+4*k,0)
        elif st['wait']>900:
            out.write(json.dumps({'id':job['id'],'error':'no start'})+'\n'); out.flush(); job=None
        return
    st['n']+=1
    for i in (0,1):
        d=e.r32(fs[i]+0x2C); s=e.r8(fs[i]+0x14); s=s-256 if s>127 else s
        if d>st['last'][i]: st['dmg'][i]+=d-st['last'][i]
        st['last'][i]=d
        st['deaths'][i]=9-s
    if st['n']>=job['frames']:
        out.write(json.dumps({'id':job['id'],'dmg_taken':st['dmg'],'deaths':st['deaths'],
          'stats':[[e.r32(sym['AI11.stats']+16*k+4*i) for i in (0,1)] for k in range(4)],
          'table':[hex(e.r32(sym['AI11.attack_table']+4*i)) for i in (0,1)],
          'lvl':[e.r8(fs[0]+0x13),e.r8(fs[1]+0x13)],'flags':[e.r8(sym['AI11.flags']+i) for i in (0,1)] if 'AI11.flags' in sym else []})+'\n'); out.flush()
        job=None
e.run(f)
