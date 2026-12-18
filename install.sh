#!/usr/bin/env bash
set -euo pipefail

repo_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
qs_target="${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/caelestia"
dropin_dir="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/caelestia-shell.service.d"
backup_root="${XDG_STATE_HOME:-$HOME/.local/state}/caelestia-marchy/backups"

echo "[1/4] Building and installing native C helpers to ~/.local/bin ..."
make -C "$repo_dir" install

echo "[2/4] Installing Caelestia fork to $qs_target ..."
if [[ -e "$qs_target" ]]; then
    mkdir -p "$backup_root"
    backup_dir="$(mktemp -d "$backup_root/$(date +%Y%m%d-%H%M%S).XXXXXX")"
    cp -a "$qs_target" "$backup_dir/caelestia"
    echo "      Backed up existing fork to $backup_dir/caelestia"
fi
mkdir -p "$(dirname "$qs_target")"
rm -rf "$qs_target"
cp -a "$repo_dir/quickshell/caelestia" "$qs_target"

echo "[3/4] Installing systemd drop-ins (Intel VAAPI + Mesa-only EGL) ..."
if [[ -f /usr/share/glvnd/egl_vendor.d/50_mesa.json ]]; then
    mkdir -p "$dropin_dir"
    cp -a "$repo_dir/systemd/caelestia-shell.service.d/"*.conf "$dropin_dir/"
    systemctl --user daemon-reload
else
    echo "      Skipped EGL drop-in (/usr/share/glvnd/egl_vendor.d/50_mesa.json not found)"
fi

echo "[4/4] Done!"
echo "      Restart with: systemctl --user restart caelestia-shell.service"
echo "      Optional zero-fork Hyprland shortcuts: see hypr/bindings.example.lua"
