"""Statistical comparison of whole fights in CD 1.0 code and in the Godot port.

Both sides get the same ships and run many seeds. The random streams differ, so
the script compares averages and prints every measure that is 4 standard errors
or more apart. Mark ticks and measures are correlated, single hits near 4 need
a larger run.

  uv run --no-project --with unicorn==2.1.4 python tools/cd_arena.py battle
  uv run --no-project --with unicorn==2.1.4 python tools/cd_arena.py sector 43

battle: --fights N --runs N --seed N --ship KIND (always include this type)
sector: --runs N, routes are in ROUTES
"""
import argparse
import json
import math
import os
import subprocess
import tempfile
from cd_engine import *
from multiprocessing import Pool

GODOT=os.environ.get('GODOT','/Applications/Godot.app/Contents/MacOS/Godot')
ROWS=[list(map(int,l.split())) for l in (CDDIR/'DATA/SHIPSTAT.TXT').read_text().splitlines() if l.strip()]
CAMP=[int(v) for v in (CDDIR/'DATA/CAMP21.TXT').read_text().split()]
FIELD=json.loads((ROOT/'original/fields/CAMP21.json').read_text())
RECS=[o for o in FIELD['initial'] if o]
flat=RECS[0]+RECS[1]
START=next(i for i in range(len(CAMP)) if CAMP[i:i+len(flat)]==flat)
STOP=START+sum(map(len,RECS)); assert CAMP[STOP]==-100000,CAMP[STOP-3:STOP+3]
def record(owner,kind,x0,y0,level=1,tag=-1):
    row=ROWS[kind*7+level-1]
    hp=[v for i in range(4) for v in (row[i],row[i])]
    return [owner,kind,x0,y0]+hp+row[4:29]+[level-1,tag,x0,y0,-1]
def prepare(c,ships):
    recs=[RECS[0] if RECS[0][:2]==[0,6] else next(r for r in RECS if r[:2]==[0,6])]+[record(*s) for s in ships]
    assert all(len(r)==len(RECS[0]) for r in recs),[len(r) for r in recs]
    c.files['data\\camp21.txt']=CAMP[:START]+[v for r in recs for v in r]+CAMP[STOP:]
    c.sector(1,2)
def sample(c,us):
    live=set(c.units()); out=[]
    for u in us:
        if u not in live: out.append(None); continue
        out.append([c.get(u+0xc),*[c.get(u+o) for o in (0x4c,0x58,0x64,0x70)],c.get(u+0x18c)+1,c.get(u+0x188),c.get(u+0x24)-135,c.get(u+0x28)-25])
    return out

def cd_battle(a):
    sc,seeds,marks=a
    c=CD(0); c.on(0x1aaa0,lambda:c.ret(0)) # no strategic orders
    c.setup(); prepare(c,sc['ships']); snap=c.save(); res=[]
    for seed in seeds:
        c.rng.seed(seed); c.load(snap)
        us=[u for u in c.units() if not(c.get(u+0xc)==0 and c.get(u+0x14)==6)]
        got=[]
        for t in range(1,marks[-1]+1):
            c.tick()
            if t in marks: got.append(sample(c,us))
        res.append(got)
    return sc['name'],res

