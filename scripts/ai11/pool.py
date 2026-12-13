import subprocess, json, os, threading, queue
HERE=os.path.dirname(os.path.abspath(__file__))
class Pool:
    def __init__(self,n=os.cpu_count(),rom=os.environ.get('SRX_ROM','train.z64'),syms=os.environ.get('SRX_SYMS','../../logfile.log'),tag=''):
        self.a=(rom,syms); self.tag=tag; self.q=queue.Queue(); self.res={}; self.cv=threading.Condition()
        for i in range(n): threading.Thread(target=self._drive,args=(i,),daemon=True).start()
    def _spawn(self,i):
        r,w=os.pipe()
        p=subprocess.Popen(['python3','-u',os.path.join(HERE,'worker.py'),*self.a,os.path.abspath(f'run{self.tag}{i}')],stdin=subprocess.PIPE,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,
            pass_fds=(w,),env=dict(os.environ,OUTFD=str(w)),text=True)
        os.close(w); return p,os.fdopen(r)
    def _drive(self,i):
        p,f=self._spawn(i); count=0
        while True:
            j=self.q.get(); line=''
            try:
                p.stdin.write(json.dumps(j)+'\n'); p.stdin.flush()
                import select
                if select.select([f],[],[],120)[0]: line=f.readline()
            except BrokenPipeError: pass
            count+=1
            if not line or 'error' in line or count>=60:
                p.kill(); p.wait(); f.close(); p,f=self._spawn(i); count=0
            with self.cv:
                self.res[j['id']]=json.loads(line) if line else {'id':j['id'],'error':'crash'}
                self.cv.notify_all()
    def map(self,jobs):
        for k,j in enumerate(jobs): j['id']=k
        self.res={}
        for j in jobs: self.q.put(j)
        with self.cv:
            while len(self.res)<len(jobs): self.cv.wait()
        return [self.res[k] for k in range(len(jobs))]
