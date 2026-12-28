"""Star Command Revolution CD 1.0 running its own sector loader and tick.

Loads the LE executable with its fixups into Unicorn 2.1.4, replaces file input,
random numbers and drawing leaves, and calls the original main loop passes.
Needs the local copy of the disc in original/cd. Used by cd_arena.py.
"""
import hashlib
import random
import struct
from pathlib import Path
from unicorn import *
from unicorn import x86_const as x

ROOT=Path(__file__).resolve().parents[1]
CDDIR=ROOT/'original/cd/STARCOM'
EXE=(CDDIR/'STARCOM.EXE').read_bytes()
if hashlib.sha256(EXE).hexdigest()!='171ca54d7fb2db26fe2d3dfcc9acd498523d2155a3e5573ecdbc15064a37bcfa':
    raise ValueError('These code offsets only apply to the tested CD 1.0 executable')

CODE,DATA=0x0,0x1000000
def load(exe):
    pos=0x2a50
    u=lambda o:struct.unpack_from('<I',exe,pos+o)[0]
    objs=[struct.unpack_from('<6I',exe,pos+u(0x40)+24*i) for i in range(u(0x44))]
    base=[CODE,DATA]; mem=[]; src=[]
    page=0
    for (vs,_,_,first,n,_),b in zip(objs,base):
        raw=exe[0x1d000+(first-1)*4096:0x1d000+(first-1+n)*4096]
        if first-1+n==u(0x14): raw=raw[:(n-1)*4096+u(0x2c)]
        mem.append(bytearray(raw[:vs].ljust(vs,b'\0')))
        for i in range(n): src.append((len(mem)-1,i*4096))
    count=0; kinds={}
    for p in range(u(0x14)):
        a,b=struct.unpack_from('<II',exe,pos+u(0x68)+4*p)
        o=pos+u(0x6c)+a; end=pos+u(0x6c)+b
        while o<end:
            st,fl=exe[o],exe[o+1]; o+=2
            offs=None
            if st&0x20: cnt=exe[o]; o+=1
            else: offs=[struct.unpack_from('<h',exe,o)[0]]; o+=2
            assert fl&3==0,hex(fl)
            if fl&0x40: obj=struct.unpack_from('<H',exe,o)[0]; o+=2
            else: obj=exe[o]; o+=1
            t=0
            if st&15!=2:
                if fl&0x10: t=struct.unpack_from('<I',exe,o)[0]; o+=4
                else: t=struct.unpack_from('<H',exe,o)[0]; o+=2
            if offs is None:
                offs=[struct.unpack_from('<h',exe,o+2*i)[0] for i in range(cnt)]; o+=2*cnt
            seg,pb=src[p]; kinds[st&15]=kinds.get(st&15,0)+len(offs)
            for s in offs:
                at=pb+s
                val={7:base[obj-1]+t,5:t}.get(st&15)
                if val is None: continue
                buf=struct.pack('<I',val)
                for k in range(4):
                    if 0<=at+k<len(mem[seg]): mem[seg][at+k]=buf[k]
                count+=1
    return mem[0],mem[1],kinds

CODE_IMG,DATA_IMG,_=load(EXE)
D=DATA
HEAP,STACK,END=0x3000000,0x5000000,0x5100000
WORLD=D+0x13d94
SHOTS=D+0x89884
FILE=D+0xd4554
R={n:getattr(x,'UC_X86_REG_'+n.upper()) for n in('eax','ebx','ecx','edx','esi','edi','ebp','esp','eip')}
# Drawing, sound and file services that return at once.
SKIP=[0x411c0,0x3c0bd,0x3ca1a,0x3d802,0x3c9b9,0x53b1,0x3656c,0x82cc,0x3e712,0x3bc40,0x2a68a,0x43280,0x3694d,0x83dc,
      0x36186,0x2a898,0x2221,0x433d0,0x3faa0,0x4388c,0x442c3,0x2430d,0x2968,0x2befe,0x5ab9]
# push es / push ds / pop es ... pop es around two block copies.
SEG=[0x3c147,0x3c148,0x3c149,0x3c170,0x3c909,0x3c90a,0x3c90b,0x3c939]

