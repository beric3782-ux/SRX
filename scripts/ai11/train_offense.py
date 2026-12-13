# evolves the punish / edge guard numbers only; guard settings and move weights stay as in genome.json
import json, random, sys, time, statistics, math, os
from pool import *
from score import *
BASE=json.load(open(os.path.join(HERE,'genome.json')))
NAMES=['punish','pframe','startup','predict','edge','margin','approach']
def clip(x,a,b): return max(a,min(b,x))
def decode(t):
    t=[clip(x,0,1) for x in t]
    return dict(BASE,punish=round(t[0]*255),pframe=round(4+t[1]*26),startup=round(4+t[2]*36),predict=round(t[3]*32),
                edge=round(t[4]*255),
                margin=max(0,round(t[5]*100-20)),       # 0 = attack only
                approach=max(0,round(t[6]*180-30)))     # 0 = never run in
START=[0.85,0.38,0.39,0.38,0.75,0.30,0.50]
if __name__=='__main__':
    theta=START[:]; sigma=[0.22]*7; lr=[0.12]*7; PAIRS=8; NS=16; hist=[]; start=0
    try:
        c=json.load(open('ckpt_off.json')); theta=c['theta']; hist=c['hist']; start=c['gen']+1
    except FileNotFoundError: pass
    P=Pool()
    for gen in range(start,int(sys.argv[1])):
        t0=time.time(); rng=random.Random(4200+gen); s=[x*0.92**gen for x in sigma]
        eps=[[rng.gauss(0,1) for _ in theta] for _ in range(PAIRS)]
        cands=[decode([t+sg*sd*x for t,sd,x in zip(theta,s,e)]) for e in eps for sg in (1,-1)]
        V=evaluate(P,cands,scenarios(NS,7000+gen))
        fit=[statistics.fmean([x for x in v if x is not None] or [-999]) for v in V]
        order=sorted(range(len(fit)),key=lambda i:fit[i]); rank=[0.0]*len(fit)
        for r,i in enumerate(order): rank[i]=r/(len(fit)-1)-0.5
        for d in range(7):
            grad=sum((rank[2*k]-rank[2*k+1])*eps[k][d] for k in range(PAIRS))/PAIRS
            theta[d]=clip(theta[d]+lr[d]*grad*2.0,0,1)
        hist.append(theta[:])
        json.dump({'gen':gen,'theta':theta,'hist':hist},open('ckpt_off.json','w'))
        d=decode(theta)
        print(f'gen {gen} mean {statistics.fmean(fit):+.1f} best {max(fit):+.1f} {time.time()-t0:.0f}s',{k:d[k] for k in NAMES},flush=True)
