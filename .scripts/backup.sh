#!/usr/bin/env bash

set -u

LOG_DIR="$HOME/Downloads"
mkdir -p "$LOG_DIR"

require_mount() {
    local mnt="$1"
    if ! mountpoint -q "$mnt"; then
        echo "Error: '$mnt' is not mounted. Aborting this step." >&2
        return 1
    fi
}

is_yes() {
    case "${1:-}" in
        y|Y|yes|YES|Yes) return 0 ;;
        *) return 1 ;;
    esac
}

run_rsync_checked() {
    local label="$1"
    shift
    echo "==> Starting: $label"
    if rsync "$@"; then
        echo "==> Completed: $label"
    else
        local rc=$?
        echo "Error: '$label' exited with status $rc. Check $LOG_DIR for details." >&2
    fi
}

read -r -p "Do you want to backup skyrimmodlist to /mnt/4TB? [y/N] " RESP_SKYRIM
if is_yes "$RESP_SKYRIM"; then
    if require_mount "/mnt/SN850" && require_mount "/mnt/4TB"; then
        run_rsync_checked "skyrimmodlist backup to /mnt/4TB" \
            -avP --delete --mkpath \
            /mnt/SN850/skyrim/modlists/ \
            /mnt/4TB/skyrim/modlists/ \
            --log-file="$LOG_DIR/skyrimmodlists.log"
    fi
fi

read -r -p "Do you want to backup /home/bhava and STANDALONES to /mnt/4TB? [y/N] " RESP_HOME
if is_yes "$RESP_HOME"; then
    if require_mount "/mnt/4TB"; then
        run_rsync_checked "/home/bhava backup to /mnt/4TB" \
            -avP --delete --delete-excluded --mkpath \
            --exclude='/.steam/' \
            --exclude='/.local/share/Steam/' \
            --exclude='.cache/' \
            --exclude='Cache/' \
            --exclude='.cargo/' \
            --exclude='.wine/' \
            --exclude='Proton/' \
            --exclude='PrismLauncher/' \
            --exclude='appcache/' \
            --exclude='runners/' \
            /home/bhava/ \
            "/mnt/4TB/backup/home backup/" \
            --log-file="$LOG_DIR/home_backup.log"
    fi

    if require_mount "/mnt/SN850" && require_mount "/mnt/4TB"; then
        run_rsync_checked "STANDALONES backup to /mnt/4TB" \
            -avP --delete --mkpath \
            /mnt/SN850/STANDALONES/ \
            /mnt/4TB/backup/STANDALONES/ \
            --log-file="$LOG_DIR/STANDALONES.log"
    fi
fi

read -r -p "Do you want to rsync /mnt/4TB/backup/ to 192.168.1.87:/mnt/one/? [y/N] " RESP_REMOTE
if is_yes "$RESP_REMOTE"; then
    if require_mount "/mnt/4TB"; then
        run_rsync_checked "/mnt/4TB/backup/ to 192.168.1.87:/mnt/one/" \
            -avP --delete \
            /mnt/4TB/backup/ \
            bhava@192.168.1.87:/mnt/one/ \
            --log-file="$LOG_DIR/4TB.log"
    fi
fi

read -r -n 1 -s -p "Press any key to exit..."
echo
