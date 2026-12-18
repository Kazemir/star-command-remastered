"""Audit the extracted Star Command CD and build a local, offline campaign atlas."""
import json
import struct
import zlib
from collections import Counter
from pathlib import Path

from galaxy import SECTORS
from shipsc import HEADS, changed_slots, head_frame, hull_frame

CD = Path(__file__).resolve().parents[1] / 'original'
DATA = CD / 'cd/STARCOM/DATA'
OUT = CD / 'sector-atlas'
LOCKS = {21: (2, 102, 'Bomb Droid → 20'), 38: (126, 117, 'Mothership → 48')}


def sprite(raw, kind, start):
    hull = list(map(bytearray, hull_frame(raw, kind, start, 0)))
    if kind in HEADS:
        offset = {0: 2, 2: 4, 5: 5}.get(kind, 0)
        for y, row in enumerate(head_frame(raw, kind, 0), offset):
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


def hull_background(field):
    # CAMP places four 5x5 blocks from MAP under the destructible modules.
    terrain = field['terrain']
    left, top = next((x, y) for y, row in enumerate(terrain) for x, v in enumerate(row) if v == 6175)
    raw = (DATA/f"MAP{field['banks'][2]}.HRM").read_bytes()
    pixels = []
    for row in terrain[top:top+10]:
        tiles = row[left:left+10]
        for j in reversed(range(24)):
            line = bytearray()
            for tile in tiles:
                assert 6175 <= tile < 6225 or 6250 <= tile < 6300
                offset = (tile-6000)*576 + j*24
                line.extend(raw[offset:offset+24])
            pixels.append(line)
    return left, top, pixels


def illustration(number, targets, base, field):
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
        left, top, pixels = hull_background(field)
        for o in targets:
            image = images[o[1]]
            x = (o[2]-left)*24
            y = (o[3]-top)*24 + 23 - len(image)
            assert 0 <= x <= 240-len(image[0]) and 0 <= y <= 240-len(image)
            for i, row in enumerate(image, y):
                for j, value in enumerate(row, x):
                    if value:
                        pixels[i][j] = value
    else:
        pieces = [(i % 4 * 50, i // 4 * 50, img) for i, img in enumerate(images.values())]
        width = max(x + len(img[0]) for x, y, img in pieces)
        height = max(y + len(img) for x, y, img in pieces)
        pixels = [bytearray(width) for _ in range(height)]
        for x, y, img in pieces:
            for i, row in enumerate(img):
                pixels[y+i][x:x+len(row)] = row
    save_png(OUT/f'{number}.png', pixels)
    return dict(group=group, parts=parts, width=len(pixels[0]))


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
                art=illustration(number, targets, base, field))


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
