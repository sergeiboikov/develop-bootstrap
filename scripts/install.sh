#!/usr/bin/env bash
# Machine setup: tools every project from develop-bootstrap needs,
# and the project-bootstrap skill linked into ~/.agents/skills.
#
# Platforms: macOS (Homebrew), Windows (run from Git Bash, uses winget), Linux (partially).
# Idempotent: installed tools with the right version are skipped.
# Shows what will be installed or changed and asks for confirmation first.
#
# Usage: scripts/install.sh [--yes] [--java]
set -euo pipefail

YES=0
JAVA=0
for arg in "$@"; do
    case "$arg" in
        -y | --yes) YES=1 ;;
        --java) JAVA=1 ;;
        -h | --help)
            echo "Usage: $0 [--yes] [--java]"
            echo "  --yes   install without asking"
            echo "  --java  also install a JDK (Temurin ${JAVA_VERSION:-from versions.env}) for Java projects"
            exit 0
            ;;
        *) echo "Unknown argument: $arg"; exit 2 ;;
    esac
done

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
# shellcheck source=versions.env
source "$HERE/versions.env"

BIN_DIR="${BIN_DIR:-$HOME/.local/bin}"

log() { printf '\n==> %s\n' "$*"; }
have() { command -v "$1" >/dev/null 2>&1; }

# =====================================================================================
# Platform
# =====================================================================================
case "$(uname -s)-$(uname -m)" in
    Darwin-arm64) PLATFORM=DARWIN_ARM64 ;;
    Darwin-x86_64) PLATFORM=DARWIN_AMD64 ;;
    Linux-x86_64) PLATFORM=LINUX_AMD64 ;;
    Linux-aarch64 | Linux-arm64) PLATFORM=LINUX_ARM64 ;;
    MINGW64*-x86_64 | MSYS*-x86_64 | CYGWIN*-x86_64) PLATFORM=WINDOWS_AMD64 ;;
    *) echo "Unsupported platform: $(uname -s)-$(uname -m)"; exit 1 ;;
esac
IS_WINDOWS=0
[[ "$PLATFORM" == WINDOWS_* ]] && IS_WINDOWS=1

# Release asset names: trivy (T), gitleaks (G), ast-index (A); archive type; binary suffix
EXT=tar.gz
EXE=""
case "$PLATFORM" in
    DARWIN_ARM64) T=macOS-ARM64 G=darwin_arm64 A=darwin-arm64 ;;
    DARWIN_AMD64) T=macOS-64bit G=darwin_x64 A=darwin-x86_64 ;;
    LINUX_AMD64) T=Linux-64bit G=linux_x64 A=linux-x86_64 ;;
    LINUX_ARM64) T=Linux-ARM64 G=linux_arm64 A=linux-arm64 ;;
    WINDOWS_AMD64) T=windows-64bit G=windows_x64 A=windows-x86_64 EXT=zip EXE=.exe ;;
esac
sha_var() { local v="${1}_SHA256_${PLATFORM}"; echo "${!v}"; }

# Git Bash path -> Windows path for native Windows programs
win_path() { if [[ $IS_WINDOWS == 1 ]]; then cygpath -w "$1"; else echo "$1"; fi; }

# =====================================================================================
# Helpers
# =====================================================================================
sha256_check() {  # file expected_sha
    if have sha256sum; then
        echo "$2  $1" | sha256sum -c - >/dev/null
    else
        echo "$2  $1" | shasum -a 256 -c - >/dev/null
    fi
}

extract() {  # archive dest_dir
    if [[ "$1" == *.zip ]]; then
        if have unzip; then
            unzip -q -o "$1" -d "$2"
        else
            # Windows 10+ ships bsdtar, which reads zip
            "$SYSTEMROOT/System32/tar.exe" -xf "$(win_path "$1")" -C "$(win_path "$2")"
        fi
    else
        tar -xzf "$1" -C "$2"
    fi
}

tool_version() {  # version_cmd -> x.y.z of the tool found in PATH
    $1 2>/dev/null | grep -Eo '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || true
}

# Physical path of a directory, following links and junctions
real_dir() { (cd "$1" 2>/dev/null && pwd -P) || true; }

