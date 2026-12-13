import ctypes as C, sys, os, struct, time
CORE=os.environ['M64P_CORE']   # patched libmupen64plus.so.2.0.0
RSP=os.environ.get('M64P_RSP','/usr/lib/x86_64-linux-gnu/mupen64plus/mupen64plus-rsp-hle.so')
DBG=C.CFUNCTYPE(None,C.c_void_p,C.c_int,C.c_char_p)
STATE=C.CFUNCTYPE(None,C.c_void_p,C.c_int,C.c_int)
FRAME=C.CFUNCTYPE(None,C.c_uint)
VERBOSE=bool(os.environ.get('EMUDBG'))
class Emu:
    def __init__(self,rom,workdir):
        os.makedirs(workdir,exist_ok=True)
        self.core=C.CDLL(CORE,mode=C.RTLD_GLOBAL)
        self._log=DBG(lambda c,l,m: (l<=2 or VERBOSE) and print('core',l,m.decode(errors='replace'),file=sys.stderr))
        self._st=STATE(lambda c,p,v: None)
        wd=workdir.encode()
        assert self.core.CoreStartup(0x020001,wd,wd,None,self._log,None,self._st)==0
        sec=C.c_void_p()
        self.core.ConfigOpenSection(b'Core',C.byref(sec))
        for name,val in ((b'R4300Emulator',int(os.environ.get('CPU','2'))),(b'SharedDataPath',None),(b'SaveSRAMPath',wd),(b'SaveStatePath',wd)):
            if val is None: continue
            if isinstance(val,int): v=C.c_int(val); self.core.ConfigSetParameter(sec,name,1,C.byref(v))
            else: self.core.ConfigSetParameter(sec,name,4,C.c_char_p(val))
        if os.environ.get('CPO'):
            v=C.c_int(int(os.environ['CPO'])); self.core.ConfigSetParameter(sec,b'CountPerOp',1,C.byref(v))
        if os.environ.get('NOAUDIO','1')=='1':
            h=C.c_void_p(); self.core.ConfigOpenSection(b'Rsp-HLE',C.byref(h)); v=C.c_int(1)
            self.core.ConfigSetParameter(h,b'AudioListToAudioPlugin',3,C.byref(v))
        data=open(rom,'rb').read()
        assert self.core.CoreDoCommand(1,len(data),C.c_char_p(data))==0,'rom open'
        self.rsp=C.CDLL(RSP,mode=C.RTLD_GLOBAL)
        self.rsp.PluginStartup.argtypes=[C.c_void_p,C.c_void_p,DBG]
        assert self.rsp.PluginStartup(self.core._handle,None,self._log)==0
        self.core.CoreAttachPlugin.argtypes=[C.c_int,C.c_void_p]
        r=self.core.CoreAttachPlugin(1,self.rsp._handle); assert r==0,('rsp',r)
        self.keys=(C.c_uint*4).in_dll(self.core,'harness_keys')
        self.frame=0; self.mem=None; self.b=None
    def run(self,fn):
        def cb(_):
            if self.mem is None:
                self.core.DebugMemGetPointer.restype=C.c_void_p
                p=self.core.DebugMemGetPointer(1)
                self.mem=(C.c_uint32*(0x800000//4)).from_address(p)
                self.b=(C.c_uint8*0x800000).from_address(p)
                v=C.c_int(0); self.core.CoreDoCommand(17,5,C.byref(v))   # speed limiter off
            self.frame+=1
            try:
                if fn(self) is False: self.core.CoreDoCommand(6,0,None)
            except Exception:
                import traceback; traceback.print_exc(); self.core.CoreDoCommand(6,0,None)
        self._cb=FRAME(cb)
        assert self.core.CoreDoCommand(15,0,self._cb)==0
        r=self.core.CoreDoCommand(5,0,None); print("execute returned",r,flush=True)
    # memory helpers (virtual addresses)
    def r8(s,a): return s.b[(a&0x7fffff)^3]
    def w8(s,a,v): s.b[(a&0x7fffff)^3]=v&255
    def r32(s,a): return s.mem[(a&0x7fffff)>>2]
    def w32(s,a,v): s.mem[(a&0x7fffff)>>2]=v&0xffffffff
    def rf(s,a): return struct.unpack('<f',struct.pack('<I',s.r32(a)))[0]
