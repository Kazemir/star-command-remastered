"""Rebuild the local Godot assets for BASIC from the user's extracted CD only."""
import json
from pathlib import Path
import shutil
import subprocess
import struct
import zlib

from galaxy import prepare_galaxy
from shipsc import campaign_sheet
from ship_info import descriptions

ROOT = Path(__file__).resolve().parents[1]
CD = ROOT / 'original'
OUT = ROOT / 'game/assets'
FOLDERS = {'.png': 'textures', '.wav': 'sounds', '.ogg': 'music', '.ogv': 'videos', '.json': 'data'}
for folder in FOLDERS.values():
    (OUT / folder).mkdir(exist_ok=True, parents=True)

# Move the old flat cache once, keeping import settings and video UIDs.
# Never overwrite an existing destination when upgrading a partial cache.
for old in OUT.iterdir():
    if not old.is_file():
        continue
    source = old.with_suffix('') if old.suffix in ('.import', '.uid') else old
    if source.suffix in FOLDERS:
        dest = OUT / FOLDERS[source.suffix] / old.name
        if not dest.exists():
            old.rename(dest)

generated = set()

def output(name):
    relative = Path(FOLDERS[Path(name).suffix]) / name
    generated.add(relative.as_posix())
    return OUT / relative


def read(path):
    return json.loads((CD / path).read_text(encoding="utf-8"))

def copy(path, newname=None):
    target = output(newname or Path(path).name)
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
output('traits.json').write_text(json.dumps(descriptions(units),ensure_ascii=False,separators=(',',':')),encoding='utf8')
ships = [[level["stats"] for level in unit["levels"]] for unit in units]
assert all(len(levels)==7 and all(len(row)==29 for row in levels) for levels in ships)
output('ship_stats.json').write_text(json.dumps(ships,separators=(',',':')),encoding='utf8')
# PCX screens extracted from the CD. BACK has no baked-in menu buttons.
for screen in ('BACK','CREDITS','INTCAMP4','CAMPLOSE','WIN2'):
    copy(f'screens/{screen}.png')
for bank in range(1,6):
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

    # CD 0x181: regular pointer, dismantle and placement, five frames each.
    write_atlas("cursors.png",strips(0,23,5,range(3)),palette)

    # CD 0x4EC: three sets of 9 bottom-up fog tiles, immediately before
    # the impact strips. Column 0 is opaque, 1..8 are edges and corners.
    write_atlas("fog.png",strips(112624,24,9,range(3)),palette)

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
    transfers = strips(269734,46,10,[0]) + strips(324750,46,10,[0])
    # 0x1F5BA composes effect 30 from successive top/bottom tiles and
    # their horizontal reflections. 0x885 loads ten small frames for 37.
    for tile in range(2):
        for y in reversed(range(46)):
            line = bytearray()
            for pair in range(5):
                start = 290894+((2*pair+tile)*46+y)*46
                half = raw[start:start+46]
                line.extend(half+half[::-1])
            transfers.append(line)
    transfers.extend(line.ljust(460,b'\0') for line in strips(422086,23,10,[0]))
    write_atlas("transfers.png",transfers,palette)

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
    output(name).write_bytes(png)

def screen_pixels(name):
    pcx = (CD/'cd/STARCOM/DATA'/name).read_bytes()
    assert pcx[:4] == bytes([10,5,1,8]) and pcx[65:68] == bytes([1,128,2])
    assert pcx[-769] == 12 and pcx[-768:] == (CD/'palette.rgb').read_bytes()
    stream = iter(pcx[128:-769])
    screen = bytearray()
    for code in stream:
        if code >= 192:
            screen.extend(bytes([next(stream)]) * (code & 63))
        else:
            screen.append(code)
    assert len(screen) == 640*480
    return screen

def console_sheet():
    # The production corner of the battle screen: lamp, race buttons and 16
    # slots. Rows 380..383 above it belong to the resource gauges.
    screen = screen_pixels('MAINB.PCX')
    write_atlas("console.png",[bytes(screen[y*640:y*640+617]) for y in range(384,480)],(CD/'palette.rgb').read_bytes())

