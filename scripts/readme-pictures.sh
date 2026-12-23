#!/bin/sh
# Draws the README's pictures again, into docs/images. Needs ffmpeg. All that is on them is made up (Sources/App/Showcase.swift).
#
#   scripts/readme-pictures.sh
set -eu

cd "$(dirname "$0")/.."
images=docs/images
drawn=$(mktemp -d)
trap 'rm -r "$drawn"' EXIT
mkdir -p "$images"
scripts/pictures.sh "$drawn" readme
ff() { ffmpeg -hide_banner -loglevel error -y "$@"; }

# Each picture of a slow show has 256 colours of its own.
show() {
    name=$1; seconds=$2; shift 2
    list=$drawn/$name.txt
    for one in "$@"; do printf "file '%s'\nduration %s\n" "$drawn/readme-$name-$one.png" "$seconds"; done > "$list"
    ff -f concat -safe 0 -i "$list" -fps_mode passthrough \
        -vf "scale=1000:-1:flags=lanczos,split[a][b];[a]palettegen=stats_mode=single[p];[b][p]paletteuse=new=1:dither=sierra2_4a" -loop 0 "$images/$name.gif"
}
# One palette for all of a film, and only what moves is drawn again.
film() {
    name=$1; width=$2; colours=$3; list=$drawn/$name.txt
    ff -f concat -safe 0 -i "$list" -fps_mode passthrough \
        -vf "scale=$width:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=$colours:stats_mode=full[p];[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle" -loop 0 "$images/$name.gif"
}

for frame in "$drawn"/readme-pour-*.png; do
    case $frame in *-16.png) seconds=2.6 ;; *-22.png) seconds=0.9 ;; *) seconds=0.04 ;; esac
    printf "file '%s'\nduration %s\n" "$frame" "$seconds"
done > "$drawn/pour.txt"
for frame in "$drawn"/readme-lights-*.png; do printf "file '%s'\nduration 0.07\n" "$frame"; done > "$drawn/lights.txt"

show style 2.2 liquid console instrument matrix blocks sticker broadsheet classic &
show colours 1.1 meniscus ocean tokyo dracula synthwave rose ember gruvbox everforest nord catppuccin phosphor mono notch classic &
film pour 640 200 &
film lights 900 128 &
for still in style-liquid style-classic style-console style-instrument style-matrix style-blocks style-sticker style-broadsheet widgets player; do
    ff -i "$drawn/readme-$still.png" -vf "scale='min(1600,iw)':-1:flags=lanczos" -q:v 4 "$images/$still.jpg" &
done
wait
du -sh "$images"