OCO_MARKER="$HOME/.local/share/develop-bootstrap/opencommit.commit"
need_pinned() { ! have "$1" || [[ "$(tool_version "$3")" != "$2" ]]; }  # name version version_cmd
need_copier() { ! have copier || [[ "$(copier --version | awk '{print $2}')" != "$COPIER_VERSION" ]]; }
need_opencommit() { ! have oco || [[ "$(cat "$OCO_MARKER" 2>/dev/null)" != "$OPENCOMMIT_COMMIT" ]]; }
need_openspec() { ! have openspec || [[ "$(openspec --version 2>/dev/null)" != "$OPENSPEC_VERSION" ]]; }
need_link() {  # target link_path: true unless link_path is a link that resolves to target
    [[ ! -L "$2" ]] || [[ "$(real_dir "$2")" != "$(real_dir "$1")" ]]
}
need_bin_in_path() { case ":$PATH:" in *":$BIN_DIR:"*) return 1 ;; *) return 0 ;; esac; }
need_git_config() { [[ "$(git config --global "$1" || true)" != "$2" ]]; }  # key value
# JDK only with --java. macOS ships /usr/bin/javac stubs without a JDK: check that javac really runs
need_jdk() { [[ $JAVA == 1 ]] && ! javac -version >/dev/null 2>&1; }

# Download a release archive, verify the pinned checksum, put the binary into BIN_DIR
install_pinned() {  # name version url sha version_cmd
    local name="$1" version="$2" url="$3" sha="$4" version_cmd="$5" tmp bin
    if ! need_pinned "$name" "$version" "$version_cmd"; then
        echo "$name $version: already installed ($(command -v "$name"))"
        return
    fi
    tmp="$(mktemp -d)"
    curl -fsSL -o "$tmp/archive.$EXT" "$url"
    if ! sha256_check "$tmp/archive.$EXT" "$sha"; then
        echo "FAIL: checksum mismatch for $url"; rm -rf "$tmp"; exit 1
    fi
    mkdir "$tmp/x"
    extract "$tmp/archive.$EXT" "$tmp/x"
    bin="$(find "$tmp/x" -type f -name "$name$EXE" | head -1)"
    [[ -n "$bin" ]] || { echo "FAIL: $name$EXE not found in $url"; rm -rf "$tmp"; exit 1; }
    install -m 0755 "$bin" "$BIN_DIR/$name$EXE"
    rm -rf "$tmp"
    echo "$name $version: installed into $BIN_DIR (checksum verified)"
    if have "$name" && [[ "$(command -v "$name")" != "$BIN_DIR/$name$EXE" ]]; then
        echo "warn: another $name comes first in PATH: $(command -v "$name")"
    fi
}

# opencommit fork from a pinned commit archive (npm 12 refuses git dependencies)
install_opencommit() {
    local tmp
    if ! need_opencommit; then
        echo "opencommit ${OPENCOMMIT_COMMIT:0:12}: already installed"
        return
    fi
    tmp="$(mktemp -d)"
    curl -fsSL -o "$tmp/opencommit.tar.gz" \
        "https://github.com/${OPENCOMMIT_REPO}/archive/${OPENCOMMIT_COMMIT}.tar.gz"
    if ! sha256_check "$tmp/opencommit.tar.gz" "$OPENCOMMIT_SHA256"; then
        echo "FAIL: checksum mismatch for opencommit archive"; rm -rf "$tmp"; exit 1
    fi
    npm install --global "$(win_path "$tmp/opencommit.tar.gz")"
    rm -rf "$tmp"
    mkdir -p "$(dirname "$OCO_MARKER")"
    echo "$OPENCOMMIT_COMMIT" > "$OCO_MARKER"
    echo "opencommit ${OPENCOMMIT_COMMIT:0:12}: installed (checksum verified)"
}

# Link a skill folder. macOS/Linux: symlink. Windows: directory junction
# (works without admin rights or Developer Mode, unlike symlinks).
link() {  # target link_path
    if [[ -e "$2" && ! -L "$2" ]]; then
        echo "skip: $2 exists and is not a link, remove it manually"
        return
    fi
    if [[ $IS_WINDOWS == 1 ]]; then
        # rmdir removes only the junction itself, never the target's content
        [[ -L "$2" ]] && cmd //c rmdir "$(win_path "$2")" >/dev/null
        cmd //c mklink //J "$(win_path "$2")" "$(win_path "$(real_dir "$1")")" >/dev/null
    else
        ln -sfn "$1" "$2"
    fi
    echo "linked: $2 -> $1"
}

SKILL_TARGET="$ROOT/skills/project-bootstrap"
SKILL_LINK="$HOME/.agents/skills/project-bootstrap"
if [[ $IS_WINDOWS == 1 ]]; then
    CLAUDE_TARGET="$SKILL_LINK"  # junctions need an absolute target
else
    CLAUDE_TARGET="../../.agents/skills/project-bootstrap"
fi
CLAUDE_LINK="$HOME/.claude/skills/project-bootstrap"

WINGET_IDS=(git:Git.Git uv:astral-sh.uv just:Casey.Just node:OpenJS.NodeJS.LTS pnpm:pnpm.pnpm)
[[ $JAVA == 1 ]] && WINGET_IDS+=("javac:EclipseAdoptium.Temurin.${JAVA_VERSION}.JDK")

