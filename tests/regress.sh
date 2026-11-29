#!/bin/sh
# Regression tests: runs every scenario in scenarios.txt with the headless build and compares
# the hashes of all frames and all audio with expected.txt.
#   tests/regress.sh HEADLESS_BINARY GAME_DIR           compare (exit status 1 on any difference)
#   tests/regress.sh HEADLESS_BINARY GAME_DIR --update  record new expected hashes
#   tests/regress.sh HEADLESS_BINARY GAME_DIR --frames  compare the frames only
# The audio is bit-exact in every build (the synthesiser does its own sin/exp2 in a fixed
# operation order), so all builds must match expected.txt exactly.
set -u
here=$(cd "$(dirname "$0")" && pwd)
bin=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); dir=$2; update=${3:-}
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
dir=$(cd "$dir" && pwd); mkdir "$tmp/game"
# link the game files, but not the saves (N.CSV): their names show in the save menus, and a
# test that saves must never write through a link into the real game folder. The first scenario
# (setup) plays a new game and saves it as 8.CSV for the others.
for f in "$dir"/*; do case "$f" in *.CSV|*.csv) ;; *) ln -s "$f" "$tmp/game/";; esac; done
dir=$tmp/game
out=$tmp/actual.txt; : > "$out"; fail=0
grep -v '^#' "$here/scenarios.txt" | while IFS='|' read -r name ticks env args events; do
    name=$(echo $name); [ -z "$name" ] && continue
    res=$(cd "$tmp" && env CENT_SEED=1 CENT_EXIT_AT=$(echo $ticks) CENT_EVENTS="$(echo $events)" $env \
          "$bin" "$dir" $args 2>/dev/null | tail -1)
    echo "$name $res" >> "$out"
done
if [ "$update" = "--update" ]; then cp "$out" "$here/expected.txt"; cat "$out"; exit 0; fi
while read -r name rest; do
    exp=$(grep "^$name " "$here/expected.txt" | cut -d' ' -f2-)
    if [ "$update" = "--frames" ]; then
        rest=$(echo "$rest" | sed 's/ audio [0-9a-f]*//'); exp=$(echo "$exp" | sed 's/ audio [0-9a-f]*//')
    fi
    if [ "$rest" = "$exp" ]; then echo "ok   $name"; else echo "FAIL $name"; echo "     got      $rest"; echo "     expected $exp"; fail=1; fi
done < "$out"
exit $fail
