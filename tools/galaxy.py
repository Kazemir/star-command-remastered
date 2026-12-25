"""Campaign overview for CD 1.0. Titles from HYPER, goals and rewards from STARCOM.EXE."""
import json

# Keep the translation keyed by DOS sector number (10*y + x), not file order.
SECTORS = {
    10: ('Тайный клад', 'Уничтожить астероиды-разрушители.', 'Шаттл флагмана получает дополнительную единицу готовности каждый такт.'),
    12: ('Скрытая колония', 'Уничтожить корабли-невидимки.', 'Башни Obliteroid выпускают четыре снаряда вместо трёх.'),
    13: ('Дредноут триумверитов', 'Взорвать флагман триумверитов.', 'Материнский корабль восстанавливает систему управления.'),
    20: ('Город потерянных дроидов', 'Уничтожить потерянных дроидов.', 'Загруженный Droid Launcher может отправить дроида в любую свободную точку сектора.'),
    21: ('Космический патруль', 'Поместить дроида-бомбу в гиперпространственный замок.', 'Открывается путь в город потерянных дроидов.'),
    22: ('Зона заграждений', 'Вывести из строя базу триумверитов.', 'Новые триумвериты начинают с 4-го уровня.'),
    23: ('Аванпост триумверитов', 'Уничтожить Облитрон.', 'Вражеские башни Obliteroid выпускают один снаряд вместо трёх.'),
    24: ('Заговор триумверитов', 'Уничтожить искусственный интеллект, союзника Нарвека.', 'Новые компьютроны начинают с 4-го уровня.'),
    25: ('Колония триумверитов', 'Отключить регулятор плазмы Нарвека.', 'Вражеские триумвериты оставляют максимум плазмы.'),
    30: ('Дредноут кочевников', 'Взорвать боевую станцию Нармад.', 'Материнский корабль восстанавливает двигатели.'),
    31: ('Аванпост кочевников', 'Уничтожить Шокку Громовержца.', 'После выстрела готовность вражеских Mass Driver сбрасывается до нуля.'),
    32: ('Штаб Star Command', 'Уничтожить гигантскую ракетную базу.', 'Ракетные базы вражеских землян ослаблены во всех секторах.'),
    33: ('Союз триборгов', 'Уничтожить базу данных компьютронов.', 'Подсказка для сектора 21. Помести дроида-бомбу в гиперпространственный замок.'),
    34: ('Аванпост компьютронов', 'Уничтожить Техуплекс.', 'Все вражеские станции Tech Post ослаблены.'),
    35: ('Дредноут компьютронов', 'Взорвать дредноут Компувека.', 'Станции Tech Post стреляют тройными залпами.'),
    36: ('Дети Века', 'Уничтожить детей Века.', 'Подсказка для сектора 38. Введи материнский корабль в гиперпространственный замок.'),
    37: ('Линия фронта', 'Уничтожить материнские корабли.', 'Скорость флагмана повышается до 60 пикселей в секунду.'),
    38: ('Буферная зона', 'Ввести материнский корабль в гиперпространственный замок.', 'Нарвек близко.'),
    41: ('Красная эскадрилья', 'Уничтожить базу Красной гвардии.', 'Вражеские кочевники оставляют максимум астероидов.'),
    42: ('Аванпост повстанцев', 'Уничтожить прототип Mass Driver.', 'Новые кочевники начинают с 4-го уровня.'),
    43: ('Гвардия землян', 'Уничтожить земного союзника Нарвека.', 'Новые земляне начинают с 4-го уровня.'),
    44: ('Колония землян', 'Уничтожить Контроллер.', 'Вражеские земляне оставляют максимум кристаллов.'),
    45: ('Колония киборгов', 'Уничтожить центральную базу компьютронов.', 'Вражеские компьютроны оставляют максимум газовых аномалий.'),
    48: ('Почётный караул', 'Уничтожить почётный караул Нарвека.', 'Флагман выпускает по две самонаводящиеся ракеты. Оружие и шаттл используют общий заряд.'),
    53: ('Дредноут землян', 'Взорвать дредноут землян.', 'Материнский корабль восстанавливает техническую подсистему.'),
    57: ('Военачальник Нарвек', 'Уничтожить Нарвека.', 'Нарвек уничтожен.'),
    58: ('Неизведанный сектор', 'Уничтожить материнские корабли.', 'Ракетные базы землян стреляют тройными залпами.'),
    66: ('Запретная зона', 'Уничтожить варельсов.', 'Радиус действия флагмана увеличивается до 480 пикселей.'),
    67: ('Скрытые силы', 'Уничтожить все вражеские материнские корабли.', 'Радиус обзора флагмана увеличивается до 16 клеток.'),
    68: ('Нет данных зонда', 'Найти и уничтожить скрытый материнский корабль.', 'Mass Driver выпускает по два снаряда за выстрел.'),
    77: ('Гости', 'Уничтожить союзников Нарвека.', 'Каждое деление заряда строительства восстанавливается на 0,3 секунды быстрее.'),
}


