"""Rebuild the local Godot assets for BASIC from the user's extracted CD only."""
import json
from pathlib import Path
import shutil
import subprocess
import struct
import zlib

from ship_info import descriptions

ROOT = Path(__file__).resolve().parents[1]
CD = ROOT / 'original'
OUT = ROOT / 'game/assets'
OUT.mkdir(exist_ok=True, parents=True)

def read(path):
    return json.loads((CD / path).read_text(encoding="utf-8"))

def copy(path, newname=None):
    target = OUT / (newname or Path(path).name)
    if not target.exists() or (CD / path).read_bytes() != target.read_bytes():
        shutil.copyfile(CD / path, target)

field = read('fields/BASIC.json')
objects = read('fields/BASIC-objects.json')
hints = read('fields/BASIC-hints.ru.json')
allowed = set(map(int, (CD / 'tables/TERRSTAT.TXT').read_text().split()))
allowed.add(-1)
assert field['banks'] == [2, 1, 16] and len(field['terrain']) == 120
hint_tiles = {hint['tile'] + k for hint in hints for k in range(25)}
walkable = allowed | hint_tiles
terrain = field['terrain']
assert set(v for row in terrain for v in row if v >= 6000) == hint_tiles
assert all(terrain[o['y']][o['x']] in walkable for o in objects)
resources = [[x,y,v] for y,row in enumerate(field['layer']) for x,v in enumerate(row) if v != 100]
assert all(terrain[y][x] in walkable for x,y,_ in resources)
level = dict(terrain=terrain, blocked=[[x,y] for y,row in enumerate(terrain)
            for x,v in enumerate(row) if v not in walkable],
            objects=objects, initial=field['parameters'][0], costs=read('tables/COSTSTAT.json'),
            resources=resources, hints=hints, sprites=read('ships/basic-units.json'))
# Every row is in file order, including Engine before Tech.
units = read('tables/units.json')
(OUT / 'traits.json').write_text(json.dumps(descriptions(units),ensure_ascii=False,separators=(',',':')),encoding='utf8')
ships = [[level["stats"] for level in unit["levels"]] for unit in units]
assert all(len(levels)==7 and all(len(row)==29 for row in levels) for levels in ships)
(OUT / 'ship_stats.json').write_text(json.dumps(ships,separators=(',',':')),encoding='utf8')
for bank in (1,2):
    copy(f'tiles/TERRAIN{bank}.png')
for sheet in ['basic-units','resources','solinite','shuttle','selection']:
    copy(f'ships/{sheet}.png')
# Decode the combat strips directly so that a previous CD extraction still works.
def combat_sheet():
    raw = (CD/'cd/STARCOM/DATA/MISC.HRM').read_bytes()
    palette = (CD/'palette.rgb').read_bytes()
    # MISC.HRM stores bottom-up frames. Each spark colour has a fourth,
    # unused variant (0x1F1CF picks 89 + 4*channel + random(3)).
    def strips(offset, size, frames, rows):
        pixels = []
        for row in rows:
            for y in reversed(range(size)):
                line = bytearray()
                for frame in range(frames):
                    start = offset + ((row*frames+frame)*size+y)*size
                    line.extend(raw[start:start+size])
                assert len(line) == frames*size
                pixels.append(line)
        return pixels

    # Keep DOS IDs as atlas rows. The two loader loops at 0x9B7 and
    # 0xA54 have variable strip lengths. 0xF81 loads four large models.
    pixels = []
    def append_strip(offset, size, frames):
        pixels.extend(line.ljust(460,b'\0') for line in strips(offset,size,frames,[0]))
        return offset + size*size*frames

    offset = 480805
    for model in range(39):
        count = 3 if model in (1,7,11,17,22,31) else 16 if model in (4,12,15,28,29,34) else 9
        offset = append_strip(offset,23,count)
    assert offset == 669658
    # CD 0xAE4 and 0xB47: four debris banks, then six production strips.
    write_atlas("particles.png",strips(offset,23,16,range(30)),palette)
    offset = 1195290
    for model in range(114,118):
        offset = append_strip(offset,46,9)
    assert offset == 1271466
    # Impacts 0..28, 42, then 16 directions of the missile wake (43..58).
    offset = 128176
    for effect in range(29):
        size,count = (23,5) if effect<26 else (46,5) if effect==26 else (72,6)
        offset = append_strip(offset,size,count)
    assert offset == 269734
    offset = append_strip(427376,23,5)
    for direction in range(16):
        offset = append_strip(offset,23,6)
    assert offset == 480805
    offset = 1271466
    for effect in range(84,88):
        offset = append_strip(offset,92,5)
    assert offset == 1440746
    write_atlas("projectiles.png",pixels,palette)

    # CD 0x6E0 and 0x7B1, Teleportal (29) and Switcher (32).
    write_atlas("transit.png", strips(269734,46,10,[0]) + strips(324750,46,10,[0]), palette)

    # CD 0x166C..0x1764, effects 118..121. The small pair follows
    # the large pair. Debris 59..88 has six strips per player colour.
    write_atlas("explosions.png", strips(1829792,64,14,range(2)), palette)
    write_atlas("explosions-small.png", strips(1944480,46,14,range(2)), palette)
    variants = [4*c+v for c in range(5) for v in range(3)]
    write_atlas("sparks.png", strips(923555,23,4,variants), palette)
    write_atlas("waves.png", strips(1440746,46,8,range(6)), palette)
    write_atlas("waves-small.png", strips(1542314,23,8,range(6)), palette)

