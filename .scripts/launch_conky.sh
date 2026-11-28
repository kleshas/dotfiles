#!/usr/bin/env bash
export PATH="$HOME/.local/bin:/usr/local/bin:/usr/bin:/bin:$PATH"
export DISPLAY="${DISPLAY:-:0}"

pkill -x conky
while pgrep -x conky >/dev/null; do sleep 0.05; done

wait_for_title() {
    local title="$1"
    for _ in {1..100}; do
        if swaymsg -t get_tree | grep -q "\"name\": \"$title\""; then
            return 0
        fi
        sleep 0.05
    done
    echo "Timed out waiting for: $title" >&2
}

swaymsg 'workspace 6; layout splith' >/dev/null

# 1. Spawn in exact left-to-right order (waiting for each to map before starting the next)
conky -c "$HOME/.dotfiles/conky/.conkyrc" &
wait_for_title "conky_main"

conky -c "$HOME/.dotfiles/conky/combined.conkyrc" &
wait_for_title "conky_combined"

if "$HOME/.dotfiles/.scripts/make_palette.sh"; then
    conky -c "$HOME/.dotfiles/conky/stocks.conf" &
    wait_for_title "conky_stocks"

    conky -c "$HOME/.dotfiles/conky/conky_rss.conf" &
    wait_for_title "conky_rss"
fi

# 2. Let Sway settle, then lock exact widths in two passes (conky_rss absorbs the 822 px remainder)
sleep 0.2
for _ in 1 2; do
    swaymsg '[title="^conky_main$"] resize set width 400 px; [title="^conky_combined$"] resize set width 645 px; [title="^conky_stocks$"] resize set width 663 px' >/dev/null
done