def prepare_galaxy(cd, output, copy, allowed, offsets):
    template = (cd / 'cd/STARCOM/DATA/GAMEA.TXT').read_text().splitlines()
    initial = list(map(int, template[1].split()))
    assert template[0].split() == ['2', '3']
    # Each exit spans five tiles. The western gate of 21 and southern gate
    # of 38 have a closed 5x5 lock instead of a normal strip on that side.
    copy('screens/CAMPMAP.png')
    data = {}
    for number, (title, goal, reward) in SECTORS.items():
        copy(f'screens/HYPER{number}.png')
        field = json.loads((cd / f'fields/CAMP{number}.json').read_text())
        rows = field['terrain']
        copy(f"tiles/MAP{field['banks'][2]}.png")
        # Slot 1 is the co-op lieutenant. Give the solo player the allied
        # contingent, excluding the second flagship.
        objects = [dict(owner=0 if o[0] == 1 else o[0], type=o[1], x=o[2], y=o[3], raw=o)
                   for o in field['initial'] if o and o[:2] != [1, 6]]
        level = dict(banks=field['banks'], terrain=rows, objects=objects, initial=initial,
                     blocked=[[x,y] for y,row in enumerate(rows) for x,v in enumerate(row) if v not in allowed],
                     resources=[[x,y,v] for y,row in enumerate(field['layer']) for x,v in enumerate(row)
                                if 101 <= v <= 107],
                     hints=[dict(title=f'{number} · {title}', text=goal),
                            dict(title='Гиперпереход', text='Приведи флагман к зелёному проходу на краю сектора. При переходе игра сохранится. ПКМ по радару открывает карту галактики.')])
        # CAMP stores four fixed-size programs. -1 jumps back, and the
        # records beyond it include leftover commands from other maps.
        level['enemy_plans'] = []
        for owner in (2, 3):
            orders = []
            for row in field['blocks'][owner]:
                if not row:
                    continue
                orders.append(row)
                if row[0] == -1:
                    break
            if len(orders) > 1:
                assert orders[-1][0] == -1 and 0 <= orders[-1][2] < len(orders)
                level['enemy_plans'].append(dict(owner=owner, orders=orders,
                                                 charge=field['parameters'][owner][5]))
        if number in offsets:
            level['sector_sprites'] = offsets[number]
        output(f'camp{number}.json').write_text(json.dumps(level, ensure_ascii=False, separators=(',',':')), encoding='utf-8')
        edges = ((-10, rows[0], 6235), (10, rows[-1], 6240),
                 (-1, [r[0] for r in rows], 6230), (1, [r[-1] for r in rows], 6225))
        exits = {}
        for step, edge, first in edges:
            if set(range(first, first+5)).issubset(edge):
                exits[number+step] = False
            elif any(6175 <= tile < 6200 for tile in edge):
                exits[number+step] = True
        data[number] = dict(title=title, goal=goal, reward=reward, exits=exits)
    for number, sector in data.items():
        for dest in sector['exits']:
            if dest not in data or number not in data[dest]['exits']:
                raise ValueError(f'Unpaired campaign gate {number} -> {dest}')
    output('galaxy.json').write_text(json.dumps(data, ensure_ascii=False), encoding='utf-8')
