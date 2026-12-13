# genome <-> memory pokes
import math
GROUND=[('jab',[0x13]),('ftilt',[0x05]),('fsmash',[0x15]),('utilt',[0x17]),('usmash',[0x19]),('dtilt',[0x20]),('dsmash',[0x22]),('nsp',[0x09]),('usp',[0x0D]),('dsp',[0x1B]),('grab',[0x1C]),('dash_attack',[0x4A])]
AIR=[('nair',[0x13]),('fair',[0x15,0x46]),('bair',[0x47]),('uair',[0x19]),('dair',[0x22]),('nsp',[0x09]),('usp',[0x0D]),('dsp',[0x1B])]
def w8(g): return max(1,min(255,round(32*2**g)))
def poke(c):
    gw=[[i,w8(g)] for (n,ids),g in zip(GROUND,c['ground']) for i in ids]
    aw=[[i,w8(g)] for (n,ids),g in zip(AIR,c['air']) for i in ids]
    p=[c['guard'],c['range'],c['frames'],c['di'],c.get('punish',0),c.get('pframe',14),c.get('startup',18),c.get('predict',12),c.get('edge',0),c.get('margin',40),c.get('approach',0)]
    return {'AI11.params':[[i,int(v)] for i,v in enumerate(p)],'AI11.ground_weights':gw,'AI11.air_weights':aw}
def neutral(**kw):
    c=dict(guard=0,range=75,frames=16,di=0,ground=[0.0]*len(GROUND),air=[0.0]*len(AIR)); c.update(kw); return c