def godot(job,runs,procs=4):
    """Split the seeds between processes and return their outputs in order."""
    with tempfile.TemporaryDirectory() as tmp:
        ps=[]
        for k in range(procs):
            i,o=Path(tmp)/f'in{k}.json',Path(tmp)/f'out{k}.json'
            i.write_text(json.dumps(dict(job,**{'from':runs*k//procs,'to':runs*(k+1)//procs})))
            ps.append((subprocess.Popen([GODOT,'--headless','--audio-driver','Dummy','--path',str(ROOT/'game'),'--script',str(ROOT/'tools/cd_arena.gd'),'--',str(i),str(o)],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True),o))
        out=[]
        for p,o in ps:
            log=p.communicate()[0]
            if 'ERROR' in log or not o.exists(): raise RuntimeError(log[-3000:])
            out.append(json.loads(o.read_text()))
        return out

KEYS=['alive','taken','shield','engine','tech','control','level','xp','x','y']
def measures(sc,row):
    """Per initial side: totals over its hulls."""
    res={}
    for side in sorted({s[0] for s in sc['ships']}):
        ids=[i for i,s in enumerate(sc['ships']) if s[0]==side]; live=[row[i] for i in ids if row[i]]
        m=dict(alive=len(live),taken=sum(r[0]!=side for r in live))
        for k,name in enumerate(KEYS[2:8],1): m[name]=sum(r[k] for r in live)
        if len(live)==len(ids): m['x']=sum(r[7] for r in live)/len(ids); m['y']=sum(r[8] for r in live)/len(ids)
        for k,v in m.items(): res[side,k]=v
    return res
def stats(v):
    m=sum(v)/len(v); return m,sum((a-m)**2 for a in v)/max(1,len(v)-1)
def score(va,vb):
    (ma,sa),(mb,sb)=stats(va),stats(vb)
    return ma,mb,(mb-ma)/math.sqrt(sa/len(va)+sb/len(vb)+1e-4)

# Hulls that appear in the game data. Resource carriers and flagships stay out.
KINDS=[k for k in range(44) if k not in {6,8,10,17,19,21,28,30,32,39,41,42,43}]
SPOTS=[(108,48),(108,54),(108,60),(113,48),(113,54),(113,60)]
def fights(n,seed,ship):
    r=random.Random(seed); out=[]
    for i in range(n):
        gap=13 if i%3 else 22 # a long approach also covers the retreat of rank IV
        ships=[[side,r.choice(KINDS),x0+dx,y0,r.choice([1,1,4,7])] for side,dx in ((2,0),(0,gap)) for x0,y0 in SPOTS]
        if ship is not None: ships[r.randrange(len(ships))][1]=ship
        for j in (5,11):
            if i%2: ships[j][1]=54; ships[j][4]=1
        out.append(dict(name=f'fight {i}',ships=ships))
    return out

def battle(args):
    marks=[1,60,150,300,450]; scs=fights(args.fights,args.seed,args.ship); a={}; b={}
    for part in godot(dict(mode='battle',marks=marks,scenarios=[dict(s,records=[record(*k) for k in s['ships']]) for s in scs]),args.runs):
        for name,r in part.items(): b.setdefault(name,[]).extend(r)
    with Pool(6) as p:
        for name,r in p.imap_unordered(cd_battle,[(s,list(range(k,args.runs,2)),marks) for s in scs for k in range(2)]): a.setdefault(name,[]).extend(r)
    bad=0; n=0
    for sc in scs:
        for t,mark in enumerate(marks):
            A=[measures(sc,r[t]) for r in a[sc['name']]]; B=[measures(sc,r[t]) for r in b[sc['name']]]
            for key in sorted({k for r in A+B for k in r}):
                va=[r[key] for r in A if key in r]; vb=[r[key] for r in B if key in r]
                if min(len(va),len(vb))<8: continue
                ma,mb,z=score(va,vb); n+=1
                if abs(z)>=4:
                    bad+=1; print(f"{sc['name']} tick {mark} side {key[0]} {key[1]}: CD {ma:.2f} port {mb:.2f} z {z:.1f}  {sc['ships']}")
    print(f'{bad} of {n} measures differ in {len(scs)} fights, {args.runs} runs each')

# A lone flagship: entry cell, goals and either order ticks or patience on arrival.
ROUTES={
    34:dict(entry=[131,116],route=[[126,93],[126,77],[139,69]],at=[1,700,1150],ticks=2000),
    35:dict(entry=[3,42],route=[[15,33],[64,18],[90,32],[115,48],[155,32]],at=[1,300,900,1300,1800],ticks=2300),
    43:dict(entry=[3,77],route=[[18,81],[30,65],[46,60],[60,60],[150,47]],patience=600,ticks=2500),
}
def move(c,u,i,j):
    rec=END+0x100
    c.put(rec,0,c.get(u+0xdc),i,j,0,0,0,0,0)
    sp=STACK-0x800; c.put(sp+0x1c,rec)
    c.run(0x182ab,0x173ac,ebp=WORLD)
def cd_sector(a):
    spec,seed=a
    c=CD(seed); c.setup()
    c.put(D+0x58846,*spec['entry'])
    c.sector(spec['sector']%10,spec['sector']//10)
    c.run(0x3701c,0x37052)
    f=c.get(D+0x1bcea); route=list(spec['route']); out=[]; since=0; sent=0; goal=None
    for t in range(1,spec['ticks']+1):
        if c.get(D+0x1bcea)!=f or f not in set(c.units()): break
        at=(c.get(f+0x2c),c.get(f+0x30))
        due=t==spec['at'][sent] if route and 'at' in spec else since==0 or (at==goal and c.get(f+0xb8)==0) or t-since>spec.get('patience',0)
        if route and due:
            goal=tuple(route.pop(0)); since=t; sent+=1; move(c,f,*goal)
        c.tick()
        if t%100==0: out.append(c.get(f+0x4c))
    return dict(shield=out,ticks=t)

def sector(args):
    spec=dict(ROUTES[args.number],sector=args.number)
    B=[r for part in godot(dict(spec,mode='sector'),args.runs) for r in part]
    with Pool(6) as p: A=p.map(cd_sector,[(spec,k) for k in range(args.runs)],chunksize=1)
    for t in range(4,spec['ticks']//100,5):
        va,vb=([r['shield'][t] if len(r['shield'])>t else 0 for r in R] for R in (A,B))
        print('shield at tick %4d: CD %5.1f port %5.1f z %5.1f'%((t+1)*100,*score(va,vb)))
    print('last tick of the flagship: CD %.0f port %.0f z %.1f'%score([r['ticks'] for r in A],[r['ticks'] for r in B]))

if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__,formatter_class=argparse.RawDescriptionHelpFormatter)
    sub=ap.add_subparsers(required=True)
    q=sub.add_parser('battle'); q.add_argument('--fights',type=int,default=10); q.add_argument('--runs',type=int,default=14); q.add_argument('--seed',type=int,default=1); q.add_argument('--ship',type=int); q.set_defaults(run=battle)
    q=sub.add_parser('sector'); q.add_argument('number',type=int,choices=ROUTES); q.add_argument('--runs',type=int,default=12); q.set_defaults(run=sector)
    args=ap.parse_args(); args.run(args)
