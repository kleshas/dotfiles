#!/usr/bin/env bash

WALL_DIR="/mnt/SN850/STANDALONES/Pictures/wallpapers"

if [ ! -d "$WALL_DIR" ]; then
    echo "Directory $WALL_DIR does not exist."
    exit 1
fi

# -o: output selected files on exit
# -t: start in thumbnail mode with large previews
# -b: hide status bar
SELECTED_WALL=$(nsxiv -otb "$WALL_DIR" | head -n 1)

if [ -n "$SELECTED_WALL" ] && [ -f "$SELECTED_WALL" ]; then
    wpg -n -s "$SELECTED_WALL"
    swaybg -i "$SELECTED_WALL" -m fill &
    sleep 0.3
    pkill -x swaybg -oldest
fi
