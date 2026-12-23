#!/bin/sh
# Draws the pictures of `meniscus --panels` in six runs at once, which takes a sixth of the time, and says each warning once.
#
#   scripts/pictures.sh DIR [NAMES]
#
# NAMES: only pictures with one of these in their names, as `dock,tray`.
set -eu

folder=${1:?a folder for the pictures}
cd "$(dirname "$0")/.."
mkdir -p "$folder"
swift build
said=$(mktemp -d)
runs=''
for part in 1 2 3 4 5 6; do
    .build/debug/meniscus --panels "$folder" --share "$part/6" ${2:+--named "$2"} > "$said/$part" 2>&1 &
    runs="$runs $!"
done
failed=0
for run in $runs; do wait "$run" || failed=1; done
sort -u "$said"/*
rm -r "$said"
exit $failed
