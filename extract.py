"""Export resources from the demo ZIP or the extracted STARCOM CD directory."""
import argparse
import hashlib
import io
import json
from pathlib import Path
import subprocess
import struct
import wave
import zipfile

import numpy as np
from PIL import Image

SOURCE_HASH = "afd17118936dc7eb325c2c52473e4ab986c95c782fead854a9cc8655ded0f1b6"
PATCHES = {759712: "ecb8439e", 3465632: "b9933a2d"}


def read_archive(path, out):
    src = path.read_bytes()
    if hashlib.sha256(src).hexdigest() == SOURCE_HASH:
        buf = bytearray(src)
        for pos, value in PATCHES.items():
            assert buf[pos:pos+4] == bytes(4)
            buf[pos:pos+4] = bytes.fromhex(value)
        src = bytes(buf)
    with zipfile.ZipFile(io.BytesIO(src)) as z:
        records = []
        data = {}
        for entry in z.infolist():
            if entry.is_dir():
                continue
            raw = z.read(entry)
            assert len(raw) == entry.file_size
            records.append(dict(path=entry.filename, size=len(raw), crc32=f"{entry.CRC:08x}"))
            if entry.filename.startswith("DATA/"):
                data[entry.filename[5:]] = raw
            if entry.filename == 'README.TXT':
                (out / 'README-DOS.txt').write_text(raw.decode('cp437'), encoding='utf8')
    if hashlib.sha256(path.read_bytes()).hexdigest() == SOURCE_HASH:
        target = out / "starcom-recovered.zip"
        if target.resolve() == path.resolve():
            raise ValueError("Choose a different output location")
        target.write_bytes(src)
    return data, records


def write_json(path, obj):
    path.write_text(json.dumps(obj, ensure_ascii=False, separators=(',', ':')), encoding='utf8')


def indexed(matrix, palette):
    h, w = matrix.shape
    img = Image.frombytes('P', (w, h), matrix.tobytes())
    img.putpalette(palette)
    return img


def atlas(frames, cols, palette):
    count, h, w = frames.shape
    rows = (count + cols - 1) // cols
    grid = np.zeros((rows * cols, h, w), dtype=np.uint8)
    grid[:count] = frames
    return indexed(grid.reshape(rows, cols, h, w).transpose(0, 2, 1, 3).reshape(rows*h, cols*w), palette)


def extract_sounds(data, out):
    bank = data['SOUND.RHM']
    at, sounds = 0, []
    while at < len(bank):
        size, = struct.unpack_from('<I', bank, at)
        raw = bank[at+4:at+4+size]
        assert len(raw) == size and raw[:4] == b'RIFF' and raw[8:12] == b'WAVE'
        assert struct.unpack_from('<I', raw, 4)[0] + 8 == size
        name = f"fx-{len(sounds):03d}"
        (out / f"{name}.wav").write_bytes(raw)
        sounds.append(name)
        at += size+4
    if 'MUSIC.WAV' in data:
        (out / 'music.wav').write_bytes(data['MUSIC.WAV'])
        sounds.insert(0, 'music')
    result = []
    for name in sounds:
        with wave.open(str(out / f'{name}.wav'), 'rb') as f:
            assert len(f.readframes(f.getnframes())) == f.getnframes()*f.getsampwidth()*f.getnchannels()
            result.append(dict(name=name, rate=f.getframerate(), bits=f.getsampwidth()*8,
                               channels=f.getnchannels(), seconds=round(f.getnframes()/f.getframerate(), 3)))
    return result


