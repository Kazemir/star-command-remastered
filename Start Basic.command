#!/bin/zsh
set -eu
cd "${0:A:h}"
godot=/Applications/Godot.app/Contents/MacOS/Godot
if [[ ! -x "$godot" ]]; then
    echo "Нужен Godot 4.8 в /Applications/Godot.app"
    exit 1
fi
sectors=(10 12 13 20 21 22 23 24 25 30 31 32 33 34 35 36 37 38 41 42 43 44 45 48 53 57 58 66 67 68 77)
data=(ship_stats.json basic.json blast.json traits.json galaxy.json camp${^sectors}.json)
assets=(TERRAIN{1..5}.png MAP{1..12}.png MAP14.png MAP15.png CAMPMAP.png CAMPLOSE.png INTCAMP4.png HYPER${^sectors}.png selection.png cursors.png BACK.png CREDITS.png secret-flagships.png WIN2.png fog.png production.png transfers.png stations.png facilities.png projectiles.png particles.png sparks.png fleet.png carriers.png swivels.png shipsc.png turrets.png fx-{060,066,022,034,046,015,001,002,003,004,009,011,013,014,023,024,025,026,027,028,005,006,029,007,008,017,018,019,020,030,031,032,033,036,037,038,039,040,041,042,043,044,065,021,035,045,047,048,049,114,115,116,059,067,068}.wav fx-{069..111}.wav)
for asset in $data logo.ogv intro.ogv talk{1..5}.ogv ending.ogv $assets; do
    if [[ ! -f game/assets/$asset || tools/galaxy.py -nt game/assets/galaxy.json || tools/shipsc.py -nt game/assets/shipsc.png ]]; then
        python3 tools/prepare_basic.py
        break
    fi
done
for asset in score.ogg $assets; do
    if [[ ! -d game/.godot/imported || ! -f game/assets/$asset.import ]]; then
        "$godot" --headless --path "$PWD/game" --import
        break
    fi
done
exec "$godot" --path "$PWD/game" "$@"
