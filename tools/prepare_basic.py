"""Rebuild the local Godot assets for BASIC from the user's extracted CD only."""
import json
from pathlib import Path
import shutil
import subprocess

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
            objects=objects,
            resources=resources, hints=hints, sprites=read('ships/basic-units.json'))
(OUT / 'basic.json').write_text(json.dumps(level,ensure_ascii=False,separators=(',',':')),encoding='utf8')
# Every row is in file order, including Engine before Tech.
ships = [[level["stats"] for level in unit["levels"]] for unit in read('tables/units.json')]
assert all(len(levels)==7 and all(len(row)==29 for row in levels) for levels in ships)
(OUT / 'ship_stats.json').write_text(json.dumps(ships,separators=(',',':')),encoding='utf8')
for bank in (1,2):
    copy(f'tiles/TERRAIN{bank}.png')
for sheet in ['basic-units','resources','solinite','shuttle','academy-fx','selection']:
    copy(f'ships/{sheet}.png')
for n in [16,59,61,62,64,67,68,79,90,101,117]:
    copy(f'audio/fx-{n:03}.wav')
music = OUT/'score.ogg'
if not music.exists() or music.stat().st_mtime < (CD/'track02.wav').stat().st_mtime:
    subprocess.run(['ffmpeg','-nostdin','-loglevel','error','-y','-i',str(CD/'track02.wav'),
                    '-c:a','libvorbis','-q:a','4',str(music)],check=True)
print(len(objects), 'objects,',len(resources),'resource markers,',len(hints),'hints')