def ship_sheets(data, out, palette):
    # Mixed sprite sizes. Address units here are blocks of 23x23 bytes.
    sheets = []
    preview = Image.new("RGB", (9*46, 4*46), (9,12,24))
    variants = [str(n) for n in range(4)] + sorted(
        name[5:-4] for name in data if name.startswith('SHIPSC') and name.endswith('.HRM'))
    for variant in variants:
        raw = data[f'SHIPS{variant}.HRM']
        def block(name, unit, w, h, count, cols, mirror=False):
            off = unit * 529
            a = np.frombuffer(raw, 'u1', count*w*h, off).reshape(count, h, w)
            img = atlas(a, cols, palette)
            file = f'{variant}-{name}'
            img.save(out / f'{file}.png', transparency=0)
            sheets.append(dict(name=file, offset=off, w=w, h=h, count=count, cols=cols,
                               mirrored=mirror))
            if mirror:
                # The raw sheet preserves disk order. Flip each half separately
                # so the rendered frames are upright and keep their original order.
                left = a[:,::-1,:]
                both = np.concatenate((left, left[:,:,::-1]), axis=2)
                atlas(both, cols, palette).save(out / f'{file}-mirror.png', transparency=0)
            return img
        for g, (begin, n) in enumerate([(0,54), (310,54), (588,54), (866,54)]):
            sheet = block(f'group{g+1}', begin, 46, 46, n, 9)
            if variant == '0':
                strip = sheet.crop((0,0,414,46))
                preview.paste(strip.convert('RGB'), (0,g*46), strip.point([0]+[255]*255, 'L'))
            block(f'small{g+1}', 260+278*g, 23,23,50,10)
            block(f'parts{g+1}', 248+278*g, 46,46,3,3)
        # MOTHER2.PCX contains the same 16 halves in two columns of eight.
        block('mothership',216,23,46,16,8,True)
        block('medium',1144,46,23,99,9)
        block('parts5',1342,46,23,40,10)
        block('parts6',1422,23,46,17,9)
        block('universities',1456,23,92,4,4,True)
        block('droid-stations',1472,23,92,4,4,True)
        block('large',1488,46,92,12,3,True)
        block('extra',1584,46,46,9,9)
        block('bases',1620,72,144,4,4,True)
        assert 1620*529+4*72*144 == len(raw)
    preview.resize((828,368), Image.Resampling.NEAREST).save(out.parent/'ships.png')
    return sheets


def basic_sprites(data, objects, out, palette):
    """Pack upright BASIC frames at their native resolution, one strip per type."""
    def strip(kind, owner):
        raw = data[f'SHIPS{owner}.HRM']

        def read(unit, w, h, n=1, mirror=False):
            a = np.frombuffer(raw, 'u1', w*h*n, unit*529).reshape(n,h,w)[:,::-1,:]
            if mirror:
                a = np.concatenate((a, a[:,:,::-1]), axis=2)
            return np.concatenate(a, axis=1)

        if kind == 6:
            return read(216,23,46,16,True)
        if kind < 44:
            race, ship = divmod(kind,11)
            start = (0,310,588,866)[race]
            if ship < 6:
                return read(start+ship*36,46,46,9 if kind == 33 else 1)
            parts = start + (248 if race == 0 else 216)
            if ship == 7:
                return read(parts,46,46,mirror=True)
            if ship in (9,10):
                return read(parts+44+(ship-9)*9,23,23)
        if 50 <= kind <= 53:
            # The rotating top and fixed bottom are separate 46x23 images.
            start = 1342+(kind-50)*20
            return np.vstack((read(start,46,23), read(start+18,46,23)))
        if 54 <= kind <= 57:
            return read((1422,1438,1444,1450)[kind-54],23,46,mirror=True)
        if 58 <= kind <= 65:
            return read(1456+(kind-58)*4,23,92,mirror=True)
        if 66 <= kind <= 69:
            return read(1488+(kind-66)*24,46,92,mirror=True)
        if 70 <= kind <= 73:
            return read(1620,72,144,4,True)[:,144*(kind-70):144*(kind-69)]
        raise ValueError(f'No BASIC sprite for {kind}')

    owners = {o['type']:o['owner'] for o in objects}
    owners[58] = 0  # university constructed in the fourth exercise
    strips = {k:strip(k,v) for k,v in sorted(owners.items())}
    width = max(s.shape[1] for s in strips.values())
    pixels = np.zeros((sum(s.shape[0] for s in strips.values()),width),dtype='u1')
    y, regions = 0, {}
    for kind, s in strips.items():
        h, w = s.shape
        pixels[y:y+h,:w] = s
        regions[kind] = [y,46 if kind in (6,33) else w,h]
        y += h
    indexed(pixels,palette).save(out/'basic-units.png',transparency=0)
    write_json(out/'basic-units.json',regions)


def basic_resources(data, out, palette):
    """Bottom-up MISC.HRM frames, checked against DOS captures of BASIC."""
    raw = data['MISC.HRM']

    def frames(offset, count, size=23):
        return np.frombuffer(raw,'u1',count*size*size,offset).reshape(count,size,size)[:,::-1,:]

    # Asteroids and crystals have three sizes with 16 frames each.
    # Plasma and gas have three sizes with eight frames each.
    minerals = frames(27984,144)
    packs = frames(1787518,16,46)
    solinite = frames(1821374,16)
    shuttle = frames(637366,9)
    atlas(np.concatenate((minerals,solinite)),16,palette).save(out/'resources.png',transparency=0)
    atlas(packs,8,palette).save(out/'solinite.png',transparency=0)
    atlas(shuttle,9,palette).save(out/'shuttle.png',transparency=0)

    # Each sweep is eight full frames. The lettering is baked into the gold sweep.
    learning = frames(1440746,8,46)
    promotion = frames(1525386,8,46)
    atlas(np.concatenate((learning,promotion)),8,palette).save(out/'academy-fx.png',transparency=0)

    # The scan panels share the four selection corners. Keep only index 71
    # inside their 5x5 patches, without the scanner art in the centre.
    corners = np.zeros((10,10),dtype='u1')
    for offset,w,h in [(2048384,23,23),(2049971,46,46),(2056319,92,46),
                       (2069015,46,92),(2081711,92,92),(2107103,144,144)]:
        panel = np.frombuffer(raw,'u1',w*h,offset).reshape(h,w)[::-1]
        patches = np.vstack((panel[:5],panel[-5:]))
        mask = np.hstack((patches[:,:5],patches[:,-5:])) == 71
        assert mask.sum() == 36
        if corners.any():
            assert np.array_equal(mask,corners==71)
        corners[mask] = 71
    indexed(corners,palette).save(out/'selection.png',transparency=0)


