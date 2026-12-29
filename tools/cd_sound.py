"""Volume of Star Command Revolution CD 1.0 field effects by distance.

Runs the original effect routine 0x3656C with the sound library replaced.
Usage: uv run --no-project --with unicorn==2.1.4 python tools/cd_sound.py
"""
import struct
from unicorn import UC_HOOK_CODE, Uc, UC_ARCH_X86, UC_MODE_32
from unicorn import x86_const as x
import cd_engine as cd

D,STACK,END=cd.DATA,0x3008000,0x90000
cpu=Uc(UC_ARCH_X86,UC_MODE_32)
for base,size in ((0,0x100000),(D,0x200000),(0x3000000,0x10000)): cpu.mem_map(base,size)
cpu.mem_write(0,bytes(cd.CODE_IMG))
cpu.mem_write(D,bytes(cd.DATA_IMG))
put=lambda addr,*values: cpu.mem_write(addr,struct.pack(f'<{len(values)}i',*values))
busy,volumes=set(),[]

def leaf(m,addr,*_):
    sp=m.reg_read(x.UC_X86_REG_ESP)
    back,first,second=struct.unpack('<3i',m.mem_read(sp,12))
    if addr==0x4c7e0: m.reg_write(x.UC_X86_REG_EAX,4 if first in busy else 2)  # status
    if addr==0x4d390: m.reg_write(x.UC_X86_REG_EAX,900)                        # play
    if addr==0x4cb30: volumes.append(second)                                   # volume
    m.reg_write(x.UC_X86_REG_ESP,sp+4)
    m.reg_write(x.UC_X86_REG_EIP,back)
for addr in (0x4c7e0,0x4d390,0x4cec0,0x4cb30): cpu.hook_add(UC_HOOK_CODE,leaf,begin=addr,end=addr)
put(D+0xfe10,1)
put(D+0x4228,1)
put(D+0xfa94,*range(1000,1175))

def play(fx,px,py):
    volumes.clear()
    put(STACK,END)
    for reg,value in (('ESP',STACK),('EAX',fx),('EDX',px),('EBX',py)):
        cpu.reg_write(getattr(x,'UC_X86_REG_'+reg),value&0xffffffff)
    cpu.reg_write(x.UC_X86_REG_FPCW,0x37f)
    cpu.emu_start(0x3656c,END,count=20000)
    assert cpu.reg_read(x.UC_X86_REG_EIP)==END
    return volumes[-1] if volumes else None

def expected(d):
    if 0<d<500: return 25+d*63//500
    if 500<d<1000: return 5+(d-500)*32//1000
    return 10

for d in (0,1,50,100,240,300,499,500,501,600,750,999,1000,1001,2000,3000):
    # The larger axis counts, from the center of the 480x360 view.
    assert play(2,240+d,180)==play(2,240,180-d)==play(2,240-d,180+d//2)==expected(d),d
    wave=play(0x43,240+d,180)
    assert wave==(40 if 0<d<500 else 30 if 500<d<1000 else 10),(d,wave)
    print(f'{d:5} px  effect {expected(d):3}  academy wave {wave}')
assert play(0x3e,-1,-1)==90
for i in range(8):
    put(D+0xfdb4+4*i,50+i)
    busy.add(50+i)
assert play(2,300,180) is None and play(0x3e,-1,-1)==90
print('interface 90, field effects stop at eight channels')
