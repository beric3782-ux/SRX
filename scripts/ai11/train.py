# evolution strategy: antithetic sampling, rank shaping, fresh shared scenarios every generation
import json, random, time, sys, statistics, math
from pool import *
from score import *
from train_common import *
theta=[0.0]*(NG+NA)+[0.35,0.5,0.3]
sigma=[0.9]*(NG+NA)+[0.2,0.15,0.12]
lr=[0.5]*(NG+NA)+[0.12,0.08,0.07]
PAIRS=8; NS=12
P=Pool(2); rng=random.Random(42); hist=[]
start=0
try:
    c=json.load(open('ckpt.json')); theta=c['theta']; hist=c['hist']; start=c['gen']+1
    sigma=[s*0.93**start for s in sigma]; rng=random.Random(42+start)
except FileNotFoundError: pass
for gen in range(start,int(sys.argv[1])):
    t0=time.time()
    eps=[[rng.gauss(0,1) for _ in theta] for _ in range(PAIRS)]
    cands=[]
    for e in eps:
        for sgn in (1,-1): cands.append(decode([t+sgn*s*x for t,s,x in zip(theta,sigma,e)]))
    V=evaluate(P,cands,scenarios(NS,1000+gen))
    # per-scenario difficulty cancels because every candidate plays the same scenarios
    fit=[statistics.fmean([x for x in v if x is not None] or [-999]) for v in V]
    order=sorted(range(len(fit)),key=lambda i:fit[i]); rank=[0.0]*len(fit)
    for r,i in enumerate(order): rank[i]=r/(len(fit)-1)-0.5
    for d in range(len(theta)):
        grad=sum((rank[2*k]-rank[2*k+1])*eps[k][d] for k in range(PAIRS))/PAIRS
        theta[d]+=lr[d]*grad*2.0
    for d in range(NG+NA): theta[d]=clip(theta[d],-3,3)
    for d in range(NG+NA,len(theta)): theta[d]=clip(theta[d],0,1)
    sigma=[s*0.93 for s in sigma]
    hist.append(theta[:])
    json.dump({'gen':gen,'theta':theta,'hist':hist},open('ckpt.json','w'))
    fails=sum(x is None for v in V for x in v)
    print(f'gen {gen} population mean {statistics.fmean(fit):+.1f} best {max(fit):+.1f} fails {fails} {time.time()-t0:.0f}s',flush=True)
