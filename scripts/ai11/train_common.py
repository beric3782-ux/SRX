from cfg import *
NG=len(GROUND); NA=len(AIR)
def clip(x,a,b): return max(a,min(b,x))
def decode(t):
    w=t[:NG+NA]; g,rg,fr=t[NG+NA:]
    return dict(guard=round(clip(g,0,1)*255), range=round(clip(rg,.2,1)*150), frames=round(clip(fr,.1,1)*40),
                di=1,
                ground=[clip(x,-3,3) for x in w[:NG]], air=[clip(x,-3,3) for x in w[NG:]])