# =====================================================================================
# Plan: what will be installed or changed. Nothing is touched before confirmation.
# =====================================================================================
PLAN=()
add() { PLAN+=("$*"); }
pinned_line() {  # name version version_cmd
    local found=""
    have "$1" && found=" (found $(tool_version "$3") at $(command -v "$1"), it stays in place)"
    add "$1 $2 -> $BIN_DIR, GitHub release, pinned SHA256$found"
}
NODE_LATER=0
RESTART_AFTER_WINGET=0
case "$PLATFORM" in
    DARWIN_*)
        have brew || { echo "Homebrew is required: https://brew.sh"; exit 1; }
        for pkg in git uv just node pnpm; do
            if ! have "$pkg"; then
                add "$pkg: brew install $pkg (Homebrew may update itself first)"
                [[ "$pkg" == node ]] && NODE_LATER=1
            fi
        done
        need_jdk && add "JDK ${JAVA_VERSION}: brew install --cask temurin@${JAVA_VERSION} (the installer asks for the password)"
        ;;
    WINDOWS_*)
        have winget || { echo "winget is required (App Installer from Microsoft Store)"; exit 1; }
        for entry in "${WINGET_IDS[@]}"; do
            cmd_name="${entry%%:*}" id="${entry#*:}"
            if ! have "$cmd_name"; then
                add "$cmd_name: winget install $id"
                RESTART_AFTER_WINGET=1
            fi
        done
        need_bin_in_path && add "user PATH (Windows): prepend $(win_path "$BIN_DIR")"
        need_git_config core.autocrlf false && add "git config --global core.autocrlf false (LF is enforced per project by .gitattributes)"
        need_git_config core.longpaths true && add "git config --global core.longpaths true"
        ;;
    *)
        have git || { echo "Install git with your package manager"; exit 1; }
        have uv || add "uv ${UV_VERSION}: official installer from astral.sh"
        have just || add "just: uv tool install rust-just"
        have pnpm || { have npm && add "pnpm ${PNPM_VERSION}: npm install --global"; }
        ;;
esac

if [[ $RESTART_AFTER_WINGET == 1 ]]; then
    # Programs installed by winget are not in PATH of this Git Bash session yet
    add "after winget: restart Git Bash and run this script again to install the rest"
else
    need_pinned trivy "$TRIVY_VERSION" "trivy --version" && pinned_line trivy "$TRIVY_VERSION" "trivy --version"
    need_pinned gitleaks "$GITLEAKS_VERSION" "gitleaks version" && pinned_line gitleaks "$GITLEAKS_VERSION" "gitleaks version"
    need_pinned ast-index "$AST_INDEX_VERSION" "ast-index --version" && pinned_line ast-index "$AST_INDEX_VERSION" "ast-index --version"
    need_copier && add "copier ${COPIER_VERSION}: uv tool install"
    if have npm || [[ $NODE_LATER == 1 ]]; then
        need_opencommit && add "opencommit (fork ${OPENCOMMIT_REPO} @ ${OPENCOMMIT_COMMIT:0:12}): npm install --global, pinned SHA256"
        need_openspec && add "@fission-ai/openspec ${OPENSPEC_VERSION}: npm install --global"
    fi
    need_link "$SKILL_TARGET" "$SKILL_LINK" && add "skill link: $SKILL_LINK -> $SKILL_TARGET"
    if [[ -d "$HOME/.claude/skills" ]] && need_link "$SKILL_TARGET" "$CLAUDE_LINK"; then
        add "skill link: $CLAUDE_LINK -> $CLAUDE_TARGET"
    fi
fi

