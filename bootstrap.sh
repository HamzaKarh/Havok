#!/usr/bin/env bash
# Fetch Havok from GitHub and run install.sh.
#
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/HamzaKarh/Havok/master/bootstrap.sh | bash
#   bash bootstrap.sh                     # clone (or update) and install
#   bash bootstrap.sh --ref v1.2.3        # install a specific tag/branch/sha
#   bash bootstrap.sh --skip-build        # forwarded to install.sh
#   bash bootstrap.sh --uninstall         # forwarded to install.sh
#
# Override the clone location with HAVOK_SRC=/path bash bootstrap.sh

set -euo pipefail

REPO_URL="https://github.com/HamzaKarh/Havok.git"
REPO_HOST_PATH="HamzaKarh/Havok"
DEFAULT_REF="master"

SRC="${HAVOK_SRC:-$HOME/.local/src/havok}"
REF="$DEFAULT_REF"

log()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31mxx \033[0m %s\n' "$*" >&2; exit 1; }

PASSTHROUGH=()
while [ $# -gt 0 ]; do
    case "$1" in
        --ref)
            [ $# -ge 2 ] || die "--ref requires a value"
            REF="$2"; shift 2 ;;
        --ref=*) REF="${1#--ref=}"; shift ;;
        -h|--help)
            sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *) PASSTHROUGH+=("$1"); shift ;;
    esac
done

command -v git     >/dev/null 2>&1 || die "git not found on PATH"
command -v flutter >/dev/null 2>&1 || die "flutter not found on PATH"

if [ -e "$SRC" ]; then
    [ -d "$SRC/.git" ] || die "$SRC exists but is not a git checkout. Remove it or set HAVOK_SRC."

    REMOTE_URL="$(git -C "$SRC" remote get-url origin 2>/dev/null || true)"
    case "$REMOTE_URL" in
        *"$REPO_HOST_PATH"*) ;;
        *) die "$SRC points to '$REMOTE_URL', not $REPO_URL. Remove it or set HAVOK_SRC." ;;
    esac

    if ! git -C "$SRC" diff --quiet || ! git -C "$SRC" diff --cached --quiet; then
        die "$SRC has uncommitted changes. Commit/stash them or set HAVOK_SRC elsewhere."
    fi

    log "Updating $SRC to $REF"
    git -C "$SRC" fetch --depth 1 origin "$REF"
    git -C "$SRC" reset --hard FETCH_HEAD
else
    log "Cloning $REPO_URL into $SRC (ref: $REF)"
    mkdir -p "$(dirname "$SRC")"
    git clone --depth 1 --branch "$REF" "$REPO_URL" "$SRC"
fi

[ -x "$SRC/install.sh" ] || die "install.sh not found or not executable in $SRC"

log "Handing off to install.sh"
cd "$SRC"
exec ./install.sh "${PASSTHROUGH[@]}"
