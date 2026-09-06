#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
APP_DIR="$HOME/.local/lib/giffer"
BIN_DIR="$HOME/.local/bin"
APPLICATIONS_DIR="$DATA_HOME/applications"
EXTENSION_DIR="$DATA_HOME/gnome-shell/extensions/giffer@dev.giffer"
BINDING_PATH="/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/giffer/"

# Some developer toolchains install an unrelated executable named `ninja`.
if ! ninja --version >/dev/null 2>&1 && \
  [[ -x /usr/bin/ninja ]] && /usr/bin/ninja --version >/dev/null 2>&1; then
  PATH="/usr/bin:$PATH"
  rm -rf "$ROOT_DIR/build/linux"
fi

cd "$ROOT_DIR"
flutter build linux --release

install -d "$APP_DIR" "$BIN_DIR" "$APPLICATIONS_DIR" "$EXTENSION_DIR"
rm -rf "${APP_DIR:?}"/*
cp -a build/linux/x64/release/bundle/. "$APP_DIR/"
ln -sfn "$APP_DIR/giffer" "$BIN_DIR/giffer"

sed "s|@EXECUTABLE@|$APP_DIR/giffer|g" \
  packaging/dev.giffer.giffer.desktop.in \
  > "$APPLICATIONS_DIR/dev.giffer.giffer.desktop"
chmod 644 "$APPLICATIONS_DIR/dev.giffer.giffer.desktop"

cp packaging/gnome-extension/extension.js "$EXTENSION_DIR/extension.js"
cp packaging/gnome-extension/metadata.json "$EXTENSION_DIR/metadata.json"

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
if binding not in paths:
    paths.append(binding)
print(repr(paths))
PY
)"
gsettings set org.gnome.settings-daemon.plugins.media-keys custom-keybindings \
  "$next_bindings"
gsettings set \
  "org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:$BINDING_PATH" \
  name 'Giffer'
gsettings set \
  "org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:$BINDING_PATH" \
  command "$APP_DIR/giffer"
gsettings set \
  "org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:$BINDING_PATH" \
  binding '<Ctrl><Alt>g'

command -v update-desktop-database >/dev/null && \
  update-desktop-database "$APPLICATIONS_DIR" || true

if command -v gnome-extensions >/dev/null; then
  gnome-extensions enable giffer@dev.giffer 2>/dev/null || true
fi

enabled_extensions="$(gsettings get org.gnome.shell enabled-extensions)"
next_enabled_extensions="$(python3 - "$enabled_extensions" <<'PY'
import ast
import sys

raw = sys.argv[1]
if raw.startswith('@as '):
    raw = raw[4:]
extensions = ast.literal_eval(raw)
if 'giffer@dev.giffer' not in extensions:
    extensions.append('giffer@dev.giffer')
print(repr(extensions))
PY
)"
gsettings set org.gnome.shell enabled-extensions "$next_enabled_extensions"

printf 'Giffer installed. Launch it with Ctrl+Alt+G or from the GNOME top bar.\n'
printf 'If the top-bar button is not visible yet, log out and back in once.\n'
