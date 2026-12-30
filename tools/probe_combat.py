"""Offline probes for Star Command Revolution CD 1.0. Requires unicorn 2.1.4."""
from pathlib import Path
import hashlib
import json
import struct
from unicorn import Uc, UC_ARCH_X86, UC_MODE_32, UC_HOOK_CODE, UC_HOOK_INTR
from unicorn import x86_const as x

ROOT = Path(__file__).resolve().parents[1]
CD = ROOT / 'original/cd/STARCOM'
exe = (CD / 'STARCOM.EXE').read_bytes()
if hashlib.sha256(exe).hexdigest() != '171ca54d7fb2db26fe2d3dfcc9acd498523d2155a3e5573ecdbc15064a37bcfa':
    raise ValueError('These code offsets only apply to the tested CD 1.0 executable')

# Isolated model of the code object and game records. No DOS or host I/O.
world, ship, target, impact, stack = 0x100000, 0x200000, 0x210000, 0x220000, 0x300000
table = world + 0x44bd7
rows = [list(map(int, line.split())) for line in (CD/'DATA/SHIPSTAT.TXT').read_text().splitlines() if line.strip()]

def put(addr, *values):
    cpu.mem_write(addr, struct.pack(f'<{len(values)}i', *values))

def get(addr):
    return struct.unpack('<i', cpu.mem_read(addr, 4))[0]

def run(start, end, limit=5000, **regs):
    regs['esp'] = stack
    for name, value in regs.items():
        cpu.reg_write(getattr(x, 'UC_X86_REG_'+name.upper()), value)
    cpu.emu_start(start, end, count=limit)
    assert cpu.reg_read(x.UC_X86_REG_EIP) == end, hex(cpu.reg_read(x.UC_X86_REG_EIP))

def stub(machine, addr, size, _):
    sp = machine.reg_read(x.UC_X86_REG_ESP)
    if addr == 0x43374:  # file input, leave destination selection to DOS code
        put(machine.reg_read(x.UC_X86_REG_EDX), next(numbers))
    else:  # controlled random draw
        machine.reg_write(x.UC_X86_REG_EAX, draw if isinstance(draw,int) else next(draw))
    machine.reg_write(x.UC_X86_REG_EIP, get(sp))
    machine.reg_write(x.UC_X86_REG_ESP, sp+4)

def fresh_cpu():
    machine = Uc(UC_ARCH_X86, UC_MODE_32)
    machine.mem_map(0, 0x400000)
    machine.mem_write(0, exe[0x1d000:0x1d000+0x6aba7])
    for addr in (0x43374, 0xbb):
        machine.hook_add(UC_HOOK_CODE, stub, begin=addr, end=addr)
    return machine

def check_nomad_position(u,cell,pixel,tick):
    # Both hulls travel one pixel per axis per tick, two once promoted. The CD constructor
    # includes viewport origin (135,25) and 23 px to the bottom of the cell.
    for axis,c in enumerate(cell):
        speed=get(u+0xbc)
        pixel[axis]+=max(-speed,min(speed,24*c-pixel[axis]))
    assert (get(u+0x2c),get(u+0x30))==cell,tick
    assert [get(u+0x24)-135,get(u+0x28)-48]==pixel,tick

# CAMP31 opening without shortening the charge cycle or the 2000-tick wait.
def camp31_wave(isolated=False,rifleman=None):
    data=ROOT/'game/assets/data'
    global draw
    sector=json.loads((data/'camp31.json').read_text())
    orders=sector['enemy_plans'][0]
    basic=json.loads((data/'basic.json').read_text())
    costs=basic['costs']
    arena,base,view,players=0x100000,0x230000,0x240000,0x280000
    put(arena+8,view)
    put(arena+0x1c,players)
    cpu.mem_write(players+0xc86+29*2,b'\x01')
    put(arena+0x7b2c,0,1,2,3)
    put(arena+0x7f26+52*2+4,base)
    put(base+0x2c,136,102)
    charge=arena+0x800e+48
    put(charge,orders['charge'])
    for i,cost in enumerate(costs):
        put(arena+0x5bb07+24*i,*cost)
    pc=arena+0x660af
    for i,row in enumerate(orders['orders'][:7]):
        put(arena+0x5c467+20000+20*i,*row)
    sprites=basic['sprites']
    # The sector is static except for the first wave. Register the last
    # player object per objective slot, as on entry through the east gate.
    planner=0x290000
    put(arena+0x10,0x2d0000)
    put(arena+0x18,planner)
    put(planner+0x16f8,view,arena)
    put(arena+0x44b02,1)
    cpu.mem_write(players+0xc86,bytes([2]))
    cpu.mem_write(0x29c,exe[0x8829c:0x882b0])
    put(arena+0x5c467+20000+7*20,-1,0,7,0,0)
    grid=bytearray(19200)
    for i,j in sector['blocked']: grid[i*120+j]=1
    for i,j,code in sector['resources']:
        if code==107:
            for a in (i,i+1): grid[a*120+j-1:a*120+j+1]=bytes([1,1])
    school=impact
    def locate(u,owner,cls,kind,i,j):
        put(u+0xc,owner,cls,kind)
        put(u+0x24,i*24,j*24,i,j,i,j,i,j,-1,-1)
        put(u+0x4c,30,30,10,10,10,10)
        put(u+0x7c,10)
        put(u+0xe8,-1)
        put(u+0xbc,0,-1)
    for o in sector['objects']:
        k,i,j=o['type'],o['x'],o['y']
        if k==6 and o['owner']==0: i,j=155,37
        if k==59: locate(school,2,6,k,i,j)
        if k in (6,73,65) and o['owner']==0:
            slot={6:12,73:3,65:7}[k]
            u=target+slot*0x300
            locate(u,0,{6:1,73:8,65:5}[k],k,i,j)
            put(arena+0x7f26+4*slot,u)
        _,w,h=sprites[str(k)][:3]
        for a in range(i,i+round(w/23)):
            for b in range(j-round(h/23)+1,j+1): grid[a*120+b]=1
    occupancy=view+0x30708
    cpu.mem_write(occupancy,bytes(grid))
    put(arena,school,school)
    for idx in range(14*7,17*7):
        row=rows[idx]
        put(table+idx*116,row[0],row[2],row[1],*row[3:])
    fleet=[]
    # Run the actual constructor. Supply linked records and skip particles.
    def create(machine,addr,size,_):
        sp=machine.reg_read(x.UC_X86_REG_ESP)
        if addr==0x6bc3:
            u=ship+len(fleet)*0x300
            fleet.append(u)
            put(u+0x222,get(arena+4))
            put(get(arena+4)+0x226,u)
            put(arena+4,u)
        machine.reg_write(x.UC_X86_REG_EIP,get(sp))
        machine.reg_write(x.UC_X86_REG_ESP,sp+(4 if addr==0x6bc3 else 44))
    for addr in (0x6bc3,0x1dae5):
        cpu.hook_add(UC_HOOK_CODE,create,begin=addr,end=addr)
    put(arena+0xc,0x270000)
    builds=[]
    pulses=[[] for _ in range(5)]
    if isolated:
        # Keep the original first order. Loop on a no-op instead of
        # building reinforcements, leaving all map objects stationary.
        put(arena+0x5c467+20000+20,-1,0,1,0,0)
    if isolated or rifleman:
        trace=(ROOT/'game/tests/camp31_spreadfire.txt').read_text().splitlines()
        assert hashlib.sha256(grid).hexdigest()==trace[0]
        steps={t:(x,y) for t,x,y in (map(int,line.split()) for line in trace[1:])}
        cell=steps[495]
        pixel=[24*c for c in cell]
    else:
        trace=(ROOT/'game/tests/camp31_academy.txt').read_text().splitlines()
        events={(t,n):((x,y),xp) for t,n,x,y,xp in (map(int,row.split()) for row in trace)}
        states={}
        pixels={}
    last_tick=1005 if isolated else 3289
    if rifleman:
        refresh,exit_x,*path=rifleman
        rifle_steps={path[i]:tuple(path[i+1:i+3]) for i in range(0,len(path),3)}
        rifle_cell=rifle_steps[693]
        rifle_pixel=[24*c for c in rifle_cell]
        last_tick=891
    for tick in range(1,last_tick+1):
        # Controlled draws, including a simultaneous order refresh every 300 ticks.
        draw=0 if tick%300==0 else 1
        if rifleman and tick==refresh: draw=30  # navigation only
        if rifleman and tick==891:
            # Factory occupancy is queried before this tick's movement.
            occupied={i for i in range(138,142) if cpu.mem_read(occupancy+i*120+96,1)[0]}
            assert occupied==set(range(138,exit_x)),(refresh,occupied)
        put(0xfe08,tick)
        run(0x16b08,0x16afe,edi=arena,ebp=2)
        put(stack,0x320000)
        run(0x1aaa0,0x320000,limit=50000,eax=arena)
        if len(fleet)>len(builds):
            u=fleet[-1]
            builds.append((tick,get(u+0x14),get(u+0x2c),get(u+0x30)))
        if fleet: run(0xae58,0x2219,limit=5000000,eax=arena)
        if tick%40==5:
            for n,u in enumerate(fleet):
                old=get(u+0x18c),get(u+0x188)
                run(0x11a0a,0x11fbe,edi=arena,esi=school,ebp=u)
                if old!=(get(u+0x18c),get(u+0x188)): pulses[n].append(tick)
        if (isolated or rifleman) and tick>=495:
            cell=steps.get(tick,cell)
            check_nomad_position(ship,cell,pixel,tick)
            if tick==496: assert get(ship+4)==school
            if tick==600: assert (get(ship+0x3c),get(ship+0x40))==(127,100)
            if tick==831: assert (get(ship+0x3c),get(ship+0x40))==(126,99)
        if rifleman and tick>=693:
            rifle_cell=rifle_steps.get(tick,rifle_cell)
            check_nomad_position(fleet[1],rifle_cell,rifle_pixel,tick)
        if not isolated and not rifleman and tick<=3287:
            for n,u in enumerate(fleet):
                if (tick,n) in events: states[n]=events[tick,n]
                cell,xp=states[n]
                if n not in pixels: pixels[n]=[24*c for c in cell]
                check_nomad_position(u,cell,pixels[n],tick)
                assert 5*get(u+0x18c)+get(u+0x188)==xp,(tick,n,xp)
                # 0x158E8 applies a promoted ship's speed between steps.
                run(0x158e8,0x158fd,ebp=u)
        if 1565<=tick<1800:
            assert get(ship+0x18c)==3 and get(ship+4)==school
            assert cpu.mem_read(ship+0x20c,1)==bytes([0])
        if tick==1800:
            assert (get(ship+4),get(ship+0x3c),get(ship+0x40))==(0,108,84)
        if tick==3287:
            assert get(pc)==6
            assert [(get(u+0x2c),get(u+0x30)) for u in fleet]==[
                (108,84),(117,84),(127,96),(125,100),(110,84)]
        if tick==3288: assert get(pc)==7 and all(get(u+0xe8)==3 for u in fleet)
    if rifleman:
        assert builds==[(495,14,138,96),(693,15,138,96),(891,15,exit_x,96)]
        return
    if isolated:
        assert builds==[(495,14,138,96)] and pulses[0]==[1005]
        print("CD CAMP31 isolated Spreadfire: occupancy, 511 ticks and first pulse OK")
        return
    assert builds==[(495,14,138,96),(693,15,138,96),(891,15,140,96),
                    (1089,14,138,96),(1287,16,138,96)]
    assert [p[0] for p in pulses]==[1005,1125,1485,1565,1725]
    assert [p[14] if len(p)>=15 else None for p in pulses]==[1565,2805,None,None,2405]
    flagship,terran=get(arena+0x7f56),get(arena+0x7f26+12)
    assert all(get(u+4)==flagship for u in fleet)
    # Isolate target selection using the same fixed formation as Godot.
    for u,(i,j) in zip(fleet,[(108,84),(110,84),(108,86),(108,82),(106,83)]):
        put(u+0x24,i*24,j*24,i,j)
        put(u+4,0)
        cpu.mem_write(u+0x20c,bytes([1]))
    put(stack,0x320000)
    run(0x1aaa0,0x320000,eax=arena)
    goals=[get(u+4) for u in fleet]
    assert goals==[flagship,flagship,flagship,terran,terran],goals
    # Exercise academy and rally decisions for each hull type.
    put(school+0x226,0)
    put(arena,ship)
    put(ship+0x226,school)
    put(school+0xc,2,6,59)
    put(arena+0x5c467+20000+7*20,-1,0,7,0,0)
    for kind in (14,15,16):
        put(ship+0xc,2,0,kind)
        put(ship+0x188,0,0)
        put(ship+0xe0,108,84,1)
        for pulse in range(16):
            if pulse: run(0x11c86,0x11fbe,edi=arena,esi=school,ebp=ship)
            cpu.mem_write(ship+0x20c,bytes([1]))
            put(stack,0x320000)
            run(0x1aaa0,0x320000,eax=arena)
            assert get(ship+0x18c)==pulse//5, (kind,pulse,get(ship+0x18c))
            if pulse<15: assert get(ship+4)==school, (kind,pulse,get(ship+4))
            else: assert (get(ship+4),get(ship+0x3c),get(ship+0x40))==(0,108,84)
    print("CD CAMP31: production, academy contact, delayed rally and raid objectives OK")

cpu = fresh_cpu()
draw = 1
camp31_wave(isolated=True)
for case in (ROOT/'game/tests/camp31_rifleman.txt').read_text().splitlines():
    cpu=fresh_cpu()
    camp31_wave(rifleman=list(map(int,case.split())))
print("CD CAMP31: Spreadfire and Rifleman trajectories, reservations and third exit OK")
cpu = fresh_cpu()
camp31_wave()

cpu = fresh_cpu()
# Run the loader's 29-column loop on each Explorer row.
for level in range(7):
    row = rows[33*7+level]
    numbers = iter(row)
    run(0x27726, 0x2771d, ebp=33, edi=level)
    stored = struct.unpack('<29i', cpu.mem_read(0x5896b+(33*7+level)*116,116))
    assert list(stored) == [row[0], row[2], row[1], *row[3:]]
    put(table+(33*7+level)*116, *stored)

put(world, target)
put(world+8, 0x240000)
put(world+0x10, 0x250000)
put(world+0x1c, 0x260000)
put(ship+0xc, 1, 0, 33)
put(world+4,ship)
run(0x7c1f,0x7d20,esi=world,edi=33)
run(0x7d4f,0x7d8e,esi=world,edi=33)
assert get(ship+0x194)==-50
put(impact+4, ship)
put(impact+0x1c, 16)
put(impact+0x28, 12, -12)
put(target+0xc, 2, 0, 33)
fields = (0x4c,0x58,0x64,0x70)
for off, hp in zip(fields, (30,10,10,25)):
    put(ship+off,hp-3,hp)
    put(target+off,hp,hp)

def hit():
    run(0x15c27,0x163bf,edi=world,ebp=impact)

# BASIC marker 107 creates type 44. Verify both Explorer I damage rolls
# against an intact pack in the actual CD contact procedure (0x15E94).
initial = bytes(cpu.mem_read(ship,0x230))
victim = bytes(cpu.mem_read(target,0x230))
for draw in (0,1):
    put(target+0xc,1,0,44)
    for off, hp in zip(fields,rows[44*7][:4]):
        put(target+off,hp,hp)
    for count in range(1,5):
        hit()
        assert get(target+0x4c)==max(0,100-(26+draw)*count)
        assert get(ship+0x188)==count
    cpu.mem_write(ship,initial)
    cpu.mem_write(target,victim)
print('Solinite: Explorer I deals 26–27 per hit, 4 contacts')
draw = 0
put(impact+0x28,1000,1000)
run(0x15c27,0x16833,edi=world,ebp=impact)
assert get(ship+0x188)==0
print("Miss: 0 XP")
put(impact+0x28,12,-12)
for hp in (30,1):
    put(target+0x4c,hp)
    hit()
    assert get(target+0x4c)==hp-1
