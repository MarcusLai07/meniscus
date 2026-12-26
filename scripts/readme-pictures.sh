#!/bin/bash
# Draws the README's pictures again, into docs/images. All that is on them is made up (Sources/App/Showcase.swift), and the film at
# the top is Sources/App/ShowcaseFilm.swift: what it shows, and for how long, is changed there. Needs ffmpeg and webp from Homebrew.
#
#   scripts/readme-pictures.sh [DIR]
#
# DIR keeps what was drawn, and what is there already isn't drawn again.
set -euo pipefail

cd "$(dirname "$0")/.."
images=docs/images rate=20 fade=6
drawn=${1:-$(mktemp -d)}
mkdir -p "$images" "$drawn/round"

# What still runs ends with the script, before its folder goes.
keeps=$#
ends() {
    local left; left=$(jobs -p)
    if [ -n "$left" ]; then kill $left 2> /dev/null || true; wait 2> /dev/null || true; fi
    [ "$keeps" -gt 0 ] || rm -r "$drawn"
}
trap ends EXIT

# Side by side; `together` waits for all of them, and stops here if one failed.
jobs=()
also() { "$@" & jobs+=($!); }
together() { local job; for job in "${jobs[@]}"; do wait "$job"; done; jobs=(); }
ff() { ffmpeg -hide_banner -loglevel error -y "$@"; }
webp() { img2webp -loop 0 -lossy -m 4 "$@" > /dev/null; }

for set in readme film; do
    [ -f "$drawn/$set.done" ] || { scripts/pictures.sh "$drawn" $set; touch "$drawn/$set.done"; }
done

# <name> <width>: smaller copies, in a folder of their own.
smaller() { mkdir -p "$drawn/$1"; ff -pattern_type glob -i "$drawn/readme-$1-*.png" -vf "scale=$2:-1:flags=lanczos" -start_number 0 "$drawn/$1/%02d.png"; }
also smaller pour 1000
also smaller lights 1200
for one in "$drawn"/readme-style-*.png "$drawn"/readme-colours-*.png; do also ff -i "$one" -vf "scale=1400:-1:flags=lanczos" "$drawn/small-$(basename "$one")"; done
# The end fades into the beginning, so that the film can go round.
frames=$(find "$drawn" -maxdepth 1 -name 'film-*.png' | wc -l | tr -d ' ')
also ff -framerate $rate -i "$drawn/film-%03d.png" -framerate $rate -i "$drawn/film-%03d.png" -filter_complex \
    "[0][1]xfade=fade:duration=$((fade * 1000 / rate))ms:offset=$(((frames - fade) * 1000 / rate))ms,trim=start_frame=$fade:end_frame=$frames,setpts=PTS-STARTPTS" \
    -r $rate -start_number 0 "$drawn/round/%03d.png"
together

# Slow shows: a whole picture each time.
show() {
    local name=$1 stays=$2 all=(); shift 2
    for one in "$@"; do all+=(-d "$stays" "$drawn/small-readme-$name-$one.png"); done
    webp -kmin 0 -kmax 1 -q 80 "${all[@]}" -o "$images/$name.webp"
}
also show style 2200 liquid console instrument matrix blocks sticker broadsheet classic
also show colours 1100 meniscus ocean tokyo dracula synthwave rose ember gruvbox everforest nord catppuccin phosphor mono notch classic
pour=()
for frame in "$drawn"/pour/*.png; do
    case $frame in */16.png) stays=2600 ;; */22.png) stays=900 ;; *) stays=40 ;; esac
    pour+=(-d $stays "$frame")
done
also webp -q 84 "${pour[@]}" -o "$images/pour.webp"
also webp -q 70 -d 70 "$drawn"/lights/*.png -o "$images/lights.webp"

# The film keeps only what changes from one frame to the next. Small changes it leaves out would stay behind as faint marks, so it
# is made as a clip from each new picture to the next, each of which starts afresh, and the clips are joined. While the camera
# moves all of the picture changes, and every frame is a whole one.
from=0 moving='' clips=()
while read -r to moves; do
    all=()
    for ((i = from; i < to - fade; i++)); do all+=("$drawn/round/$(printf %03d "$i").png"); done
    clip=$drawn/clip-$(printf %03d "$from").webp
    if [ -n "$moving" ]; then how=(-kmin 0 -kmax 1 -q 64); else how=(-q 76); fi
    also webp "${how[@]}" -d $((1000 / rate)) "${all[@]}" -o "$clip"
    clips+=("$clip" $((${#all[@]} * 1000 / rate)))
    from=$((to - fade)) moving=$moves
done < <(cat "$drawn/film-parts.txt"; echo "$frames")
also cwebp -quiet -q 84 -resize 1676 0 "$drawn/readme-numbered.png" -o "$images/numbered.webp"
also cwebp -quiet -q 82 -resize 1080 0 "$drawn/readme-numbered-phone.png" -o "$images/numbered-phone.webp"
also cwebp -quiet -q 82 "$drawn/lights/16.png" -o "$images/lights-still.webp"
also ff -i "$drawn/readme-social.png" -vf "scale=1280:-1:flags=lanczos" "$images/social.png"
for still in style-liquid style-classic style-console style-instrument style-matrix style-blocks style-sticker style-broadsheet widgets player; do
    also ff -i "$drawn/readme-$still.png" -vf "scale='min(1600,iw)':-1:flags=lanczos" -q:v 4 "$images/$still.jpg"
done
together
python3 - "$images/film.webp" "${clips[@]}" <<'PY'
# A moving WebP is a header (VP8X), its settings (ANIM) and a piece for each frame (ANMF). A clip in which nothing moves comes as a
# plain picture, and is made a frame here.
import struct, sys

def pieces(path):
    file, at = open(path, "rb").read(), 12
    while at < len(file):
        size = 8 + struct.unpack_from("<I", file, at + 4)[0]
        size += size % 2
        yield file[at:at + 4], file[at:at + size]
        at += size

def piece(name, data): return name + struct.pack("<I", len(data)) + data + b"\0" * (len(data) % 2)
def three(number): return number.to_bytes(3, "little")

heads, settings, frames, clips = [], [], [], sys.argv[2:]
for path, takes in zip(clips[::2], map(int, clips[1::2])):
    found = list(pieces(path))
    heads += [data for name, data in found if name == b"VP8X"]
    settings += [data for name, data in found if name == b"ANIM"]
    moving = [data for name, data in found if name == b"ANMF"]
    if not moving:
        moving = [(b"".join(data for name, data in found if name in (b"ALPH", b"VP8 ", b"VP8L")), takes)]
    else: assert sum(int.from_bytes(data[20:23], "little") for data in moving) == takes, path
    frames += moving
head = bytearray(heads[0])
for other in heads: head[8] |= other[8]
# Its size, less one, is in the header as a frame has it. Without blending, and staying until the next.
frames = [data if isinstance(data, bytes) else piece(b"ANMF", three(0) * 2 + bytes(head[12:18]) + three(data[1]) + b"\2" + data[0]) for data in frames]
body = b"WEBP" + bytes(head) + settings[0] + b"".join(frames)
open(sys.argv[1], "wb").write(b"RIFF" + struct.pack("<I", len(body)) + body)
PY
ls -l "$images" | awk 'NF > 8 { print $5, $9 }'
