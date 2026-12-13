from cfg import *
import statistics, random
STAGES=[0x10,0x06]
def scenarios(n,seed):
    r=random.Random(seed); chars=list(range(12)); r.shuffle(chars)
    return [dict(char=chars[k%12],stage=STAGES[(k//12+k)%2],seed=r.getrandbits(32),port=(k+k//2)%2) for k in range(n)]
def job(c,s,frames=3600):
    lv=[10,10]; lv[s['port']]=11
    return {'lvl':lv,'chars':[s['char']]*2,'stage':s['stage'],'seed':s['seed'],'frames':frames,'poke':poke(c),'port':s['port']}
def score(j,r):
    if 'error' in r: return None
    a=j['port']; b=1-a
    return (r['dmg_taken'][b]-r['dmg_taken'][a]) + 150*(r['deaths'][b]-r['deaths'][a])
def evaluate(P,cands,scen):
    jobs=[job(c,s) for c in cands for s in scen]
    R=P.map(jobs); n=len(scen); out=[]
    for i in range(len(cands)):
        v=[score(jobs[i*n+k],R[i*n+k]) for k in range(n)]
        out.append(v)
    return out
def summary(v,r=None):
    v=[x for x in v if x is not None]
    m=statistics.fmean(v); se=statistics.stdev(v)/len(v)**.5
    w=sum(x>0 for x in v)/len(v)
    return f'{m:+7.1f} +-{se:4.1f}  ahead in {w*100:4.0f}% of {len(v)}'
