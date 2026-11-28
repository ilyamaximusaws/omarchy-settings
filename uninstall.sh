#!/usr/bin/env bash
set -euo pipefail

BIN_DIR="${HOME}/.local/bin"
SHARE_DIR="${HOME}/.local/share/omarchy-settings"
QS_DIR="${HOME}/.config/quickshell"
HOOKS_DIR="${HOME}/.config/omarchy/hooks"
APPS_DIR="${HOME}/.local/share/applications"

echo "==> Stopping running Omarchy Settings window (if any)..."
pkill -f 'quickshell.*hub/shell.qml' 2>/dev/null || true

echo "==> Removing Quickshell UI and control library..."
rm -rf "$QS_DIR/hub" "$QS_DIR/reload-cover" "$SHARE_DIR"

echo "==> Removing binaries and CLI helpers..."
for b in omarchy-settings omarchy-control-ctl omarchy-plugins-ctl omarchy-theme-generate omarchy-wallpapers-online omarchy-settings-test omagen ryoku-hub ryoku-wm-hyprland ryoku-shell ryoku-app ryoku-bluetooth-power ryoku-bt-audio ryoku-gpu ryoku-gpu-detect ryoku-gpu-mux ryoku-monitor ryoku-power ryoku-profile-stats ryoku-reload-cover ryoku-sysinfo ryoku-terminal; do
  rm -f "$BIN_DIR/$b"
done

echo "==> Removing hooks and desktop entry..."
rm -f "$HOOKS_DIR/theme-set.d/20-ryoku-sync" \
      "$HOOKS_DIR/font-set.d/20-omarchy-settings-sync" \
      "$HOOKS_DIR/post-update.d/20-omarchy-settings-sync" \
      "$APPS_DIR/ryoku-hub.desktop"

echo "✓ Omarchy Settings uninstalled."
