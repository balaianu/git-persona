#!/bin/bash

# install.sh: One-liner installer for git-persona
# Usage: curl -fsSL https://raw.githubusercontent.com/balaianu/git-persona/main/install.sh | bash
# Pin a release: GIT_PERSONA_REF=vX.Y.Z bash install.sh

# Everything lives in main() and runs only after the whole script has
# arrived: piped to bash, a truncated download would otherwise execute
# whatever prefix made it through.
main() {
set -euo pipefail

REPO="balaianu/git-persona"
INSTALL_DIR="${HOME}/.local/bin"
SCRIPT_NAME="git-persona"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
NC='\033[0m'

info()  { echo -e "${GREEN}==>${NC} $1"; }
warn()  { echo -e "${YELLOW}==> WARNING:${NC} $1"; }
error() { echo -e "${RED}==> ERROR:${NC} $1"; exit 1; }

# Detect download tool
if command -v curl >/dev/null 2>&1; then
    FETCH="curl -fsSL"
elif command -v wget >/dev/null 2>&1; then
    FETCH="wget -qO-"
else
    error "Neither curl nor wget is installed. Please install one and try again."
fi

# Default to the latest published release, not main: strangers should get
# reviewed code, not whatever landed last. GIT_PERSONA_REF still overrides.
REF="${GIT_PERSONA_REF:-}"
if [ -z "$REF" ]; then
    info "Resolving the latest release..."
    # a failing lookup must not die in silence: with pipefail the assignment
    # inherits curl's exit status and set -e would end the script — exit 22
    # and no message — before any explanation could print
    REF="$($FETCH "https://api.github.com/repos/${REPO}/releases/latest" 2>/dev/null | sed -n 's/.*"tag_name":[^"]*"\([^"]*\)".*/\1/p' | head -1 || true)"
    if [ -z "$REF" ]; then
        error "Could not resolve the latest release (network down, API limit, or no release published yet). Pin one explicitly: GIT_PERSONA_REF=vX.Y.Z"
    fi
fi

# Create install directory
mkdir -p "$INSTALL_DIR"

# Download to a temp file first so an interrupted download or a failed check
# never replaces a working install.
TMP="$(mktemp "${INSTALL_DIR}/.${SCRIPT_NAME}.XXXXXX")"
trap 'rm -f "$TMP"' EXIT

info "Downloading git-persona (${REF})..."
URL="https://raw.githubusercontent.com/${REPO}/${REF}/src/${SCRIPT_NAME}"
if ! $FETCH "$URL" > "$TMP" 2>/dev/null; then
    error "Failed to download from $URL — the release may not exist or the connection dropped. The existing install is untouched."
fi

# a connection cut mid-transfer can leave a prefix that still parses, so the
# check demands the script's own tail marker, not just a valid beginning
if ! bash -n "$TMP" 2>/dev/null || ! head -n 1 "$TMP" | grep -q '^#!.*bash' || ! tail -n 5 "$TMP" | grep -q 'main "\$@"'; then
    error "Downloaded script is truncated or corrupt. Installation aborted; the existing install is untouched."
fi

# consistency check: the script's own VERSION must match the release tag —
# a mismatched or truncated payload cannot pass even if it parses
case "$REF" in
    v[0-9]*)
        want="${REF#v}"
        got="$(bash "$TMP" version 2>/dev/null | sed 's/git-persona //')"
        if [ "$got" != "$want" ]; then
            error "Downloaded version '$got' does not match release '$REF'. Installation aborted."
        fi
        ;;
esac

chmod +x "$TMP" || error "Could not mark the download executable. The existing install is untouched."
mv "$TMP" "${INSTALL_DIR}/${SCRIPT_NAME}" || error "Could not move the script into ${INSTALL_DIR}. The existing install is untouched."

# Check PATH
case ":${PATH}:" in
    *":${INSTALL_DIR}:"*)
        info "Installed to ${INSTALL_DIR}/${SCRIPT_NAME}"
        info "Version: $(${INSTALL_DIR}/${SCRIPT_NAME} version)"
        info "Try it: git persona help"
        ;;
    *)
        warn "${INSTALL_DIR} is not in your PATH."
        warn "Add this line to your ~/.bashrc or ~/.zshrc:"
        echo ""
        echo "  export PATH=\"${INSTALL_DIR}:\$PATH\""
        echo ""
        info "Then run: source ~/.bashrc"
        ;;
esac
}

main "$@"
