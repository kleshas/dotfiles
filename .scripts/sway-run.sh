#!/bin/sh
export QT_QPA_PLATFORM=wayland
# export XDG_CURRENT_DESKTOP=sway
export XDG_SESSION_DESKTOP=sway
export MOZ_DBUS_REMOTE=1
export QT_WAYLAND_DISABLE_WINDOWDECORATION=1
export QT_WAYLAND_FORCE_DPI=physical
export QT_QPA_PLATFORMTHEME=gtk3
export WLR_RENDERER=vulkan

mkdir -p "$HOME/.cache/wal"
wpg -m || true

if [ ! -s "$HOME/.cache/wal/wal.jpg" ] && [ -s "$HOME/.cache/wal/wal" ]; then
    src_img=$(cat "$HOME/.cache/wal/wal")
    if [ -n "$src_img" ] && [ -f "$src_img" ]; then
        cp -f "$src_img" "$HOME/.cache/wal/wal1.jpg"
        magick "$HOME/.cache/wal/wal1.jpg" -strip -quality 80 "$HOME/.cache/wal/wal.jpg" || true
    fi
fi

exec sway
