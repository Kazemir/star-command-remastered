"""Russian HUD copy keyed by the original SHIPINFO phrases and level rows."""
import re

# Prefix punctuation selects DOS symbols. A few longer phrases occupy all
# three lines, so combine them before translating the individual bullets.
PHRASES = {
    'Harvest_Resources': 'Добывает ресурсы',
    'Build_Structures': 'Строит сооружения',
    'Target_Solinite': 'Раскалывает скопления солинита',
    'Guided': 'Снаряды наводятся на цель',
    'Double_Shot': 'Два выстрела за залп',
    'Triple_Shot': 'Три выстрела за залп',
    'Quad_Shot': 'Четыре выстрела за залп',
    'Rapid_Fire': 'Ведёт беглый огонь',
    'Long_Range': 'Стреляет на большую дальность',
    'Shield_Damage': 'Повреждает щит',
    'Shield_Piercer': 'Пробивает щит',
    'Engine_Damage': 'Повреждает двигатель',
    'Control_Damage': 'Повреждает систему управления',
    'Tech_Damage': 'Замедляет перезарядку цели',
    'Tech_Repair': 'Восстанавливает технологии',
    'Shield_Repair': 'Восстанавливает щит',
    'Engine_Repair': 'Ремонтирует двигатель',
    'Control_Repair': 'Восстанавливает управление',
    'Radial_Blast': 'Наносит урон по площади',
    'Multi_Shot_Reflex': 'Стреляет по всем целям в радиусе',
    'Stations': 'Наносит больше урона станциям',
    'Droids': 'Наносит больше урона дроидам',
    'Station_Immune': 'Станции его не атакуют',
    'Ship_Immune': 'Обычные корабли его не атакуют',
    'Laser_Immune': 'Защищён от лазерного перехвата',
    'Enemy_Projectiles': 'Перехватывает вражеские снаряды',
    'Enemy_Fighters': 'Отгоняет вражеские истребители',
    'Fighters': 'Выпускает истребители',
    'Fighter': 'Выпускает истребитель',
    'Self_Destruct': 'Взрывается при гибели',
    'Inviso_Map': 'Скрыт на мини-карте противника',
    'Plasma_Graft': 'Усиливает управление союзников',
    'Build_Ships': 'Строит корабли',
    'Faster_Production': 'Ускоряет зарядку производства',
    'Builds_Droids': 'Производит дроидов',
    'Upgrade_Mothership': 'Флагман изучает технологии',
    'Fold_Space': 'Может переместиться в другую точку',
    'Launch_Torpedo': 'Запускает торпеды',
    'Omni_Repair': 'Запускает ремонтный заряд',
    'Controller': 'Запускает модуль Controller',
    'Blast_target_area': 'Повреждает щиты в зоне взрыва',
    'Upgrade_area': 'Усиливает все подсистемы в зоне',
    'Control_Shuttle': 'Нарушает управление в зоне взрыва',
}
WRAPPED = {
    'Right_click_on': ['Принимает своего дроида', 'Перебрасывает его в заданную точку'],
    'Swap_locations': ['Меняется местами со своим кораблём', 'Работает и со своими станциями'],
    'Transport_target': ['Переносит союзный корабль к себе'],
    'Can_be_hit': ['Служит мишенью для своих кораблей', 'Помогает им набирать опыт'],
    'Transport': ['Переносит в разведанную зону'],
}
TRAINEES = {'Terrans':'землян', 'Computrons':'компьютронов', 'Nomads':'кочевников', 'Triumverites':'триумверитов'}


def bullets(info):
    words = [re.sub('^[^A-Za-z]+', '', s) for s in info[1:] if s != '_']
    if words[0] in WRAPPED:
        return WRAPPED[words[0]]
    if 'Train_Adjacent' in words:
        return [PHRASES[words[0]], 'Обучает ' + TRAINEES[words[-1]] + ' поблизости']
    if 'Left_click_to' in words:
        return [PHRASES[words[0]], 'Взрывается по команде владельца']
    return [PHRASES[word] for word in words]


def descriptions(units):
    # Skip placeholders and the unused MOM record, which has dummy lines.
    result = []
    for unit in units:
        kind = unit['id']
        assert kind == len(result)
        if kind in (8, 19, 30, 39, 41) or 44 <= kind < 50:
            result.append([])
        else:
            result.append([bullets(level['info']) for level in unit['levels']])
    return result
