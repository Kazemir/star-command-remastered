# Сборка и тесты

Нужны Godot 4.8, Python 3.10+ с Pillow и NumPy, FFmpeg с libvorbis. Команды выполняются из корня проекта.

```sh
GODOT=/Applications/Godot.app/Contents/MacOS/Godot
```

## Подготовка ресурсов

Графика, звук и карты оригинала в репозиторий не входят. Папки `original`, `export`, `game/assets` и `build` остаются на компьютере.

1. Положи в `original/disc` образ диска: `STARCOM.img`, `STARCOM.ccd`, `STARCOM.cue`, `STARCOM.sub`. [Какой образ проверен](original-data.md#извлечение-с-диска).
2. Извлеки данные и подготовь ресурсы для Godot:

```sh
python3 import_disc.py
python3 extract.py original/cd/STARCOM --out original
python3 tools/prepare_basic.py
"$GODOT" --headless --path game --import
```

`import_disc.py` сравнивает диск с восстановленной демоверсией `export/starcom-recovered.zip`. [Как она получена](original-data.md#восстановление-архива-демо).

На Mac последние два шага выполняет `Star Command.command`. Он запускает подготовку заново, если изменился генератор или пропал файл из `game/assets/.asset-list`, и затем открывает игру.

Ресурсы лежат в `game/assets`: PNG в `textures/`, WAV в `sounds/`, OGG в `music/`, OGV в `videos/`, JSON в `data/`.

## Запуск из проекта

```sh
"$GODOT" --path game
"$GODOT" --path game -- --basic   # сразу обучение, без заставок
```

В редакторе импортируй `game/project.godot` и нажми F5.

## Тесты

```sh
for t in orders mission movement combat fleet economy duel campaign; do
  "$GODOT" --headless --audio-driver Dummy --path game --script res://tests/${t}_test.gd
done
"$GODOT" --headless --audio-driver Dummy --path game --script res://tests/campaign_route_test.gd
"$GODOT" --audio-driver Dummy --path game -- --smoke-test
```

| Проверка | Что делает |
|---|---|
| `orders_test`, `mission_test`, `movement_test`, `combat_test`, `fleet_test`, `economy_test`, `duel_test`, `campaign_test` | Правила модели без окна |
| `campaign_route_test` | Проходит маршруты кампании через оба гиперзамка |
| `--smoke-test` | Управляет игрой в окне событиями мыши и клавиатуры, сохраняет снимки во временную папку. Сохранения игрока не трогает |
| `--smoke-test --test-audio-toggle` | То же с проверкой звука |
| `--smoke-test --test-full-intro` | Дожидается конца заставок |

Сверка с кодом оригинала требует извлечённого диска и Unicorn:

```sh
uv run --no-project --with unicorn==2.1.4 python tools/probe_combat.py
uv run --no-project --with unicorn==2.1.4 python tools/cd_arena.py battle
```

[probe_combat.py](../tools/probe_combat.py) запускает отдельные процедуры `STARCOM.EXE`, [cd_arena.py](../tools/cd_arena.py) сравнивает целые бои, [cd_sound.py](../tools/cd_sound.py) — громкость.

[Справочник кораблей](ships.md) пересоздаёт `python3 tools/ship_reference.py`.

## Сборки

Шаблоны экспорта ставятся один раз: в редакторе Godot «Редактор → Управление шаблонами экспорта», версия 4.8. Профили macOS и Web лежат в `game/export_presets.cfg`.

[Проверка экспорта](../tools/check_export.py) сравнивает размеры и положение элементов панелей и меню в сборке и в проекте. Тесты запускаются из проекта и таких потерь не видят.

### Приложение для macOS

Из шаблонов достаточно `macos.zip` и `version.txt` в `~/Library/Application Support/Godot/export_templates/4.8.stable`.

```sh
mkdir -p build/macOS
"$GODOT" --headless --path game --export-release macOS "../build/macOS/Star Command • Remastered.app"
python3 tools/check_export.py "build/macOS/Star Command • Remastered.app"
open "build/macOS/Star Command • Remastered.app"
```

Перед пересборкой закрой игру. Приложению не нужны Godot и папка проекта. Оно работает на Apple Silicon (macOS 13 и новее) и Intel (macOS 11 и новее) и использует те же сохранения и настройки, что и запуск из проекта. Подпись локальная, без нотаризации Apple. На другом Mac первый запуск нужно разрешить в «Системные настройки → Конфиденциальность и безопасность».

### Сборка для браузера

Нужен шаблон `web_nothreads_release.zip`.

```sh
mkdir -p build/web
"$GODOT" --headless --path game --export-release Web ../build/web/index.html
python3 tools/check_export.py build/web/index.pck
python3 -m http.server 8137 --bind 127.0.0.1 --directory build/web
```

Открой `http://127.0.0.1:8137`. Файл `index.html` с диска не запускается, нужен сервер. Сохранения и настройки хранятся в браузере отдельно для каждого адреса и порта. Очистка данных сайта удалит их. Cmd + 1–4 браузер может забрать себе, для записи групп используй Ctrl.

Обе сборки содержат материалы оригинальной игры и предназначены для личного использования.
