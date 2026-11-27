#!/usr/bin/env bash

CACHE_DIR="$HOME/.cache/wal"
COLORS="$CACHE_DIR/colors.json"

rm -f "$CACHE_DIR"/c_*.png

mapfile -t palette < <(
    jq -r '.colors | to_entries | sort_by(.key | ltrimstr("color") | tonumber) | .[].value' "$COLORS"
)

if [[ ${#palette[@]} -ne 16 ]]; then
    echo "Error: Expected 16 colors, found ${#palette[@]}"
    exit 1
fi

for i in {0..15}; do
    filename=$(printf "%02d" "$i")
    magick -size 30x30 "xc:${palette[$i]}" "$CACHE_DIR/c_${filename}.png"
done

img_list=()

for i in {0..15}; do
    filename=$(printf "%02d" "$i")
    img_list+=("$CACHE_DIR/c_${filename}.png")
done

magick montage "${img_list[@]}" \
    -geometry 40x40+0+0 \
    -tile 8x2 \
    "$CACHE_DIR/wal_palette.png"

rm -f "$CACHE_DIR"/c_*.png