class CD:
    def __init__(s,seed=1):
        s.rng=random.Random(seed); s.top=HEAP; s.ints=iter(()); s.files={}
        m=s.m=Uc(UC_ARCH_X86,UC_MODE_32)
        m.mem_map(0,0x80000); m.mem_map(D,0x100000); m.mem_map(HEAP,0x1000000); m.mem_map(STACK-0x10000,0x20000); m.mem_map(END,0x1000)
        m.mem_write(0,bytes(CODE_IMG)); m.mem_write(D,bytes(DATA_IMG))
        # Flat segments: string helpers save and reload ES around copies.
        for a in SEG: m.mem_write(a,b'\x90')
        def ret(v=None,pop=0):
            sp=m.reg_read(R['esp']); 
            if v is not None: m.reg_write(R['eax'],v)
            m.reg_write(R['eip'],s.get(sp)); m.reg_write(R['esp'],sp+4+pop)
        s.ret=ret
        def on(addr,fn): m.hook_add(UC_HOOK_CODE,lambda *a:fn(),begin=addr,end=addr)
        s.on=on
        for a in SKIP: on(a,lambda a=a:ret(0))
        on(0x59bd,lambda:ret(0,4))
        on(0xbb,lambda:ret(s.rng.randrange(32768)))
        on(0x3bc1c,lambda:ret(s.rng.randrange(32768)))
        def malloc():
            n=m.reg_read(R['eax']); p=s.top; s.top+=(n+15)&~15; m.mem_write(p,bytes(n)); ret(p)
        on(0x3c178,malloc)
        def opened():
            name=s.string(m.reg_read(R['edx']))
            st=m.reg_read(R['eax'])
            s.stream=st; s.feed(name); ret(0)
        on(0x43500,opened)
        def readint(short=False):
            st=m.reg_read(R['eax']); v=next(s.ints,None)
            if v is None: s.put(st+0x10,3)   # eof
            else:
                s.put(st,END+0x800); s.put(st+0x10,0); m.mem_write(m.reg_read(R['edx']),struct.pack('<h' if short else '<i',v))
            ret(st)
        on(0x43374,readint)
        on(0x43220,lambda:readint(True))
        m.hook_add(UC_HOOK_MEM_INVALID,s.bad)
    def feed(s,name):
        if name in s.files: data=s.files[name]
        else:
            p=CDDIR.joinpath(*name.upper().split('\\')); data=[int(v) for v in p.read_text(errors='replace').split() if v.lstrip('+-').isdigit()] if p.exists() else []
        s.ints=iter(data)
    def bad(s,m,kind,addr,size,val,_):
        s.fault=(kind,hex(addr),hex(m.reg_read(R['eip']))); return False
    def string(s,a):
        return bytes(s.m.mem_read(a,64)).split(b'\0')[0].decode('latin1')
    def get(s,a): return struct.unpack('<i',s.m.mem_read(a,4))[0]
    def put(s,a,*v): s.m.mem_write(a,struct.pack(f'<{len(v)}i',*v))
    def byte(s,a): return s.m.mem_read(a,1)[0]
    def call(s,addr,stack=(),limit=0,**regs):
        sp=STACK; s.put(sp,END,*stack)
        s.m.reg_write(R['esp'],sp)
        for k,v in regs.items(): s.m.reg_write(R[k],v&0xffffffff)
        s.fault=None
        try: s.m.emu_start(addr,END,count=limit)
        except UcError as e: raise RuntimeError(f'{e} {s.fault} in {addr:x} eip {s.m.reg_read(R["eip"]):x}')
        ip=s.m.reg_read(R['eip'])
        assert ip==END,(hex(addr),'stopped at',hex(ip))
        return s.m.reg_read(R['eax'])
    def run(s,a,b,**regs):
        s.m.reg_write(R['esp'],STACK-0x800)
        for k,v in regs.items(): s.m.reg_write(R[k],v&0xffffffff)
        s.fault=None
        try: s.m.emu_start(a,b)
        except UcError as e: raise RuntimeError(f'{e} {s.fault} in {a:x}')
        assert s.m.reg_read(R['eip'])==b
    def setup(s):
        s.run(0x2bbc1,0x2bcc3,ecx=D+0xce970,ebx=D+0xce9b4)
        s.call(0x27525,eax=FILE,edx=D+0xb23)
        s.run(0x269c8,0x26a0b,ecx=D+0xd00c0)
        s.put(D+0xce8b8,0)
        s.run(0x2b3fa,0x2b44e)
        s.m.mem_write(D+0xd06c9,b'\1')
        s.time=0
    def sector(s,row,col):
        g=[int(v) for v in (CDDIR/'DATA/GAMEA.TXT').read_text().split()]
        g[0],g[1]=row,col
        s.files['data\\gamea.txt']=g
        s.m.mem_write(FILE+0x3d1c,b'a')
        s.call(0x27ad0,eax=FILE,edx=D+0xa39)
    def units(s):
        u=s.get(WORLD)
        while u:
            yield u; u=s.get(u+0x226)
    def tick(s,ai=True,draw=True):
        """One lap of the loop at 0x2F45D..0x30808, starting at the movement pass."""
        s.time+=1; s.m.mem_write(D+0xfe08,struct.pack('<H',s.time&0xffff))
        s.call(0xae58,eax=WORLD)
        s.call(0x186bc,eax=WORLD)
        if draw:
            for n in (2,1,0): s.call(0x868c,eax=WORLD,edx=n)
            for n in (2,1): s.call(0x1f548,eax=D+0x79e64,edx=n)
            s.call(0x1dd28,eax=D+0x89884,edx=0)
            s.call(0x1f548,eax=D+0x79e64,edx=0)
        s.call(0xcb78,eax=WORLD)
        s.call(0x1eb17,eax=D+0x89884)
        s.call(0x143e0,eax=WORLD)
    def save(s): return bytes(s.m.mem_read(D,0x100000)),bytes(s.m.mem_read(HEAP,s.top-HEAP)),s.top,s.time
    def load(s,snap):
        s.m.mem_write(D,snap[0]); s.m.mem_write(HEAP,snap[1]); s.top=snap[2]; s.time=snap[3]
