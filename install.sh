#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="${HOME}/.local/bin"
SHARE_DIR="${HOME}/.local/share/omarchy-settings"
QS_DIR="${HOME}/.config/quickshell"
HOOKS_DIR="${HOME}/.config/omarchy/hooks"
APPS_DIR="${HOME}/.local/share/applications"
WALLPAPERS_DIR="${HOME}/Pictures/Wallpapers"

if [[ -d "${HOME}/.local/share/mise/shims" ]]; then
  export PATH="${HOME}/.local/share/mise/shims:${BIN_DIR}:${PATH}"
else
  export PATH="${BIN_DIR}:${PATH}"
fi

echo "==> [1/6] Checking dependencies..."
for cmd in go jq curl python3 quickshell hyprctl; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "ERROR: Missing required dependency: $cmd" >&2
    echo "Install dependencies on Arch / Omarchy:" >&2
    echo "  sudo pacman -S --needed go jq curl python quickshell" >&2
    exit 1
  fi
done

mkdir -p "$BIN_DIR" "$SHARE_DIR/control" "$QS_DIR" "$APPS_DIR" "$WALLPAPERS_DIR"

echo "==> [2/6] Building Go backends (omarchy-settings-hub, omarchy-settings-host, omarchy-settings-wm-hyprland, omarchy-settings-shell, omagen)..."
TMPDIR=/tmp go build -C "$REPO_DIR/hub/backend" -o "$BIN_DIR/omarchy-settings-hub" .
TMPDIR=/tmp go build -C "$REPO_DIR/host/backend" -o "$BIN_DIR/omarchy-settings-host" .
TMPDIR=/tmp go build -C "$REPO_DIR/wm/hyprland" -o "$BIN_DIR/omarchy-settings-wm-hyprland" .
TMPDIR=/tmp go build -C "$REPO_DIR/shell/ipc" -o "$BIN_DIR/omarchy-settings-shell" .
TMPDIR=/tmp go build -C "$REPO_DIR/omagen" -o "$BIN_DIR/omagen" ./cmd/omagen

echo "==> [3/6] Installing Quickshell UI and control library..."
rm -rf "$QS_DIR/hub" "$QS_DIR/reload-cover"
cp -a "$REPO_DIR/quickshell/hub" "$QS_DIR/hub"
cp -a "$REPO_DIR/quickshell/reload-cover" "$QS_DIR/reload-cover"

rm -rf "$SHARE_DIR/control"
mkdir -p "$SHARE_DIR/control"
cp -a "$REPO_DIR/control/"* "$SHARE_DIR/control/"
chmod +x "$SHARE_DIR/control/bin/omacontrol"

echo "==> [4/6] Installing CLI tools and helper scripts..."
for f in "$REPO_DIR/bin/"*; do
  [[ -f "$f" ]] || continue
  install -m 0755 "$f" "$BIN_DIR/$(basename "$f")"
done
ln -sf "$SHARE_DIR/control/bin/omacontrol" "$BIN_DIR/omarchy-control-ctl"

echo "==> [5/6] Installing Omarchy theme/font/update sync hooks & desktop entry..."
for sub in theme-set.d font-set.d post-update.d; do
  mkdir -p "$HOOKS_DIR/$sub"
  for hf in "$REPO_DIR/hooks/$sub/"*; do
    [[ -f "$hf" ]] || continue
    install -m 0755 "$hf" "$HOOKS_DIR/$sub/$(basename "$hf")"
  done
done
install -m 0644 "$REPO_DIR/desktop/omarchy-settings-hub.desktop" "$APPS_DIR/omarchy-settings-hub.desktop"

echo "==> [6/6] Syncing current Omarchy theme palette and verifying installation..."
"$BIN_DIR/omarchy-settings-shell" theme sync >/dev/null 2>&1 || true

echo ""
echo "✓ Omarchy Settings installed successfully!"
echo "  • Launch / toggle GUI:  omarchy-settings   (or press Super + ,)"
echo "  • Generate theme:       omarchy-theme-generate --variant balanced --mode dark"
echo "  • Online wallpapers:    omarchy-wallpapers-online search --query cyberpunk"
echo "  • Run self-test suite:  omarchy-settings-test"
