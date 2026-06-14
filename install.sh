#!/usr/bin/env bash
# Build and install Havok on Linux (user-level, no sudo).
#
# Usage:
#   ./install.sh              # build release and install
#   ./install.sh --skip-build # install from existing build/linux/x64/release/bundle/
#   ./install.sh --uninstall  # remove everything this script installed

set -euo pipefail

APP_ID="dev.hamzakarhat.havok"
APP_NAME="havok"
APP_DISPLAY="Havok"

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

XDG_DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
INSTALL_DIR="$XDG_DATA_HOME/$APP_NAME"
BIN_LINK="$HOME/.local/bin/$APP_NAME"
ICON_DIR="$XDG_DATA_HOME/icons/hicolor/512x512/apps"
ICON_PATH="$ICON_DIR/$APP_ID.png"
DESKTOP_DIR="$XDG_DATA_HOME/applications"
DESKTOP_PATH="$DESKTOP_DIR/$APP_ID.desktop"

BUNDLE_SRC="$SCRIPT_DIR/build/linux/x64/release/bundle"
DESKTOP_TEMPLATE="$SCRIPT_DIR/linux/packaging/$APP_ID.desktop.in"
ICON_SRC="$SCRIPT_DIR/assets/icon.png"

log()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!! \033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31mxx \033[0m %s\n' "$*" >&2; exit 1; }

refresh_caches() {
    if command -v update-desktop-database >/dev/null 2>&1; then
        update-desktop-database "$DESKTOP_DIR" >/dev/null 2>&1 || true
    fi
    if command -v gtk-update-icon-cache >/dev/null 2>&1; then
        gtk-update-icon-cache -f -t "$XDG_DATA_HOME/icons/hicolor" >/dev/null 2>&1 || true
    fi
}

uninstall() {
    log "Removing $INSTALL_DIR"
    rm -rf "$INSTALL_DIR"
    log "Removing $DESKTOP_PATH"
    rm -f "$DESKTOP_PATH"
    log "Removing $ICON_PATH"
    rm -f "$ICON_PATH"
    if [ -L "$BIN_LINK" ]; then
        log "Removing symlink $BIN_LINK"
        rm -f "$BIN_LINK"
    fi
    refresh_caches
    log "Uninstall complete."
    exit 0
}

SKIP_BUILD=0
for arg in "$@"; do
    case "$arg" in
        --uninstall) uninstall ;;
        --skip-build) SKIP_BUILD=1 ;;
        -h|--help)
            sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *) die "Unknown argument: $arg" ;;
    esac
done

[ -f "$DESKTOP_TEMPLATE" ] || die "Missing desktop template: $DESKTOP_TEMPLATE"
[ -f "$ICON_SRC" ]         || die "Missing icon source: $ICON_SRC"

if [ "$SKIP_BUILD" -eq 0 ]; then
    command -v flutter >/dev/null 2>&1 || die "flutter not found on PATH"
    log "Fetching dependencies"
    flutter pub get
    log "Building Linux release"
    flutter build linux --release
fi

[ -x "$BUNDLE_SRC/$APP_NAME" ] || die "Build output not found at $BUNDLE_SRC/$APP_NAME"

log "Installing bundle to $INSTALL_DIR"
rm -rf "$INSTALL_DIR"
mkdir -p "$INSTALL_DIR"
cp -r "$BUNDLE_SRC/." "$INSTALL_DIR/"
chmod +x "$INSTALL_DIR/$APP_NAME"

log "Installing icon to $ICON_PATH"
mkdir -p "$ICON_DIR"
cp "$ICON_SRC" "$ICON_PATH"

log "Writing desktop entry to $DESKTOP_PATH"
mkdir -p "$DESKTOP_DIR"
sed -e "s|@EXEC@|$INSTALL_DIR/$APP_NAME|g" \
    -e "s|@ICON@|$APP_ID|g" \
    "$DESKTOP_TEMPLATE" > "$DESKTOP_PATH"

log "Linking $BIN_LINK -> $INSTALL_DIR/$APP_NAME"
mkdir -p "$(dirname "$BIN_LINK")"
ln -sfn "$INSTALL_DIR/$APP_NAME" "$BIN_LINK"

refresh_caches

if command -v kbuildsycoca6 >/dev/null 2>&1; then
    log "Refreshing KDE service cache"
    kbuildsycoca6 --noincremental >/dev/null 2>&1 || true
elif command -v kbuildsycoca5 >/dev/null 2>&1; then
    log "Refreshing KDE service cache"
    kbuildsycoca5 --noincremental >/dev/null 2>&1 || true
fi

case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) warn "$HOME/.local/bin is not on your PATH — add it to launch '$APP_NAME' from a terminal." ;;
esac

log "$APP_DISPLAY installed."
echo "    Launch from your app menu, or run: $APP_NAME"
echo "    KDE Plasma: if the entry doesn't appear, run 'kquitapp6 plasmashell && kstart plasmashell'."
echo "    Uninstall with: $SCRIPT_DIR/install.sh --uninstall"