if [[ ${#PLAN[@]} -eq 0 ]]; then
    echo "Everything is already installed, nothing to do."
    exit 0
fi

echo "The following will be installed or changed:"
for line in "${PLAN[@]}"; do echo "  - $line"; done
echo
if [[ $YES == 0 ]]; then
    if [[ ! -t 0 ]]; then
        echo "No terminal to ask for confirmation. Run again with --yes to install without asking."
        exit 1
    fi
    read -r -p "Continue? [y/N] " answer
    [[ "$answer" =~ ^[Yy]([Ee][Ss])?$ ]] || { echo "Cancelled, nothing was changed."; exit 1; }
fi
mkdir -p "$BIN_DIR"

# =====================================================================================
log "Package manager tools"
# =====================================================================================
case "$PLATFORM" in
    DARWIN_*)
        for pkg in git uv just node pnpm; do
            if have "$pkg"; then echo "$pkg: already installed"; else brew install "$pkg"; fi
        done
        if need_jdk; then
            brew install --cask "temurin@${JAVA_VERSION}"
        elif [[ $JAVA == 1 ]]; then
            echo "JDK: already installed ($(javac -version 2>&1))"
        fi
        ;;
    WINDOWS_*)
        for entry in "${WINGET_IDS[@]}"; do
            cmd_name="${entry%%:*}" id="${entry#*:}"
            if have "$cmd_name"; then
                echo "$cmd_name: already installed"
            else
                winget install --exact --id "$id" --accept-source-agreements --accept-package-agreements
            fi
        done
        if need_bin_in_path; then
            powershell.exe -NoProfile -Command "\$d = '$(win_path "$BIN_DIR")'; \$p = [Environment]::GetEnvironmentVariable('Path', 'User'); if ((\$p -split ';') -notcontains \$d) { [Environment]::SetEnvironmentVariable('Path', \"\$d;\$p\", 'User') }"
            export PATH="$BIN_DIR:$PATH"
            echo "added $(win_path "$BIN_DIR") to the user PATH"
        fi
        need_git_config core.autocrlf false && git config --global core.autocrlf false
        need_git_config core.longpaths true && git config --global core.longpaths true
        if [[ $RESTART_AFTER_WINGET == 1 ]]; then
            echo
            echo "Restart Git Bash and run scripts/install.sh again to install the rest."
            exit 0
        fi
        ;;
    *)
        have uv || curl -LsSf "https://astral.sh/uv/${UV_VERSION}/install.sh" | sh
        have just || uv tool install rust-just
        have node || echo "warn: install Node.js with your package manager"
        need_jdk && echo "warn: install JDK ${JAVA_VERSION} with your package manager (for Java projects)"
        have pnpm || { have npm && npm install --global "pnpm@${PNPM_VERSION}"; }
        ;;
esac

# =====================================================================================
log "Pinned binaries (checksums from versions.env)"
# =====================================================================================
install_pinned trivy "$TRIVY_VERSION" \
    "https://github.com/aquasecurity/trivy/releases/download/v${TRIVY_VERSION}/trivy_${TRIVY_VERSION}_${T}.${EXT}" \
    "$(sha_var TRIVY)" "trivy --version"
install_pinned gitleaks "$GITLEAKS_VERSION" \
    "https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/gitleaks_${GITLEAKS_VERSION}_${G}.${EXT}" \
    "$(sha_var GITLEAKS)" "gitleaks version"
install_pinned ast-index "$AST_INDEX_VERSION" \
    "https://github.com/defendend/Claude-ast-index-search/releases/download/v${AST_INDEX_VERSION}/ast-index-v${AST_INDEX_VERSION}-${A}.${EXT}" \
    "$(sha_var AST_INDEX)" "ast-index --version"

# =====================================================================================
log "Python tools (uv tool)"
# =====================================================================================
if ! need_copier; then
    echo "copier $COPIER_VERSION: already installed"
else
    uv tool install --force "copier==${COPIER_VERSION}"
fi

# =====================================================================================
log "Node tools (npm global)"
# =====================================================================================
if have npm; then
    install_opencommit
    if ! need_openspec; then
        echo "openspec $OPENSPEC_VERSION: already installed"
    else
        npm install --global "@fission-ai/openspec@${OPENSPEC_VERSION}"
    fi
else
    echo "warn: npm not found, opencommit and openspec are not installed"
fi

# =====================================================================================
log "Skills"
# =====================================================================================
# Skills are stored only in ~/.agents/skills. Agents that read their own folder
# (Claude Code: ~/.claude/skills) get a link to ~/.agents/skills, like the other skills here.
mkdir -p "$HOME/.agents/skills"
need_link "$SKILL_TARGET" "$SKILL_LINK" && link "$SKILL_TARGET" "$SKILL_LINK"
if [[ -d "$HOME/.claude/skills" ]] && need_link "$SKILL_TARGET" "$CLAUDE_LINK"; then
    link "$CLAUDE_TARGET" "$CLAUDE_LINK"
fi

# =====================================================================================
log "Checks"
# =====================================================================================
if [[ $IS_WINDOWS == 0 ]] && need_bin_in_path; then
    echo "warn: add $BIN_DIR to PATH (e.g. in ~/.zshrc: export PATH=\"$BIN_DIR:\$PATH\")"
fi
if [[ $IS_WINDOWS == 1 ]]; then
    echo "done. Restart Git Bash and your IDE so they pick up the new PATH"
else
    echo "done. Open a new terminal or run \`rehash\` (zsh) / \`hash -r\` (bash): the shell caches old command paths"
fi
echo "Next: /project-bootstrap in a new project folder (restart the agent session if the skill is not listed)"
