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
for b in omarchy-settings omarchy-control-ctl omarchy-plugins-ctl omarchy-theme-generate omarchy-wallpapers-online omarchy-settings-test omagen omarchy-settings-hub omarchy-settings-wm-hyprland omarchy-settings-shell omarchy-settings-app omarchy-settings-bluetooth-power omarchy-settings-bt-audio omarchy-settings-gpu omarchy-settings-gpu-detect omarchy-settings-gpu-mux omarchy-settings-monitor omarchy-settings-power omarchy-settings-profile-stats omarchy-settings-reload-cover omarchy-settings-sysinfo omarchy-settings-terminal; do
  rm -f "$BIN_DIR/$b"
done

echo "==> Removing hooks and desktop entry..."
rm -f "$HOOKS_DIR/theme-set.d/20-omarchy-settings-sync" \
      "$HOOKS_DIR/font-set.d/20-omarchy-settings-sync" \
      "$HOOKS_DIR/post-update.d/20-omarchy-settings-sync" \
      "$APPS_DIR/omarchy-settings-hub.desktop"

echo "✓ Omarchy Settings uninstalled."
