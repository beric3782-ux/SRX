# held-out test of the built ROM on unseen matches against level 10, run twice on the same
# scenarios: as shipped, and with only the punish / edge guard behaviour switched off
import json, statistics, math, threading
from pool import *
from score import *
# separate emulator processes: settings injected for an "off" match stay in that emulator's memory
ON=Pool(1,tag='on'); OFF=Pool(1,tag='off'); rows=[]
for block in range(10):
    scen=scenarios(48,120000+block)
    on=[job(neutral(),s) for s in scen]; off=[job(neutral(),s) for s in scen]
    for j in on: del j['poke']
    for j in off: j['poke']={'AI11.params':[[4,0],[8,0],[10,0]]}
    res={}
    t=threading.Thread(target=lambda: res.update(off=OFF.map(off))); t.start()
    res['on']=ON.map(on); t.join()
    for j,a_,b_ in zip(on,res['on'],res['off']):
        if 'error' in a_ or 'error' in b_: continue
        a=j['port']; b=1-a
        rows.append(dict(on=score(j,a_),off=score(j,b_),dealt=a_['dmg_taken'][b],taken=a_['dmg_taken'][a],
            kos=a_['deaths'][b],lost=a_['deaths'][a],punish=a_['stats'][0][a],edge=a_['stats'][1][a],run=a_['stats'][3][a]))
    json.dump(rows,open('test_offense.json','w'))
    d=[r['on']-r['off'] for r in rows]
    print(len(rows),'vs level 10:',summary([r['on'] for r in rows]),'| new behaviour adds',
          f"{statistics.fmean(d):+.1f} +-{statistics.stdev(d)/len(d)**.5:.1f}",
          '| KOs',sum(r['kos'] for r in rows),'lost',sum(r['lost'] for r in rows),
          'dealt',sum(r['dealt'] for r in rows),'taken',sum(r['taken'] for r in rows),
          '| punishes',sum(r['punish'] for r in rows),'edge attacks',sum(r['edge'] for r in rows),flush=True)
