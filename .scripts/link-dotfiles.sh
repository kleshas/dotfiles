#!/usr/bin/env bash
set -euo pipefail

DRY_RUN=0
REPO_DIR="$HOME/.dotfiles"

usage() {
  printf 'Usage: %s [--dry-run|-n] [repo_dir]\n' "$(basename "$0")" >&2
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run|-n)
      DRY_RUN=1
      shift
      ;;
    -h|--help)
      usage
      ;;
    --)
      shift
      break
      ;;
    -*)
      printf 'Unknown option: %s\n' "$1" >&2
      usage
      ;;
    *)
      REPO_DIR="$1"
      shift
      break
      ;;
  esac
done

if [[ $# -gt 0 ]]; then
  usage
fi

HOME_SRC="$REPO_DIR/home"
CONFIG_SRC="$REPO_DIR/config"
TEMPLATES_SRC="$REPO_DIR/wpg/templates"
BACKUP_DIR="$HOME/.config-backup/$(date +%Y%m%d-%H%M%S)"

link_file() {
  local src="$1"
  local dst="$2"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    if [[ -e "$dst" && ! -L "$dst" ]]; then
      printf '[dry-run] Would back up: %s -> %s/\n' "$dst" "$BACKUP_DIR"
    fi
    printf '[dry-run] Would link: %s -> %s\n' "$dst" "$src"
    return 0
  fi

  mkdir -p "$(dirname "$dst")"

  if [[ -e "$dst" && ! -L "$dst" ]]; then
    mkdir -p "$BACKUP_DIR"
    mv "$dst" "$BACKUP_DIR/"
    printf 'Backed up: %s -> %s/\n' "$dst" "$BACKUP_DIR"
  fi

  ln -sfn "$src" "$dst"
  printf 'Linked: %s -> %s\n' "$dst" "$src"
}

link_tree() {
  local src_root="$1"
  local dst_root="$2"

  [[ -d "$src_root" ]] || return 0

  while IFS= read -r -d '' src; do
    rel="${src#"$src_root"/}"
    link_file "$src" "$dst_root/$rel"
  done < <(find "$src_root" -type f -print0)
}

link_tree "$HOME_SRC" "$HOME"
link_tree "$CONFIG_SRC" "$HOME/.config"
link_tree "$TEMPLATES_SRC" "$HOME/.config/wpg/templates"