assert get(ship+0x188)==2
print('Nonlethal, lethal: 1 XP each')
put(target+0x4c,30)
put(ship+0x1a8,0)
hit()
assert get(target+0x4c)==30 and get(ship+0x188)==3
print('Zero damage: 1 XP')
put(ship+0x1a8,1)
put(ship+0x188,0)
for i in range(1,36):
    put(target+0x4c,30)
    hit()
    level = min(i//5,6)
    assert get(ship+0x18c)==level
    assert get(ship+0x188)==(i%5 if level<6 else 0)
    assert get(ship+0x194)==-50
    row = rows[33*7+level]
    for off, maximum in zip(fields,row[:4]):
        assert (get(ship+off),get(ship+off+4))==(maximum-3,maximum)
    if i%5==0:
        print(i,'hits, level',level+1,'step',get(ship+0x20d),'reset',get(ship+0x194))

# Sample all residues of the relevant divisors, not elapsed wall time.
for hp in (10,6,5,1,0):
    put(ship+0x58,hp,10)
    put(ship+0x64,hp,10)
    moves = charges = 0
    for draw in range(140):
        put(ship+0xb8,1,2)
        run(0xacb3,0xae00,edx=ship,ebx=6)
        moves += get(ship+0xb8)==0
        put(ship+0x7c,0)
        run(0x158fd,0x15964,ebp=ship)
        charges += get(ship+0x7c)
    print(hp,'of 10: movement',moves,'charge',charges,'out of 140')
    assert (moves,charges)==((140,140) if hp>5 else (70,35) if hp else (28,10))

# Compare fresh subsystem damage with an already depleted subsystem.
def damage(engine, tech, control, owner=2):
    put(target+0xc,owner)
    put(target+0x4c,30,30)
    put(target+0x58,engine,10)
    put(target+0x64,tech,10)
    put(target+0x70,control,25)
    put(stack,0,1,0,0,4,3,0)
    run(0x16056,0x163bf,edi=world,ebp=impact,esi=target,ebx=2)
    return tuple(get(target+i) for i in (*fields,0xc))

assert damage(1,1,2)==(28,0,0,1,2)
assert damage(0,0,1)==(21,0,0,25,1)
print("Damage spillover and change of owner OK")
# An Academy credit and a collision credit use the same counter.
put(ship+0x18c,0)
put(ship+0x188,4)
put(target+0x14,61)
put(target+0xc,1)
run(0x11c86,0x11fbe,edi=world,esi=target,ebp=ship)
assert get(ship+0x18c)==1 and get(ship+0x188)==0
print("4 credits + Academy pulse: level II")

# Exercise the type dispatch and XP routine for each mobile type.
assert get(0xca6c+4*16)==0xe6e8
for kind in range(44):
    if kind in (8,19,30,41):  # placeholder entries in SHIPINFO
        continue
    put(ship+0x14,kind)
    put(ship+0x188,0,0)
    run(0x6e17,0x6e48,esi=world,ebx=kind,ebp=1)
    for count in range(1,52):
        put(stack,0x68000)
        run(0x13e98,0x68000,eax=world,edx=ship)
        if get(ship+0x18c):
            break
    handler = get(0x13de8+4*kind)
    expected = 51 if kind in (6,17,28,39) else get(handler+1)
    assert count==expected, (kind,count,expected)
    print(f'{kind}: {count if count<51 else "excluded"}',end='  ')
print()

# Capture projectile and particle requests before allocation.
request_args=[]
def count_request(machine, addr, size, _):
    requests.append(machine.reg_read(x.UC_X86_REG_EBX))
    sp = machine.reg_read(x.UC_X86_REG_ESP)
    machine.reg_write(x.UC_X86_REG_EIP, get(sp))
    request_args.append(struct.unpack("<10i",machine.mem_read(sp+4,40)))
    machine.reg_write(x.UC_X86_REG_ESP, sp+44)

request_hook=cpu.hook_add(UC_HOOK_CODE,count_request,begin=0x1dae5,end=0x1dae5)
put(ship,target)
put(ship+0x14,33)
put(ship+0x1e4,16)
for level in range(7):
    requests = []
    put(ship+0x18c,level)
    run(0xfb86,0xed55,edi=world,esi=ship)
    assert requests == [16]*(1+int(level==6))
print('Explorer shots: 1 at I-VI, 2 at VII')

# Guided projectile controller, CD 1.0. The unrelocated code references two
# doubles in the data object, overlapping unused code here.
cpu.mem_write(0x29c, exe[0x88000+0x29c:0x88000+0x2ac])
assert struct.unpack('<dd', cpu.mem_read(0x29c,16)) == (0.25,0.75)
axis = [0,1,2,2,2,2,2,1,0,-1,-2,-2,-2,-2,-2,-1]
for n in range(16):
    put(impact+0x28,0,0)
    put(impact+0x38,1)
    put(stack,0x320000)
    run(0x1eba4,0x320000,edx=impact,ebx=n)
    assert (get(impact+0x28),get(impact+0x2c)) == (axis[n],axis[n-4])
for dx, dy, sector in [(100,25,4),(100,26,5),(100,75,5),(100,76,6),(0,0,0),(-100,0,12)]:
    put(stack+4,dy)
    put(stack,0x320000)
    run(0x1ec45,0x320000,edx=0,ebx=0,ecx=dx)
    assert cpu.reg_read(x.UC_X86_REG_EAX) == sector
for speed, heading, side, expected in [(2,4,8,(19,138,2)),(3,12,0,(13,-135,-5)),(3,12,8,(13,-135,7))]:
    put(impact,target)
    put(impact+0x1c,16 if speed==2 else 37,1)
    put(impact+0x28,0,0 if speed==2 else -8,0,0,speed,heading,0,side,3,4)
    put(impact+0x78,0)
    put(target+0x10,0)
    put(target+0x24,(144 if speed==2 else -144)-12,12)
    put(world+0x10,world)
    for tick in range(1,80):
        draw=tick%5
        put(stack,0x320000)
        run(0x1e8bd,0x320000,eax=world,edx=impact)
        if get(impact+0x78): break
    assert (tick,get(impact+0x28),get(impact+0x2c)) == expected
print("Guided flight: 16 vectors, sector boundaries and three trajectories OK")

# Shuttle 33, fixed resource then a live mothership target.
sx=sy=heading=0
side=4
put(target+0x10,1)
put(target+0x24,-12,12)
for inbound in (False,True):
    put(impact,target if inbound else 0)
    put(impact+0x1c,33,1)
    put(impact+0x28,sx,sy,120,0,1,heading,0,side,3,4)
    put(impact+0x78,0)
    for tick in range(1,180):
        draw=tick%5
        put(stack,0x320000)
        run(0x1e8bd,0x320000,eax=world,edx=impact)
        if get(impact+0x78): break
    sx,sy,heading,side=[get(impact+i) for i in (0x28,0x2c,0x3c,0x44)]
    expected=(32,6,2,12,12) if inbound else (29,112,-3,4,4)
    assert (tick,sx,sy,heading,side)==expected
    side=(heading+8)%16
print("CD shuttle: outbound 29 ticks, inbound 32 ticks with controlled turns")

# F5 cycles normal, fast, slow. Test the delay with no CPU slowdown.
put(0xfe18,1)
for speed,delay in [(0,25),(2,100),(1,50)]:
    run(0x3127c,0x3129d)
    assert get(0xfe18)==speed
    put(0xfe14,1)
    run(0x315a8,0x31618)
    assert get(0xfe14)==delay
print("CD F5: normal to fast to slow to normal, 25/100/50 ms")
put(ship+0x10,0)
put(ship+0x58,10,10)
for current in range(16):
    for goal in range(16):
        put(ship+0x84,current,goal)
        run(0xbcc3,0xbd99,esi=ship)
        diff=(goal-current)%16
        step=0 if not diff else (1 if diff<=8 else -1)
        assert get(ship+0x84)==(current+step)%16
for speed in range(1,5):
    for direction in range(0,16,2):
        put(ship+0x24,0,0)
        put(ship+0xb8,24//speed,speed,direction)
        for tick in range(24//speed):
            run(0xacb3,0xae00,edx=ship,ebx=direction)
        assert (get(ship+0x24),get(ship+0x28)) == (axis[direction]*12,axis[direction-4]*12)
        assert get(ship+0xb8)==0 and get(ship+0xc0)==-1
print("Normal 50 ms tick, 256 heading pairs and 32 cell traversals OK")

# Isolated non-campaign scan. Player type 2, computer type 1.
players, second = 0x260000, 0x270000
put(world+0x1c,players)
put(world+0x44b02,0)
put(world,ship)
for unit, following in [(ship,target),(target,second),(second,0)]:
    cpu.mem_write(unit,bytes(0x230))
    put(unit+0x226,following)
    put(unit+0x4c,30,30)
put(ship+0x7c,10)

def opponents(player, kind):
    for owner, role in enumerate([2,1] if player else [1,2]):
        cpu.mem_write(players+0xc86+29*owner,bytes([role]))
    put(ship+0xc,0,4 if kind==53 else 0,kind)
    put(ship+0x198,280 if kind==53 else 180)
    for unit in (target,second):
        put(unit+0xc,1,0,33)

def scan(x,y,preferred=0):
    put(ship,0,preferred)
    put(target+0x24,x,0)
    put(second+0x24,y,0)
    put(stack,0x320000)
    run(0x1c2a1,0x320000,eax=world,edx=ship)
    return get(ship),get(ship+4)

opponents(True,33)
assert scan(100,180)==scan(180,100)==(second,0)
assert scan(100,180,target)==(target,target)
assert scan(201,250)==(0,0)
opponents(False,53)
assert scan(180,100)==(target,target)
put(second+0x4c,10)
assert scan(100,180)==(second,second)
assert scan(301,450)==(0,0)
put(ship+0x7c,9)
assert scan(100,180)==(0,0)
put(ship+0x7c,10)
opponents(False,33)
assert scan(220,350)==(0,target)
assert scan(601,650)==(0,0)
assert scan(600,650)==(0,target)
print("Player priority, computer shield priority, pursuit and cooldown OK")

# CD 0x1CB42, campaign-only scan. Class 3 drops a distant Scrambler
# but gets a second chance to shoot at close range at 0x1D572.
put(world+0x44b02,1)
cpu.mem_write(players+0xc86+29*2,b'\x01')
put(ship+0xc,2,0,33)
assert scan(100,180)==(second,second)
assert scan(600,650)==(0,target) and scan(601,650)==(0,0)
# Campaign raiders: run the weapon dispatch through acquisition, then
# stop at the ready-to-fire branch before any projectile allocation.
def raid_contacts():
    saved=[(u,bytes(cpu.mem_read(u,0x230))) for u in (ship,target,second,impact)]
    put(impact+4,target)
    for kind,fire in [(14,0xe49c),(15,0xe5e2)]:
        put(ship+0x10,0,kind)
        reach=rows[kind*7][10]+400+33
        put(ship+0x198,rows[kind*7][10])
        put(ship+0x215,1)
        put(target+0x10,6,58)
        put(second+0x10,0,33)
        # Class 6: the scan point is 11 left and 4 down from sprite centre.
        for dx,dy,other,expected in [(reach+7,0,900,target),(reach+10,0,900,target),
                                     (reach+11,0,900,0),(11-reach,0,900,0),
                                     (0,reach-4,900,0),(410,0,405,target),
                                     (411,0,400,target),(412,0,400,second)]:
            put(ship,0,0)
            put(target+0x24,dx,dy+23)
            put(second+0x24,0,-other)
            put(stack,0x320000)
            run(0x1c2a1,0x320000,eax=world,edx=ship)
            assert (get(ship),get(ship+4))==(0,expected),(kind,dx,dy,get(ship+4))
        put(target+0x24,180,23)
        put(second+0x24,0,-96)
        put(target+0x4c,10)
        put(second+0x4c,30)
        put(ship,0,second)
        run(0x120c8,0xceed,esi=ship,edi=world)
        assert get(ship)==get(ship+4)==target
        # A raid order changes pursuit. The next valid lock restores it,
        # even while charging and even if another shield is now weaker.
        put(ship+4,second)
        put(second+0x4c,5)
        put(ship+0x7c,9)
        run(0x120c8,0xceed,esi=ship,edi=world)
        assert get(ship)==get(ship+4)==target
        put(ship+0x7c,10)
        run(0x120c8,fire,esi=ship,edi=world)
        run(0x16076,0x16186,edi=world,esi=ship,ebp=impact)
        assert get(ship)==get(ship+4)==0 and get(ship+0x178)==1
        run(0x120c8,0xceed,esi=ship,edi=world)
        assert get(ship)==get(ship+4)==second
        run(0x120c8,fire,esi=ship,edi=world)
    # Both attackers see the same tower and escort. Only Spreadfire is hit.
    wing=ship+0x1000
    cpu.mem_write(wing,bytes(cpu.mem_read(ship,0x230)))
    put(ship+0x226,wing)
    put(wing+0x24,0,72)
    put(target+0x10,4,53)
    put(target+0x24,168,36)
    put(target+0x4c,10)
    put(second+0x24,96,36)
    put(second+0x4c,30)
    for u,kind in [(ship,14),(wing,15)]:
        put(u,0,0)
        put(u+0x14,kind)
        put(u+0x198,rows[kind*7][10])
        run(0x120c8,0xceed,esi=u,edi=world)
        assert get(u)==get(u+4)==target
    put(second+0x4c,5)
    run(0x16076,0x16186,edi=world,esi=ship,ebp=impact)
    run(0x120c8,0xceed,esi=ship,edi=world)
    run(0x120c8,0xe5e2,esi=wing,edi=world)
    assert get(ship)==get(ship+4)==second and get(wing)==get(wing+4)==target
    cpu.mem_write(wing,bytes(0x230))
    for u,record in saved: cpu.mem_write(u,record)
    print("CD campaign: Spreadfire and Rifleman pursuit, lock, hit and reacquisition OK")

raid_contacts()

for enemy,cls in [(33,0),(40,2),(42,3),(53,4),(56,5),(66,6)]:
    put(ship+0x10,cls,enemy)
    for victim in [10,32]:
        put(target+0x14,victim)
        fire = (cls,victim) not in [(0,32),(4,10)]
        chase = fire and not (cls==3 and victim==10) and cls!=4 and enemy!=66
        assert scan(100,850)==((target,target) if fire else (0,0))
        assert scan(400,850)==(0,target if chase else 0)
put(world+0x44b02,0)
cpu.mem_write(players+0xc86+29*2,b'\x00')
print("CD campaign: shield priority, pursuit limits and class exceptions OK")

# The impact branch only requests a scan for a computer-controlled scout.
cpu.ctl_remove_cache(0x16056,0x163bf)
put(impact+4,target)
for player, kind, expected in [(True,33,0),(False,53,0),(False,33,1)]:
    opponents(player,kind)
    put(ship,second,second)
    put(ship+0x178,0)
    run(0x16076,0x16186,edi=world,esi=ship,ebp=impact)
    assert get(ship+0x178)==expected
    assert get(ship)==get(ship+4)==(0 if expected else second)

# Moving target refresh requires a difference of two cells and a random gate.
put(ship+4,target)
for draw, delta, expected in [(1,2,0),(0,1,0),(30,2,2)]:
    put(ship+0x3c,0,0)
    put(target+0x2c,delta,0)
    run(0xae6d,0xaf2e,esi=ship,edi=world)
    assert get(ship+0x3c)==expected
print("Damage response and pursuit refresh OK")

# BASIC loader 0x28B75 stores column 39 as the per-unit order at +0xE8.
# 0x1AE91 dispatches only orders 0..4, including the rally order 1.
basic = [list(map(int, line.split())) for line in (CD/'DATA/BASIC.TXT').read_text().splitlines()]
units = [line for line in basic if len(line)==42 and line[0]!=0]
assert units and all(line[38]==-1 for line in units)
begins = [i+1 for i,line in enumerate(basic) if line==[-100000]][:4]
assert len(begins)==4
for slot, start in enumerate(begins):
    program = world+0x5c467+slot*10000
    put(program,*basic[start])
    put(world+0x7b2c,slot)
    pc = world+0x660a7+4*slot
    put(pc,0)
    put(stack+0x2c,0)
    # No units in the list. Read a command and execute one dispatch.
    put(world,0)
    run(0x1b8f7,0x1b8c4,edi=world,edx=0)
    assert get(pc)==0 and get(stack+8)==-1
assert all(get(0xca6c+k*4)==0xceed for k in (63,64))
print("BASIC: no initial patrol orders, all four scripts jump to row zero")

put(world,ship)
for kind, category in [(14,0),(15,0),(18,2),(20,3),(21,3),(31,3),(32,3)]:
    opponents(False,kind)
    put(ship+0x10,category)
    put(ship+0x7c,10)
    radius = next(line[18] for line in units if line[1]==kind)
    put(ship+0x198,radius)
    # Carrier centre is 23 pixels farther right. Droids are 11 pixels left.
    offset = {0:0,2:23,3:-11}[category]
    limit = radius+421+offset
    assert scan(limit-1,limit+50)==(0,target),kind
    assert scan(limit,limit+50)==(0,0),kind
    put(ship,second,second)
    run(0x16076,0x16186,edi=world,esi=ship,ebp=impact)
    assert get(ship)==get(ship+4)==0 and get(ship+0x168)==10
print("Nomad and Trium mobile scan boundaries and hit response OK")

# Execute the actual click dispatch until the order is queued or rejected.
# Keep the world pointer and the interface globals local to this probe.
def check_placement():
    saved={addr:get(addr) for addr in (0x13d9c,0x992cc,0x992d0,0x99300,0x99304,0xce8ac,0xce8b0)}
    view=0x340000
    put(0x13d9c,view)
    put(0xce8ac,3)
    put(0x99300,135+5*24+12,25+5*24+12)
    for slot,queue,dx,dy,w,h in [(9,0x2d783,0,0,2,2),(8,0x2d41d,0,1,2,4),
                                (10,0x2d4a5,0,0,2,2),(11,0x2d52c,0,1,2,4),
                                (14,0x2d5b0,-1,1,4,4),(0,0x2d39a,-2,2,6,6)]:
        put(0xce8b0,slot)
        for col,row in [(50,50),(120,14),(140,100)]:
            put(0x992cc,col-5,row-5)
            run(0x2d6a6,queue)
            assert (get(stack-12),get(stack-8))==(col+dx,row+dy)
        # One dark or occupied tile, including the ring just outside.
        for i in range(-1,w+1):
            for j in range(-1,h+1):
                cell=(col+dx+i)*120+row+dy-j
                for address in (view+0x30708+cell,view+0x1db09+2*cell):
                    cpu.mem_write(address,b'\x01')
                    run(0x2d6a6,0x2d295 if 0<=i<w and 0<=j<h else queue)
                    cpu.mem_write(address,b'\x00')
    for addr,value in saved.items():
        put(addr,value)
    print("CD placement: occupancy and fog inside a supplied viewport OK")

check_placement()

# Execute the actual occupancy query before the factory probe replaces it.
nav_view, planner = 0x280000, 0x290000
saved_view=get(world+8)
put(world+8,nav_view)
occupancy=nav_view+0x30708
put(planner,ship)
# 0x217A3 and 0x217E2 save/restore goal tiles via the planner view.
# This must alias the occupancy grid used by world+8.
put(planner+0x16f8,nav_view,world)
def nav_cell(dx,dy):
    return occupancy+120*(50+dx)+50+dy

def local_move(cls,dx,dy):
    put(ship+0x10,cls)
    put(ship+0x2c,50,50,50+dx,50+dy,50+dx,50+dy,-1,-1)
    run(0xb332,0xb6b1,esi=ship,edi=world)
    return get(ship+0xc0)

for cls,(width,height) in enumerate([(2,2),(2,2),(4,2),(1,1)]):
    put(ship+0x10,cls)
    cpu.mem_write(occupancy,bytes(19200))
    for dx in range(-1,5):
        for dy in range(-2,2):
            cpu.mem_write(nav_cell(dx,dy),bytes([1]))
            put(stack,0x320000)
            run(0xc278,0x320000,eax=world,edx=cls,ebx=50,ecx=50)
            overlaps=0<=dx<width and -height<dy<=0
            assert cpu.reg_read(x.UC_X86_REG_EAX)==int(not overlaps)
            cpu.mem_write(nav_cell(dx,dy),bytes(1))
    # Neither straight step fits. Both line check and step allow SE.
    for dx,dy in [(width,1-height),(0,1)]:
        cpu.mem_write(nav_cell(dx,dy),bytes([1]))
    assert local_move(cls,1,1)==6
    put(stack,0x320000,51)
    run(0x210fc,0x320000,eax=planner,edx=50,ebx=50,ecx=51)
    assert cpu.reg_read(x.UC_X86_REG_EAX)==1
    cpu.mem_write(occupancy,bytes(19200))
    cpu.mem_write(nav_cell(width,1),bytes([1]))
    assert local_move(cls,1,1)==(-1 if cls==3 else 8)
    assert local_move(cls,5,5)==8
    cpu.mem_write(nav_cell(0,1),bytes([1]))
    assert local_move(cls,5,5)==4
    cpu.mem_write(nav_cell(width,0),bytes([1]))
    assert local_move(cls,5,5)==-1

# Two 2x2 Explorer hulls. Test a straight step east, then the two
# alternatives, with the target three and two cells from the attacker.
for gap,expected in [(3,4),(2,-1)]:
    cpu.mem_write(occupancy,bytes(19200))
    for dx in (gap,gap+1):
        for dy in (-1,0):
            cpu.mem_write(nav_cell(dx,dy),b'\x01')
    put(ship+4,target)
    cpu.mem_write(ship+0x221,bytes(1))
    assert local_move(0,gap,0)==expected
print("CD close attack: 72 px allows an eastward step, 48 px blocks all three forward steps")

# Observe the line walker without replacing the occupancy check.
walk=[]
def trace_cell(machine,addr,size,_):
    walk.append((machine.reg_read(x.UC_X86_REG_EBX)-50,machine.reg_read(x.UC_X86_REG_ECX)-50))
trace=cpu.hook_add(UC_HOOK_CODE,trace_cell,begin=0xc278,end=0xc278)
cpu.ctl_remove_cache(0xc278,0xc43a)
cpu.mem_write(occupancy,bytes(19200))
put(ship+0x10,0)
put(stack,0x320000,52)
run(0x210fc,0x320000,eax=planner,edx=50,ebx=50,ecx=56)
assert walk==[(0,0),(1,1),(2,2),(3,2),(4,2),(5,2),(6,2)]
cpu.hook_del(trace)
put(ship+4,0)
put(ship+0x3c,55,55)
cpu.mem_write(ship+0x221,bytes([1]))
for wait in (13,14,15,78,79,80,98,99):
    put(ship+0x16c,wait)
    put(ship+0xc0,-1)
    # Stop at the retry branch, before the next path search.
    run(0xb6b1,0xb88e if wait in (14,79) else 0xbbae,esi=ship,edi=world)
    assert get(ship+0x16c)==(wait+1)%100
    assert get(ship+0x3c)==(50 if wait==99 else 55)
# Replan after the first failed steps, treating the oncoming hull as parked.
# Isolate BASIC terrain from the group scheduler and movable obstacles.
basic=json.loads((ROOT/'game/assets/data/basic.json').read_text())
rocks=set(map(tuple,basic['blocked']))
def hull_cells(i,j):
    return {(i+dx,j-dy) for dx in range(2) for dy in range(2)}

def explorer_path(start,goal,obstacles):
    grid=bytearray(19200)
    for i,j in rocks|obstacles:
        grid[i*120+j]=1
    cpu.mem_write(occupancy,bytes(grid))
    cpu.mem_write(ship,bytes(0x230))
    put(ship+0x14,33)
    put(ship+0x2c,*start,*goal,*goal,-1,-1)
    put(stack,0x320000)
    run(0x20622,0x320000,limit=5000000,eax=planner)
    count=get(ship+0xf8)
    assert 0<count<=50
    return list(struct.iter_unpack('BB',cpu.mem_read(ship+0xfc,count*2)))

assert explorer_path((29,15),(57,23),set())==[(29,15),(50,26),(52,25),(57,23),(57,23)]
for start,other,goal,bend in [
        ((31,16),(33,16),(39,16),[(31,17),(34,18)]),
        ((33,16),(31,16),(25,16),[(33,15),(30,14)]),
        ((32,14),(32,16),(32,22),[(31,14),(30,17)]),
        ((32,16),(32,14),(32,8),[(33,16),(34,13)])]:
    assert explorer_path(start,goal,hull_cells(*other))==[start,*bend,goal,goal]

# All three friendly towers removed. Check the four approaches separately,
# then test the firing boundary against the pack with the CD range routine.
packs=hull_cells(65,21)|hull_cells(64,23)
for start in [(29,15),(29,17),(29,19),(24,14)]:
    path=explorer_path(start,(65,21),packs)
    assert path==[start,(50,26),(52,25),(65,21),(65,21)]
put(ship,target)
put(ship+0x198,rows[33*7][10])
put(target+0x10,0,44)
put(target+0x24,65*24,21*24)
for col in (56,57):
    for row in (21,23,25,27):
        put(ship+0x24,col*24,row*24)
        put(stack,0x320000)
        run(0x1c1fa,0x320000,eax=world,edx=ship)
        assert cpu.reg_read(x.UC_X86_REG_EAX)==int(col==57)
print("CD BASIC: wall, right-hand detours on both axes and four pack approaches OK")

put(world+8,saved_view)
print("CD routes: four footprints, diagonal line and step, detours and retry thresholds OK")

# Probe retreat and defensive construction with a fresh occupancy grid.
saved_records=bytes(cpu.mem_read(world,stack-world+256))
saved_draw=draw
saved_cpu=cpu.context_save()
# CAMP fields 36..40, including the zero-based rank.
old_head=get(0x13d98)
numbers=iter([10,3,-4,40,41])
run(0x28b5d,0x28b99,esi=world)
put(0x13d98,ship)
run(0x28e34,0x28e80)
assert get(ship+0x18c)==3
put(0x13d98,old_head)
put(world+0x1c,players)
put(world+8,nav_view)
cpu.mem_write(nav_view+0x30708,bytes(19200))
for owner,role in enumerate([2,2,1,1]):
    cpu.mem_write(players+0xc86+29*owner,bytes([role]))
for obj in (ship,target,second):
    cpu.mem_write(obj,bytes(0x230))
put(world,ship)
put(ship+0xc,2,1,6)
put(ship+0x226,target)
put(world+0x7f56+2*52,ship)
put(ship+0x24,100,200)
put(target+0xc,0,0,33)
put(target+0x24,400,200)
put(target+0x2c,20,20)
put(ship+0x7c,10)
run(0xdab7,0xdbf0,esi=ship,edi=world)
put(target+0x24,399)
put(ship+0x7c,9)
run(0xdab7,0xdbf0,esi=ship,edi=world)
put(ship+0x7c,10)
for index,draw in enumerate((2,3,4,6,7,8),1):
    put(stack,0x320000)
    run(0xdab7,0xdbd3,esi=ship,edi=world)
    assert (cpu.reg_read(x.UC_X86_REG_EBX),cpu.reg_read(x.UC_X86_REG_ECX),get(stack-8),get(ship+0x1f4))==(50+draw%4,20+draw%5,20+draw%5,index)
    run(0xdbd8,0xdbf0,esi=ship,edi=world,ebp=draw%4)
    assert get(ship+0x7c)==-250
    put(ship+0x7c,10)
run(0xdab7,0xdbf0,esi=ship,edi=world)
for kind,rank in [(33,2),(33,3),(33,6),(2,3),(6,3),(14,3),(21,3)]:
    put(ship+0xc,2,0,kind)
    put(ship+0xec,12,14)
    put(ship+0x7c,9)
    put(ship+0x18c,rank)
    put(ship,target,target)
    put(ship+0x208,0)
    run(0xcdb2,0xce86,esi=ship,edi=world)
    assert get(ship+0x208)==int(kind==33 and rank>=3)
    if get(ship+0x208):
        assert (get(ship+0x34),get(ship+0x38),get(ship))==(12,14,0)
    put(ship+0x7c,10)
    run(0xcdb2,0xce86,esi=ship,edi=world)
    assert get(ship+0x208)==0
# A base hit does not change the following guard's orders.
put(ship+0xc,2,8,70)
put(ship+0x226,second)
put(second+0xc,2,0,33)
put(second+0x34,42,45)
before=cpu.mem_read(second,0x230)
put(impact+4,target)
run(0x16076,0x16186,edi=world,esi=ship,ebp=impact)
assert cpu.mem_read(second,0x230)==before
put(ship+0xc,2,1,6)
put(impact+4,0)
put(ship+0x34,20,20)
run(0x16076,0x16186,edi=world,esi=ship,ebp=impact)
assert (get(ship+0x34),get(ship+0x38))==(12,14)
put(impact+4,target)
cpu.ctl_remove_cache(0xd931,0xdbf0)
# CD computer flagship selects from home, then launches from its current hull.
saved_clock=get(0xfe08)
put(world+0xc,0x250000)
put(0x250000,impact)
put(nav_view+0x20,0,0)
put(ship+0xec,10,10)
put(ship+0x2c,15,11)
put(impact,0,0,112)
put(impact+0x10,375+120,265+25)
put(impact+0x3c,second)
put(second,0,0,117)
put(second+0x10,375-120,265-25)
put(second+0x3c,0)
for tick,draw,expected in [(5000,0,False),(5001,0,True),(5001,1,False),(54999,200,True),(55000,0,False)]:
    put(0xfe08,tick)
    put(ship+0x3c,15,11)
    put(ship+0x164,0)
    run(0xd931,0xdab7,esi=ship,edi=world)
    assert (get(ship+0x3c),get(ship+0x40),get(ship+0x164))==((5,8,1) if expected else (15,11,0))
put(second,ship)
put(ship+0x164,0)
put(0xfe08,5001)
put(ship+0x3c,15,11)
run(0xd931,0xdab7,esi=ship,edi=world)
assert (get(ship+0x3c),get(ship+0x40),get(ship+0x164))==(15,11,1)
put(0xfe08,saved_clock)
put(ship+0x24,375,265)
put(ship+0x7c,10)
put(ship+0xac,7)
put(ship+0x194,-50,150)
put(world+0x44b02,0)
run(0xdbf0,0xdd3a,esi=ship,edi=world)
assert get(ship+0x7c)==-50 and get(stack-32)==495 and get(stack-28)==290
put(world,ship)
funds=world+0x7ffa+2*24
put(funds,0,0,0,0,0,9)
run(0x15c10,0x15a84,edi=world,ebp=world,eax=impact)
assert get(funds)==2
run(0x16b26,0x16b69,edi=world,ebp=2,edx=1)
assert struct.unpack('<6i',cpu.mem_read(funds,24))==(50,50,50,50,50,9)
print("CD enemy harvest: clock, home, tie, reservation, launch, credit and refill OK")
cpu.mem_write(world,saved_records)
draw=saved_draw
cpu.context_restore(saved_cpu)
print("CD defence: return orders, tower placement, cooldown and lifetime limit OK")

# Player production (0x2F00D). Stop just before queueing the order.
# A parked Explorer blocks the first two overlapping candidate positions.
put(world+8,nav_view)
put(ship+0x2c,50,50)
for model in (33,40):
    for blocked,expected in [(False,(52,44)),(True,(54,44))]:
        cpu.mem_write(occupancy,bytes(19200))
        if blocked:
            for dx in (2,3): cpu.mem_write(nav_cell(dx,-7),bytes([1,1]))
        run(0x12276,0x12d4a,eax=world,edx=ship,ebx=model,ecx=0)
        sp=cpu.reg_read(x.UC_X86_REG_ESP)
        assert (get(sp),get(sp+4))==expected
    cpu.mem_write(occupancy,bytes([1])*19200)
    run(0x12276,0x12d51,eax=world,edx=ship,ebx=model,ecx=0)
cpu.mem_write(occupancy,bytes(19200))
put(world+8,saved_view)
print("CD player base: north exit, occupied exit and blocked perimeter OK")

# Stub only the map occupancy query. Record the full clockwise search on failure.
cells=[]
def probe_cell(machine,addr,size,_):
    cells.append((cpu.reg_read(x.UC_X86_REG_EBX),cpu.reg_read(x.UC_X86_REG_ECX)))
    sp=cpu.reg_read(x.UC_X86_REG_ESP)
    cpu.reg_write(x.UC_X86_REG_EAX,0)
    cpu.reg_write(x.UC_X86_REG_EIP,get(sp))
    cpu.reg_write(x.UC_X86_REG_ESP,sp+4)
cpu.hook_add(UC_HOOK_CODE,probe_cell,begin=0xc278,end=0xc278)
put(ship+0x2c,50,50)
put(stack,0x320000,second+4)
run(0x12d62,0x320000,eax=world,edx=ship,ebx=20,ecx=second)
assert [(a-50,b-50) for a,b in cells]==[
    (0,-4),(1,-4),(2,-4),(2,-3),(2,-2),(2,-1),(2,0),(2,1),
    (1,1),(0,1),(-1,1),(-1,0),(-1,-1),(-1,-2),(-1,-3),(-1,-4)]
assert cpu.reg_read(x.UC_X86_REG_EAX)==0
print("Droid release: all 16 adjacent cells checked in CD order")

for model,left in [(14,-2),(40,-4)]:
    cells.clear()
    put(stack,0x320000,second+4)
    run(0x12d62,0x320000,eax=world,edx=ship,ebx=model,ecx=second)
    expected=([(i,-6) for i in range(2,6)]+[(6,i) for i in range(-6,2)]
              +[(i,2) for i in range(6,left,-1)]+[(left,i) for i in range(2,-6,-1)]
              +[(i,-6) for i in range(left,2)])
    ai_cells=cells.copy()
    cells.clear()
    run(0x12276,0x12d51,eax=world,edx=ship,ebx=model,ecx=0)
    assert cells==ai_cells
    # Standard hull repeats two previously blocked cells at the end.
    assert [(a-50,b-50) for a,b in cells]==expected[:32]+([(-2,2),(-2,1)] if model==14 else [])

# Command 6, destruction and shuttle delivery in BASIC. Intercept only
# creation of the map pickups, then feed their IDs to the delivery switch.
pickups=[]
def log_pickup(machine,addr,size,_):
    pickups.append(machine.reg_read(x.UC_X86_REG_EDX))
    sp=machine.reg_read(x.UC_X86_REG_ESP)
    machine.reg_write(x.UC_X86_REG_EIP,get(sp))
    machine.reg_write(x.UC_X86_REG_ESP,sp+4)

cpu.hook_add(UC_HOOK_CODE,log_pickup,begin=0x1f3df,end=0x1f3df)
put(world,ship,ship,0x240000)
put(world+0x44b02,0)
put(ship+0xdc,42)
put(ship+0xe8,-1)
put(ship+0x226,0)
put(stack+0x1c,impact)
put(impact,6,42)
draw=7

def salvage(kind,owner,demolish=False):
    pickups.clear()
    run(0x6e11,0x6e52,esi=world,ebp=owner,ebx=kind,edi=kind)
    put(ship+0x14,kind)
    put(ship+0x21d,-1 if demolish else 3-owner)
    put(ship+0x64,0)  # isolate the wreck from Bomb Droid's secondary blast
    put(world+0x7ffa,0,0,0,0,0)
    if demolish:
        put(ship+0x4c,100)
        run(0x182ab,0x173ac,ebp=world)
        assert get(ship+0x4c)==-100
    else:
        put(ship+0x4c,0)
    run(0x143ed,0x14e02,edi=world,ebp=ship)
    assert bytes(cpu.mem_read(world+0x7ffa,20))==bytes(20)
    # Use player zero's shuttle to collect even a hostile wreck.
    put(ship+0xc,0)
    for code in pickups:
        put(impact+8,code)
        run(0x15c10,0x15a84,edi=world,ebp=world,eax=impact)
    return struct.unpack('<5i',cpu.mem_read(world+0x7ffa,20))

for kind in range(50,74):
    race=(kind-50)%4
    amounts=salvage(kind,0,True)
    assert pickups==[112,(106,100,109,103)[race]],(kind,pickups)
    assert amounts==(2,*(int(i==race) for i in range(4))),(kind,amounts)
    for owner in (0,2,3):
        assert salvage(kind,owner)==amounts
for kind in range(44):
    slot=kind%11
    if slot==8: continue  # unused
    expected=(2,*(int(i==kind//11) for i in range(4)))
    if slot==6: expected=(10,15,15,15,15)
    if slot in (9,10): expected=(0,)*5
    for owner in (0,2,3):
        assert salvage(kind,owner)==expected,(kind,owner,pickups)
print('CD demolition and combat: 24 structures and 40 ships, owners 0/2/3, credit only on delivery')

# Stationary turret (class 4). The RNG stub returns the same draw twice.
# 100 passes the %100 check and selects sector 4 via %16.
put(ship+0x10,4)
for draw in range(1,201):
    put(ship,0)
    put(ship+0x84,3,3)
    run(0xbcc3,0xbd99,esi=ship)
    assert get(ship+0x84)==3
    assert get(ship+0x88)==(draw%16 if draw%100==0 else 3)
draw=100
for locked,current,goal,after in [(target,3,3,3),(0,15,0,0),(0,0,14,15)]:
    put(ship,locked)
    put(ship+0x84,current,goal)
    run(0xbcc3,0xbd99,esi=ship)
    assert (get(ship+0x84),get(ship+0x88))==(after,goal)
print("Idle turret: 1/100 roll when aligned and untargeted, no reroll on the turning tick")

# Class 5 stations advance their own frame after drawing the mirrored halves.
for kind,count in [(54,8),(55,3),(56,3),(57,3)]:
    put(ship+0x14,kind)
    put(ship+0xac,0)
    for tick in range(1,2*count+1):
        run(0x8c97,0x8afd,esi=ship)
        assert get(ship+0xac)==tick%count
print("CD station animation: Teleportal 8 frames, Bomb/Omni-Fighter/Target 3 each")

# Supply the allocated record and omit placement. Execute both production
# bursts, intercepting only the final request to allocate each particle.
def skip_creation_service(machine, addr, size, _):
    sp = machine.reg_read(x.UC_X86_REG_ESP)
    machine.reg_write(x.UC_X86_REG_EIP, get(sp))
    machine.reg_write(x.UC_X86_REG_ESP, sp + (8 if addr == 0xc4a4 else 4))

for addr in (0x6bc3, 0xc4a4):
    cpu.hook_add(UC_HOOK_CODE, skip_creation_service, begin=addr, end=addr)

# The carrier deck setup writes to the most recently created effect.
put(world+0xc, 0x270000)
put(0x270004, 0x280000)

def build_bay(kind, owner, current, loading=0):
    requests.clear()
    request_args.clear()
    cpu.mem_write(target, bytes(0x22a))
    put(world+4, target)
    put(world+0x7f56, ship)
    put(world+0x7f56+2*0x34, impact)
    put(ship+0xac, current, 0, 0)
    put(impact+0xb4, 0)
    put(stack+4, 12, loading)
    run(0x6de8, 0x7d4f, eax=world, edx=owner, ebx=kind, ecx=15)
    if loading:
        assert not requests
    else:
        dx,dy=[(12,-12),(12,-12),(36,-12),(0,0),(12,-12),(12,-12),
               (12,-36),(36,-36),(60,-60)][get(target+0x10)]
        sx,sy=get(target+0x24)+dx,get(target+0x28)+dy
        step=draw%120-60
        step+=35 if step>0 else -35
        assert requests==[83+draw%6]*24,(kind,requests)
        assert request_args==[(sx,sy,sx+step,sy+step,2+draw%4,0,0,0,0,0)]*24,(kind,request_args[:1])
    assert get(ship+0xac)==current
    assert (get(ship+0xb4),get(impact+0xb4))==((15,0) if owner==0 else (0,15))

def bay_step():
    run(0x89bf, 0x8a05, esi=ship)
    return get(ship+0xac)

for draw in (0,1,2,3,4,5,60,61,119):
    build_bay(33,0,0)
build_bay(33,0,0,loading=1)
for kind in (0,33,34,35,36,37,38,40,42,43,53,54,57,58,61,65,68,69,70,73):
    for owner in (0,2):
        build_bay(kind,owner,0)
build_bay(33,0,0)
assert [bay_step() for _ in range(30)]==list(range(1,16))+list(range(14,-1,-1))
build_bay(53,0,9)
assert [bay_step() for _ in range(7)]==[10,11,12,13,14,15,14]
print("CD production: 20 types, 24 construction particles each, owners 0/2, bay opens to 15 and closes in 30 ticks")

# Pack 44: intercept only the blit. Tag the 16 sprite pointers with their
# indices to check the frame actually submitted, including odd start phases.
frames=[]
def record_pack(machine, addr, size, _):
    sp=machine.reg_read(x.UC_X86_REG_ESP)
    frames.append(get(sp+4))
    machine.reg_write(x.UC_X86_REG_EIP,get(sp))
    machine.reg_write(x.UC_X86_REG_ESP,sp+4)

cpu.hook_add(UC_HOOK_CODE,record_pack,begin=0x3ca1a,end=0x3ca1a)
put(world+0x449d6,*range(16))
put(0x13d98,ship)
put(ship+0x14,44)
for draw in range(16):
    run(0x289b5,0x289d9)
    frames.clear()
    for _ in range(24):
        run(0x880a,0x8afd,esi=ship,ebp=world)
    assert frames==(list(range(draw,16,2))+list(range(0,16,2))*3)[:24]

# Resource effects 100..112 use a per-instance divisor, 117 advances every tick.
put(world+0xc,0x270000)
put(stack+4,stack+64,stack+68)
for kind,period in [(117,1)]+[(k,p) for k in range(100,113) for p in (1,2)]:
    put(impact+8,kind)
    put(impact+0x20,0)
    put(impact+0x34,period)
    for tick in range(1,33):
        put(0xfe08,tick)
        run(0x1f73a,0x1f7d4,eax=world,edx=impact,ebx=stack+56,ecx=stack+60)
        assert get(impact+0x20)==(tick//period)%(8 if 106<=kind<=111 else 16)
print("CD pack and resource cycles: 100..112 and 117 OK")

# Tech Repair dispatch and the shared station order. Stop at creation to
# inspect the actual arguments (x, y, target, speed, headings, divisors).
assert get(0xca6c+4*34)==0xfc5b
put(ship,target)
put(ship+0x24,100,200)
put(ship+0x7c,10)
put(ship+0x84,4)
put(ship+0x1e4,17)
put(target+0x10,1)
put(target+0x24,184,212)
put(target+0x64,1,10)
put(world+0x10,world)
put(ship+0x10,1)
run(0xfc5b,0xfd00,esi=ship,edi=world)
assert [get(stack+i*4-40) for i in range(10)]==[112,180,0,0,3,4,4,3,3,target]
for kind in (115,116,117):
    put(world+8,0x240000)
    put(0x240000+0x20,0,0)
    put(stack+0x1c,0x250000)
    put(stack+0x14,0)
    put(0x250000+4,0,240,200)
    put(world+0x7f46,ship)
    put(ship+0x1e4,kind)
    run(0x17fc8,0x18024,ebp=world,esi=0)
    assert [get(stack+i*4-40) for i in range(10)]==[146,130,217,223,3,0,0,3,3,0]
    assert cpu.reg_read(x.UC_X86_REG_EBX)==kind
    put(impact,0)
    put(impact+0x1c,kind,1)
    put(impact+0x28,0,0,140,0,3,0,0,0,3,3)
    put(impact+0x78,0)
    for tick in range(1,80):
        draw=tick%5
        put(stack,0x320000)
        run(0x1e8bd,0x320000,eax=world,edx=impact)
        if get(impact+0x78): break
    assert (tick,get(impact+0x28),get(impact+0x2c))==(15,135,-3)
print("Tech Repair, Torpedo, Matrix and Controller: launch parameters and station trajectories OK")

# Dispatch for all projectile types used by the current mission and duel.
effects={0:10,1:0,2:1,3:2,4:27,5:3,6:10,7:7,8:8,9:8,10:10,11:13,12:14,13:15,14:16,15:26,16:10,17:20,18:28,19:21,20:22,21:4,22:5,23:6,
         24:10,25:11,26:12,27:17,28:18,29:19,30:23,31:24,32:25,34:2,35:8,36:16,
         37:21,38:42,114:84,115:85,116:86,117:87}
for kind,effect in effects.items():
    put(impact+0x1c,kind)
    put(impact+0x74,0)
    put(impact+0x3c,11)
    put(impact+0x58,0)
    put(stack+4,stack+64,stack+68,stack+72)
    for tick in range(1,20):
        run(0x1de12,0x1e100,eax=world,edx=impact,ebx=stack+56,ecx=stack+60)
        frame=11
        if kind in (1,7,11,17,22,31): frame=tick%3
        if kind in (15,28): frame=tick if tick<16 else 13+(tick-13)%3
        if kind in (4,29,34): frame=tick%16
        assert get(impact+0x74)==frame,(kind,tick)
        assert get(stack+56)==(46 if kind>=114 else 23)
    pickups.clear()
    run(0x16833,0x16a12,edi=world,ebp=impact)
    assert pickups==[effect],(kind,pickups)
print("CD projectile frames and impact effects OK")


# CD 0x1DEAC: advance before drawing, retire after frame 15.
for kind in range(83,89):
    put(impact+0x1c,kind)
    put(impact+0x74,0,0)
    for tick in range(1,17):
        run(0x1de12,0x1e100,eax=world,edx=impact,ebx=stack+56,ecx=stack+60)
        assert (get(impact+0x74),get(impact+0x78))==(min(tick,15),int(tick>15))
print("CD production: particle models 83..88, frames 1..15 OK")

# CD BASIC: the last project enables only the following faction's base.
put(world+8,0x240000)
put(0x240000+0x35614,0)
for kind in range(58,62):
    put(ship+0xc,0)
    put(ship+0x14,kind)
    addr=world+0x805a+64*((kind-57)%4)
    counter=world+0x7a7c+4*kind
    put(addr,0)
    put(counter,1)
    run(0x11ef8,0x11f92,edi=world,esi=ship)
    assert get(addr)==1 and get(counter)==0
    put(counter,2)
    run(0x11ea3,0x11ee9,edi=world,esi=ship)
    assert get(counter)==0
    cpu.mem_write(world+0x805a,bytes(256))
    build_bay(kind+12,0,0)
    assert [i for i in range(64) if get(world+0x805a+4*i)]==[16*(kind-58)+i for i in (0,1,8,9)]
print("CD production: four treaties, skip known bases, four starting panels OK")

# 0x2BD93 obtains a BIOS tick through 0x3694D -> 0x50980.
# Supply only INT 1Ah, retaining both halves of the tick and both divisions.
def bios_clock(machine,interrupt,_):
    assert interrupt==0x1a and machine.reg_read(x.UC_X86_REG_AH)==0
    machine.reg_write(x.UC_X86_REG_CX,ticks>>16)
    machine.reg_write(x.UC_X86_REG_DX,ticks&0xffff)

clock_hook=cpu.hook_add(UC_HOOK_INTR,bios_clock)
previous_draw=draw
for ticks in range(70000,70007):
    for draw in range(10):
        run(0x2bd93,0x2bdac if ticks%7==0 else 0x2bdf2)
        if ticks%7==0:
            offset=0x88000+cpu.reg_read(x.UC_X86_REG_EAX)
            assert exe[offset:offset+10]==f'talk{1+draw%5}.smk'.encode()+bytes(1)
cpu.hook_del(clock_hook)
cpu.ctl_remove_cache(0x3694d,0x36959)
draw=previous_draw
print("CD startup: BIOS tick gate and all five TALK choices OK")

# CD radio dispatch. Intercept the clock and mixer, keeping the game's
# first selected object, faction lookup, modulo and shared counter intact.
radio = []
def record_radio(machine, addr, size, data):
    radio.append(machine.reg_read(x.UC_X86_REG_EAX))
    skip_creation_service(machine, addr, size, data)

cpu.hook_add(UC_HOOK_CODE, stub, begin=0x3694d, end=0x3694d)
cpu.hook_add(UC_HOOK_CODE, record_radio, begin=0x3656c, end=0x3656c)
put(0xce8b8,0)
put(0xce8d2,3)  # BASIC starts as Terran, even when viewing another panel.
put(0x13db4,ship,target)
put(0xfe94,0)
put(ship+0xc,0)
for mode,start,end in [('select',0x2e124,0x2e1ce),('move',0x2e822,0x2e6c7),('target',0x2dba1,0x2da2d)]:
    for kind in [*range(44),*range(50,74)]:
        put(ship+0x14,kind)
        race = 3 if kind==6 else kind//11 if kind<44 else (kind-50)%4
        for count in (0,10):
            for draw in range(3):
                radio.clear()
                put(0xfe98,count)
                run(start,end,esi=ship,edi=1,ebp=1)
                if kind>=58:
                    expected = [61] if mode=='select' else []
                    after = count
                else:
                    base = 69+11*race
                    if mode=='select':
                        expected = [base+(3 if count==10 else draw)]
                    elif count==10:
                        expected = [base+7+(0 if kind==6 and mode=='move' else draw)]
                    else:
                        expected = [base+4+draw]
                    after = (count+1)%11
                assert (radio,get(0xfe98))==(expected,after),(kind,mode,count,draw,radio,get(0xfe98))
put(ship+0xc,1)
radio.clear()
run(0x2e124,0x2e1ce,esi=ship)
assert not radio
print("CD radio: selection, moves, targeted orders, base click and 11th reply OK")

# A click on a Bomb queues command 5 only when it is already selected alone.
orders = []
def record_order(machine, addr, size, data):
    orders.append(machine.reg_read(x.UC_X86_REG_EBX))
    sp = machine.reg_read(x.UC_X86_REG_ESP)
    machine.reg_write(x.UC_X86_REG_EIP, get(sp))
    machine.reg_write(x.UC_X86_REG_ESP, sp+16)
order_hook = cpu.hook_add(UC_HOOK_CODE, record_order, begin=0x1ffc2, end=0x1ffc2)
saved = {a:get(a) for a in (0x13db4,0x13db8,0xd06bf,ship+0xc,ship+0x14)}
for kind,owner,chosen,expected in [(55,0,(0,0),[]),(55,0,(target,0),[]),(55,0,(ship,target),[]),
                                   (55,0,(ship,0),[5]),(55,1,(ship,0),[]),(54,0,(ship,0),[])]:
    orders.clear()
    put(0xd06bf,0)
    put(ship+0xc,owner)
    put(ship+0x14,kind)
    put(0x13db4,*chosen)
    run(0x2e1ce,0x2e23a,esi=ship)
    assert orders==expected and get(0x13db4)==ship,(kind,owner,chosen,orders)
for a,v in saved.items(): put(a,v)
cpu.hook_del(order_hook)
print("CD Bomb: the first click selects, the second one detonates")

# Credits scan codes. F10 resets both the input count and an invalid choice.
for keys,model in [('111',1),('323',2),('233',3),('411',4),('441',5),('334',6),
                   ('1111',0),('591',0),('',0)]:
    radio.clear()
    cpu.mem_write(0xd00c0,b'\x06')
    run(0x32b2b,0x32b32)
    for scan in [0x3a+int(k) for k in keys]+[0x44]:
        cpu.mem_write(0xd8a51,bytes([scan]))
        run(0x32bc6,0x32b32)
    assert cpu.reg_read(x.UC_X86_REG_ESI)==0
    assert cpu.mem_read(0xd00c0,1)==bytes([model])
    assert radio==([60] if model else [])
    cpu.mem_write(0xd0d27,b'\0')
    run(0x2c3c0,0x2c454)
    for frame in range(16):
        run(0x2c3da,0x2c420,esi=0,edi=frame)
        assert (get(stack-8),get(stack-4))==(48*model+24*(frame//8),45+47*(frame%8))
print("CD credits: six flagship skins, invalid codes, FX-060 and all bay frames OK")

# Order rules. Every slot against the three buildings, with payment granted.
def grant(machine, addr, size, data):
    sp = machine.reg_read(x.UC_X86_REG_ESP)
    machine.reg_write(x.UC_X86_REG_EAX, 1)
    machine.reg_write(x.UC_X86_REG_EIP, get(sp))
    machine.reg_write(x.UC_X86_REG_ESP, sp+4)
grant_hook = cpu.hook_add(UC_HOOK_CODE, grant, begin=0x19d71, end=0x19d71)
cells = [0x1bcea,0x1bcba,0x1bcca,0x1bcda,0xce8ac,0xce8b8,*range(0x1bdee,0x1bdee+64,4)]
kept = [(a,get(a)) for a in cells]
put(0xce8ac,0)
put(0xce8b8,0)
put(0x1bdee,*[1]*16)
entries = [0x2e906,0x2e9f7,0x2ea58,0x2eac2,0x2eb41,0x2ebb0,0x2ec21,0x2ec9c,0x2ed17,0x2ed9c,0x2ee24,0x2ef02,0x2ef8b,0x2f017,0x2f092,0x2f13d]
granted = [0x2e960,0x2ea28,0x2eaa4,0x2eb0e,0x2eb8d,0x2ebfe,0x2ec70,0x2eceb,0x2ed65,0x2edea,0x2ee72,0x2ef63,0x2efda,0x2f066,0x2f0f3,0x2f178]
for mask in range(16):
    base,factory,special,flagship = [bool(mask>>i&1) for i in range(4)]
    for address,present in ((0x1bcba,base),(0x1bcca,factory),(0x1bcda,special),(0x1bcea,flagship)): put(address,ship if present else 0)
    for slot in range(16):
        ok = (not base and flagship if slot==0 else base if slot<8 else flagship if slot<11 else not factory and flagship if slot==11
              else factory if slot<14 else not special and flagship if slot==14 else special)
        run(entries[slot],granted[slot] if ok else 0x2e9e6)
for a,v in kept: put(a,v)
cpu.hook_del(grant_hook)
print("CD orders: 256 cases of base, droid factory, ability station and flagship OK")

# Reuse the mixer hook for panel feedback. Stop before cursor/UI redraw.
for start,end,fx in [(0x2e9ad,0x2e9be,62),   # base placement
                     (0x2eec1,0x2eed2,62),   # station placement
                     (0x2f19c,0x2f1ad,62),   # station ability
                     (0x2e9e6,0x2d2b8,117)]: # unavailable order
    radio.clear()
    run(start,end)
    assert radio==[fx]
put(0xd8ac4,0)
for race,start in enumerate((0x2f1c9,0x2f1ed,0x2f216,0x2f249)):
    put(0x1bdee+64*race,1)
    radio.clear()
    run(start,0x2d2b8)
    assert radio==[62] and get(0xce8ac)==race
    put(0x1bdee+64*race,0)
    put(0xce8ac,9)
    radio.clear()
    run(start,0x2d2b8)
    assert not radio and get(0xce8ac)==9 # a closed race stays closed
    put(0x1bdee+64*race,1)
    put(0xce8ac,race)
for kind in (0,33,43,50,61,73):
    put(stack+0x1c,target)
    put(target+4,kind)
    radio.clear()
    run(0x179cc,0x173ac)
    assert radio==[60 if kind<50 else 66]
for race,fx in enumerate((12,22,34,46)):
    radio.clear()
    run(0x17ec8,0x17ed4,edx=race,eax=4*race)
    assert radio==[fx]
print("CD buttons: faction, placement, rejection, production and ability sounds OK")

# Class 7 Foldspace needs all 16 tiles explored, even one missing corner fails.
view=0x240000
put(world+8,view)
put(view+0x35614,0)
put(stack,0x320000)
for dark in (None,(0,0),(3,3),(1,2),(4,0)):
    if dark:
        tile=view+0x1db09+2*((50+dark[0])*120+50-dark[1])
        cpu.mem_write(tile,b'\x01')
    run(0x84fc,0x320000,eax=world,edx=7,ebx=50,ecx=50)
    assert cpu.reg_read(x.UC_X86_REG_EAX)==int(dark in (None,(4,0)))
    if dark: cpu.mem_write(tile,b'\x00')
for model,size,frames in [(30,46,[2,4,6,8,-1]),(37,23,[*range(1,10),-1])]:
    put(impact+8,model)
    put(impact+0x20,0)
    put(stack+4,stack+64,stack+68)
    for frame in frames:
        run(0x1f73a,0x1f7d4,eax=world,edx=impact,ebx=stack+56,ecx=stack+60)
        assert get(impact+0x20)==frame and get(stack+56)==size

# Load a friendly droid, then invoke deployment after the cell check.
put(world,ship)
put(world+0xc,0x250000)
put(0x250004,impact)
put(ship+4,target,0,0,0,13)
put(ship+0x226,0)
put(ship+0x24,100,200)
put(target+0xc,0,3,20)
put(target+0xd8,1)
put(ship+0x7c,0)
pickups.clear()
run(0xe2a8,0xe440,edi=world,esi=ship)
assert pickups==[37,37] and get(ship+8)==target and get(target+8)==ship
assert (get(target+0x24),get(target+0x28),get(target+0xd8))==(112,184,0)
put(stack,240)
put(stack+0x1c,0x260000)
put(0x260008,10,12)
pickups.clear()
run(0x17a76,0x17bbf,ebp=world,esi=ship,edi=311)
assert pickups==[37,37] and get(ship+8)==get(target+8)==0
assert (get(target+0x24),get(target+0x28),get(target+0xd8))==(240,311,1)
assert get(ship+0x7c)==0

# Cloaker skips the minimap pass only for a different owner.
for owner,stop in [(0,0x1a6cd),(1,0x1a7de)]:
    put(ship+0xc,owner,0,25)
    run(0x1a6b5,stop,edi=ship,ebp=world)
# Devastator converts a friendly hit to +1 maximum control, except Target.
put(impact+4,ship)
put(ship+0xc,0,0,27)
for owner,kind,bonus in [(0,33,True),(1,33,False),(0,57,False)]:
    put(target+0xc,owner,0,kind)
    put(stack+12,0)
    run(0x15eaf,0x16056,esi=target,ebp=impact,ebx=3)
    assert (cpu.reg_read(x.UC_X86_REG_EBX),get(stack+12))==((0,-1) if bonus else (3,0))
print("CD Foldspace, droid transfer, Cloaker and Devastator OK")

# Reflex sweeps hostile hulls once each. Selecting the practice Target
# instead jumps around this loop and consumes only a single shot.
put(world,ship)
put(world+0x1c,players)
put(world+0x10,0x250000)
put(0x250004,impact)
put(ship,target)
put(ship+0x226,target)
put(target+0x226,second)
put(second+0x226,0)
put(ship+0x24,0,0)
put(ship+0x17c,11,40,40)
put(ship+0x1e4,2)
put(target+0x24,80,0)
draw=20
for owner,kind,xpos,count in [(1,33,200,2),(1,33,201,1),(0,33,100,1),(1,44,100,1),(0,57,100,1),
                               (1,32,200,2),(1,10,200,2)]:  # Evaser and Scrambler are swept too
    opponents(True,2)
    put(target+0xc,owner,0,kind)
    put(second+0x24,xpos,0)
    requests.clear()
    run(0xd163,0xed69,esi=ship,edi=world)
    assert requests==[2]*count,(owner,kind,xpos,requests)
print("CD Reflex Weapon: sweep, strict radius, ally, solinite and Target OK")

# Execute the actual weapon dispatch and projectile initializer. Replace only
# the allocation, giving each projectile a distinct address for inspection.
cpu.hook_del(request_hook)
# Restore code overlapped by DOS data in this flat probe.
cpu.mem_write(0xd000,exe[0x1d000+0xd000:0x1d000+0x12100])
cpu.ctl_remove_cache(0xd000,0x12100)
cpu.ctl_remove_cache(0x1dae5,0x1dc80)
cpu.mem_write(0x2ac,exe[0x882ac:0x882b0])
created=[]
def allocate_round(machine,addr,size,_):
    record=0x280000+0x100*len(created)
    created.append(record)
    cpu.mem_write(record,bytes(0x8c))
    put(machine.reg_read(x.UC_X86_REG_EAX)+4,record)
    skip_creation_service(machine,addr,size,_)

cpu.hook_add(UC_HOOK_CODE,allocate_round,begin=0x1da71,end=0x1da71)
def salvo(kind,level,delta=60,follow=0):
    created.clear()
    radio.clear()
    for u in (ship,target): cpu.mem_write(u,bytes(0x230))
    put(world,ship)
    put(world+0x10,0x250000)
    put(ship+0x226,target)
    put(ship,target)
    row=rows[kind*7+level]
    cat=7 if kind==66 else 4 if kind>=50 else 3 if kind%11>=9 else 0
    put(ship+0xc,0,cat,kind)
    put(ship+0x24,100,200)
    put(ship+0x7c,10)
    put(ship+0x84,4,4,4,4)
    put(ship+0x17c,row[6],row[4],row[5])
    put(ship+0x18c,level)
    put(ship+0x1f0,follow)
    put(ship+0x194,rows[kind*7][8],row[10])
    put(ship+0x1e4,row[11])
    put(ship+0x215,1,0)
    put(target+0xc,int(kind not in (1,12,23,34)),0,33)
    put(target+0x24,100+delta,200)
    for off in fields: put(target+off,1,10)
    run(0x120c8,0xceed,esi=ship,edi=world)
    return [(get(a+0x1c),get(a+0x20),get(a+0x28)-100,get(a+0x2c)-200,get(a+0x30),get(a+0x34),
             get(a+0x38),get(a+0x3c),get(a+0x44),get(a+0x48),get(a+0x4c),get(a+0x7c)) for a in created]

# Campaign support dispatch. Use real CAMP records in the weapon loop.
put(world+0x44b02,1)
put(world+0x1c,players)
for owner,role in enumerate([2,2,1,1]):
    cpu.mem_write(players+0xc86+29*owner,bytes([role]))
def support_actor(kind,owner=3,other=0,dx=120):
    for obj in (ship,target,second): cpu.mem_write(obj,bytes(0x230))
    put(world,ship)
    put(world+0x10,0x250000)
    put(ship+0x226,target)
    put(ship+0xc,owner,0,kind)
    put(ship+0x24,100,200)
    put(ship+0x7c,10)
    put(ship+0x84,4,4,4,4)
    put(ship+0x17c,3,2,2)
    put(ship+0x194,-25,200)
    put(ship+0x1e4,1)
    put(target+0xc,other,0,33)
    put(target+0x24,100+dx,200)
    for off in fields: put(target+off,1,10)
    created.clear()
    radio.clear()
def support_tick():
    run(0xce86,0xceed,esi=ship,edi=world)

draw=1
counts={13:0,35:0}
for path in sorted((ROOT/'original/fields').glob('CAMP*.json')):
    for record in json.loads(path.read_text())['initial']:
        if not record or record[0]!=3 or record[1] not in counts: continue
        kind=record[1]
        counts[kind]+=1
        support_actor(kind)
        put(ship+0x17c,record[14],record[12],record[13])
        put(ship+0x194,record[16],record[18])
        put(ship+0x1e4,record[19])
        support_tick()
        support_tick()
        if kind==13:
            assert not created and not get(ship) and not get(ship+4)
        else:
            assert get(ship)==get(ship+4)==target and radio==[26]
            assert len(created)==1 and get(ship+0x7c)==record[16]
            shot=created[0]
            assert (get(shot+28),get(shot+32),get(shot+56))==(record[19],0,record[14])
            assert (get(shot+48),get(shot+52))==(232,188)
assert counts=={13:13,35:15}
# A nearby friendly droid alone is not a load order (0xE2A8).
support_actor(13,other=3)
put(target+0x10,3,20)
for draw in (0,1,10):
    support_tick()
    assert not get(ship+8) and not get(target+8) and not created
draw=1
support_actor(35,owner=2)
support_tick()
assert not get(ship) and not get(ship+4) and not created
support_actor(35,dx=500)
support_tick()
assert not get(ship) and get(ship+4)==target
print("CD campaign: 15 armed Switchers, pursuit and 13 idle launchers OK")

for kind,system in [(1,0),(12,1),(23,3),(34,2)]:
    support_actor(kind,other=2)
    draw=1
    support_tick()
    assert not get(ship)
    draw=0
    for off in fields: put(target+off,10,10)
    support_tick()
    assert not get(ship)
    put(target+fields[system],1)
    support_tick()
    assert get(ship)==target
    put(ship+0x84,0,0,4,4)
    support_tick()
    assert len(created)==int(kind in (1,12))
    if kind==12:
        put(ship+0x7c,10)
        put(ship+0x8c,6)
        support_tick()
        assert get(created[-1]+60)==6
    support_actor(kind,other=0)
    support_tick()
    assert not get(ship)
print("CD campaign: repair scan gate, allied systems, turret and hull alignment OK")

# CD 0xEA14 filters by projectile model before checking teams or range.
support_actor(16)
old_head=get(0x250000)
put(0x250000,impact)
put(impact+4,target)
put(impact+0x28,160,200)
put(impact+0x88,0)
cpu.mem_write(players+0x5eb,bytes(16))
eligible=set(range(14))|set(range(16,23))|{24,25,27,28,30,31}|set(range(34,38))|set(range(43,59))|set(range(114,118))
for model in range(118):
    put(impact+0x1c,model)
    put(impact+0x80,0)
    run(0xe6e8,0xe80b if model in eligible else 0xceed,esi=ship,edi=world)
put(impact+0x1c,22)
for owner in (2,3):
    put(impact+0x80,owner)
    run(0xe6e8,0xceed,esi=ship,edi=world)
print("CD campaign: Point Laser checked all 118 models and both allied owners")
put(0x250000,old_head)
put(world+0x44b02,0)


weapons=[0,1,2,3,4,5,9,10,11,12,14,15,20,21,22,23,24,25,26,27,31,32,33,34,36,37,38,42,43,50,51,52,53,66]
draw=0
tested=0
flight_records={}
for kind in weapons:
    for level in range(7 if kind<44 else 1):
        v=salvo(kind,level)
        if kind in (0,33):
            assert radio==([0] if kind==0 else [35])
            assert all(a[0]==(0 if kind==0 else 16) for a in v)
        if level==0: flight_records[kind]=bytes(cpu.mem_read(created[0],0x8c))
        row=rows[kind*7+level]
        reset=rows[kind*7][8]
        double=kind in (3,5) and level==6
        assert get(ship+0x7c)==(8 if double else reset), (kind,level,get(ship+0x7c))
        if double:
            assert get(ship+0x1f0)==1
            assert len(salvo(kind,level,follow=1))==1
            assert get(ship+0x7c)==reset and not get(ship+0x1f0)
        offsets=None
        if kind in (1,12,23,34): offsets=[0]
        if kind in (9,20,31,42): offsets=[4]
        if kind in (0,11,22,33):
            offsets=([4 if kind==11 else -4] if level==6 else [])+[4]
        if kind in (50,53): offsets=[4,-4]
        if kind==37: offsets=([4] if level>=3 else [])+([2] if level>=5 else [])+([-2] if level==6 else [])+[-4]
        radii=[{4:45,36:45,66:30}.get(kind,5)]
        if offsets: radii=[5]*len(offsets)
        if kind==52: radii=[5]*3
        if kind in (26,27):
            radii=([35] if level>=3 else [])+[40]*(1+(level==6))
            if kind==26: radii=[5]*len(radii)
        assert [a[-1] for a in v]==radii,(kind,level,v)
        for i,a in enumerate(v):
            speed=3 if kind in (0,12,34) else row[6]
            assert (a[0],a[1],a[6])==(row[11],int(bool(offsets)),speed),(kind,level,a,row[6])
            if offsets:
                period={12:2,1:3,23:3,34:3,37:5}.get(kind,4)
                assert a[7:11]==(4,4+offsets[i],3,period),(kind,level,a)
                start=0 if kind in (9,20,31,42) else 12
                assert a[2]==start+(0 if kind==33 and i==0 and level==6 else 2*speed),(kind,level,a)
            elif kind==66:
                assert a[4:6]==(172,188)
            else:
                assert a[4:6]==(172-row[4]//2,188-row[5]//2),(kind,level,a)
        for a,p in zip(v,created):
            if offsets: continue
            x0,y0,dx,dy,t=struct.unpack("<5f",cpu.mem_read(p+0x5c,20))
            n=2 if kind in (26,27,52) and ((len(v)==3 and p==created[1]) or (kind==26 and len(v)==2 and p==created[0])) else 1
            assert (a[2]+100-x0,a[3]+200-y0)==(axis[a[7]]*speed*n,axis[a[7]-4]*speed*n),(kind,level)
            assert t==max(abs(a[4]-x0),abs(a[5]-y0))//speed,(kind,level,t)
        tested+=1
print(f'CD weapon dispatch: {tested} cases across {len(weapons)} models')
# Firing right at 144 px, including the initial muzzle displacement.
for kind,expected in [(12,(11,138,-2)),(37,(37,137,-3)),(11,(19,142,2)),
                      (0,(13,141,6)),(1,(17,140,0)),(23,(17,140,0))]:
    draw=0
    salvo(kind,0,144)
    a=created[0]
    for tick in range(1,100):
        draw=tick%5
        put(stack,0x320000)
        run(0x1e8bd,0x320000,eax=world,edx=a)
        if get(a+0x78): break
    assert (tick,get(a+0x28)-112,get(a+0x2c)-188)==expected,kind
print('Six guided trajectories from launch to arrival OK')

# Keep one initialized round per weapon for the destruction tests below.
for kind in (67,68,69):
    created.clear()
    put(world+8,view)
    put(view+0x20,0,0)
    put(stack+0x1c,0x2d0000)
    put(stack+0x14,0)
    put(0x2d0000+4,0,309,107)
    put(world+0x7f46,ship)
    put(ship+0x1e4,rows[kind*7][11])
    run(0x17fc8,0x18036,ebp=world,esi=0)
    flight_records[kind]=bytes(cpu.mem_read(created[0],0x8c))

# Fog edge pass, one tile of the 20 x 15 viewport. N, E, S, W bits.
put(view+0x28,50,50)
put(world+8,view)
def fog_cell(x,y):
    return view+0x1db09+2*(x*120+y)
edges=[]
for mask in range(16):
    for bit,(dx,dy) in enumerate([(0,-1),(1,0),(0,1),(-1,0)]):
        cpu.mem_write(fog_cell(50+dx,50+dy),bytes([(mask>>bit)&1]))
    cpu.mem_write(fog_cell(50,50),b'\0')
    run(0x55d7,0x55fb,eax=view)
    edges.append(cpu.mem_read(fog_cell(50,50),1)[0])
assert edges==[0,4,5,6,2,4,7,6,3,9,3,9,8,9,8,9],edges
# Reveal updates the 120x90 bottom-up radar at floor(0.75 * tile).
# A second visit leaves the explored edge intact.
cpu.mem_write(0x1b5,exe[0x881b5:0x881bd])
for x0 in range(48,52):
    cpu.mem_write(fog_cell(x0,50),b'\1')
    cpu.mem_write(world+0xab8e,b'*'*10800)
    put(stack,0x320000)
    run(0x18aa4,0x320000,eax=world,edx=x0,ebx=50)
    assert bytes(cpu.mem_read(world+0xab8e,10800)).index(0)==52*120+x0*3//4
    assert cpu.mem_read(fog_cell(x0,50),1)==b'\0'
    cpu.mem_write(fog_cell(x0,50),b'\x06')
    run(0x18aa4,0x320000,eax=world,edx=x0,ebx=50)
    assert cpu.mem_read(fog_cell(x0,50),1)==b'\x06'
for code in range(10):
    cpu.mem_write(fog_cell(50,50),bytes([code]))
    put(stack,0x320000)
    run(0x6b5a,0x320000,eax=view,edx=50,ebx=50)
    assert cpu.reg_read(x.UC_X86_REG_EAX)==int(code!=1)
print("CD fog: all 16 edge masks, radar projection, repeated visit and cursor visibility OK")
# Execute each class's scan against an entirely unexplored field.
cpu.mem_write(0x185,exe[0x88185:0x881bd])
put(world,ship)
put(ship+0x226,0)
put(ship+0x2c,50,50)
put(ship+0x1ec,4)
for category,(dx,dy) in enumerate([(0.5,-0.5)]*2+[(1.5,-0.5)]+[(0.5,-0.5)]*3+
                                  [(0.5,-1.5),(1.5,-1.5),(2.5,-2.5)]):
    cpu.mem_write(fog_cell(0,0),b'\1\0'*(160*120))
    put(ship+0x10,category)
    put(ship+0x174,1)
    cpu.reg_write(x.UC_X86_REG_ESP,stack)
    cpu.reg_write(x.UC_X86_REG_EAX,world)
    cpu.emu_start(0x186bc,0x32f81,count=500000)
    assert cpu.reg_read(x.UC_X86_REG_EIP)==0x32f81
    mask=cpu.mem_read(fog_cell(0,0),160*120*2)[::2]
    cleared={divmod(i,120) for i,v in enumerate(mask) if v==0}
    expected={(i,j) for i in range(40,61) for j in range(40,61)
              if (i-50-dx)**2+(j-50-dy)**2<=16}
    assert cleared==expected,(category,len(cleared),len(expected))
print("CD fog: all nine class centres and circular reveal OK")

# Compare the sprite pointers actually passed to both hull blits and the
# deck blit. Skip screen positioning and dirty rectangle bookkeeping only.
for addr in (0x3c0bd,0x3d802,0x59bd):
    cpu.hook_add(UC_HOOK_CODE,record_pack if addr==0x3d802 else skip_creation_service,
                 begin=addr,end=addr)
deck=0x270000
cpu.mem_write(ship,bytes(0x230))
put(deck,impact)
put(deck+0xc,view,world+0x200)
put(ship+0x10,2)
put(ship+0x194,150)
put(world+0x204,0x280000)
for race,kind in enumerate((7,18,29,40,56)):
    if kind!=56:
        put(ship+0x14,kind)
        put(ship+0xac,0,0,0)
        put(world+0x9c0+64*kind,0,1,2)
        frames.clear()
        for tick in range(20):
            run(0x8dd6,0x8afd,esi=ship,ebp=world)
        # Both halves use the same frame before the state update.
        assert frames==[0,0,0,0]+[1,1,0,0]*9,(kind,frames)
    model=60+race if kind!=56 else 88  # first owner, four different hulls
    last=15 if kind!=56 else 7
    put(deck+0x20+model*64,*range(last+1))
    cpu.mem_write(impact,bytes(64))
    put(impact+4,ship,model,2)
    dx,dy=[(7,-22),(7,-19),(9,-23),(10,-24),(0,-20)][race]
    put(impact+0x18,dx,dy)
    put(ship,0)
    frames.clear()
    for tick in range(160):
        run(0x1f548,0x1de0a,eax=deck,edx=2)
    assert frames==[min(i,last) for i in range(1,161)] and get(impact+0x30)==160
    # Losing a target mid-unfold reverses progress from the current frame.
    for locked in [target]*3+[0]*3:
        put(ship,locked)
        run(0x1f548,0x1de0a,eax=deck,edx=2)
    assert frames[-6:]==[last-n for n in (1,2,3,2,1,0)]
    put(ship,target)
    # The pad timer is independent of Tech and the shared readiness.
    put(ship+0x14,kind)
    put(ship+0x10,5 if kind==56 else 2)
    for tech in (10,5,0):
        put(ship+0x64,tech,10)
        put(ship+0x7c,-150)
        put(impact+0x20,last)
        put(impact+0x2c,0,0)
        created.clear()
        for tick in range(150+last):
            assert not created
            run(0x1f548,0x1de0a,eax=deck,edx=2)
        assert frames[-last:]==list(reversed(range(last))) and len(created)==1
        assert get(impact+0x2c)==1 and get(created[0]+0x3c)==4
    f=created[0]
    assert (get(f+0x28),get(f+0x2c))==(dx,dy)
    launched=bytes(cpu.mem_read(f,0x8c))
    # Fire at (112,188) with spread 10 and controlled draw 2.
    put(ship+0x184,10)
    put(ship+0x1e4,rows[kind*7][11])
    put(target+0x10,0)
    put(target+0x24,100,200)
    put(f+0x28,52,188,112,188)
    put(f+0x40,4)
    draw=2
    run(0x1e371,0x1e3c1,esi=f,edi=deck)
    assert len(created)==(3 if kind==7 else 2)
    assert get(f+0x10)==[14,2,9,9,9][race]
    for shot in created[1:]:
        assert (get(shot),get(shot+4),get(shot+0x30),get(shot+0x34))==(0,ship,109,185)
        assert get(shot+0x20)==int(kind in (7,40))
    flight_records[kind]=bytes(cpu.mem_read(created[1],0x8c))
    # Keep the generated shot and normalize damage to one shield point.
    a=created[1]
    put(a+0x28,112,188)
    saved_ship=bytes(cpu.mem_read(ship,0x230))
    cpu.mem_write(ship,initial)
    put(ship+0xc,1,5 if kind==56 else 2,kind)
    put(ship+0x188,0,0)
    cpu.mem_write(target,initial)
    put(target+0xc,2)
    put(target+0x24,100,200)
    put(world,target)
    put(target+0x226,0)
    draw=0
    for hp in (30,1):
        put(target+0x4c,hp)
        run(0x15c27,0x163bf,edi=world,ebp=a)
        assert get(target+0x4c)==hp-1
        assert get(ship+0x188)==(0 if kind==56 else (1 if hp==30 else 2))
    cpu.mem_write(ship,saved_ship)
    put(deck+0x14,0x260000)
    put(0x260004,impact)
    # 0xC953 returns zero for exact coincidence and for the upper limit.
    cpu.ctl_remove_cache(0x1e15c,0x1e3d3)
    for distance in (0,5,6,29,30):
        cpu.mem_write(f,launched)
        put(f,0)
        put(f+0x28,dx+distance,dy)
        pickups.clear()
        run(0x1e199,0x1e286,eax=deck,edi=deck,esi=f)
        assert get(f+0x38)==(1 if 0<distance<30 else 2)
        assert pickups==([model] if 0<distance<6 else [])
    # Track the original berth on a moving hull after target loss.
    cpu.mem_write(f,launched)
    pickups.clear()
    put(f,0)
    put(f+0x28,dx+144,dy-40)
    for tick in range(1,151):
        if kind!=56: put(ship+0x24,tick,tick//2)
        draw=tick%5
        put(stack,0x320000)
        run(0x1e15c,0x320000,eax=deck,edx=f)
        if kind!=56 and tick in (15,30,45):
            expected={15:(164,-46,10,3,2),30:(144,10,12,9,2),45:(48,22,13,13,1)}
            assert (get(f+0x28)-dx,get(f+0x2c)-dy,get(f+0x3c),get(f+0x44),get(f+0x38))==expected[tick]
        if get(f+0x78): break
    put(ship+0x24,0,0)
    assert kind==56 or tick==46
    assert pickups==[model] and get(f+0x78)==1,(model,pickups)
    assert (get(impact+4),get(impact+0x18),get(impact+0x1c))==(ship,dx,dy)
print("CD carriers: deck, Tech, attack point, XP and return to moving hull OK")

# Campaign: run the CD class loader, Control decision, loot/sound dispatch and
# explosion routines for the actual marked records. Intercept allocations only.
# Earlier probes overlay parts of the code segment with DOS data.
cpu.mem_write(0,exe[0x1d000:0x1d000+0x6aba7])
cpu.ctl_remove_cache(0,0x6aba7)
cpu.hook_add(UC_HOOK_CODE,count_request,begin=0x1dae5,end=0x1dae5)
cpu.ctl_remove_cache(0x1dae5,0x1dc80)
cpu.mem_write(world,bytes(0x45000))
put(world,ship,ship,0x240000,0x270000,0x250000)
put(0x270004,0x280000)
put(0x250000,0,0x290000)
put(impact+4,target)
put(target+0xc,0)
draw=7

def control(kind,owner,tag):
    cpu.mem_write(ship,bytes(0x230))
    run(0x6e11,0x6e52,esi=world,ebp=owner,ebx=kind,edi=kind)
    put(ship+0x14,kind)
    put(ship+0xe8,tag)
    run(0x18bf2,0x18c1a if tag in (-2,-3) else 0x18c67,esi=ship)
    if tag in (-2,-3): assert cpu.reg_read(x.UC_X86_REG_ECX)==0x1bd
    put(ship+0x4c,90,90)
    put(ship+0x70,0,45)
    run(0x16289,0x163bf,edi=world,ebp=impact,esi=ship)
    result=tuple(get(ship+i) for i in (0xc,0x4c,0x50,0x70))
    captured=tag not in (-2,-3) and kind not in (6,7,18,29,40) and kind<=54
    assert result==((0,90,90,45) if captured else (owner,0,0,0)),(kind,tag,result)
    return get(ship+0x10)

for kind in (6,7,18,29,40,*range(50,74)):
    for tag in (-1,-2,-3,-4):
        control(kind,3,tag)

counts={}
for path in sorted((ROOT/'original/fields').glob('CAMP*.json')):
    for record in json.loads(path.read_text())['initial']:
        if not record or record[38]>=-1: continue
        owner,kind,xpos,ypos=record[:4]
        tag=record[38]
        counts[tag]=counts.get(tag,0)+1
        category=control(kind,owner,tag)
        put(ship+0xc,owner)
        put(ship+0x4c,0)
        put(ship+0x64,record[8])
        put(ship+0x24,xpos*24,ypos*24+23)
        pickups.clear()
        requests.clear()
        run(0x143ed,0x14e02,edi=world,ebp=ship)
        assert cpu.reg_read(x.UC_X86_REG_EAX)==(115,114,116,114,115,115,115,116,116)[category]
        expected=0 if tag in (-2,-3) or category==3 else 25 if category==1 else 2
        assert len(pickups)==expected,(path,kind,tag,pickups)
        assert requests==([115] if kind==21 and record[8]>0 else [])
        pickups.clear()
        requests.clear()
        run(0x15849,0x158d8,limit=20000,edi=world,ebp=ship)
        groups=5 if category==8 else 1
        assert pickups==([120] if category==3 else [119,118,120,121]*groups),(kind,pickups)
        assert len(requests)==(0 if category==3 else 12*groups)
assert counts=={-2:97,-3:77,-4:110}
print("CD campaign: 284 marked opponents, capture, drops, sound, Bomb Droid and explosions OK")

# Hyperlock of sector 21. Row 1, column 2 in the galaxy state 0xD8268.
chart = 0x340000
kept = bytes(cpu.mem_read(chart,0x36000)), bytes(cpu.mem_read(0xd80d8,0x200)), get(world+8)
for cell,tech in [((2,102),15),((2,102),0),((3,102),15),((2,101),15)]:
    cpu.mem_write(chart,bytes(0x36000))
    cpu.mem_write(chart+0x3076c,b'\x01'*5)
    cpu.mem_write(ship,bytes(0x230))
    put(world+8,chart)
    put(0xd8268,1,2)
    put(0xd8108,0)
    put(ship+0x14,21)
    put(ship+0x2c,*cell)
    put(ship+0x4c,100,100)
    put(ship+0x64,tech)
    put(ship+0x21d,-1)
    run(0xeb74,0xec3c,esi=ship,edi=world)
    opened = cell==(2,102)
    tiles = [struct.unpack('<5h',cpu.mem_read(chart+0x27108+240*i+200,10)) for i in range(5)]
    assert tiles==[tuple(6200+5*i+j if opened else 0 for j in range(5)) for i in range(5)],(cell,tiles)
    assert cpu.mem_read(chart+0x3076c,5)==bytes([0 if opened else 1])*5
    assert get(0xd80d8+40+8)==(2 if opened else 0) and get(ship+0x4c)==(-100 if opened else 100)
    if opened:
        requests.clear()
        run(0x143ed,0x14e02,edi=world,ebp=ship)
        assert requests==([115] if tech else [])
cpu.mem_write(chart,kept[0])
cpu.mem_write(0xd80d8,kept[1])
put(world+8,kept[2])
print("CD hyperlock 21: the Bomb Droid dies, its blast needs Tech, 25 tiles open")

# Remove modules using DOS unlink, then run the list scan that sets the
# completion flag. Leave all guards (including Switchers) in the sector.
cpu.hook_add(UC_HOOK_CODE,skip_creation_service,begin=0x411c0,end=0x411c0)
for number in (13,23,30,31,32,34,35,53,57):
    field=json.loads((ROOT/f'original/fields/CAMP{number}.json').read_text())
    records=[o for o in field['initial'] if o]
    nodes=[0x200000+0x300*i for i in range(len(records))]
    put(0x13d94,nodes[0],nodes[-1])
    modules=[]
    for i,(node,o) in enumerate(zip(nodes,records)):
        put(node+0xc,o[0],0,o[1])
        put(node+0xe8,o[38])
        put(node+0x222,nodes[i-1] if i else 0,nodes[i+1] if i+1<len(nodes) else 0)
        if o[38]<-1 and o[1]!=35: modules.append(node)
    put(0xd8268,number%10,number//10)
    flag=0xd80d8+40*(number%10)+4*(number//10)
    put(flag,0)
    for node in modules:
        run(0x39124,0x39157)
        assert cpu.reg_read(x.UC_X86_REG_EDX)==1
        run(0x158d8,0x158e1,edi=0x13d94,ebp=node)
    run(0x39124,0x3918e,ebx=number)
    cpu.ctl_remove_cache(0x39124,0x3918e)  # next scan stops at the branch again
    assert get(flag)==2
print("CD campaign: all nine composite targets clear only after the final module")

# 57: the campaign flag at x=7, y=5 is the same one just set by
# 0x39183. All surviving guards stay linked, including the three Switchers.
assert flag==0xd8204
arena=0x13d94
put(arena+0x1c,players)
cpu.mem_write(players+0x609,bytes([1]))
put(0xd8271,0)
put(0xfa4c,0)
put(0x588ab,0)
# CAMP-04. Run both solo checks in their actual order. Keep the guards
# linked, with player 0 human, slot 1 inactive and no ending played yet.
combat_cpu=cpu
cpu=fresh_cpu()
cpu.mem_write(0,bytes(combat_cpu.mem_read(0,0x400000)))
put(0x58896,1)
put(arena+0x1c,0xd00c0)
cpu.mem_write(0xd00c0+0x609,bytes([1]))
cpu.mem_write(0xd0d46,bytes([2]))
cpu.mem_write(0xd0d63,bytes([0]))
put(0x1bcea,0)
for elapsed in range(102):
    put(0xfa4c,elapsed)
    put(0x422c,1)
    put(0x588ab,0)
    for ticks in range(1,53):
        run(0x16c35,0x170a2,edi=arena)
        if not get(0x422c): break
    assert ticks==(103-elapsed)//2 and get(0x422c)==0
    assert get(0x588ab)==int(elapsed%2==0)
    run(0x318a5,0x318c1 if elapsed%2==0 else 0x31fc5)

# The main loop calls the east gate check at 0x31670 before testing
# 0x422c at 0x2c955. Skip the transition graphics and file I/O.
put(0x1bcea,ship)
put(ship+0xb8,0)
for elapsed in (0,1,100):
    put(0xfa4c,elapsed)
    put(0x422c,1)
    put(0x588ab,0)
    run(0x16c35,0x170a2,edi=arena)
    assert get(0xfa4c)==elapsed+1 and get(0x422c)==1
    put(ship+0x2c,157,57)
    run(0x36e05,0x372e1,eax=0)
    put(ship+0x2c,158,57)
    run(0x36e05,0x36e3b,eax=0)
    run(0x36e50,0x36e57)
    assert cpu.reg_read(x.UC_X86_REG_EAX)==1 and cpu.reg_read(x.UC_X86_REG_EDX)==0
    run(0x36fb2,0x36fb8)
    assert get(0xd8268)==8 and get(flag)==2
    run(0x16c35,0x170a2,edi=arena)
    assert get(0x588ab)==0 and get(0xfa4c)==elapsed+1
    put(0xd8268,7)
cpu=combat_cpu
print("CD Narvek: 102 flagship loss timings and east exit during countdown OK")
put(flag,1)
run(0x16fc9,0x170a2,edi=arena)
assert get(arena+0x44b0e)>0 and get(arena+0x44b12)==3 and get(0xfa4c)==0
put(flag,2)
for tick in range(1,102):
    run(0x16fc9,0x170a2,edi=arena)
    assert get(0xfa4c)==tick and get(0x588ab)==0
run(0x16fc9,0x170a2,edi=arena)
assert get(0x588ab)==1 and get(0xfa4c)==0
put(0x58896,1)
run(0x318a5,0x318c7)
assert get(0xd8271)==1
put(0x588ab,0)
put(0xfa4c,101)
run(0x16fc9,0x170a2,edi=arena)
assert get(0x588ab)==0
put(0xd8271,0)
put(0xd8268,6)
run(0x16fc9,0x170a2,edi=arena)
assert get(0x588ab)==0
put(0xd8268,7)
put(flag,0)
put(arena,0)
run(0x16fc9,0x170a2,edi=arena)
assert get(0x588ab)==1
assert exe[0x88e28:0x88e30]==b'end.smk\0'
assert exe[0x88e30:0x88e3e]==b'data\\win2.pcx\0'
print("CD Narvek: surviving guards, 102 checks, one-shot ending and empty sector OK")

# CD campaign interpreter: one command per computer per tick.
put(world,0)
put(world+0x1c,players)
for owner in range(4):
    cpu.mem_write(players+0xc86+29*owner,bytes([int(owner==2)]))
put(world+0x7b2c,0,1,2,3)
put(world+0x660a7,0,0,0,0)
program=world+0x5c467+20000
put(program,16,0,2,3,0,-1,0,0,0,0)
for pc,delay in [(0,1),(1,3),(0,3),(0,2),(0,1)]:
    put(stack,0x320000)
    run(0x1aaa0,0x320000,eax=world)
    assert (get(world+0x660af),get(program+8))==(pc,delay)
put(world,ship)
cpu.mem_write(ship,bytes(0x230))
put(ship+0xc,2,0,14)
put(ship+0xe8,1)
for order,expected in [((18,1,108,84,1),1),((17,0,1,3,0),3)]:
    put(world+0x660af,0)
    put(program,*order)
    cpu.mem_write(ship+0x20c,bytes(1))
    put(stack,0x320000)
    run(0x1aaa0,0x320000,eax=world)
    assert (get(ship+0xe0),get(ship+0xe4),get(ship+0xe8))==(108,84,expected)
    assert cpu.mem_read(ship+0x20c,1)==bytes([1])
print("CD campaign: wait, repeat, rally and attack orders OK")

# Controlled CD station launches from computer 2.
cpu.mem_write(players+0xc86,bytes([2]))
cpu.mem_write(world+0x7f26,bytes(4*52))
for obj in (ship,target,second):
    cpu.mem_write(obj,bytes(0x230))
put(ship+0xc,2,7,67)
put(ship+0x24,100,300)
put(ship+0x226,target)
put(target+0x226,second)
put(target+0x24,800,860)
put(second+0x24,1500,1700)
put(second+0x10,2,40)
put(world+0x7f46+52*2+4,ship)
put(world+0x7f56,target)
put(world+0x5bb07+24*31,0,0,0,0,0,6)
put(program,15,1,0,0,0)

def launch(draw_value,cls,charge=15):
    global draw
    draw=draw_value
    put(target+0x10,cls,6)
    put(world+0x660af,0)
    put(world+0x800e+48,charge)
    put(stack,0x320000)
    request_args.clear()
    run(0x1aaa0,0x320000,eax=world)
    return get(ship+4),get(world+0x800e+48),get(world+0x660af)

# No launch before full charge. Draw 1 skips both sampling passes.
assert launch(1,1,14)==(0,14,0) and not request_args
for cls,(dx,dy) in enumerate([(12,-12),(12,-12),(36,-12),(0,0),(12,-12),
                              (12,-12),(12,-36),(36,-36),(60,-60)]):
    assert launch(1,cls)==(target,9,1)
    assert request_args==[(146,230,800+dx-23,860+dy+23,0,0,0,3,3,0)]
    assert radio[-1]==22
for kind in (32,38,40):
    put(second+0x14,kind)
    assert launch(6,1)==(second,9,1)
put(second+0x14,33)
put(world+0x7f56,0)
assert launch(1,1)==(0,15,1) and not request_args
put(program,15,3,0,0,0)
put(world+0x7f46+52*2+12,ship)
put(world+0x5bb07+24*63,0,0,0,0,0,6)
assert launch(0,1)==(target,9,1) and radio[-1]==46
print("CD campaign: station charge, priority, nine aim offsets and no-target skip OK")

# Equal lower-left distances. The base is ahead of the flagship in
# the objective table, even though the flagship was placed first.
put(world+0x7f56,target)
put(program,-1,0,0,0,0)
put(ship+0xc,2,0,14)
put(ship+0xe0,108,84,1)
put(second+0x10,8,70)
put(target+0x10,1,6)
put(world+0x7f26,second)
put(second+0x24,800,860)
for group in [3,1]:
    for force,draw in [(0,299),(0,300),(1,299)]:
        put(ship+0xe8,group)
        put(ship,target,target)
        cpu.mem_write(ship+0x20c,bytes([force]))
        put(stack,0x320000)
        run(0x1aaa0,0x320000,eax=world)
        if not force and draw==299:
            assert get(ship)==get(ship+4)==target
        elif group==3:
            assert (get(ship),get(ship+4))==(target,second)
        else:
            assert (get(ship),get(ship+4),get(ship+0x3c),get(ship+0x40))==(0,0,108,84)
put(ship,target,target)
put(ship+0x7c,10)
put(ship+0x198,180)
put(world+0x44b02,1)
put(stack,0x320000)
run(0x1c2a1,0x320000,eax=world,edx=ship)
assert (get(ship),get(ship+4),get(ship+0x3c),get(ship+0x40),get(ship+0x164))==(0,0,108,84,1)
put(ship+0xe8,3)
cpu.mem_write(ship+0x20c,bytes([1]))
put(stack,0x320000)
run(0x1aaa0,0x320000,eax=world)
assert (get(ship),get(ship+4))==(0,second)
print("CD campaign: raid, regroup, periodic refresh and raid after lost contact OK")

# CODE-03. A raid order replaces +4 only, even between cells. The blocked
# step counter, goal and route survive until 0xAE6D accepts the new cell.
for same in (False,True):
    for busy in (0,1):
        cpu.mem_write(ship+0xf4,bytes(8))
        put(ship+0x2c,40,40)
        put(ship+0x3c,*((80,60) if same else (60,60)))
        put(second+0x2c,80,60)
        put(ship+0xb8,busy)
        put(ship+0x160,0,0)
        put(ship+0x16c,99)
        put(ship+4,second if same else target)
        cpu.mem_write(ship+0x20c,bytes([1]))
        draw=1
        put(stack,0x320000)
        run(0x1aaa0,0x320000,eax=world)
        assert (get(ship+4),get(ship+0x3c),get(ship+0x164),get(ship+0x16c))==(second,80 if same else 60,0,99)
        run(0xae6d,0xaf2e,esi=ship,edi=world)
        assert (get(ship+0x3c),get(ship+0x164),get(ship+0x16c))==(80 if same else 60,0,99)
        draw=30
        run(0xae6d,0xaf2e,esi=ship,edi=world)
        # Repeating the same objective never restarts the counter.
        assert (get(ship+0x3c),get(ship+0x164),get(ship+0x16c))==((80,0,99) if same else (80,1,0))
put(ship+0xb8,0)
put(ship+0xc0,-1)
put(ship+0x16c,99)
run(0xb6b1,0xb749,esi=ship,edi=world)
assert (get(ship+4),get(ship+0x3c),get(ship+0x16c))==(0,40,0)
print("CD campaign: new raid target keeps the blocked counter until the 1/30 refresh OK")

# CD 0x2C7D4: four clickable slots on the right. Follow the actual dispatch
# table, then recall via the keyboard state read by 0x411C9.
selection=0x13db4
def selected_ids():
    return [get(selection+4*i) for i in range(50) if get(selection+4*i)]

for slot,(start,end) in enumerate([(0x3081c,0x30918),(0x30918,0x30a14),
                                   (0x30a14,0x30b10),(0x30b10,0x30c0c)]):
    first=ship+slot*0x400
    put(selection,first,target,*([0]*98))
    radio.clear()
    run(get(0x2c280+4*(22+slot+3)),0x2d2b8)
    assert radio==[62]
    for shift in [0,0x2a,0x36]:
        put(selection,target,impact,0)
        cpu.mem_write(0x4454,bytes(128))
        cpu.mem_write(0x4454+0x3b+slot,b'\1')
        if shift: cpu.mem_write(0x4454+shift,b'\1')
        run(start,end)
        assert selected_ids()==([target,impact,first] if shift else [first,target])
print("CD groups: four HUD slots, F1-F4 recall, both Shift keys merge without duplicates")

# Stop at command dispatch. The first selection belongs to the opponent.
cpu.mem_write(0x4454,bytes(128))
put(0xce8b8,0)
put(0xd06bf,0)
put(0x1b920,0)
cpu.mem_write(0xd06be,b'\0')
put(selection,target,ship,*([0]*98))
for unit,owner,serial in [(target,3,111),(ship,0,222)]:
    put(unit+0xc,owner,0,33)
    put(unit+0xdc,serial)
run(0x30125,0x30188)
assert cpu.reg_read(x.UC_X86_REG_EBX)==7 and cpu.reg_read(x.UC_X86_REG_ECX)==222
put(selection,target,0)
run(0x30125,0x301a6)
put(selection,ship,0)
put(0x99300,240,120)
for shift in [0,0x2a,0x36]:
    cpu.mem_write(0x4454,bytes(128))
    if shift: cpu.mem_write(0x4454+shift,b'\1')
    run(0x2d855,0x2d8f6 if shift else 0x2d976,esi=target)
    assert cpu.reg_read(x.UC_X86_REG_EBX)==(10 if shift else 1)
    assert get(stack-4)==111
    run(0x2e4bd,0x2e571 if shift else 0x2e60d,esi=0)
    assert cpu.reg_read(x.UC_X86_REG_EBX)==(9 if shift else 0)
print("CD orders: friendly halt only, separate Shift move and Shift attack")

# CD cursor: Ctrl cannot override a pending placement. Stop at the blitter.
for pending,ctrl,expected in [(0,1,1),(1,0,0),(2,1,2),(2,0,2)]:
    put(0xce8f2,pending)
    cpu.mem_write(0x4454+0x1d,bytes([ctrl]))
    run(0x2d30a,0x2f458)
    assert get(0xce8f2)==expected
for row in range(3):
    put(world+0xa4,0,1)
    put(world+0xbc,*range(15))
    put(stack,row)
    for frame in [0,1,2,3,4,3,2,1,0]:
        run(0x3ec7,0x3eea,esi=world)
        assert [get(stack-i) for i in (4,8,12)]==[23,23,row*5+frame]
        run(0x3f0b,0x3f55,esi=world)
print("CD cursor: Ctrl, placement priority and three 23x23 ping-pong sequences")

# Compare player orders with the preferred target already acquired. The
# movement branch tests a flag, not a second range in pixels.
put(world+0x1c,0x260000)
cpu.mem_write(0x260000+0xc86,b'\x02')
for command in (1,10):
    cpu.ctl_remove_cache(0xae6d,0xbca3)
    for distance in (2,3,4,6,7):
        cpu.mem_write(ship,bytes(0x230))
        put(ship,target,target)
        put(ship+0x14,33)
        put(ship+0x2c,20,20)
        put(target+0x10,0)
        put(target+0x2c,20+distance,20)
        put(stack+0x1c,impact)
        put(impact,command)
        run(0x1773f,0x173ac,esi=ship,edi=target)
        assert cpu.mem_read(ship+0x221,1)[0]==int(command==1)
        run(0xaf2e,0xbca2 if command==1 else 0xb0dd,esi=ship,edi=world)
        assert get(ship+0x3c)==(20 if command==1 else 20+distance)
cpu.ctl_remove_cache(0xae6d,0xbca3)
for draw,delta,expected in [(0,1,27),(1,2,27),(30,2,29)]:
    put(target+0x2c,27+delta)
    run(0xae6d,0xaf2e,esi=ship,edi=world)
    assert get(ship+0x3c)==expected
put(ship+0xc0,-1)
put(ship+0x16c,99)
run(0xb6b1,0xb749,esi=ship,edi=world)
assert get(ship+0x3c)==20 and get(ship+4)==target
print("CD attack: order 10 advances at 48..168 px, refreshes after two cells, retains target on blockage")

# Spreadfire: charge eleven volleys, repeat the attack while cooling.
for command in (1,10):
    cpu.mem_write(ship,bytes(0x230))
    put(ship,target,target)
    put(ship+0x14,14)
    put(ship+0x215,1,0)
    for volley in range(11):
        run(0x10b4d,0xceed,esi=ship)
        assert get(ship+0x215)==int(volley<10)
    put(stack+0x1c,impact)
    put(impact,command)
    run(0x1773f,0x173ac,esi=ship,edi=target)
    assert get(ship+0x215)==0 and get(ship+0x219)==55
    for remaining in reversed(range(55)):
        run(0x108fd,0x10921,esi=ship)
        assert get(ship+0x219)==remaining and get(ship+0x215)==int(remaining==0)
print("CD Spreadfire: repeat attack and Shift attack preserve 55 cooling ticks")

# The DOS input loop clears its short-press latches at 0x2CDA0.
# Hold each key across a move, then release it and check the skip branch.
put(0xce8b8,0)
put(0x1bcea,ship)
put(0x13db4,ship)
put(0x1bd8a,ship)
put(ship+0x10,0)
for key,start,center,skip in [(0x1c,0x310de,0x31120,0x31195),
                              (0x39,0x31195,0x311ce,0x3121b),
                              (0x26,0x314b7,0x314f3,0x31581)]:
    cpu.ctl_remove_cache(start,skip+1)
    for xcell,held in [(40,1),(41,1),(42,0)]:
        put(ship+0x2c,xcell,30)
        cpu.mem_write(0x4454+key,bytes([held]))
        cpu.mem_write(0xd8a60+key,bytes(1))
        run(start,center if held else skip)
        if held:
            assert cpu.reg_read(x.UC_X86_REG_EDX)==xcell-9
            assert cpu.reg_read(x.UC_X86_REG_EBX)==23
print("CD camera: Enter, Space and L center on held ticks only")

# Campaign defeat. Isolate video, the delay routine and the post-battle
# service. The mixer hook above records the actual sample requests.
assert exe[0x88f24:].startswith(b'data\\camplose.pcx\0')
assert exe[0x890c7:].startswith(b'data\\intcamp1.pcx\0')
put(0x58896,1)
cpu.mem_write(0xd0d46,b'\x02')
put(0x1bcea,0)
run(0x31f88,0x31fc5,eax=0)
delays=[]
def loss_service(machine,addr,size,_):
    if addr==0x4188b:
        assert get(machine.reg_read(x.UC_X86_REG_ESP)+4)==0xf24
    elif addr==0x42d42:
        delays.append((radio[-1],machine.reg_read(x.UC_X86_REG_EAX)))
    skip_creation_service(machine,addr,size,None)

for addr in (0x4188b,0x42d42,0x238c4):
    cpu.hook_add(UC_HOOK_CODE,loss_service,begin=addr,end=addr)
radio.clear()
run(0x3200b,0x3206b)
assert radio==[114,115,116] and delays==[(114,100),(115,100),(116,100)]
for key,mouse in [(0,0),(1,0),(0,1)]:
    cpu.mem_write(0xd8a50,bytes([key]))
    put(0x992fc,mouse)
    radio.clear()
    run(0x32159,0x3258b if key or mouse else 0x320c5)
    assert radio==([62] if key or mouse else [])
for start in (0x2b4f9,0x2b73b):
    put(stack+0x30,1)
    run(start,0x2b771)
print("CD defeat: CAMPLOSE, FX 114/115/116 spaced 100 ms, keyboard or mouse, FX 62 and campaign slots")

# Sector resource grid. A pickup linked to a returning shuttle still
# occupies one grid cell. Animation and size variants share a marker.
grid = 0x320000
for effect,marker in [(33,0),(100,2),(102,2),(103,3),(105,3),(106,4),
                      (108,4),(109,5),(111,5),(112,1),(117,6)]:
    for carrier,frame,period in [(0,0,1),(target,7,2)]:
        cpu.mem_write(impact,bytes(0x40))
        put(impact,carrier)
        put(impact+8,effect)
        put(impact+0x10,135+20*24,25+30*24)
        put(impact+0x20,frame)
        put(impact+0x34,period)
        address=grid+4*(20*120+30)
        put(address,0)
        run(0x29d61,0x29e52,ebx=impact,edi=grid)
        assert get(address)==marker
print("CD sector grid: same resource marker for loose and attached pickups")

# check_placement supplies the camera origin directly. Verify which origins
# the player can actually reach before the click, including both map edges.
view=0x992a4
put(view+12,world,0x250000,0x260000)
put(0xce8ac,3)
put(0xce8b8,0)
for head in (world,0x250000,0x260000): put(head,0)
put(0x1bcea,ship)
put(ship+0x14,6)
def camera(): return get(view+0x28),get(view+0x2c)

# Start after the eligibility checks, whose successful result is 1.
# All six building slots center and lock, including the main base.
for slot,start in [(0,0x2e960),(8,0x2ed6c),(9,0x2edea),(10,0x2ee72),
                   (11,0x2ef63),(14,0x2f0f3)]:
    for pos,expected in [((20,14),(11,7)),((80,60),(71,53)),
                         ((3,4),(0,0)),((155,115),(140,105))]:
        put(ship+0x2c,*pos)
        put(0xce8ee,0)
        run(start,0x2e9ad if slot==0 else 0x2eec1,edi=1,ebp=1,esi=1)
        assert get(0xce8b0)==slot and camera()==expected and get(0xce8ee)==1
        put(stack,0x320000)
        run(0x5ab9,0x320000,eax=view,edx=120,ebx=51)
        assert camera()==expected
        run(0x2d26e,0x2d295)
        assert get(0xce8ee)==0
        run(0x5ab9,0x320000,eax=view,edx=120,ebx=51)
        assert camera()==(120,51)
# Slot 15 targets a station ability, including Foldspace for Computron.
for race in range(4):
    put(0xce8ac,race)
    run(0x2f178,0x2f19c)
    assert get(0xce8b0)==15 and get(0xce8ee)==0 and camera()==(120,51)
print("CD placement: all six buildings lock camera, four abilities leave it free")

# Pointer at the outer two pixels of 640x480. The main loop grows the step
# every four scrolling passes up to game speed + 2 (0 fast, 1 normal, 2 slow).
def edge_pass(px,py):
    run(0x2ccfc,0x2cd74)
    before=camera()
    put(view+0x88,px,py)
    put(stack,0x320000)
    run(0x5c53,0x320000,eax=view)
    return camera()[0]-before[0],camera()[1]-before[1]
speed_code=bytes(cpu.mem_read(0xfe18,4))
put(0xce8ee,0)
for speed in range(3):
    put(0xfe18,speed)
    for px,py,dx,dy in [(0,240,-1,0),(1,240,-1,0),(2,240,0,0),(637,240,0,0),(638,240,1,0),
                        (639,240,1,0),(320,1,0,-1),(320,2,0,0),(320,477,0,0),(320,478,0,1),
                        (639,479,1,1),(0,0,-1,-1)]:
        put(view+0x28,70,52)
        edge_pass(320,240)
        steps=[edge_pass(px,py) for _ in range(14)]
        assert steps==[(dx*n,dy*n) for n in (min(1+i//4,speed+2) for i in range(14))],(speed,px,py,steps)
put(view+0x28,70,52)
edge_pass(320,240)
assert edge_pass(639,240)==(1,0)
put(0xce8ee,1)
assert edge_pass(639,240)==(0,0)
put(0xce8ee,0)
cpu.mem_write(0xfe18,speed_code)
print("CD edge scroll: two pixels, step grows every four passes to game speed + 2, placement locks it")

# BASIC after removing the three towers. Replay normal attack orders with
# controlled draws, then use a constant draw for subsequent movement retries.
def explorer_fleet(order_draws,kind=44,scan_draw=1,obstacles=(),redirect=False):
    global cpu,draw
    cpu=fresh_cpu()
    cpu.mem_write(0x29c,exe[0x8829c:0x882b0])
    large=kind in (61,73)
    starts=[(30,50),(70,50),(50,30),(50,70)] if large else [(29,15),(29,17),(29,19),(24,14)]
    gx,gy=(50,50) if large else (65,21)
    cls,w,h={44:(0,2,2),53:(4,2,2),61:(6,2,4),73:(8,6,6)}[kind]
    fleet=[ship+i*0x300 for i in range(4)]
    put(world,ship)
    put(world+8,nav_view)
    put(world+0x10,0x250000)
    put(world+0x18,planner,players)
    put(planner+0x16f8,nav_view,world)
    cpu.mem_write(players+0xc86,bytes([2]))
    grid=bytearray(19200)
    blocked=set().union(*(hull_cells(*p) for p in starts))
    blocked.update(obstacles)
    buildings=[(gx,gy,w,h)]
    if redirect: buildings.append((30,30,2,2))
    if not large:
        blocked.update(rocks|packs)
        buildings.extend([(20,20,6,6),(22,14,2,4),(20,14,2,2)])
    for i,j in blocked: grid[i*120+j]=1
    for left,bottom,width,height in buildings:
        for i in range(left,left+width):
            for j in range(bottom-height+1,bottom+1):
                grid[i*120+j]=1
    cpu.mem_write(occupancy,bytes(grid))
    put(target+0xc,1,cls,kind)
    put(target+0x24,gx*24,gy*24,gx,gy,gx,gy,gx,gy)
    put(target+0x4c,30,30)
    for k,(u,(i,j)) in enumerate(zip(fleet,starts)):
        put(u+0x14,33)
        put(u+0x24,i*24,j*24,i,j,gx,gy,gx,gy,-1,-1)
        put(u+0x4c,30,30,10,10,10,10)
        put(u+0x7c,10)
        put(u+0xbc,2,-1)
        put(u+0x17c,2,85,85)
        put(u+0x1e4,16)
        put(u+0x215,1,0)
        put(u+0x190,rows[33*7][7],-50,180)
        put(stack+0x1c,impact)
        put(impact,1)
        if redirect and k==0:
            old=target+0x1000
            put(old+0xc,1,4,53)
            put(old+0x24,30*24,30*24,30,30,30,30,30,30)
            put(old+0x4c,30,30)
            draw=10
            run(0x174b3,0x173ac,esi=u,edi=old,ebp=world)
            draw=1
            for _ in range(18):
                run(0xae58,0x2219,limit=5000000,eax=world)
            assert (get(u+0x2c),get(u+0x30),get(u+0xb8))==(30,49,5)
        draw=order_draws[k]
        run(0x174b3,0x173ac,esi=u,edi=target,ebp=world)
        assert get(u+0x168)==2+draw%15
        put(u+0x226,fleet[k+1] if k<3 else target)
    draw=scan_draw
    departed={}
    fired={}
    overlap_ticks=set()
    steps=[]
    # Stop at projectile allocation. Leave the target intact for all four shots.
    def first_shot(machine,addr,size,_):
        fired[k]=(tick,get(u+0x2c),get(u+0x30))
        machine.emu_stop()
    cpu.hook_add(UC_HOOK_CODE,first_shot,begin=0x1da71,end=0x1da71)
    for tick in range(1,801):
        # The movement routine walks the entire linked list on one shared grid.
        run(0xae58,0x2219,limit=5000000,eax=world)
        for k,u in enumerate(fleet):
            # Pixel rectangles can overlap even with disjoint reserved cells.
            for v in fleet[k+1:]:
                assert any(abs(get(u+o)-get(v+o))>=2 for o in (0x2c,0x30))
                if all(abs(get(u+o)-get(v+o))<46 for o in (0x24,0x28)):
                    overlap_ticks.add(tick)
            if get(u+0xb8)==11:  # First 2 px of a 24 px step
                steps.append(f"{tick} {k} {get(u+0x2c)} {get(u+0x30)}")
                departed.setdefault(k,tick)
            if k in fired: continue
            cpu.reg_write(x.UC_X86_REG_ESI,u)
            cpu.reg_write(x.UC_X86_REG_EDI,world)
            cpu.reg_write(x.UC_X86_REG_ESP,stack)
            cpu.emu_start(0xcb8f,0xceed,count=50000)
            assert cpu.reg_read(x.UC_X86_REG_EIP) in (0xceed,0x1da71)
    if large:
        # Add two alternatives to the list, retaining the current target.
        a,b=target+0x300,target+0x600
        for obj,dx,following in [(a,100,b),(b,180,0)]:
            put(obj+0xc,1,0,33)
            put(obj+0x24,get(ship+0x24)+dx,get(ship+0x28))
            put(obj+0x4c,30,30)
            put(obj+0x226,following)
        assert get(ship)==get(ship+4)==target
        # Run building death with sound, drawing, salvage and allocation
        # services disabled. Skip cosmetic explosion creation at 0x15872.
        put(world+0xc,0x240000)
        put(world+4,b)
        put(target+0x222,fleet[-1],a)
        put(a+0x222,target)
        put(b+0x222,a)
        put(target+0x4c,0)
        put(target+0xe8,-1)
        for addr in (0x3656c,0x82cc,0x1f3df,0x411c0):
            cpu.hook_add(UC_HOOK_CODE,skip_creation_service,begin=addr,end=addr)
        run(0x143ed,0x15872,edi=world,ebp=target,limit=50000)
        run(0x158d8,0x158e1,edi=world,ebp=target)
        assert get(fleet[-1]+0x226)==a and get(a+0x222)==fleet[-1]
        assert get(ship)==get(ship+4)==get(ship+0x178)==0
        for draw in (1,9,0):
            run(0xcb8f,0xceed,esi=ship,edi=world,limit=50000)
            assert get(ship)==(b if draw==0 else 0)
    return departed,fired,overlap_ticks,steps

departures,shots,overlaps,steps=explorer_fleet([10,13,12,11])
assert steps==(ROOT/'game/tests/basic_fleet.txt').read_text().splitlines()
assert departures=={0:13,1:16,2:15,3:14}
assert shots=={2:(346,57,21),1:(401,57,23),3:(473,57,25),0:(538,57,27)}
assert explorer_fleet([10,13,12,11],kind=53)==(departures,shots,overlaps,steps)
assert len(overlaps)==61 and min(overlaps)==162
# Even the 16-tick timer is cut short by the retry on failed step 15.
assert explorer_fleet([0,1,13,14])[0]=={0:3,1:4,2:16,3:16}
print("CD BASIC: shared grid, staggered departures and four first shots OK")

# West, east, north, south. Match Godot order seeds 145402 and 321905.
# Each academy stub draw supplies both delay (%15) and perimeter (%17).
for kind,draws,expected,automatic in [
    (73,[10,13,12,11],[(156,43,50),(148,59,52),(147,48,41),(157,50,57)],
                      [(156,43,50),(113,62,52),(112,48,38),(157,50,57)]),
    (61,[27,132,216,215],[(159,42,46),(158,58,51),(141,52,42),(150,52,58)],
                         [(147,41,46),(158,58,51),(133,52,41),(150,52,58)])]:
    assert explorer_fleet(draws,kind)[1]==dict(enumerate(expected))
    assert explorer_fleet(draws,kind,0)[1]==dict(enumerate(automatic))
print("CD four-sided attacks on Terran base and Academy with and without automatic scans OK")

wall={(37,y) for y in range(46,53)}
east={(52,y) for y in range(47,52)}
ring={(i,j) for i in range(49,53) for j in range(46,52) if i in (49,52) or j in (46,51)}
for kind,blocks,redirect,expected in [
    (73,wall,False,[(157,43,50),(148,59,52),(147,48,41),(157,50,57)]),
    (61,east,False,[(159,42,52),(158,58,51),(153,53,42),(150,51,58)]),
    (61,ring,False,[(159,42,45),(153,58,50),(153,53,42),(152,53,58)]),
    (61,(),True,[(159,42,46),(158,58,51),(141,52,42),(150,52,58)])]:
    draws=[10,13,12,11] if kind==73 else [27,132,216,215]
    _,shots,_,trace=explorer_fleet(draws,kind,obstacles=blocks,redirect=redirect)
    assert shots==dict(enumerate(expected)),shots
    if kind==73: assert '85 0 37 54' in trace and '97 0 38 53' in trace
    if redirect: assert '15 0 31 48' in trace
print("CD wall, occupied Academy perimeter, mid-step redirection and post-destruction scans OK")

def group_order(ships,idle,rocks,goal,steps,close=False,until=None):
    """Command 0, or 10 against a Missile Base, for a whole group."""
    global cpu,draw
    cpu=fresh_cpu()
    hulls=ships+idle+([goal] if close else [])
    units=[ship+0x300*k for k in range(len(hulls))]
    put(world,ship)
    put(world+8,nav_view)
    put(world+0x10,0x250000)
    put(world+0x18,planner,players)
    put(planner+0x16f8,nav_view,world)
    cpu.mem_write(players+0xc86,bytes([2]))
    grid=bytearray(19200)
    for x0,y0,x1,y1 in rocks:
        for i in range(x0,x1+1): grid[i*120+y0:i*120+y1+1]=bytes([1]*(y1-y0+1))
    for k,(u,(i,j)) in enumerate(zip(units,hulls)):
        for a in (i,i+1): grid[a*120+j-1:a*120+j+1]=bytes([1,1])
        put(u+0x14,33)
        put(u+0x24,i*24,j*24,i,j,i,j,i,j,-1,-1)
        put(u+0x4c,30,30,10,10,10,10)
        put(u+0xbc,2,-1)
        put(u+0x190,rows[33*7][7])
        put(u+0xdc,k+1)
        put(u+0x226,units[k+1] if k+1<len(units) else 0)
    cpu.mem_write(occupancy,bytes(grid))
    if close:
        put(units[-1]+0xc,1,4,53)
        put(units[-1]+0xbc,0)
    for k in range(len(ships)):
        put(impact,*((10,k+1,0,0,len(units)) if close else (0,k+1,*goal,0)))
        put(impact+0x20,0)
        put(stack+0x1c,impact)
        draw=k
        run(0x182ab,0x173ac,limit=50000,ebp=world)
        assert get(units[k]+0x168)==(2+k%15 if close else 1+k%4)
    draw=1
    at=[list(p) for p in hulls]
    trace=[]
    for tick in range(1,until or (steps[-1][0] if steps else 0)+231):
        run(0xae58,0x2219,limit=20000000,eax=world)
        for k,u in enumerate(units):
            cell=[get(u+0x2c),get(u+0x30)]
            if cell!=at[k]: trace.append([tick,k,*cell])
            at[k]=cell
    return trace

# Ticks after the first expired counter depend on random refreshes.
groups=json.loads((ROOT/'game/tests/group_orders.json').read_text())
for name,spec in groups.items():
    assert group_order(**spec)==spec['steps'],name
print(f"CD group orders: {len(groups)} fleets, moves and Shift attacks, {sum(len(g['steps']) for g in groups.values())} steps OK")

# Blocked tick 100 (0xB6D5): the goal becomes the ship's own tile, the target stays.
group_order(**{**groups['single_close'],'until':groups['single_close']['until']+5})
base=ship+0x300
assert [get(ship+0x3c),get(ship+0x40)]==[get(ship+0x2c),get(ship+0x30)] and get(ship+4)==base
# A move order with Shift (0x18220) drops the pursuit only, without it both links.
for command,gun in ((9,base),(0,0)):
    put(ship,base,base)
    put(impact,command,1,20,20,0)
    put(stack+0x1c,impact)
    run(0x182ab,0x173ac,limit=50000,ebp=world)
    assert (get(ship),get(ship+4))==(gun,0),command
print("CD blocked close attack and Shift move keep the right links OK")

# All four orders forget the previous tile (+0x44), so a ship can leave a dead end.
group_order([[45,50]],[],[[35,48,53,48],[35,51,53,51],[53,49,53,50]],[51,50],[],until=300)
assert get(ship+0x2c)>=50
for command in (1,10,9,0):
    put(ship+0x300+0x24,20*24,50*24,20,50)
    put(ship+0x300+0xc,1,0,33)
    put(ship+0x300+0xdc,2)
    put(ship+0x226,ship+0x300)
    put(ship+0x44,49,50)
    put(impact,command,1,*((0,0,2) if command in (1,10) else (38,50,0)))
    put(impact+0x20,0)
    put(stack+0x1c,impact)
    run(0x182ab,0x173ac,limit=50000,ebp=world)
    assert get(ship+0x44)==get(ship+0x48)==-1,command
put(ship+0x226,0)
def leaves_dead_end(previous):
    state=[get(ship+4*k) for k in range(0x226//4)]
    put(ship+0x44,*previous)
    x0=get(ship+0x2c)
    for _ in range(60): run(0xae58,0x2219,limit=20000000,eax=world)
    moved=get(ship+0x2c)<x0
    put(ship,*state)
    return moved
assert not leaves_dead_end((get(ship+0x2c)-1,50)) and leaves_dead_end((-1,-1))
print("CD orders 0, 1, 9 and 10 let a ship turn back in a dead end OK")

# Controlled CD movement with explicit waypoints in a two-cell lane.
def mixed_lane(command=None,open_exit=False,wall=False):
    global cpu,draw
    cpu=fresh_cpu()
    draw=1
    fleet=[ship+i*0x300 for i in range(3)]
    put(world,ship)
    put(world+8,nav_view)
    put(world+0x10,0x250000)
    put(world+0x18,planner,players)
    put(planner+0x16f8,nav_view,world)
    cpu.mem_write(players+0xc86,bytes([2]))
    grid=bytearray([1]*19200)
    for i in range(10,61):
        for j in (23,24): grid[i*120+j]=0
    if open_exit:
        grid=bytearray(19200)
        for i in range(10,36):
            for j in (22,25): grid[i*120+j]=1
    if wall:
        for j in (23,24): grid[32*120+j]=1
    hulls=[(40,2,24,4,2),(42,3,23,1,1),(37,0,21,2,2)]
    for k,(u,(kind,cls,i,w,h)) in enumerate(zip(fleet,hulls)):
        for a in range(i,i+w):
            for b in range(25-h,25): grid[a*120+b]=1
        put(u+0x10,cls,kind)
        put(u+0x24,i*24,24*24,i,24,i+8,24,i+8,24,-1,-1)
        put(u+0x4c,30,30,10,10,10,10)
        put(u+0xbc,rows[kind*7][9],-1)
        put(u+0x190,rows[kind*7][7])
        put(u+0xdc,k+1)
        cpu.mem_write(u+0x221,bytes([1]))
        put(u+0x226,fleet[k+1] if k<2 else 0)
    cpu.mem_write(occupancy,bytes(grid))
    if command is not None:
        # Run the click loop and queue insertion, stubbing only allocation.
        queue=0xce970
        put(queue+0x38,world)
        cpu.mem_write(0x4454,bytes(128))
        put(selection,*fleet,*([0]*(100-len(fleet))))
        put(0x992cc,24,18)
        cpu.mem_write(0x4454+0x2a,bytes([int(command==9)]))
        records=iter(impact+0x30*i for i in range(6))
        def allocate(machine,addr,size,_):
            sp=machine.reg_read(x.UC_X86_REG_ESP)
            assert machine.reg_read(x.UC_X86_REG_EAX)==0x24
            machine.reg_write(x.UC_X86_REG_EAX,next(records))
            machine.reg_write(x.UC_X86_REG_EIP,get(sp))
            machine.reg_write(x.UC_X86_REG_ESP,sp+4)
        cpu.hook_add(UC_HOOK_CODE,allocate,begin=0x3c178,end=0x3c178)
        for click in ((40,32) if wall else (32,40)):
            put(queue,0)
            put(queue+0x10,0)
            put(0x99300,135+(click-24)*24+12,25+(24-18)*24+12)
            run(0x2e4bd,0x2e61c,esi=0)
            order=get(queue)
            for k in range(len(fleet)):
                assert order and [get(order+i) for i in (0,4,8,12)]==[command,k+1,click,24]
                put(stack+0x1c,order)
                run(0x182ab,0x173ac,ebp=world)
                order=get(order+0x20)
            assert not order
            for _ in range(300):
                run(0xae58,0x2219,limit=5000000,eax=world)
                held=set()
                for u,(_,_,_,w,h) in zip(fleet,hulls):
                    for i in range(get(u+0x2c),get(u+0x2c)+w):
                        for j in range(get(u+0x30)-h+1,get(u+0x30)+1):
                            assert (i,j) not in held and cpu.mem_read(occupancy+i*120+j,1)[0]
                            held.add((i,j))
            expected=[(click-dx,24) for dx in (3,4,6)]
            if wall:
                expected=[(28,24),(27,24),(25,24)]
            if open_exit and click==40:
                expected=[(37,24),(39,25),(35,24)]
            for u,(i,j) in zip(fleet,expected):
                assert (get(u+0x2c),get(u+0x30))==(i,j)
                assert (get(u+0x24),get(u+0x28))==(i*24,j*24)
        return
    for tick in range(1,121):
        run(0xae58,0x2219,limit=5000000,eax=world)
        step,phase=divmod(tick-1,24)
        for u,(kind,_,i,_,_) in zip(fleet,hulls):
            assert (get(u+0x2c),get(u+0x30))==(i+step+1,24)
            offset=min(24,(phase+1)*rows[kind*7][9])
            assert (get(u+0x24),get(u+0x28))==((i+step)*24+offset,24*24), (tick,kind,get(u+0x24),offset)

mixed_lane()
print("CD mixed lane: carrier, droid and ROC4 lockstep for five cells OK")
for command in (0,9):
    mixed_lane(command)
    mixed_lane(command,open_exit=True)
    mixed_lane(command,wall=True)
print("CD mixed lane: normal and Shift clicks stop at the leading hull edge twice OK")

def setup_nomad_raid(turn_first):
    global cpu
    wing,scout=ship+0x300,target+0x300
    cpu=fresh_cpu()
    cpu.mem_write(0x29c,exe[0x8829c:0x882b0])
    put(world,ship,scout,nav_view,0x240000,0x250000)
    put(world+0x18,planner,players)
    put(planner+0x16f8,nav_view,world)
    put(world+0x44b02,1)
    for n,role in enumerate([2,2,1,1]): cpu.mem_write(players+0xc86+29*n,bytes([role]))
    fleet=[ship,wing,target,scout]
    for k,(u,i,j,kind) in enumerate([(ship,35,50,14),(wing,65,50,15),(target,50,50,53),(scout,50,35,33)]):
        row=rows[kind*7]
        put(u+0xc,2 if k<2 else 0,4 if k==2 else 0,kind)
        put(u+0x24,24*i,24*j,i,j,i,j,i,j,-1,-1)
        for m in range(4): put(u+0x4c+12*m,row[m],row[m])
        put(u+0x7c,10)
        put(u+0x84,*([0 if turn_first else 4]*4))
        put(u+0xbc,row[9],-1)
        put(u+0x17c,row[6],row[4],row[5])
        put(u+0x190,row[7],row[8],row[10])
        put(u+0x1e4,row[11])
        put(u+0x215,1,0)
        put(u+0x222,fleet[k-1] if k else 0,fleet[k+1] if k<3 else 0)
        for x0 in (i,i+1):
            for y in (j,j-1):cpu.mem_write(nav_view+0x30708+x0*120+y,b'\1')
    return fleet

# Replay shared damage inputs, independently running movement, weapons,
# hit response and death. Projectile creation is counted, not simulated.
def nomad_raid(turn_first):
    global cpu,draw,requests,request_args
    fleet=setup_nomad_raid(turn_first)
    _,wing,_,scout=fleet
    requests,request_args=[],[]
    cpu.hook_add(UC_HOOK_CODE,count_request,begin=0x1dae5,end=0x1dae5)
    for addr in (0x3656c,0x82cc,0x1f3df,0x411c0):
        cpu.hook_add(UC_HOOK_CODE,skip_creation_service,begin=addr,end=addr)
    def idx(a): return fleet.index(a) if a else -1
    trace={}
    for line in (ROOT/'game/tests/nomad_raid.txt').read_text().splitlines():
        t,k,*state=map(int,line.split())
        trace[t,k]=state
    prev={}
    gone=set()
    for tick in range(1,67 if turn_first else 990):
        if tick==901:
            # Move the scout outside scan range while Spreadfire is mid-step.
            for i,j in hull_cells(50,35):
                cpu.mem_write(occupancy+i*120+j,b'\0')
                cpu.mem_write(occupancy+(i+50)*120+j,b'\1')
            put(scout+0x24,2400,840,100,35,100,35,100,35)
        draw=1 if 901<=tick<960 else 30
        if tick==960:
            # Force the next raid refresh with a registered distant flagship.
            base=scout+0x300
            put(base+0xc,0,1,6)
            put(base+0x24,240,1104,10,46,10,46,10,46)
            put(base+0x4c,50,50)
            put(world+0x7f56,base)
            put(world+0x7b2c,0,1,2,3)
            put(world+0x5c467+20000,-1,0,0,0,0)
            put(ship+0xe8,3)
            cpu.mem_write(ship+0x20c,b'\1')
            put(stack,0x320000)
            run(0x1aaa0,0x320000,eax=world)
            assert get(ship+4)==base, get(ship+4)

        run(0xae58,0x2219,limit=5000000,eax=world)
        draw=0  # open the 0xCE86 scan gate on every weapon pass
        shots={}
        for k,u in enumerate(fleet[:3]):
            if u in gone: continue
            requests.clear()
            run(0xcb8f,0xceed,esi=u,edi=world,limit=50000)
            shots[u]=len(requests)
        # 0x143F5 unlinks hulls lost on the previous tick, then the others charge.
        for u in fleet[:3]:
            if u in gone: continue
            if get(u+0x4c)<=0:
                gone.add(u)
                put(u+0xe8,-1)
                run(0x143ed,0x15872,edi=world,ebp=u,limit=50000)
                run(0x158d8,0x158e1,edi=world,ebp=u)
            elif get(u+0x7c)<10: run(0x158fd,0x15964,ebp=u)
        for k,u in enumerate(fleet[:3]):
            # Replay Godot impact timing after all weapons have fired.
            if (tick,k) in trace:
                prev[k]=trace[tick,k][:5]
                hp=prev[k][4]
                if hp<get(u+0x4c):
                    put(u+0x4c,hp)
                    put(impact+4,target if k!=2 else ship)
                    run(0x16076,0x16186,edi=world,esi=u,ebp=impact)
        for k,u in enumerate(fleet[:3]):
            if not prev[k][4]: continue
            exp=prev[k]+[trace.get((tick,k),[0])[-1]]
            actual=[get(u+0x2c),get(u+0x30),idx(get(u)),idx(get(u+4)),get(u+0x4c),shots[u]]
            if turn_first and k==2: exp[-1]=2 if tick==66 else 0
            assert actual==exp,(tick,k,actual,exp)

def raid_support(kind,patient=False):
    """A raider without a gun chases the flagship, which moves on tick 100."""
    global draw
    raider,ally,base,_=setup_nomad_raid(False)
    for i,j in ((65,50),(50,50),(50,35),(35,50)):
        for a,b in ((i,j),(i+1,j),(i,j-1),(i+1,j-1)): cpu.mem_write(occupancy+a*120+b,b'\0')
    def place(u,i,j,solid=1):
        for a,b in ((i,j),(i+1,j),(i,j-1),(i+1,j-1)): cpu.mem_write(occupancy+a*120+b,bytes([solid]))
        put(u+0x24,24*i,24*j,i,j,i,j,i,j,-1,-1)
    row=rows[kind*7]
    put(raider+0xc,2,0,kind)
    for m in range(4): put(raider+0x4c+12*m,row[m],row[m])
    put(raider+0xbc,row[9],-1)
    put(raider+0x17c,row[6],row[4],row[5])
    put(raider+0x190,row[7],row[8],row[10])
    put(raider+0x1e4,row[11])
    place(raider,30,50)
    put(base+0xc,0,1,6)
    put(base+0x4c,50,50)
    place(base,60,50)
    chain=[raider,ally,base] if patient else [raider,base]
    if patient:
        place(ally,38,53)
        for m in range(4): put(ally+0x4c+12*m,5,30)
        put(ally+0xbc,0,-1)
    for a,b in zip(chain,chain[1:]+[0]): put(a+0x226,b)
    for a,b in zip(chain[1:],chain): put(a+0x222,b)
    for addr in (0x3656c,0x82cc,0x1f3df,0x411c0):
        cpu.hook_add(UC_HOOK_CODE,skip_creation_service,begin=addr,end=addr)
    # Every refresh (0x32) and scan (0x13) draw succeeds, nothing else does.
    draw=iter(lambda:0 if cpu.reg_read(x.UC_X86_REG_EAX) in (0x32,0x13) else 1,None)
    put(raider+4,base)
    turn=None
    for tick in range(1,4 if patient else 900):
        if tick==100:
            place(base,60,50,0)
            place(base,60,56)
        run(0xae58,0x2219,limit=20000000,eax=world)
        if tick==100: turn=(get(raider+0x2c),get(raider+0x30))
        if not get(raider+4): break
        run(0xcb8f,0xceed,esi=raider,edi=world,limit=200000)
        put(raider+0x7c,10)
    cell=(get(raider+0x2c),get(raider+0x30))
    if patient: return get(raider)==get(raider+4)==ally,(get(raider+0x3c),get(raider+0x40))
    return turn,cell,tick

for kind in (13,1,12,23,34): assert raid_support(kind)==((39,50),(58,56),436),kind
assert raid_support(16)==((35,50),(58,56),772)
assert raid_support(23,True)==raid_support(1,True)==(True,(38,53))
print("CD raid without a gun: refresh, give up at the hull and repair detour OK")

def raid_departure(rng,limit):
    """One idle group 3 raider, a flagship beyond its scan and real odds."""
    global draw
    raider,wing,tower,base=setup_nomad_raid(False)
    for i,j in ((65,50),(50,50),(50,35)):
        for x0 in (i,i+1):
            for y in (j,j-1): cpu.mem_write(nav_view+0x30708+x0*120+y,b'\0')
    put(raider+0x226,base)
    put(base+0x222,raider,0)
    put(base+0xc,0,1,6)
    put(base+0x24,2400,1104,100,46,100,46,100,46)
    put(world+0x7f56,base)
    put(world+0x7b2c,0,1,2,3)
    put(world+0x5c467+20000,-1,0,0,0,0)
    put(raider+0xe8,3)
    cpu.mem_write(raider+0x20c,b'\1')
    for addr in (0x3656c,0x82cc,0x1f3df,0x411c0):
        cpu.hook_add(UC_HOOK_CODE,skip_creation_service,begin=addr,end=addr)
    draw=iter(lambda:rng.randrange(32768),None)
    for tick in range(1,limit):
        put(stack,0x320000)
        run(0x1aaa0,0x320000,eax=world)
        run(0xae58,0x2219,limit=5000000,eax=world)
        if get(raider+0x2c)!=35 or get(raider+0x30)!=50: return tick
        run(0xcb8f,0xceed,esi=raider,edi=world,limit=50000)
    return 0

import random
rng=random.Random(31)
departures=[raid_departure(rng,300) for _ in range(120)]
early=sum(0<t<=30 for t in departures)
# 0xCE86 clears the target on one draw in ten, 0xAE6D accepts it on one in
# thirty. The port gives 27% over 400 runs, CD 24%.
assert 15<=early<=45,early
print(f"CD raid departure: {early} of 120 leave within 30 ticks, the scan drops the rest OK")

nomad_raid(True)
nomad_raid(False)
print("CD Nomad raid: tower turn, 989 ticks of movement, targets and salvos OK")

def capture_raid_rounds():
    created=[]
    def allocate(machine,addr,size,_):
        # The standard salvo probe's storage overlaps the navigation grid.
        record=0x2d0000+0x100*len(created)
        created.append(record)
        put(machine.reg_read(x.UC_X86_REG_EAX)+4,record)
        skip_creation_service(machine,addr,size,_)
    cpu.hook_add(UC_HOOK_CODE,allocate,begin=0x1da71,end=0x1da71)
    cpu.hook_add(UC_HOOK_CODE,skip_creation_service,begin=0x3656c,end=0x3656c)
    return created

# Independent first two salvos. Feed only turn and damage draws to CD.
# The shared trace supplies comparison values after each flight step.
def nomad_missiles():
    global draw
    fleet=setup_nomad_raid(False)
    wing=fleet[1]
    put(target+0x1a4,*rows[53*7][12:28])
    created=capture_raid_rounds()
    trace={}
    for line in (ROOT/'game/tests/nomad_missiles.txt').read_text().splitlines():
        tick,index,*sample=map(int,line.split())
        trace[tick,index]=sample
    assert len(trace)==90
    contacts=[]
    for tick in range(1,142):
        draw=30
        run(0xae58,0x2219,limit=5000000,eax=world)
        draw=0
        for u in fleet[:3]:
            run(0xcb8f,0xceed,esi=u,edi=world,limit=50000)
            if get(u+0x7c)<10: run(0x158fd,0x15964,ebp=u)
        # Exclude Rifleman's unguided return fire.
        missiles=[a for a in created if get(a+0x1c)==37]
        for index,a in enumerate(missiles):
            if get(a+0x78): continue
            assert get(a)==wing and get(a+4)==target
            sample=trace.pop((tick,index))
            draw=iter(sample[:3])
            put(stack,0x320000)
            run(0x1e8bd,0x320000,eax=world,edx=a)
            # Class 0 aim offset (+12,-12) relative to lower-left tile.
            actual=[get(a+0x28)-12,get(a+0x2c)+12,get(a+0x3c),get(a+0x44),
                    int(get(a+0x48)==1),get(a+0x78),get(wing+0x24)]
            assert actual==sample[3:10],(tick,index,actual,sample)
            if get(a+0x78):
                # CD rolls current values before limits. Only shield and
                # engine have a nontrivial random range for model 37.
                draw=iter(sample[10:]+[0]*6)
                run(0x15c27,0x163bf,edi=world,ebp=a)
                contacts.append((tick,index,get(wing+0x4c)))
    assert not trace and len(missiles)==4
    assert contacts==[(85,0,29),(87,1,28),(121,2,26),(121,3,25)],contacts

nomad_missiles()
print("CD Missile Base: 90 guidance steps and four independent Rifleman impacts OK")

# Use the raid's launch schedule and random draws. CD dispatch sets the
# aim point, velocity and lifetime. Resolve simultaneous arrivals in order.
def nomad_return_fire():
    global draw
    ship,wing,target,_=setup_nomad_raid(False)
    created=capture_raid_rounds()
    # Stop on contact before the cosmetic effects, or at 0x16833 on a miss.
    cpu.hook_add(UC_HOOK_CODE,lambda machine,*args: machine.emu_stop(),begin=0x163bf,end=0x163bf)
    lines=(ROOT/'game/tests/nomad_return_fire.txt').read_text().splitlines()
    expected=[list(map(int,line.split())) for line in lines]
    launches={row[0]:row[1:5] for row in expected}
    assert len(launches)==len(expected)==18
    for u in (ship,wing):
        put(u,target,target)
        put(u+0x1a4,*rows[get(u+0x14)*7][12:28])
    active={}
    records=[]
    for tick in range(123,236):
        if tick in launches:
            kind,dy,dx,x0=launches[tick]
            u=ship if kind==14 else wing
            put(u+0x24,x0,1200)
            put(u+0x7c,10)
            draw=iter([dy,dx])
            run(0x120c8,0xceed,esi=u,edi=world)
            assert len(created)==len(records)+1
            a=created[-1]
            assert get(a+4)==u and get(a+0x1c)==rows[kind*7][11]
            row=[tick,kind,dy,dx,x0,get(a+0x30)-12,get(a+0x34)+12,0,0]
            active[a]=row
            records.append(row)
        for a,row in list(active.items()):
            put(stack,0x320000)
            run(0x1eac4,0x320000,edx=a)
            point=[get(a+0x28)-12,get(a+0x2c)+12]
            if not get(a+0x78):
                row.extend(point)
                continue
            assert point==row[5:7]
            del active[a]
            before=get(target+0x4c)
            draw=0
            cpu.reg_write(x.UC_X86_REG_EDI,world)
            cpu.reg_write(x.UC_X86_REG_EBP,a)
            cpu.reg_write(x.UC_X86_REG_ESP,stack)
            cpu.emu_start(0x15c27,0x16833,count=50000)
            assert cpu.reg_read(x.UC_X86_REG_EIP) in (0x163bf,0x16833)
            row[7:9]=[tick,before-get(target+0x4c)]
    assert not active and len(records)==len(expected)
    for row,wanted in zip(records,expected):
        assert row==wanted,(row,wanted)
    assert get(target+0x4c)==42

nomad_return_fire()
print("CD Nomad return fire: 18 shots, 223 flight positions and eight hits OK")

# Same southbound pair as test_crossing_fire. Replay the two spread
# remainders, then let the CD victim loop visit every hull at impact.
def crossing_fire(kind,offset,other,arrival,first_loss,second_loss):
    global draw
    spread,rifle,blocker,lead=setup_nomad_raid(False)
    gun,trail=(spread,rifle) if kind==14 else (rifle,spread)
    created=capture_raid_rounds()
    # Continue the original victim loop after skipping hit graphics and audio.
    def skip_fx(machine,*args):
        machine.reg_write(x.UC_X86_REG_EIP,0x16608)
    cpu.hook_add(UC_HOOK_CODE,skip_fx,begin=0x163bf,end=0x163bf)
    gap=192 if kind==14 else 240
    put(world,gun)
    put(gun+0x226,blocker)
    put(blocker+0x226,lead)
    put(lead+0x226,trail if other>=0 else 0)
    put(trail+0x226,0)
    put(gun,lead,lead)
    put(gun+0x24,1200-gap,1200)
    put(gun+0x1a4,*rows[kind*7][12:28])
    put(blocker+0x24,1104,1200)
    movers=[(lead,1200,0)]
    if other>=0: movers.append((trail,1152,other))
    for u,y0,owner in movers:
        put(u+0xc,owner,0,33)
        put(u+0x24,1200,y0)
        put(u+0x4c,30,30)
        put(u+0xbc,2,8)
    for tick in range(1,arrival+1):
        draw=0
        for u,y0,_ in movers:
            if (tick-1)%12==0:put(u+0xb8,12,2,8)
            run(0xacb3,0xae00,edx=u,ebx=8)
            assert get(u+0x28)==y0+tick*2
        if tick==1:
            half=rows[kind*7][4]//2
            draw=iter([half+offset,half])
            run(0x120c8,0xceed,esi=gun,edi=world)
            a,=created
        put(stack,0x320000)
        run(0x1eac4,0x320000,edx=a)
        assert (get(a+0x30)-12,get(a+0x34)+12)==(1200,1202+offset)
        assert get(a+0x78)==int(tick==arrival)
    draw=0
    run(0x15c27,0x16833,edi=world,ebp=a)

    losses=(30-get(lead+0x4c),30-get(trail+0x4c) if other>=0 else 0)
    assert losses==(first_loss,second_loss),(kind,offset,other,losses)
    assert get(gun+0x188)==sum(losses)
    assert get(blocker+0x4c)==rows[53*7][0]

cases=(ROOT/'game/tests/nomad_crossing.txt').read_text().splitlines()
assert len(cases)==17
for case in cases:
    kind,seed,offset,other,arrival,first_loss,second_loss=map(int,case.split())
    crossing_fire(kind,offset,other,arrival,first_loss,second_loss)
print("CD Nomad crossing: 17 cases including misses, friendly fire and two credits OK")

missile_rows=[list(map(int,l.split())) for l in (CD/'DATA/MISSSTAT.TXT').read_text().splitlines() if l.strip()]

def launch_test_rounds(kind):
    global draw
    spread,rifle,base,scout=setup_nomad_raid(False)
    gun,victim,other=(base,rifle,spread) if kind==53 else (rifle,scout,base)
    if kind==1:
        put(victim+0xc,2)
        put(victim+0x4c,10)
        put(other+0x4c,10)
    if kind==38: put(victim+0x70,1)
    put(gun+0x14,kind)
    put(gun+0x17c,rows[kind*7][6],rows[kind*7][4],rows[kind*7][5])
    put(gun+0x1e4,rows[kind*7][11])
    shots=capture_raid_rounds()
    for addr in (0x82cc,0x1f3df,0x411c0):
        cpu.hook_add(UC_HOOK_CODE,skip_creation_service,begin=addr,end=addr)
    def skip_fx(machine,*args):
        machine.reg_write(x.UC_X86_REG_EIP,0x16608)
    cpu.hook_add(UC_HOOK_CODE,skip_fx,begin=0x163bf,end=0x163bf)
    put(gun,victim,victim)
    put(gun+0x24,960,1200)
    put(victim+0x24,1200,1200)
    put(other+0x24,1200,960)
    put(gun+0x1a4,*rows[kind*7][12:28])
    model=rows[kind*7][11]
    put(world+0x58907+model*64,*missile_rows[model])
    draw=rows[kind*7][4]//2
    run(0x120c8,0xceed,esi=gun,edi=world)
    # Link the captured rounds for the CD death pass.
    assert len(shots)==(2 if kind==53 else 1)
    put(get(world+0x10),shots[0])
    for a,b in zip(shots,shots[1:]):put(a+0x88,b)
    draw=0
    return gun,victim,other,shots

def destroy_launcher_or_target(dead):
    put(dead+0x4c,0)
    put(dead+0xe8,-1)
    run(0x143ed,0x15872,edi=world,ebp=dead,limit=50000)
    run(0x158d8,0x158e1,edi=world,ebp=dead)

def after_death(kind,kill_gun):
    gun,victim,other,shots=launch_test_rounds(kind)
    dead=gun if kill_gun else victim
    recipient=victim if kill_gun else other
    hits=[]
    for tick in range(1,20):
        if tick==6 and kill_gun and kind==53:put(victim+0x28,1248)
        if tick==2 and kind==53:put(victim+0x28,1224)
        if tick==4:
            destroy_launcher_or_target(dead)
            if not kill_gun:put(other+0x24,1200,1224 if kind==53 else 1200)
            for a in shots:
                assert get(a)==(victim if kill_gun else 0)
                assert get(a+4)==(0 if kill_gun else gun)
                assert not get(a+0x78)
        for a in shots:
            if get(a+0x78):continue
            put(stack,0x320000)
            run(0x1e8bd if kind==53 else 0x1eac4,0x320000,eax=world,edx=a)
            if get(a+0x78):
                run(0x15982,0x16833,edi=world,ebp=a)
                hits.append((tick,get(a+0x28)-12,get(a+0x2c)+12))
    if kind==15:
        assert hits==[(17,1200,1200)], hits
        expected=(29,29,0) if kill_gun else (49,50,1)
    else:
        assert hits==[(19,1191,1243 if kill_gun else 1219)]*2, hits
        expected=(26,28,0) if kill_gun else (28,30,0)
    actual=get(recipient+0x4c),get(recipient+0x50),get(gun+0x188)
    assert actual==expected,(kind,kill_gun,actual)

for k in (15,53):
    for dies in (True,False):after_death(k,dies)
print("CD Rifleman and Missile Base: flight, impact and credit after death OK")

def change_side(u,owner,controller=0x2e0000):
    put(controller+0xc,owner)
    put(impact+4,controller)
    put(u+0x70,0)
    run(0x16289,0x163bf,edi=world,ebp=impact,esi=u)
    assert get(u+0xc)==owner and get(u+0x70)==get(u+0x74)

def after_capture(kind,capture_gun):
    gun,victim,other,shots=launch_test_rounds(kind)
    owner=get(gun+0xc)
    hits=[]
    for tick in range(1,60):
        if tick==2 and kind in (53,1): put(victim+0x28,1224)
        if tick==4:
            actor=gun if capture_gun else victim
            change_side(actor,2-get(actor+0xc))
            for a in shots:
                assert get(a+4)==gun and get(a+0x80)==owner
                assert get(a)==(victim if capture_gun and kind!=38 else 0)
        if tick==6 and kind in (53,1):
            put(victim+0x28,1248 if capture_gun else 1320)
            if not capture_gun: put(other+0x24,1200,1224)
        for a in shots:
            if get(a+0x78): continue
            put(stack,0x320000)
            run(0x1e8bd if get(a+0x20) else 0x1eac4,0x320000,eax=world,edx=a)
            if get(a+0x78):
                run(0x15982,0x16833,edi=world,ebp=a)
                hits.append((tick,get(a+0x28)-12,get(a+0x2c)+12))
        if len(hits)==len(shots): break
    if kind==53:
        assert hits==[(19,1191,1243 if capture_gun else 1219)]*2
        expected=(0,28,30) if capture_gun else (0,30,28)
    elif kind==1:
        assert hits==[(29,1196,1248 if capture_gun else 1224)]
        expected=(1,13,10) if capture_gun else (1,10,13)
    else:
        assert hits==[(17,1200,1200)]
        expected=(1,29 if kind==15 else 30,50)
    assert (get(gun+0x188),get(victim+0x4c),get(other+0x4c))==expected
    if kind==38:
        # The shot that depletes Control uses the gun's current owner.
        assert (get(victim+0xc),get(victim+0x70))==((0,25) if capture_gun else (2,24))

for kind in (53,15,38,1):
    for capture_gun in (True,False): after_capture(kind,capture_gun)
print("CD capture: guidance, shield repair, damage, XP and Control OK")

def laser_after_launch(death_tick,capture=False):
    base,_,laser,shots=launch_test_rounds(53)
    row=rows[16*7]
    put(laser+0x14,16)
    put(laser+0x24,1080,1272)
    put(laser+0x190,row[7],row[8],row[10])
    # Skip beam drawing and sparks, keeping selection, damage and credit.
    def skip_beam(machine,addr,*args):
        machine.reg_write(x.UC_X86_REG_EIP,0xe8ea if addr==0xe84f else 0xceed)
    for addr in (0xe84f,0xe945):
        cpu.hook_add(UC_HOOK_CODE,skip_beam,begin=addr,end=addr)
    for tick in range(1,6):
        if capture and tick==3:
            change_side(base,2)
            # Owner 0 ignores its old rounds, owner 2 still intercepts them.
            put(laser+0xc,0)
            run(0xe6e8,0xceed,esi=laser,edi=world)
            assert get(shots[0]+0x70)==6
            put(laser+0xc,2)
        if tick==death_tick: destroy_launcher_or_target(base)
        run(0xe6e8,0xceed,esi=laser,edi=world)
        pulses=tick if death_tick is None else min(tick,death_tick-1)
        intercepted=pulses==5
        assert [get(a+0x70) for a in shots]==[10-2*pulses,10]
        assert [get(a+0x78) for a in shots]==[int(intercepted),0]
        assert get(laser+0x7c)==(-30 if intercepted else 10)
        assert get(laser+0x188)==int(intercepted)
        for a in shots:
            if not get(a+0x78):
                put(stack,0x320000)
                run(0x1e8bd,0x320000,eax=world,edx=a)

    if capture:
        # Force a new volley from the same base against its former side.
        put(base,laser,laser)
        put(base+0x7c,10)
        put(laser+0xc,0)
        put(laser+0x24,1104,1200)
        put(laser+0x7c,10)
        run(0x120c8,0xceed,esi=base,edi=world)
        assert len(shots)==4 and get(shots[2]+0x80)==2
        put(get(world+0x10),shots[2])
        run(0xe6e8,0xceed,esi=laser,edi=world)
        assert get(shots[2]+0x70)==8

for death_tick in (None,1,3): laser_after_launch(death_tick)
laser_after_launch(None,capture=True)
print("CD Point Laser: intact, captured and destroyed launchers OK")


def round_loss(kind,record,loss):
    global draw
    # Replay the initialized round against a stationary hull. Only the
    # actor links move into the raid fixture, preserving the flight state.
    gun,_,_,victim=setup_nomad_raid(False)
    for addr in (0x82cc,0x1f3df,0x411c0):
        cpu.hook_add(UC_HOOK_CODE,skip_creation_service,begin=addr,end=addr)
    a=0x2d0000
    cpu.mem_write(a,record)
    assert get(a+4)==gun and not get(a+8) and get(a+0x1c)==rows[kind*7][11]
    if get(a): put(a,victim)
    put(victim+0x24,160,200)
    put(get(world+0x10),a)
    put(a+0x84,0,0)
    model=get(a+0x1c)
    path=[]
    for tick in range(1,301):
        draw=tick%5
        if loss and tick==(1 if loss=='early' else 2):
            destroy_launcher_or_target(gun if loss=='source' else victim)
            assert not get(a+0x78)
            assert get(a+4)==(0 if loss=='source' else gun)
            if loss!='source': assert not get(a)
        put(stack,0x320000)
        run(0x1eb17,0x320000,eax=get(world+0x10))
        path.append((get(a+0x28),get(a+0x2c)))
        if get(a+0x78): break
    assert 1<len(path)<300,(kind,loss,len(path))
    if loss=='source':
        # Isolate the hit from accuracy. Set a single damaged hull exactly
        # at impact so changes to all eight subsystem values are visible.
        put(world,victim)
        put(victim+0x226,0)
        put(victim+0x24,path[-1][0]-12,path[-1][1]+12)
        for i in range(4): put(victim+0x4c+12*i,50,75)
        if model==117: put(victim+0x70,1)  # Controller exhausts control.
        row=missile_rows[model]
        put(world+0x58907+model*64,*row)
        draw=0
        run(0x15c27,0x163bf,edi=world,ebp=a)
        result=[get(victim+0x4c+12*(i//2)+4*(i%2)) for i in range(8)]
        expected=[v-d for v,d in zip([50,75]*4,row[1::2])]
        if model==117: expected[6]=0
        assert get(victim+0xc)==0
        assert result==expected,(kind,model,result,expected)
        assert not get(gun+0x188)
    return path

samples=[]
for kind,record in flight_records.items():
    baseline=round_loss(kind,record,None)
    for loss in ('source','target'):
        assert round_loss(kind,record,loss)==baseline,(kind,loss)
    r=struct.unpack('<35i',record)
    sx,sy=r[10:12] if r[8] else map(int,struct.unpack_from('<ff',record,0x5c))
    early=round_loss(kind,record,'early') if r[8] and r[0] else baseline
    samples.append([kind,r[7],r[8],int(bool(r[0])),sx,sy,*r[12:16],r[17],r[19],r[31],len(baseline),*baseline[-1],len(early),*early[-1]])

assert {r[1] for r in samples}==(set(range(39))-{33}) | set(range(114,118))
expected_samples=(ROOT/'game/tests/projectile_loss.txt').read_text().splitlines()
assert samples==[list(map(int,line.split())) for line in expected_samples]
print("CD projectile loss: 42 models, launch and mid-flight loss, eight effect fields OK")

# Moving the muzzle 600 pixels east lengthens the flight to the initial
# (0,0) destination when tracking is lost before the first update.
long_round=bytearray(flight_records[9])
struct.pack_into('<i',long_round,0x28,702)
path=round_loss(9,bytes(long_round),'early')
assert (len(path),path[119],path[-1])==(188,(281,70),(9,2))
print("CD model 21: still flying after 120 ticks, arrives on tick 188 OK")

def setup_capture(owner,station,enemy,kind):
    u,gun,foe,_=setup_nomad_raid(False)
    shots=capture_raid_rounds()
    row=rows[kind*7]
    put(u+0xc,2-owner,0,kind)
    put(u+0x17c,row[6],row[4],row[5])
    put(u+0x190,row[7],row[8],row[10])
    put(u+0x1e4,row[11])
    put(gun+0xc,owner,7 if station else 0,69 if station else 38)
    put(foe+0xc,2-owner)
    put(gun+0x226,foe if enemy else 0)
    put(foe+0x226,0)
    for addr in (0x82cc,0x1f3df,0x411c0):
        cpu.hook_add(UC_HOOK_CODE,skip_creation_service,begin=addr,end=addr)
    def place(obj,i,j,size=2):
        for x0,y in hull_cells(get(obj+0x2c),get(obj+0x30)):
            cpu.mem_write(occupancy+x0*120+y,b'\0')
        put(obj+0x24,24*i,24*j,i,j,i,j,i,j)
        for x0 in range(i,i+size):
            for y in range(j-size+1,j+1):cpu.mem_write(occupancy+x0*120+y,b'\1')
    place(gun,40,50,4 if station else 2)
    if enemy:place(foe,35,45)
    return u,gun,foe,shots,place

# Stationary StatCon or a ship which departs after the first approach.
# Run movement before the captured ship's weapon pass, like 0x2F641.
def capture_orders(owner,station=False,enemy=False,scan=True,kind=14,release=False):
    global draw
    u,gun,foe,shots,place=setup_capture(owner,station,enemy,kind)
    change_side(u,owner,gun)
    assert get(u+4)==gun and not get(u)
    if release: put(u+4,0)
    for tick in range(1,4 if enemy else 221):
        if tick==110 and not station:place(gun,46,50)
        draw=30 if tick in (1,110) else 1
        run(0xae58,0x2219,limit=5000000,eax=world)
        draw=0 if scan else 1
        run(0xcb8f,0xceed,esi=u,edi=world,limit=50000)
        if get(u+0x7c)<10:run(0x158fd,0x15964,ebp=u)
        if enemy:
            assert get(u)==foe and get(u+4)==(foe if owner else (0 if release else gun))
            assert len(shots)==int(tick>=2)
        else:
            assert not get(u) and not shots
            linked=not owner or (not scan and not (station and tick>=172))
            assert get(u+4)==(gun if linked else 0),(owner,station,scan,tick,get(u+4))
            cell=36+min(2,(tick-1)//24)
            if tick>=110 and not station:cell=39+((tick-110)//24 if linked else 0)
            assert (get(u+0x2c),get(u+0x30))==(cell,50),(owner,station,scan,tick,cell)

for owner in (0,2):
    for station in (True,False):
        for scan in (True,False): capture_orders(owner,station,scan=scan)
    for kind in (14,15):
        capture_orders(owner,enemy=True,kind=kind)
        if owner==0: capture_orders(owner,enemy=True,kind=kind,release=True)
print("CD capture orders: follow, StatCon approach, scan and independent fire OK")

def capture_hit(u,gun,owner):
    global draw
    put(impact+4,gun)
    put(impact+0x1c,20)
    put(impact+0x28,get(u+0x24)+12,get(u+0x28)-12)
    put(impact+0x7c,5)
    draw=0
    run(0x15c27,0x163bf,edi=world,ebp=impact)
    assert get(u+0xc)==owner and get(u+4)==gun and not get(u)

# Compare actual impacts (including 0x16102 before capture) during the
# first reserved step. Keep the weapon scan out of this movement probe.
def moving_capture(owner,locked,refresh,when,diagonal):
    global draw
    u,gun,_,_=setup_nomad_raid(False)
    put(gun+0x226,0)
    put(u+0xc,2-owner)
    put(gun+0xc,owner,0,38)
    put(gun+0x1a4,*rows[38*7][12:28])
    for i,j in hull_cells(65,50):cpu.mem_write(occupancy+i*120+j,b'\0')
    for i,j in hull_cells(36,45):cpu.mem_write(occupancy+i*120+j,b'\1')
    put(gun+0x24,36*24,45*24,36,45,36,45,36,45)
    goal=40,50+5*diagonal
    put(u+0x34,*goal,*goal)
    put(u+0x70,1)
    for tick in range(1,61):
        draw=30 if tick==when+1 and refresh else 1
        run(0xae58,0x2219,limit=5000000,eax=world)
        if tick==when:
            if locked:put(u,gun)
            capture_hit(u,gun,owner)
            if owner==0 and locked: goal=36,50+diagonal
        if tick==when+1 and refresh: goal=36,45
        dx,dy=tick,tick*diagonal
        if tick>24 and refresh:
            delay=max(0,when+9-24) if owner==0 else 0
            dx,dy=24,24*diagonal-max(0,tick-24-delay)
        elif tick>24 and owner==0 and locked:
            dx,dy=24,24*diagonal
        step_x=(dx+23)//24
        step_y=(dy+23)//24 if tick<=24 or not refresh else diagonal-(24*diagonal-dy+23)//24
        cell=35+step_x,50+step_y
        actual=tuple(get(u+offset) for offset in (0x24,0x28,0x2c,0x30,0x3c,0x40))
        expected=(840+dx,1200+dy,*cell,*goal)
        assert actual==expected,(owner,locked,refresh,when,diagonal,tick,actual,expected)
        assert all(cpu.mem_read(occupancy+i*120+j,1)==b'\1' for i,j in hull_cells(*cell))

for owner in (0,2):
    for locked in (False,True):
        for refresh in (False,True):
            for when in (1,12,23):
                for diagonal in (0,1):moving_capture(owner,locked,refresh,when,diagonal)
print("CD moving capture: 48 cases x 60 ticks, pixels, reserved hulls and destinations OK")

# Gate is the first successful random search. A second succeeds on tick 10.
def capture_fire(owner,kind,ready,moving,gate):
    global draw
    u,gun,foe,shots,_=setup_capture(owner,False,True,kind)
    put(gun+0x1a4,*rows[38*7][12:28])
    draw=1
    if moving:
        put(u+0x34,40,50,40,50)
        for _ in range(12):run(0xae58,0x2219,limit=5000000,eax=world)
    put(u+0x7c,ready)
    put(u+0x70,1)
    capture_hit(u,gun,owner)
    assert get(u+0x178)==int(owner==0)
    lock=1 if owner==0 else (10 if gate==1 and ready<10 else gate)
    fire=max(lock+1,11-ready if ready<10 else 0)
    for tick in range(1,fire+1):
        draw=1
        run(0xae58,0x2219,limit=5000000,eax=world)
        draw=0 if tick in (gate,10) else 1
        run(0xcb8f,0xceed,esi=u,edi=world,limit=50000)
        if get(u+0x7c)<10:run(0x158fd,0x15964,ebp=u)
        actual=get(u),get(u+0x178),len(shots)
        expected=(foe if tick>=lock else 0,0,int(tick==fire))
        assert actual==expected,(owner,kind,ready,moving,gate,tick,actual,expected)

for owner in (0,2):
    for kind in (14,15):
        for ready in (10,6):
            for moving in (False,True):
                for gate in (1,8):capture_fire(owner,kind,ready,moving,gate)
print("CD capture fire: 32 cases, forced search, weapon lock and first shot OK")

def retarget_after_hit(dying=False):
    global draw
    gun,other,base,_=setup_nomad_raid(False)
    shots=capture_raid_rounds()
    for addr in (0x82cc,0x1f3df,0x411c0):
        cpu.hook_add(UC_HOOK_CODE,skip_creation_service,begin=addr,end=addr)
    row=rows[33*7]
    put(gun,base,base)
    put(gun+0xc,0,0,33)
    put(gun+0x24,1056,1200,44,50)
    put(gun+0x17c,row[6],row[4],row[5])
    put(gun+0x190,row[7],row[8],row[10])
    put(gun+0x1a4,*row[12:28])
    put(gun+0x1e4,row[11])
    put(base+0xc,2)
    put(base+0x4c,1,100)
    put(base+0x226,0)
    put(world+4,base)
    put(other+0x24,1152,1200,48,50)
    put(world+0x58907+16*64,*missile_rows[16])
    draw=0
    put(base+0xe8,-1)
    # Skip hit graphics, death graphics and spent missile disposal.
    def skip_fx(machine,addr,*args):
        machine.reg_write(x.UC_X86_REG_EIP,{0x163bf:0x16608,0x15872:0x158d8,0x16833:0x16a2e}[addr])
    for addr in (0x163bf,0x15872,0x16833):
        cpu.hook_add(UC_HOOK_CODE,skip_fx,begin=addr,end=addr)
    if dying:
        # ORDER-01. Only the object pass tests the shield, so a hull hit on
        # the previous tick still fires before it is unlinked.
        put(gun+0x4c,0,100)
        put(gun+0xe8,-1)
        put(gun+0x21d,-1)
        run(0xcb8f,0xceed,esi=gun,edi=world,limit=50000)
        assert len(shots)==1 and get(world)==gun
        put(get(world+0x10),shots[0])
        put(stack,0x320000)
        run(0x143e0,0x15872,eax=world,limit=50000)
        assert get(shots[0]+4)==0 and get(shots[0])==base
        return
    for tick in range(1,62):
        draw={18:1,19:9,20:0}.get(tick,1)
        run(0xcb8f,0xceed,esi=gun,edi=world,limit=50000)
        assert len(shots)==1+int(tick==61)
        if tick in (1,61):put(get(world+0x10),shots[-1])
        draw=0
        put(stack,0x320000)
        run(0x1eb17,0x320000,eax=get(world+0x10))
        run(0x143e0,0x16a2e,eax=world,limit=50000)
        assert (get(base+0x4c)==0)==(tick>=17)
        assert get(other+0x226)==(base if tick<=17 else 0)
        assert get(gun)==(base if tick<=17 else 0 if tick<20 else other)
        if tick==17:
            assert get(shots[0]+0x78)==1
            put(get(world+0x10),0,0)
    assert get(shots[1])==other

retarget_after_hit()
print("CD Explorer: impact 17, removal 18, new lock 20, next launch 61 OK")
retarget_after_hit(True)
print("CD Explorer: shield 0 still fires, then the object pass unlinks it OK")

# CAMP-03. Initialise the host without a guest, then feed the actual
# CAMP records to the CD reader. Capture constructor arguments before
# allocation so that the comparison does not depend on rendering.
cpu=fresh_cpu()
def solo_loader(machine,addr,size,_):
    if addr==0x3c121:  # skip copying the default player name
        sp=machine.reg_read(x.UC_X86_REG_ESP)
        machine.reg_write(x.UC_X86_REG_EIP,get(sp))
        machine.reg_write(x.UC_X86_REG_ESP,sp+4)
    else:
        created.append((machine.reg_read(x.UC_X86_REG_EDX),
                        machine.reg_read(x.UC_X86_REG_EBX),
                        machine.reg_read(x.UC_X86_REG_ECX),get(stack-8)))
        machine.reg_write(x.UC_X86_REG_ESP,stack)
        machine.reg_write(x.UC_X86_REG_EIP,0x28a3d)

for addr in (0x3c121,0x28d0d):
    cpu.hook_add(UC_HOOK_CODE,solo_loader,begin=addr,end=addr)
run(0x269c8,0x26a0b,ecx=0xd00c0)
put(0xce8b8,0)
put(0x58846,-1)
run(0x2b3fa,0x2b44e)
assert [cpu.mem_read(0xd0d46+29*i,1)[0] for i in range(4)]==[2,0,1,1]
data=ROOT/'game/assets/data'
charts=json.loads((data/'galaxy.json').read_text())
assert len(charts)==31
for number in charts:
    source=json.loads((ROOT/f'original/fields/CAMP{number}.json').read_text())
    records=[o for o in source['initial'] if o]
    numbers=iter([n for o in records for n in o]+[-100000])
    created=[]
    run(0x28a3d,0x28f24,limit=100000,esi=0xd4554)
    imported=json.loads((data/f'camp{number}.json').read_text())['objects']
    assert created==[(o['owner'],o['type'],o['x'],o['y']) for o in imported],number
    assert sum(owner==0 and kind==6 for owner,kind,_,_ in created)==1
    assert not any(o[0]==1 and o[38]<-1 for o in records)
print(f"CD solo loader: {len(charts)} campaign rosters, owners and positions OK")

# SAVE-01. Use the actual sector writer and reader, replacing DOS text
# output with an integer stream. Allocate one hull in a fixed slot.
def resume_hull(kind,owner):
    global cpu,numbers,draw
    cpu=fresh_cpu()
    draw=1
    stream=[]
    def save_int(machine,addr,size,_):
        stream.append(struct.unpack('<i',struct.pack('<I',machine.reg_read(x.UC_X86_REG_EDX)))[0])
        skip_creation_service(machine,addr,size,_)
    cpu.hook_add(UC_HOOK_CODE,save_int,begin=0x43404,end=0x43404)
    for addr in (0x3bd20,0x3be38,0x6bc3,0xc4a4):
        cpu.hook_add(UC_HOOK_CODE,skip_creation_service,begin=addr,end=addr)
    row=rows[kind*7]
    put(ship+0xc,owner,0,kind)
    put(ship+0x2c,35,50)
    for i in range(4): put(ship+0x4c+12*i,row[i],row[i])
    put(ship+0x17c,row[6],row[4],row[5])
    put(ship+0x190,row[7],row[8],row[10])
    put(ship+0xbc,row[9])
    put(ship+0x1e4,row[11])
    put(ship+0x1a4,*row[12:28])
    for ready in (-49,6,9):
        put(ship+0x7c,ready)
        stream.clear()
        run(0x29f7e,0x2a1d1,ecx=ship,esi=0xd4554)
        if ready==-49: first=stream.copy()
        assert stream==first and len(stream)==43
    numbers=iter(stream)
    put(0x13d98,target,nav_view,0x240000)
    put(0x13d94+0x7f56+52*owner,0)
    put(0x13d94+0x1c,0xd00c0)
    put(0x58896,1)
    put(0x58846,25,32)
    cpu.mem_write(0xd0d46+owner*29,bytes([2 if not owner else 1]))
    put(target+0x7c,9)
    run(0x28a3d,0x28f24,esi=0xd4554,limit=50000)
    if kind==6:
        run(0x3701c,0x37052)
        assert (get(target+0x2c),get(target+0x30))==(25,32)
    assert (get(target+0x7c),get(target+0x194))==(0,row[8])
    assert (get(target+0xac),get(target+0xb4))==(0,15 if kind==6 else 0)
    return bytes(cpu.mem_read(target,0x222))

spread=resume_hull(14,2)
resume_hull(6,0)
# The cargo effect follows the shuttle, retaining its original offset.
put(0x79e64,impact,impact)
put(impact+8,105,1)
put(impact+0x10,135+20*24,25+30*24)
put(world+0x10,0x240000)
put(0x240004,ship)
put(second+0x28,135+20*24-3,25+30*24+2)
run(0x15a27,0x15a4f,edi=world,ebp=second,esi=impact)
put(ship+0x28,135+22*24,25+31*24+4)
run(0x1f548,0x1f587,eax=0x79e64,edx=1)
assert (get(impact+0x10),get(impact+0x14))==(135+22*24+3,25+31*24+2)
run(0x29d61,0x29e52,ebx=impact,edi=grid)
marker=get(grid+4*(22*120+31))
assert marker==3 and get(grid+4*(20*120+30))==0
for variant in range(3):
    put(stack+0xd0,marker)
    put(stack+0x110,22,31)
    draw=iter([6,6,variant])
    run(0x286a5,0x28789)
    assert cpu.reg_read(x.UC_X86_REG_EBX)==135+22*24
    assert cpu.reg_read(x.UC_X86_REG_ECX)==25+32*24
    assert cpu.reg_read(x.UC_X86_REG_EDX)==103+variant
    put(impact+8,103+variant)
    put(world,target)
    put(world+0x800a,0)
    run(0x15c10,0x15a84,edi=world,ebp=world,eax=impact)
    assert get(world+0x800a)==variant+1
put(world+0xc,0x79e64)
put(impact,0)
put(impact+0x10,135+22*24,25+32*24)
assert (get(target+0x24),get(target+0x28))==(135+25*24,25+32*24+23)
draw=1
for tick in range(1,16):
    run(0x89bf,0x8a05,esi=target)
    end=0xceed if tick<=10 else (0xdd48 if tick<15 else 0xdd3a)
    run(0xdbf0,end,esi=target,edi=world)
    if get(target+0x7c)<10: run(0x158fd,0x15964,ebp=target)
assert get(stack-32)==135+22*24 and get(stack-28)==25+32*24
print("CD return: moving cargo, cell 22/31, three crystal sizes and launch on tick 15 OK")

u,gun,foe,shots,_=setup_capture(2,False,True,14)
cpu.mem_write(u,spread)
put(u+0x24,35*24,50*24)
# Charging follows the guns (0x15954), so the search opens at ten on tick 11.
for tick in range(1,13):
    draw=1
    run(0xae58,0x2219,limit=5000000,eax=world)
    draw=0 if tick==11 else 1
    run(0xcb8f,0xceed,esi=u,edi=world,limit=50000)
    if get(u+0x7c)<10: run(0x158fd,0x15964,ebp=u)
    assert (get(u),len(shots))==(foe if tick>=11 else 0,int(tick==12)),(tick,get(u),len(shots))
print("CD return: Spreadfire reset, scan 11, shot 12 OK")

# 0xFD52 swaps only classes 0, 1, 4 and 5, the 46x46 hulls. It exchanges the
# lower-left anchors and drops everyone else's movement target (+4) on either.
switcher_cpu=fresh_cpu()
main_cpu,cpu=cpu,switcher_cpu
def skip_swap_service(machine,addr,size,_):
    sp=machine.reg_read(x.UC_X86_REG_ESP)
    machine.reg_write(x.UC_X86_REG_EIP,get(sp))
    machine.reg_write(x.UC_X86_REG_ESP,sp+4)
for addr in (0x3656c,0x82cc,0x1f3df):
    cpu.hook_add(UC_HOOK_CODE,skip_swap_service,begin=addr,end=addr)
view,watcher=0x240000,0x250000
for cls in range(9):
    put(world,watcher)
    put(world+8,view)
    put(world+0xc,0)
    put(watcher+4,target)
    put(watcher+0x226,0)
    for u,i,j in ((ship,20,30),(target,40,50)):
        put(u+0xc,2,cls if u==target else 0)
        put(u+0x24,24*i,24*j,i,j)
        put(u+0xb8,0)
    put(ship,target)
    accepted=cls in (0,1,4,5)
    run(0xfd52,0x1000b if accepted else 0xceed,esi=ship,edi=world)
    where=lambda u:tuple(get(u+n) for n in (0x24,0x28,0x2c,0x30))
    a,b=(480,720,20,30),(960,1200,40,50)
    assert (where(ship),where(target))==((b,a) if accepted else (a,b)),cls
    assert get(watcher+4)==(0 if accepted else target),cls
print("CD Switcher: classes 0, 1, 4 and 5 trade anchors, other hulls are refused OK")

# Full weapon passes from a fresh order. Both hulls finish the current step,
# the gun link keeps the request. Neither charge nor distance is tested.
put(world+0x1c,0x260000)
cpu.mem_write(0x260000+0xc86+2*29,b'\x02')
draw=1
for busy in (None,ship,target):
    for u,i,j in ((ship,20,30),(target,90,80)):
        cpu.mem_write(u,bytes(0x230))
        put(u+0xc,2,0,35 if u==ship else 33)
        put(u+0x24,24*i,24*j,i,j)
    put(ship+4,target)
    put(ship+0x194,-100)
    put(ship+0x198,100)
    put(world,watcher)
    put(watcher+4,target)
    put(watcher,target)
    if busy:
        put(busy+0xb8,1)
        put(busy+0x34,99,99,99,99)
        for _ in range(2):
            run(0xcb8f,0xceed,esi=ship,edi=world)
            assert (get(ship),get(ship+4),get(ship+0x7c),get(watcher+4))==(target,0,0,target)
            assert (get(ship+0x2c),get(target+0x2c))==(20,90)
            assert [get(busy+n) for n in (0x34,0x38)]==[get(busy+0x2c),get(busy+0x30)]
        put(busy+0xb8,0)
    run(0xcb8f,0xceed,esi=ship,edi=world)
    assert (get(ship+0x2c),get(ship+0x30),get(target+0x2c),get(target+0x30))==(90,80,20,30)
    # The watcher forgets its destination and keeps the weapon lock.
    assert (get(ship),get(ship+0x7c),get(watcher+4),get(watcher))==(0,-100,0,target)
cpu=main_cpu
print("CD Switcher: waits for both steps, ignores charge and range, drops pursuit OK")
