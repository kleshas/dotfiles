#!/usr/bin/env bash
set -u

CACHE_FILE="/tmp/conky_stats.cache"
TMP_FILE="${CACHE_FILE}.$$"
HDD_CACHE="/tmp/conky_hdd_temps.cache"
HDD_TMP="${HDD_CACHE}.$$"
HDD_MAX_AGE=60

# --- GPU metrics (refreshes every 5s via conky_cache.sh) ---
GPU_D="$(amdgpu_top -d 2>/dev/null)"
GPU_GM="$(amdgpu_top -gm 2>/dev/null)"

gpu_fan="$(printf '%s\n' "$GPU_D" | awk '/Fan RPM \(Current\)/ {print $5; exit}')"
gpu_hotspot="$(printf '%s\n' "$GPU_GM" | awk '/temperature_hotspot/ {gsub(/,/, "", $2); print $2; exit}')"
gpu_mclk="$(printf '%s\n' "$GPU_GM" | awk 'FNR==28 {gsub(/,/, "", $2); print $2; exit}')"
gpu_vram="$(printf '%s\n' "$GPU_D" | awk '/^VRAM[[:space:]]+:/ {print $4; exit}')"
gpu_power="$(printf '%s\n' "$GPU_D" | awk '/Power \(Average\)/ {print $4; exit}')"
gpu_gfx="$(printf '%s\n' "$GPU_GM" | awk '/average_gfx_activity/ {gsub(/,/, "", $2); print $2; exit}')"

# --- HDD temperatures via smartctl (refreshes only every 60s) ---
now_epoch="$(date +%s)"
refresh_hdd=1

if [[ -r "$HDD_CACHE" ]]; then
    hdd_mtime="$(stat -c %Y "$HDD_CACHE" 2>/dev/null || echo 0)"
    if (( now_epoch - hdd_mtime < HDD_MAX_AGE )); then
        refresh_hdd=0
    fi
fi

if (( refresh_hdd == 1 )); then
    hdd_temp() {
        local dev="$1"
        sudo -n smartctl -A "$dev" 2>/dev/null | awk '/Temperature_Celsius/ {print $10; exit}'
    }

    temp_12tb="$(hdd_temp /dev/disk/by-id/ata-HUH721212ALE601_8DKJ8X1H)"
    temp_10tb="$(hdd_temp /dev/disk/by-id/ata-HUH721010ALE601_7PKRYX6G)"
    temp_8tb="$(hdd_temp /dev/disk/by-id/ata-WDC_WD80EAZZ-00BKLB0_WD-CA2AZRXK)"
    temp_4tb="$(hdd_temp /dev/disk/by-id/ata-WDC_WD40EZRZ-22GXCB0_WD-WCC7K2NJ459R)"

    {
        printf 'temp_12tb=%s\n' "${temp_12tb:-n/a}"
        printf 'temp_10tb=%s\n' "${temp_10tb:-n/a}"
        printf 'temp_8tb=%s\n' "${temp_8tb:-n/a}"
        printf 'temp_4tb=%s\n' "${temp_4tb:-n/a}"
    } > "$HDD_TMP"

    mv -f "$HDD_TMP" "$HDD_CACHE"
fi

# --- Combine GPU + cached HDD temps into main cache file ---
{
    printf 'gpu_fan=%s\n' "${gpu_fan:-n/a}"
    printf 'gpu_hotspot=%s\n' "${gpu_hotspot:-n/a}"
    printf 'gpu_mclk=%s\n' "${gpu_mclk:-n/a}"
    printf 'gpu_vram=%s\n' "${gpu_vram:-n/a}"
    printf 'gpu_power=%s\n' "${gpu_power:-n/a}"
    printf 'gpu_gfx=%s\n' "${gpu_gfx:-n/a}"
    cat "$HDD_CACHE"
} > "$TMP_FILE"

mv -f "$TMP_FILE" "$CACHE_FILE"