def parse_field(raw):
    rows = [list(map(int, row.split())) for row in raw.splitlines()]
    terrain, layer = rows[:120], rows[121:241]
    assert all(len(r) == 160 for r in terrain + layer)
    assert all(rows[i] == [-100000] for i in [346,447,548,649,750])
    return dict(terrain=terrain, layer=layer, starts=rows[242:246],
                initial=rows[246:346], blocks=[rows[i:i+100] for i in (347,448,549,650)],
                parameters=rows[751:755], banks=rows[755], tail=rows[756:])


def render_field(field, tiles, palette):
    first, second, special = field['banks']
    ids = np.asarray(field['terrain'])
    # 555 basic tiles, then 1050 additional tiles, per terrain file.
    lookup = np.zeros((6300,24,24), dtype='u1')
    valid = {-1}
    for base, bank in [(0,first), (3000,second)]:
        src = tiles[f'TERRAIN{bank}']
        lookup[base:base+555] = src[:555]
        lookup[base+1000:base+2050] = src[555:]
        valid.update(range(base,base+555))
        valid.update(range(base+1000,base+2050))
    lookup[6000:] = tiles[f'MAP{special}']
    valid.update(range(6000,6300))
    assert set(ids.ravel()) <= valid
    grid = lookup[np.maximum(ids,0)]
    grid[ids==-1] = 0
    return indexed(grid.transpose(0,2,1,3).reshape(2880,3840),palette)


def training_hints(field, out):
    """Find the six 5x5 lettering blocks in the original BASIC terrain grid."""
    hints = json.loads(Path(__file__).with_name('training.ru.json').read_text(encoding='utf8'))
    terrain = field['terrain']
    for hint in hints:
        tile = hint['tile']
        [(x,y)] = [(x,y) for y,row in enumerate(terrain) for x,v in enumerate(row) if v==tile]
        if any(terrain[y+dy][x+dx] != tile+5*dx+dy for dx in range(5) for dy in range(5)):
            raise ValueError(f'Unexpected tile ordering in training hint {tile}')
        hint.update(x=x, y=y, width=5, height=5)
    write_json(out/'fields'/'BASIC-hints.ru.json', hints)
    return hints


