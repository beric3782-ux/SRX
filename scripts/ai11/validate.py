# held-out test: each genome plays level 10 on the same unseen scenarios
import json, sys, statistics, math
from pool import *
from score import *
from train_common import decode
P=Pool()
t=json.load(open('ckpt.json'))['hist']
final=decode([statistics.fmean(h[d] for h in t[-3:]) for d in range(len(t[0]))])   # average of last 3 generations
try: final=dict(json.load(open('genome.json')),**final)     # keep the punish / edge guard numbers
except FileNotFoundError: pass
json.dump(final,open('genome.json','w'),indent=1)
C={'trained':final,'untrained':neutral()}
res={n:[] for n in C}
for block in range(int(sys.argv[1])):
    scen=scenarios(48,50000+block)
    V=evaluate(P,list(C.values()),scen)
    for n,v in zip(C,V): res[n]+=[(x,s['char'],s['stage']) for x,s in zip(v,scen) if x is not None]
    json.dump(res,open('validate.json','w'))
    for n in C: print(block,n,summary([r[0] for r in res[n]]),flush=True)
