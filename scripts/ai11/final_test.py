# shipped-build test: no settings injected, level 11 vs level 10 on unseen matches
import json
from pool import *
from score import *
P=Pool(); out=[]
for block in range(10):
    scen=scenarios(48,90000+block)
    jobs=[job(neutral(),s) for s in scen]
    for j in jobs: del j['poke']
    for j,r in zip(jobs,P.map(jobs)):
        if 'error' in r: continue
        a=j['port']; b=1-a
        out.append(dict(score=score(j,r),dealt=r['dmg_taken'][b],taken=r['dmg_taken'][a],kos=r['deaths'][b],lost=r['deaths'][a],flag=r['flags'][a]))
    json.dump(out,open('final.json','w'))
    v=[o['score'] for o in out]
    print(len(out),summary(v),'dealt',sum(o['dealt'] for o in out),'taken',sum(o['taken'] for o in out),'KOs',sum(o['kos'] for o in out),'lost',sum(o['lost'] for o in out),'behind',sum(x<0 for x in v),'flags',sum(o['flag'] for o in out),flush=True)
