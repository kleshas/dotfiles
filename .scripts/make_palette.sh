#!/usr/bin/env bash

CACHE_DIR="$HOME/.cache/wal"

# 1. Clean out any old temporary blocks
rm -f "$CACHE_DIR"/c_*.png

# 2. Generate exactly 16 colored squares
for i in {0..15}; do
    # Grab the hex color from Pywal
    c=$(sed -n "$((i+1))p" "$CACHE_DIR/colors" | tr -d '\r')
    # Make sure it starts with a '#' symbol
    [[ "$c" != \#* ]] && c="#${c}"
    
    # Save each block as a temporary numbered image
    # Using %02d makes them c_00.png, c_01.png ... up to c_15.png
    magick convert -size 30x30 xc:"$c" "$CACHE_DIR/c_$(printf "%02d" $i).png"
done

# 3. Create a specific file list of all 16 images to guarantee none are missed
img_list=()
for i in {0..15}; do
    img_list+=("$CACHE_DIR/c_$(printf "%02d" $i).png")
done

# 4. Grid them instantly (8 columns wide makes it wrap perfectly into 2 rows)
magick montage "${img_list[@]}" -geometry 40x40+0+0 -tile 8x2 "$CACHE_DIR/wal_palette.png"

# 5. Clean up the individual block files
rm -f "$CACHE_DIR"/c_*.png
