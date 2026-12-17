#!/bin/sh
# Compares two folders of pictures from `meniscus --panels`, byte for byte, to prove that a change to
# the drawing code changed nothing that is drawn.
#
#   scripts/same-pictures.sh OLD NEW
#
# Names every picture of OLD that looks different in NEW, or is missing there, and then exits with 1.
# Pictures that are only in NEW are counted.
set -eu

old=${1:?the folder with the pictures from before}
new=${2:?the folder with the pictures from now}
same=0 differ=0 extra=0
for picture in "$old"/*.png; do
    [ -e "$picture" ] || { echo "no pictures in $old" >&2; exit 2; }
    name=$(basename "$picture")
    if [ ! -e "$new/$name" ]; then
        echo "missing: $name"
        differ=$((differ + 1))
    elif cmp -s "$picture" "$new/$name"; then
        same=$((same + 1))
    else
        echo "differs: $name"
        differ=$((differ + 1))
    fi
done
for picture in "$new"/*.png; do
    [ -e "$old/$(basename "$picture")" ] || extra=$((extra + 1))
done
echo "$same same, $differ differ, $extra new"
[ "$differ" -eq 0 ]
