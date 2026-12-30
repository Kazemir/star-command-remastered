"""Write docs/ships.md from the CD tables. Python 3, no dependencies.

  python3 tools/ship_reference.py
"""
import json
import re
from pathlib import Path
from ship_info import descriptions

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / 'original/cd/STARCOM/DATA'
STEP = 0.05
LEVELS = ['I', 'II', 'III', 'IV', 'V', 'VI', 'VII']
RACES = ['Компьютроны', 'Кочевники', 'Триум', 'Земляне']
KEYS = ['COMPUTRON', 'NOMAD', 'TRIUM', 'TERRAN']
SYSTEMS = [('щиту', 'щита'), ('двигателю', 'двигателя'), ('технике', 'техники'), ('управлению', 'управления')]
GOODS = ['солинит', 'газ', 'астероид', 'плазма', 'кристалл']
CARRIERS = {7, 18, 29, 40}
# No damage of their own: Droid Launcher and Point Laser.
REACH = {13, 16}

rows = [list(map(int, s.split())) for s in (DATA / 'SHIPSTAT.TXT').read_text().splitlines() if s.strip()]
costs = [list(map(int, s.split())) for s in (DATA / 'COSTSTAT.TXT').read_text().splitlines() if s.strip()]
assert len(rows) == 74*7 and len(costs) == 64
# Abilities cost 16, one more than the meter holds. 0x1A04E stops at zero.
for row in costs:
    row[5] = min(row[5], 15)
traits = descriptions(json.loads((ROOT / 'original/tables/units.json').read_text()))
# Names and experience come from the game itself.
research = (ROOT / 'game/scripts/research.gd').read_text()
panel = [re.findall(r'"([^"]+)"', re.search(key + r': \[(.*?)\]', research[research.index('const PANEL'):], re.S)[1]) for key in KEYS]
state = (ROOT / 'game/scripts/ship_state.gd').read_text()
xp = [int(v) for v in re.search(r'const THRESHOLDS := \[(.*?)\]', state, re.S)[1].replace('\n', '').split(',')]
assert all(len(p) == 16 for p in panel) and len(xp) == 44


def kind(race, slot):
    if 1 <= slot <= 7:
        return race*11 + (slot-1 if slot < 7 else 7)
    if slot in (12, 13):
        return race*11 + slot-3
    return {0: 70, 8: 58, 9: 50, 10: 54, 11: 62, 14: 66}[slot] + race


def span(count, base):
    """Values base .. base+count-1. A negative effect is a repair."""
    ends = sorted(abs(v) for v in (base, base+max(1, count)-1))
    return str(ends[0]) if ends[0] == ends[1] else f'{ends[0]}–{ends[1]}'


def effects(row):
    out = []
    for i, (target, repaired) in enumerate(SYSTEMS):
        for j, limit in enumerate(('', 'максимуму ', )):
            count, base = row[12+4*i+2*j:14+4*i+2*j]
            if base == 0 and count <= 1:
                continue
            if base < 0:
                out.append((f'Ремонт {"максимума " if j else ""}{repaired}', span(count, base)))
            else:
                out.append((f'Урон {limit}{repaired if j else target}', span(count, base)))
    return out


def price(order):
    parts = [f'{name} {n}' for n, name in zip(costs[order], GOODS) if n]
    return ', '.join(parts) or '—'


def reload(k):
    # Promotion keeps the reset value of the first level.
    if k in CARRIERS:
        return '7,5 с'
    return f'{(10-rows[k*7][8])*STEP:.1f} с'.replace('.', ',')


def armed(k):
    return bool(effects(rows[k*7]))


def level_table(k):
    block = rows[k*7:k*7+7]
    lines = [('Щит', [r[0] for r in block]), ('Двигатель', [r[1] for r in block]),
             ('Техника', [r[2] for r in block]), ('Управление', [r[3] for r in block]),
             ('Скорость, пкс/с', [r[9]*20 for r in block])]
    if armed(k) or k in REACH:
        lines.append(('Дальность, пкс', [r[10] for r in block]))
    lines.append(('Обзор, клеток', [r[28] for r in block]))
    names = []
    for r in block:
        names += [n for n, _ in effects(r) if n not in names]
    for name in names:
        lines.append((name, [dict(effects(r)).get(name, '—') for r in block]))
    text = ['| | ' + ' | '.join(LEVELS) + ' |', '|---|' + '---:|'*7]
    for name, values in lines:
        cells = [f'**{v}**' if i and v != values[i-1] else str(v) for i, v in enumerate(values)]
        text.append(f'| {name} | ' + ' | '.join(cells) + ' |')
    return '\n'.join(text)