def flagship_sheet():
    # CD 0x2C3DA: two columns per model, eight 23x46 halves per column.
    data = CD/'cd/STARCOM/DATA'
    screen = screen_pixels('MOTHER1.PCX')

    def half(model, frame, y):
        start = (frame%8*47+y)*640 + (model*2+frame//8)*24
        return screen[start:start+23]

    # Validate orientation and frame order against the standard bottom-up hull.
    standard = b''.join(half(0,f,y) for f in range(16) for y in reversed(range(46)))
    assert standard == (data/'SHIPS0.HRM').read_bytes()[216*529:248*529]
    # Project and application icon: standard flagship, closed bay, frame 0.
    # Preserve the CD palette and transparent index 0 at integer pixel scale.
    scale = 20
    pad = (1024 - 46 * scale) // 2
    icon = [bytes(1024)] * pad
    for y in range(46):
        left = half(0, 0, y)
        row = bytes(pad) + b''.join(bytes([v]) * scale for v in left + left[::-1]) + bytes(pad)
        icon.extend([row] * scale)
    icon.extend([bytes(1024)] * pad)
    write_atlas("icon.png", icon, (CD/'palette.rgb').read_bytes())

    pixels = []
    for model in range(1,7):
        for y in range(46):
            line = bytearray()
            for frame in range(16):
                left = half(model,frame,y)
                line.extend(left+left[::-1])
            pixels.append(line)
    write_atlas("secret-flagships.png",pixels,(CD/'palette.rgb').read_bytes())

def turret_sheet():
    for kind in range(50,54):
        level['sprites'][str(kind)] = [(kind-50)*46,46,46]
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

def fleet_sheet():
    # Nine directions for ships without a separate swivel and for all droids.
    pixels = []
    banks = [(CD/f'cd/STARCOM/DATA/SHIPS{i}.HRM').read_bytes() for i in range(4)]
    for race,start in enumerate([0,310,588,866]):
        for slot in (0,1,2,3,4,5,9,10):
            kind = race*11+slot
            if kind in SWIVELS:
                continue
            size = 23 if slot>=9 else 46
            block = 292+278*race+9*(slot-9) if size==23 else start+36*slot
            level['sprites'][str(kind)] = [len(pixels),size,size]
            for raw in banks:
                for y in reversed(range(size)):
                    line = bytearray()
                    for i in range(9):
                        offset = block*529+(i*size+y)*size
                        line.extend(raw[offset:offset+size])
                    pixels.append(line.ljust(414,b'\0'))
    write_atlas("fleet.png",pixels,(CD/'palette.rgb').read_bytes())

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

SWIVELS = [0,1,2,3,4,5,13,14,15,16,66]

def swivel_sheet():
    # CD 0x942B draws a 46x23 overlay independently of the hull.
    banks = [(CD/f'cd/STARCOM/DATA/SHIPS{i}.HRM').read_bytes() for i in range(4)]
    pixels = []
    for index,kind in enumerate(SWIVELS):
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
    write_atlas("stations.png",pixels,(CD/'palette.rgb').read_bytes())

def facility_sheet():
    # HRM stores bottom-up, mirrored halves. Keep four player colours per type.
    banks = [(CD/f'cd/STARCOM/DATA/SHIPS{i}.HRM').read_bytes() for i in range(4)]
    pixels = []
    for first,count,width,height,block in [(58,8,23,92,1456),(67,3,46,92,1512),(70,4,72,144,1620)]:
        for kind in range(first,first+count):
            level['sprites'][str(kind)] = [len(pixels),width*2,height]
            stride = 24*529 if first==67 else width*height
            offset = block*529+(kind-first)*stride
            for raw in banks:
                for y in reversed(range(height)):
                    start = offset+y*width
                    half = raw[start:start+width]
                    assert len(half)==width
                    pixels.append((half+half[::-1]).ljust(144,b'\0'))
    write_atlas("facilities.png",pixels,(CD/'palette.rgb').read_bytes())

pixels, offsets = campaign_sheet(CD/'cd/STARCOM/DATA')
write_atlas('shipsc.png', pixels, (CD/'palette.rgb').read_bytes())
prepare_galaxy(CD, output, copy, allowed, offsets)
flagship_sheet()
facility_sheet()
turret_sheet()
production_sheet()
console_sheet()
station_sheet()
carrier_sheet()
swivel_sheet()
fleet_sheet()
output('basic.json').write_text(json.dumps(level,ensure_ascii=False,separators=(',',':')),encoding='utf8')
combat_sheet()
missiles = [list(map(int,r.split())) for r in (CD/'cd/STARCOM/DATA/MISSSTAT.TXT').read_text().splitlines() if r.strip()]
assert len(missiles) == 118 and all(len(row) == 16 for row in missiles)
output('missile_stats.json').write_text(json.dumps(missiles))
for n in [0,60,66,22,34,46,15,1,2,3,4,9,11,13,14,23,24,25,26,27,28,5,6,7,8,29,16,17,18,19,20,21,30,31,32,33,36,37,38,39,40,41,42,43,44,65,35,45,47,48,49,59,61,62,64,67,68,*range(69,112),114,115,116,117]:
    copy(f'audio/fx-{n:03}.wav')
# 0x2BD7F and 0x3191E: keep each CD movie's frame rate and soundtrack.
for name in ('LOGO','INTRO','TALK1','TALK2','TALK3','TALK4','TALK5','END'):
    movie = CD/'cd/STARCOM/MOVIES'/f'{name}.SMK'
    video = output('ending.ogv' if name=='END' else f'{name.lower()}.ogv')
    if video.exists() and video.stat().st_mtime >= movie.stat().st_mtime:
        continue
    temp = video.with_suffix('.tmp.ogv')
    subprocess.run(['ffmpeg','-nostdin','-loglevel','error','-y','-i',str(movie),
                    '-c:v','libtheora','-pix_fmt','yuv420p','-q:v','10',
                    '-c:a','libvorbis','-q:a','5',str(temp)],check=True)
    temp.replace(video)
music = output('score.ogg')
if not music.exists() or music.stat().st_mtime < (CD/'track02.wav').stat().st_mtime:
    subprocess.run(['ffmpeg','-nostdin','-loglevel','error','-y','-i',str(CD/'track02.wav'),
                    '-c:a','libvorbis','-q:a','4',str(music)],check=True)
# The launcher checks exactly the outputs of this run, including dynamic banks.
(OUT / '.asset-list').write_text('\n'.join(sorted(generated))+'\n', encoding='utf8')
print(len(objects), 'objects,',len(resources),'resource markers,',len(hints),'hints')