def disc_resources(source, out):
    data = {p.name:p.read_bytes() for p in (source/'DATA').iterdir() if p.is_file()}
    records = [dict(path=p.relative_to(source).as_posix(),size=p.stat().st_size)
               for p in sorted(source.rglob('*')) if p.is_file()]
    movies = []
    (out/'movies').mkdir(exist_ok=True)
    for name in ['INTRO','LOGO','TALK1','TALK2','TALK3','TALK4','TALK5','END']:
        src = source/'MOVIES'/f'{name}.SMK'
        dest = out/'movies'/f'{name}.mp4'
        if not dest.exists() or dest.stat().st_mtime < src.stat().st_mtime:
            subprocess.run(['ffmpeg','-loglevel','error','-nostdin','-y','-i',str(src),
                            '-vf','setsar=5/6,format=yuv420p','-c:v','libx264','-preset','fast',
                            '-crf','15','-c:a','aac','-b:a','96k','-movflags','+faststart',str(dest)],check=True)
        movies.append(name)
    return data, records, movies


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('archive', type=Path)
    parser.add_argument('--out', type=Path, default=Path('export'))
    args = parser.parse_args()
    out = args.out
    for folder in ('screens','audio','ships','tiles','fields','tables'):
        (out / folder).mkdir(parents=True, exist_ok=True)
    disc = args.archive.is_dir()
    if disc:
        data, records, movies = disc_resources(args.archive, out)
    else:
        data, records = read_archive(args.archive, out)
        movies = []
    meta = dict(archive=records, disc=disc, movies=movies, screens=[], fields=[], tiles=[], tables=[])
    palette = data['BASIC.PCX'][-768:]
    (out/'palette.rgb').write_bytes(palette)
    tiles = {}
    for name, raw in sorted(data.items()):
        stem = name.split('.')[0]
        if name.endswith('.PCX'):
            with Image.open(io.BytesIO(raw)) as img:
                img.save(out/'screens'/f'{stem}.png')
                meta['screens'].append(dict(name=stem, w=img.width, h=img.height))
        if name.endswith('.HRM') and stem.startswith(('MAP','TERRAIN')):
            # DOS fields use bottom-up scanlines within each tile.
            a = np.frombuffer(raw, 'u1').reshape(-1,24,24)[:,::-1,:]
            tiles[stem] = a
            cols = 30 if stem.startswith('MAP') else 45
            atlas(a, cols, palette).save(out/'tiles'/f'{stem}.png')
            meta['tiles'].append(dict(name=stem, count=len(a), cols=cols))
        if name.endswith('STAT.TXT'):
            rows = [list(map(int,r.split())) for r in raw.splitlines()]
            write_json(out/'tables'/f'{stem}.json', rows)
            meta['tables'].append(dict(name=stem, rows=len(rows), populated=sum(map(bool,rows))))
        if name.endswith('.TXT') and (name.endswith('STAT.TXT') or stem in ['SHIPINFO','FILES','CRC']):
            (out/'tables'/name).write_bytes(raw)
    info = data['SHIPINFO.TXT'].decode('cp437').splitlines()
    cards = [info[i:i+4] for i in range(0,len(info),5)]
    write_json(out/'tables'/'SHIPINFO.json', cards)
    stats = [list(map(int,r.split())) for r in data['SHIPSTAT.TXT'].splitlines()]
    # Each group has seven levels and a blank separator except after the last group.
    groups = []
    for start in range(0,len(stats),8):
        levels = stats[start:start+7]
        assert len(levels) == 7 and all(len(row) == 29 for row in levels)
        assert not any(stats[start+7:start+8])
        group = start // 8
        groups.append(dict(id=group, levels=[
            dict(level=j+1, info=cards[group*7+j], stats=row) for j,row in enumerate(levels)
        ]))
    write_json(out/'tables'/'units.json',groups)
    if disc:
        fields = ['BASIC'] + sorted(k[:-4] for k in data if k.startswith('CAMP') and k.endswith('.TXT'))
    else:
        fields = [f'NET{i}' for i in range(1,16)]+['NET100','BASIC']
    for stem in fields:
        field = parse_field(data[stem+'.TXT'])
        write_json(out/'fields'/f'{stem}.json',field)
        image = render_field(field,tiles,palette)
        image.save(out/'fields'/f'{stem}.png', compress_level=3)
        image.convert('RGB').resize((960,720),Image.Resampling.LANCZOS).save(out/'fields'/f'{stem}-preview.png')
        meta['fields'].append(dict(name=stem, banks=field['banks'], starts=field['starts']))
        if disc and stem=='BASIC':
            objects = [dict(owner=r[0], type=r[1], name=groups[r[1]]['levels'][0]['info'][0],
                            x=r[2], y=r[3], raw=r) for r in field['initial'] if r]
            write_json(out/'fields'/'BASIC-objects.json',objects)
            basic_sprites(data,objects,out/'ships',palette)
            basic_resources(data,out/'ships',palette)
            meta['fields'][-1]['objects'] = [{k:v for k,v in obj.items() if k != 'raw'} for obj in objects]
            meta['fields'][-1]['hints'] = training_hints(field,out)
    meta['ships'] = ship_sheets(data,out/'ships',palette)
    meta['audio'] = extract_sounds(data,out/'audio')
    if disc:
        with wave.open(str(out/'track02.wav'),'rb') as f:
            meta['audio'].insert(0,dict(name='track02',rate=f.getframerate(),bits=f.getsampwidth()*8,
                                       channels=f.getnchannels(),seconds=round(f.getnframes()/f.getframerate(),3)))
        meta['screens'].sort(key=lambda s: s['name']!='INTMAI1')
    misc = np.frombuffer(data['MISC.HRM'], 'u1', 23*23*324).reshape(-1,23,23)
    atlas(misc,18,palette).save(out/'misc-sample.png',transparency=0)
    write_json(out/'manifest.json',meta)
    template = Path(__file__).with_name('viewer.html').read_text(encoding='utf8')
    manifest = json.dumps({k:v for k,v in meta.items() if k != 'archive'}, ensure_ascii=False)
    (out/'index.html').write_text(template.replace('__MANIFEST__', manifest.replace('<', r'\u003c')), encoding='utf8')
    print({k:len(v) for k,v in meta.items() if isinstance(v,list)})


if __name__ == '__main__':
    main()