def ship(race, slot):
    k, order = kind(race, slot), race*16+slot
    name = panel[race][slot]
    first = traits[k][0]
    out = ['<details>', f'<summary><b>{name}</b> — {first[0].lower()}</summary>', '']
    out += [f'- {line}' for line in first]
    seen = list(first)
    for level in range(1, 7):
        for line in traits[k][level]:
            if line not in seen:
                seen.append(line)
                out.append(f'- С уровня {LEVELS[level]}: {line[0].lower()+line[1:]}')
    out.append(f'- Цена: {price(order)}, заряд {costs[order][5]}')
    if armed(k) or k == 16:
        out.append(('- Подготовка истребителя: ' if k in CARRIERS else '- Перезарядка: ') + reload(k))
    if xp[k]:
        out.append(f'- Опыт на уровень: {xp[k]}')
    return '\n'.join(out + ['', level_table(k), '', '</details>', ''])


def summary(race, slots):
    text = ['| Корабль | Щит | Скорость | Дальность | Перезарядка | Цена | Заряд |', '|---|---:|---:|---:|---:|---|---:|']
    for slot in slots:
        k, order = kind(race, slot), race*16+slot
        r = rows[k*7]
        text.append(f'| {panel[race][slot]} | {r[0]} | {r[9]*20} | {r[10] if armed(k) or k in REACH else "—"} | '
                    f'{reload(k) if armed(k) or k == 16 else "—"} | {price(order)} | {costs[order][5]} |')
    return '\n'.join(text)


def buildings(race):
    text = ['| Здание | Щит | Дальность | Особенности | Цена | Заряд |', '|---|---:|---:|---|---|---:|']
    for slot in (0, 8, 9, 10, 11, 14):
        k, order = kind(race, slot), race*16+slot
        r = rows[k*7]
        reach = r[10] if (slot == 9 or k == 66) and armed(k) else '—'
        text.append(f'| {panel[race][slot]} | {r[0]} | {reach} | {". ".join(traits[k][0])} | {price(order)} | {costs[order][5]} |')
    order = race*16+15
    text.append(f'| {panel[race][15]} (способность) | — | — | {". ".join(traits[kind(race, 14)][6])} | {price(order)} | {costs[order][5]} |')
    return '\n'.join(text)


page = ['''# Справочник кораблей

Характеристики с диска Star Command Revolution 1.0. Файл создаёт [ship_reference.py](../tools/ship_reference.py), править его вручную не нужно.

'''+' · '.join(f'[{r}](#{r.lower()})' for r in RACES)+'''

- **Сводные таблицы** показывают корабль I уровня. Скорость указана в пикселях в секунду по одной оси при обычной скорости игры, дальность — в пикселях, клетка равна 24.
- **Подробности** раскрываются по клику. Жирным выделены значения, которые выросли или изменились на этом уровне.
- **Урон** указан за одно попадание. Урон максимуму постоянный: обычный ремонт его не возвращает. Взрыв по площади задевает всех рядом, в том числе своих.
- **Перезарядка** указана для корабля, построенного на I уровне. Повышение в бою её не меняет, повреждённая техника удлиняет.
- Награды кампании меняют часть значений, здесь они не учтены. Правила боя описаны в [combat.md](combat.md).
''']
for race, title in enumerate(RACES):
    page += [f'## {title}\n', summary(race, range(1, 8)), '']
    page += ['**Дроиды**\n', summary(race, (12, 13)).replace('| Корабль |', '| Дроид |'), '', '**Здания**\n', buildings(race), '', '**По уровням**\n']
    page += [ship(race, slot) for slot in (*range(1, 8), 12, 13)]
page.append('''## Флагман

Материнский корабль не получает уровней, он изучает технологии. Щит, двигатель, техника и управление у него по 100, скорость 40 пкс/с. Вооружение появляется в кампании после сектора 48.
''')
(ROOT / 'docs/ships.md').write_text('\n'.join(page))
print('docs/ships.md', sum(len(p) for p in page))
