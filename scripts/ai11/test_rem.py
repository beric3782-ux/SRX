# held-out test of the built ROM: level 12 (REM) against levels 10 and 11, mirror matches
# usage: python3 test_rem.py        (480 matches, about 20 minutes on 2 cores)
from pool import *
from score import *

def rem_job(s,other):
    lv=[other,other]; lv[s['port']]=12
    return {'lvl':lv,'chars':[s['char']]*2,'stage':s['stage'],'seed':s['seed'],'frames':3600,'port':s['port']}

P=Pool()
scen=scenarios(240,90210)
for other in (10,11):
    jobs=[rem_job(s,other) for s in scen]
    R=P.map(jobs)
    ok=[(j,r) for j,r in zip(jobs,R) if 'error' not in r]
    total=lambda key,who: sum(r[key][j['port'] if who=='rem' else 1-j['port']] for j,r in ok)
    print(f"REM vs level {other}:",summary([score(j,r) for j,r in ok]),
          '| KOs',total('deaths','them'),'lost',total('deaths','rem'),
          '| damage dealt',total('dmg_taken','them'),'taken',total('dmg_taken','rem'),flush=True)
