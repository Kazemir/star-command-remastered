"""Extract CD 1.0 action parameters and map overrides. Python 3, no dependencies."""
import csv
import hashlib
import json
from pathlib import Path
import struct

ROOT = Path(__file__).resolve().parents[1]
CD = ROOT / 'original/cd/STARCOM'
DATA = CD / 'DATA'
DOC = ROOT / 'docs'
EMPTY = {8, 19, 30, 41, *range(44, 50)}
# The handlers below test readiness against 10. Several other actions use
# separate state machines, even when their SHIPSTAT reset looks ordinary.
CHECK = {
    0: 0xcf3e, 1: 0xd088, 2: 0xd137, 3: 0xd480, 4: 0xd5ef, 5: 0xd726,
    9: 0xdf15, 10: 0xdfcd, 11: 0xe0fa, 12: 0xe256, 14: 0xe485,
    15: 0xe5d8, 16: 0xe6e8, 20: 0xeae8, 21: 0xec82, 22: 0xedbd,
    23: 0xef19, 24: 0xefc8, 25: 0xf0ed, 26: 0xf227, 27: 0xf597,
    31: 0xf953, 32: 0xfa39, 33: 0xfb6a, 34: 0xfcb1, 36: 0x1009c,
    37: 0x101e6, 38: 0x10409, 42: 0x1052e, 43: 0x1060e, 50: 0x1072f,
    51: 0x10932, 52: 0x10baa, 53: 0x10fb4,
    58: 0x119f0, 59: 0x119f0, 60: 0x119f0, 61: 0x119f0, 66: 0x1202a,
}
FIELDS = ['spread_x', 'spread_y', 'speed', 'param7', 'reset', 'move', 'range', 'effect']
for system in ('shield', 'engine', 'tech', 'control'):
    for pool in ('current', 'max'):
        FIELDS.extend([f'{system}_{pool}_span', f'{system}_{pool}_base'])
FIELDS.append('param28')


def category(k):
    if k in EMPTY:
        return 'Резерв'
    if k in (6, 17, 28, 39):
        return 'Мазершип'
    if k in (7, 18, 29, 40, 56):
        return 'Истребители'
    if k in (1, 12, 23, 34, 68):
        return 'Ремонт'
    if k in (13, 16, 21, 35, 54, 55, 66, 67, 69):
        return 'Особое действие'
    if k in (58, 59, 60, 61):
        return 'Обучение'
    return 'Атака' if k in CHECK else 'Вне общей атаки'


def read_rows():
    code = (CD / 'STARCOM.EXE').read_bytes()
    if hashlib.sha256(code).hexdigest() != '171ca54d7fb2db26fe2d3dfcc9acd498523d2155a3e5573ecdbc15064a37bcfa':
        raise ValueError('Expected STARCOM.EXE CD 1.0')
    dispatch = struct.unpack_from('<67I', code, 0x1d000 + 0xca6c)
    for offset in CHECK.values():
        assert code[0x1d000 + offset:0x1d004 + offset] == bytes.fromhex("83 7e 7c 0a")
    stats = [list(map(int, s.split())) for s in (DATA / 'SHIPSTAT.TXT').read_text().splitlines() if s.strip()]
    info = (DATA / 'SHIPINFO.TXT').read_text('cp437').split()
    assert len(stats) == 74 * 7 and all(len(s) == 29 for s in stats)
    assert len(info) >= 4 * len(stats)

    def entry(k, level, values, source, position=''):
        idx = k * 7 + max(0, level - 1)
        name, *labels = info[idx*4:idx*4+4]
        mode = category(k)
        # Ordinary promotions preserve the reset with which the unit spawned.
        reset = stats[k*7][8] if level else values[4]
        ticks = 10 - reset if k in CHECK and reset < 10 else None
        tags = ' / '.join(t.partition('_')[2].replace('_', ' ') for t in labels if '_' in t and t != '_')
        volley = ''
        if level:
            for tag, n in [('Double Shot', 2), ('Triple Shot', 3), ('Quad Shot', 4)]:
                if tag in tags:
                    volley = n
        if k == 53:
            volley = 2
        if k == 33:
            volley = 2 if level == 7 else 1
        return dict(source=source, position=position, id=k, name=name.replace('_', ' '),
                    level=level or '', mode=mode, handler=hex(dispatch[k]) if k < 67 and dispatch[k] != 0xceed else '',
                    ready_check=hex(CHECK[k]) if k in CHECK else '', tags=tags if level else '',
                    volley=volley, initial_reset=reset, ticks=ticks or '',
                    seconds=round(ticks * .06, 2) if ticks and mode in ('Атака', 'Ремонт') else '',
                    **dict(zip(FIELDS, values)))

    for i, row in enumerate(stats):
        yield entry(i // 7, i % 7 + 1, row[4:], 'SHIPSTAT')
    for path in [DATA / 'BASIC.TXT', *sorted(DATA.glob('CAMP*.TXT'))]:
        for line in path.read_text('cp437').splitlines():
            if len(line.split()) == 42:
                obj = list(map(int, line.split()))
                owner, k, x, y = obj[:4]
                yield entry(k, 0, obj[12:37], path.stem, f'{owner} @ {x},{y}')


if __name__ == '__main__':
    rows = list(read_rows())
    with (DOC / 'fire.csv').open('w', encoding='utf-8-sig', newline='') as f:
        writer = csv.DictWriter(f, fieldnames=rows[0], lineterminator='\n')
        writer.writeheader()
        writer.writerows(rows)
    # Group identical map profiles for display. Keep individual positions in CSV.
    profiles = {}
    for row in rows:
        key = tuple(v for k, v in row.items() if k != 'position')
        profiles[key] = row
    template = Path(__file__).with_name('fire.html').read_text()
    data = [list(r.values()) for r in profiles.values()]
    payload = json.dumps([list(rows[0]), data], ensure_ascii=False, separators=(',', ':'))
    (DOC / 'fire.html').write_text(template.replace('/*DATA*/', payload.replace('<', r'\u003c')))
    print(len(rows), 'rows,', len(profiles), 'profiles by source')