def write_atlas(name,pixels,palette):
    def chunk(tag, data):
        return struct.pack('>I',len(data))+tag+data+struct.pack('>I',zlib.crc32(tag+data))
    header = struct.pack('>IIBBBBB',len(pixels[0]),len(pixels),8,3,0,0,0)
    body = zlib.compress(b''.join(b'\0'+line for line in pixels))
    png = (b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',header)+chunk(b'PLTE',palette)
           +chunk(b'tRNS',b'\0')+chunk(b'IDAT',body)+chunk(b'IEND',b''))
    (OUT/name).write_bytes(png)

def turret_sheet():
    # CD 0x8729: only the upper strip is mirrored. Lower frame 9 stays fixed.
    pixels = []
    for owner in range(4):
        raw = (CD/f'cd/STARCOM/DATA/SHIPS{owner}.HRM').read_bytes()
        for tower in range(4):
            start = (1342+tower*20)*529
            for y in range(46):
                line = bytearray()
                for direction in range(16):
                    frame = min(direction,16-direction) if y<23 else 9
                    offset = start + (frame*23+22-y%23)*46
                    row = raw[offset:offset+46]
                    line.extend(row[::-1] if y<23 and direction>8 else row)
                pixels.append(line)
    write_atlas("turrets.png", pixels, (CD/'palette.rgb').read_bytes())

def terran_sheet():
    raw = (CD/'cd/STARCOM/DATA/SHIPS0.HRM').read_bytes()
    # Ship bank 4, two droid strips and station halves.
    strips = [(34+i,902+i*36,46,46,9) for i in range(5)]
    strips += [(42,1126,23,23,9),(43,1135,23,23,9),
               (65,1484,23,92,1),(69,1560,46,92,1)]
    pixels = []
    for kind,block,w,h,count in strips:
        level['sprites'][str(kind)] = [len(pixels),w*2 if count==1 else w,h]
        for y in reversed(range(h)):
            line = bytearray()
            for i in range(count):
                start = block*529 + (i*h+y)*w
                line.extend(raw[start:start+w])
            if count==1:
                line.extend(line[::-1])
            pixels.append(line.ljust(414,b'\0'))
    write_atlas("terran.png",pixels,(CD/'palette.rgb').read_bytes())

def carrier_sheet():
    # CD 0x7382..0x76FD. Each mobile hull has three pads sharing a sprite bank.
    misc = (CD/'cd/STARCOM/DATA/MISC.HRM').read_bytes()
    pixels = []
    level['wings'] = {}
    def strip(raw,offset,size,count,mirror=False):
        first = len(pixels)
        for y in reversed(range(size)):
            line = bytearray()
            for i in range(count):
                start = offset + (i*size+y)*size
                row = raw[start:start+size]
                assert len(row)==size
                line.extend(row)
                if mirror:
                    line.extend(row[::-1])
            pixels.append(line.ljust(9*46,b'\0'))
        return first

    for owner in range(4):
        raw = (CD/f'cd/STARCOM/DATA/SHIPS{owner}.HRM').read_bytes()
        for race,kind in enumerate([7,18,29,40]):
            first = 248+278*race
            hull = strip(raw,first*529,46,3,True)
            if owner==0:
                level['sprites'][str(kind)] = [hull,92,46]
            deck = strip(raw,(first+12)*529,23,16)
            flight = strip(raw,(first+28)*529,23,9)
            level['wings'].setdefault(str(kind),[]).append([hull,deck,flight])
        deck = strip(raw,1584*529,46,8)
        flight = strip(misc,345910+owner*9*46*46,46,9)
        level['wings'].setdefault('56',[]).append([None,deck,flight])
    write_atlas("carriers.png",pixels,(CD/'palette.rgb').read_bytes())

def swivel_sheet():
    # CD 0x942B draws a 46x23 overlay independently of the hull.
    banks = [(CD/f'cd/STARCOM/DATA/SHIPS{i}.HRM').read_bytes() for i in range(4)]
    pixels = []
    for index,kind in enumerate([0,1,2,3,4,5,13,14,15,16,66]):
        height = 92 if kind==66 else 46
        level['sprites'][str(kind)] = [len(pixels),height,height]
        hull = 1488 if kind==66 else (0 if kind<6 else 310) + (kind%11)*36
        for raw in banks:
            for start,h in [(hull,height),(1144+index*18,23)]:
                for y in reversed(range(h)):
                    line = bytearray()
                    for direction in range(16):
                        frame = 0 if h==92 else min(direction,16-direction)
                        offset = start*529+(frame*h+y)*46
                        row = raw[offset:offset+46]
                        line.extend(row[::-1] if direction>8 else row)
                        if h==92:
                            line.extend(row[::-1])
                            break
                    pixels.append(line.ljust(16*46,b'\0'))
    write_atlas("swivels.png",pixels,(CD/'palette.rgb').read_bytes())

