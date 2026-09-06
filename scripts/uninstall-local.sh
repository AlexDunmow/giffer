#!/usr/bin/env bash
set -euo pipefail

DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
APP_DIR="$HOME/.local/lib/giffer"
APPLICATIONS_DIR="$DATA_HOME/applications"
EXTENSION_DIR="$DATA_HOME/gnome-shell/extensions/giffer@dev.giffer"
BINDING_PATH="/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/giffer/"

if command -v gnome-extensions >/dev/null; then
  gnome-extensions disable giffer@dev.giffer 2>/dev/null || true
fi

enabled_extensions="$(gsettings get org.gnome.shell enabled-extensions)"
next_enabled_extensions="$(python3 - "$enabled_extensions" <<'PY'
import ast
import sys

raw = sys.argv[1]
if raw.startswith('@as '):
    raw = raw[4:]
extensions = ast.literal_eval(raw)
print(repr([
    extension for extension in extensions
    if extension != 'giffer@dev.giffer'
]))
PY
)"
gsettings set org.gnome.shell enabled-extensions "$next_enabled_extensions"

current_bindings="$(
  gsettings get org.gnome.settings-daemon.plugins.media-keys custom-keybindings
)"
next_bindings="$(python3 - "$current_bindings" "$BINDING_PATH" <<'PY'
import ast
import sys

raw, binding = sys.argv[1:]
if raw.startswith('@as '):
    raw = raw[4:]
paths = ast.literal_eval(raw)
print(repr([path for path in paths if path != binding]))
PY
)"
gsettings set org.gnome.settings-daemon.plugins.media-keys custom-keybindings \
  "$next_bindings"

rm -rf "$APP_DIR" "$EXTENSION_DIR"
rm -f "$HOME/.local/bin/giffer"
rm -f "$APPLICATIONS_DIR/dev.giffer.giffer.desktop"

command -v update-desktop-database >/dev/null && \
  update-desktop-database "$APPLICATIONS_DIR" || true

printf 'Giffer was uninstalled. ~/.giffer/library was left intact.\n'
