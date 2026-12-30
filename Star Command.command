#!/bin/zsh
set -eu
cd "${0:A:h}"
godot=/Applications/Godot.app/Contents/MacOS/Godot
if [[ ! -x "$godot" ]]; then
    echo "Нужен Godot 4.8 в /Applications/Godot.app"
    exit 1
fi
manifest=game/assets/.asset-list
needs_assets() {
    [[ -s $manifest ]] || return 0
    local source asset
    for source in tools/{prepare_basic,galaxy,shipsc,ship_info}.py; do
        [[ $source -nt $manifest ]] && return 0
    done
    while IFS= read -r asset; do
        [[ -f game/assets/$asset ]] || return 0
    done < "$manifest"
    return 1
}

stamp=game/.godot/assets-imported
needs_import() {
    [[ -d game/.godot/imported && -f $stamp && ! $manifest -nt $stamp ]] || return 0
    local asset metadata
    while IFS= read -r asset; do
        case $asset in
            *.json) continue ;;
            *.ogv) metadata=uid ;;
            *) metadata=import ;;
        esac
        [[ -f game/assets/$asset.$metadata ]] || return 0
    done < "$manifest"
    return 1
}

if needs_assets; then
    python3 tools/prepare_basic.py
fi
if needs_import; then
    "$godot" --headless --path "$PWD/game" --import
    touch "$stamp"
fi
exec "$godot" --path "$PWD/game" "$@"