def patrol_sheet():
    # Nine directions, mirrored horizontally by sector.gd.
    pixels = []
    for owner, start, size in [(2,570,23),(2,579,23),(3,848,23),(3,857,23),
                               (2,292,23),(2,301,23)]:
        raw = (CD/f'cd/STARCOM/DATA/SHIPS{owner}.HRM').read_bytes()
        for row in reversed(range(size)):
            line = bytearray(9*46)
            for i in range(9):
                src = start*529+(i*size+row)*size
                line[i*size:(i+1)*size] = raw[src:src+size]
            pixels.append(line)
    write_atlas("patrol.png", pixels, (CD/'palette.rgb').read_bytes())

def production_sheet():
    raw = (CD/'cd/STARCOM/DATA/MISC.HRM').read_bytes()
    pixels = []
    # Four factions, three button states. The build slots and lamp follow
    # their DOS order, with rows stored bottom first inside each frame.
    for offset, w, h, cols, rows in [(1016682,36,32,3,4), (1030506,50,40,8,8),
                                      (1567706,100,100,4,4)]:
        for j in range(rows):
            for y in reversed(range(h)):
                line = bytearray(400)
                for i in range(cols):
                    src = offset + ((j*cols+i)*h+y)*w
                    line[i*w:(i+1)*w] = raw[src:src+w]
                pixels.append(line)
    write_atlas("production.png",pixels,(CD/'palette.rgb').read_bytes())

def station_sheet():
    # CD class 5: consecutive 23x46 left halves in each owner's bank.
    pixels = []
    for owner in range(4):
        raw = (CD/f'cd/STARCOM/DATA/SHIPS{owner}.HRM').read_bytes()
        for kind,block,count in [(54,1422,8),(55,1438,3),(56,1444,3),(57,1450,3)]:
            if owner==0:
                level['sprites'][str(kind)] = [len(pixels),46,46]
            for y in reversed(range(46)):
                line = bytearray()
                for frame in range(count):
                    start = (block+2*frame)*529+y*23
                    half = raw[start:start+23]
                    line.extend(half+half[::-1])
                pixels.append(line.ljust(8*46,b'\0'))
    # Repair Matrix halves are in block 1536 of each player's bank.
    level['sprites']['68'] = [len(pixels),92,92]
    for owner in range(4):
        raw = (CD/f'cd/STARCOM/DATA/SHIPS{owner}.HRM').read_bytes()
        for y in reversed(range(92)):
            start = 1536*529+y*46
            half = raw[start:start+46]
            pixels.append((half+half[::-1]).ljust(8*46,b'\0'))
    write_atlas("stations.png",pixels,(CD/'palette.rgb').read_bytes())

def facility_sheet():
    # HRM stores bottom-up, mirrored halves. Keep four player colours per type.
    banks = [(CD/f'cd/STARCOM/DATA/SHIPS{i}.HRM').read_bytes() for i in range(4)]
    pixels = []
    for first,width,height,block in [(58,23,92,1456),(70,72,144,1620)]:
        for kind in range(first,first+4):
            level['sprites'][str(kind)] = [len(pixels),width*2,height]
            offset = block*529+(kind-first)*width*height
            for raw in banks:
                for y in reversed(range(height)):
                    start = offset+y*width
                    half = raw[start:start+width]
                    assert len(half)==width
                    pixels.append((half+half[::-1]).ljust(144,b'\0'))
    write_atlas("facilities.png",pixels,(CD/'palette.rgb').read_bytes())

facility_sheet()
production_sheet()
station_sheet()
carrier_sheet()
swivel_sheet()
terran_sheet()
(OUT / 'basic.json').write_text(json.dumps(level,ensure_ascii=False,separators=(',',':')),encoding='utf8')
combat_sheet()
turret_sheet()
patrol_sheet()
missiles = [list(map(int,r.split())) for r in (CD/'cd/STARCOM/DATA/MISSSTAT.TXT').read_text().splitlines() if r.strip()]
assert len(missiles[115]) == 16
(OUT/'blast.json').write_text(json.dumps(missiles[115]))
for n in [5,6,7,8,29,16,17,18,19,20,21,30,31,32,33,36,37,38,39,40,41,42,43,44,65,35,45,47,48,49,59,61,62,64,67,68,79,90,101,115,117]:
    copy(f'audio/fx-{n:03}.wav')
music = OUT/'score.ogg'
if not music.exists() or music.stat().st_mtime < (CD/'track02.wav').stat().st_mtime:
    subprocess.run(['ffmpeg','-nostdin','-loglevel','error','-y','-i',str(CD/'track02.wav'),
                    '-c:a','libvorbis','-q:a','4',str(music)],check=True)
print(len(objects), 'objects,',len(resources),'resource markers,',len(hints),'hints')
