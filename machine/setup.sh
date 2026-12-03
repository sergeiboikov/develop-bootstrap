#!/usr/bin/env bash
# Machine setup for macOS (and Linux, partially): tools every project from develop-bootstrap needs.
# Idempotent: installed tools with the right version are skipped.
#
# Usage: machine/setup.sh
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=versions.env
source "$HERE/versions.env"

BIN_DIR="${BIN_DIR:-$HOME/.local/bin}"
mkdir -p "$BIN_DIR"

log() { printf '\n==> %s\n' "$*"; }
have() { command -v "$1" >/dev/null 2>&1; }

case "$(uname -s)-$(uname -m)" in
    Darwin-arm64) PLATFORM=DARWIN_ARM64 ;;
    Darwin-x86_64) PLATFORM=DARWIN_AMD64 ;;
    Linux-x86_64) PLATFORM=LINUX_AMD64 ;;
    Linux-aarch64 | Linux-arm64) PLATFORM=LINUX_ARM64 ;;
    *) echo "Unsupported platform: $(uname -s)-$(uname -m)"; exit 1 ;;
esac

sha256_check() {  # file expected_sha
    if have sha256sum; then
        echo "$2  $1" | sha256sum -c - >/dev/null
    else
        echo "$2  $1" | shasum -a 256 -c - >/dev/null
    fi
}

# Download a release archive, verify the pinned checksum, put the binary into BIN_DIR
install_pinned() {  # name version url sha version_cmd
    local name="$1" version="$2" url="$3" sha="$4" version_cmd="$5" tmp current
    if have "$name"; then
        current="$($version_cmd 2>/dev/null | grep -Eo '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || true)"
        if [[ "$current" == "$version" ]]; then
            echo "$name $version: already installed ($(command -v "$name"))"
            return
        fi
        echo "$name: found $current at $(command -v "$name"), installing pinned $version into $BIN_DIR"
    fi
    tmp="$(mktemp -d)"
    curl -fsSL -o "$tmp/archive.tar.gz" "$url"
    if ! sha256_check "$tmp/archive.tar.gz" "$sha"; then
        echo "FAIL: checksum mismatch for $url"; rm -rf "$tmp"; exit 1
    fi
    tar -xzf "$tmp/archive.tar.gz" -C "$tmp" "$name"
    install -m 0755 "$tmp/$name" "$BIN_DIR/$name"
    rm -rf "$tmp"
    echo "$name $version: installed into $BIN_DIR (checksum verified)"
    if have "$name" && [[ "$(command -v "$name")" != "$BIN_DIR/$name" ]]; then
        echo "warn: another $name comes first in PATH: $(command -v "$name")"
    fi
}

# opencommit fork from a pinned commit archive (npm 12 refuses git dependencies)
install_opencommit() {
    local marker="$HOME/.local/share/develop-bootstrap/opencommit.commit" tmp
    if have oco && [[ "$(cat "$marker" 2>/dev/null)" == "$OPENCOMMIT_COMMIT" ]]; then
        echo "opencommit ${OPENCOMMIT_COMMIT:0:12}: already installed"
        return
    fi
    tmp="$(mktemp -d)"
    curl -fsSL -o "$tmp/opencommit.tar.gz" \
        "https://github.com/${OPENCOMMIT_REPO}/archive/${OPENCOMMIT_COMMIT}.tar.gz"
    if ! sha256_check "$tmp/opencommit.tar.gz" "$OPENCOMMIT_SHA256"; then
        echo "FAIL: checksum mismatch for opencommit archive"; rm -rf "$tmp"; exit 1
    fi
    npm install --global "$tmp/opencommit.tar.gz"
    rm -rf "$tmp"
    mkdir -p "$(dirname "$marker")"
    echo "$OPENCOMMIT_COMMIT" > "$marker"
    echo "opencommit ${OPENCOMMIT_COMMIT:0:12}: installed (checksum verified)"
}

# -------------------------------------------------------------------------------------
log "Package manager tools"
# -------------------------------------------------------------------------------------
if [[ "$PLATFORM" == DARWIN_* ]]; then
    have brew || { echo "Homebrew is required: https://brew.sh"; exit 1; }
    for pkg in git uv just node pnpm; do
        if have "$pkg"; then echo "$pkg: already installed"; else brew install "$pkg"; fi
    done
else
    have git || { echo "Install git with your package manager"; exit 1; }
    have uv || curl -LsSf "https://astral.sh/uv/${UV_VERSION}/install.sh" | sh
    have just || uv tool install rust-just
    have node || echo "warn: install Node.js with your package manager"
    have pnpm || { have npm && npm install --global "pnpm@${PNPM_VERSION}"; }
fi

# -------------------------------------------------------------------------------------
log "Pinned binaries (checksums from versions.env)"
# -------------------------------------------------------------------------------------
case "$PLATFORM" in
    DARWIN_ARM64) T=macOS-ARM64 G=darwin_arm64 A=darwin-arm64 ;;
    DARWIN_AMD64) T=macOS-64bit G=darwin_x64 A=darwin-x86_64 ;;
    LINUX_AMD64) T=Linux-64bit G=linux_x64 A=linux-x86_64 ;;
    LINUX_ARM64) T=Linux-ARM64 G=linux_arm64 A=linux-arm64 ;;
esac
sha_var() { local v="${1}_SHA256_${PLATFORM}"; echo "${!v}"; }

install_pinned trivy "$TRIVY_VERSION" \
    "https://github.com/aquasecurity/trivy/releases/download/v${TRIVY_VERSION}/trivy_${TRIVY_VERSION}_${T}.tar.gz" \
    "$(sha_var TRIVY)" "trivy --version"
install_pinned gitleaks "$GITLEAKS_VERSION" \
    "https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/gitleaks_${GITLEAKS_VERSION}_${G}.tar.gz" \
    "$(sha_var GITLEAKS)" "gitleaks version"
install_pinned ast-index "$AST_INDEX_VERSION" \
    "https://github.com/defendend/Claude-ast-index-search/releases/download/v${AST_INDEX_VERSION}/ast-index-v${AST_INDEX_VERSION}-${A}.tar.gz" \
    "$(sha_var AST_INDEX)" "ast-index --version"

# -------------------------------------------------------------------------------------
log "Python tools (uv tool)"
# -------------------------------------------------------------------------------------
if have copier && [[ "$(copier --version | awk '{print $2}')" == "$COPIER_VERSION" ]]; then
    echo "copier $COPIER_VERSION: already installed"
else
    uv tool install --force "copier==${COPIER_VERSION}"
fi

# -------------------------------------------------------------------------------------
log "Node tools (npm global)"
# -------------------------------------------------------------------------------------
if have npm; then
    install_opencommit
    if have openspec && [[ "$(openspec --version 2>/dev/null)" == "$OPENSPEC_VERSION" ]]; then
        echo "openspec $OPENSPEC_VERSION: already installed"
    else
        npm install --global "@fission-ai/openspec@${OPENSPEC_VERSION}"
    fi
else
    echo "warn: npm not found, opencommit and openspec are not installed"
fi

# -------------------------------------------------------------------------------------
log "Checks"
# -------------------------------------------------------------------------------------
case ":$PATH:" in
    *":$BIN_DIR:"*) ;;
    *) echo "warn: add $BIN_DIR to PATH (e.g. in ~/.zshrc: export PATH=\"$BIN_DIR:\$PATH\")" ;;
esac
echo "done. Open a new terminal or run \`rehash\` (zsh) / \`hash -r\` (bash): the shell caches old command paths"
