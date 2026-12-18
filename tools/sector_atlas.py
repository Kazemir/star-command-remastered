"""Audit the extracted Star Command CD and build a local, offline campaign atlas."""
import json
import struct
import zlib
from collections import Counter
from pathlib import Path

from galaxy import SECTORS

CD = Path(__file__).resolve().parents[1] / 'original'
DATA = CD / 'cd/STARCOM/DATA'
OUT = CD / 'sector-atlas'
LOCKS = {21: (2, 102, 'Bomb Droid → 20'), 38: (126, 117, 'Mothership → 48')}
HEADS = [0, 1, 2, 3, 4, 5, 13, 14, 15, 16, 66]
BLOCK = 23 * 23


def sprite_parts():
    # Block intervals, in units of 23x23 bytes. Only slots changed by SHIPSC.
    for race, start in enumerate((0, 310, 588, 866)):
        for slot in range(6):
            yield race*11 + slot, start + slot*36, 36
        for slot in range(2):
            yield race*11 + 9 + slot, 292 + race*278 + slot*9, 9
    for i, kind in enumerate(HEADS):
        yield kind, 1144 + i*18, 18
    for i in range(4):
        yield 50+i, 1342 + i*20, 20
    for i, start in enumerate((1422, 1438, 1444, 1450)):
        yield 54+i, start, 16 if i == 0 else 6


def changed_slots(raw, base):
    assert len(raw) == len(base)
    changed = {i//BLOCK for i in range(0, len(raw), BLOCK)
               if raw[i:i+BLOCK] != base[i:i+BLOCK]}
    parts = {}
    for kind, start, size in sprite_parts():
        interval = range(start, start+size)
        if changed.intersection(interval):
            parts.setdefault(kind, []).append(start)
            changed.difference_update(interval)
    if changed:
        raise ValueError(f'Unidentified blocks: {sorted(changed)}')
    return parts


def sprite(raw, kind, start):
    # Frame zero. Preserve the fixed lower half of a turret.
    def rows(block, width, height):
        start = block * BLOCK
        return [raw[start + width*y:start + width*(y+1)] for y in reversed(range(height))]

    if kind >= 54:
        return [r + r[::-1] for r in rows(start, 23, 46)]
    if kind >= 50:
        return rows(start, 46, 23) + rows(start+18, 46, 23)
    if kind % 11 >= 9:
        return rows(start, 23, 23)
    hull = list(map(bytearray, rows(start, 46, 46)))
    if kind in HEADS:
        offset = {0: 2, 2: 4, 5: 5}.get(kind, 0)
        for y, row in enumerate(rows(1144 + HEADS.index(kind)*18, 46, 23), offset):
            for x, pixel in enumerate(row):
                if pixel:
                    hull[y][x] = pixel
    return hull


def save_png(path, pixels):
    def chunk(tag, data):
        return struct.pack('>I', len(data)) + tag + data + struct.pack('>I', zlib.crc32(tag+data))

    header = struct.pack('>IIBBBBB', len(pixels[0]), len(pixels), 8, 3, 0, 0, 0)
    data = zlib.compress(b''.join(b'\0' + row for row in pixels))
    path.write_bytes(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', header)
                     + chunk(b'PLTE', (CD/'palette.rgb').read_bytes()) + chunk(b'tRNS', b'\0')
                     + chunk(b'IDAT', data) + chunk(b'IEND', b''))


def illustration(number, targets, base):
    path = DATA / f'SHIPSC{number}.HRM'
    if not path.exists():
        return {}
    raw = path.read_bytes()
    parts = changed_slots(raw, base)
    assert set(parts) == {o[1] for o in targets if o[0] == 3}
    images = {k: sprite(raw, k, starts[0]) for k, starts in parts.items()}
    # A single stationary group can be assembled at the original 24px spacing.
    group = len(targets) == len(parts) and all(o[17] == 0 for o in targets)
    if group:
        left = min(o[2] for o in targets)
        top = min(o[3] for o in targets)
        pieces = [((o[2]-left)*24, (o[3]-top)*24, images[o[1]]) for o in targets]
    else:
        pieces = [(i % 4 * 50, i // 4 * 50, img) for i, img in enumerate(images.values())]
    width = max(x + len(img[0]) for x, y, img in pieces)
    height = max(y + len(img) for x, y, img in pieces)
    pixels = [bytearray(width) for _ in range(height)]
    for x, y, img in pieces:
        for i, row in enumerate(img):
            pixels[y+i][x:x+len(row)] = row
    save_png(OUT/f'{number}.png', pixels)
    return dict(group=group, parts=parts, width=width)


def sector(number, names, base):
    field = json.loads((CD/f'fields/CAMP{number}.json').read_text())
    enemies = [o for o in field['initial'] if o and o[0] > 1]
    targets = [o for o in enemies if o[38] < -1 and o[:2] != [3, 35]]
    assert bool(targets) == (number not in LOCKS)
    markers = []
    for o in enemies:
        owner, kind, x, y = o[:4]
        role = 'goal' if o in targets else 'extra' if o[38] < -1 else 'guard'
        markers.append(dict(x=x, y=y, role=role, kind=kind, owner=owner, name=names[kind],
                            flag=o[38], systems=o[4:12:2], speed=o[17], reach=o[18], shot=o[19]))
    for y, row in enumerate(field['layer']):
        for x, tile in enumerate(row):
            if tile == 101:
                markers.append(dict(x=x, y=y, role='ore', name='Солинит ×2'))
    if number in LOCKS:
        x, y, name = LOCKS[number]
        markers.append(dict(x=x, y=y, role='lock', name=name))
    title, goal, reward = SECTORS[number]
    return dict(title=title, goal=goal, reward=reward, markers=markers,
                art=illustration(number, targets, base))


def main():
    OUT.mkdir(exist_ok=True)
    units = json.loads((CD/'tables/units.json').read_text())
    names = {u['id']: u['levels'][0]['info'][0].replace('_', ' ') for u in units}
    base = (DATA/'SHIPS3.HRM').read_bytes()
    sectors = {n: sector(n, names, base) for n in SECTORS}
    counts = Counter(m['role'] for s in sectors.values() for m in s['markers'])
    print(len(sectors), 'sectors,', sum(bool(s['art']) for s in sectors.values()), 'banks,', counts)
    template = Path(__file__).with_suffix('.html').read_text(encoding='utf-8')
    data = json.dumps(sectors, ensure_ascii=False, separators=(',', ':')).replace('<', r'\u003c')
    (OUT/'index.html').write_text(template.replace('/*DATA*/', data), encoding='utf-8')


if __name__ == '__main__':
    main()
