#!/usr/bin/env bash
# Link the project-bootstrap skill into ~/.agents/skills (the only place skills are stored).
# Agents that read their own folder (Claude Code: ~/.claude/skills) get a link to ~/.agents/skills,
# the same way as the other skills on this machine.
#
# Usage: ./install.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
SKILL=project-bootstrap
AGENTS_DIR="$HOME/.agents/skills"

link() {  # target link_path
    if [[ -e "$2" && ! -L "$2" ]]; then
        echo "skip: $2 exists and is not a link, remove it manually"
        return
    fi
    ln -sfn "$1" "$2"
    echo "linked: $2 -> $1"
}

mkdir -p "$AGENTS_DIR"
link "$ROOT/skills/$SKILL" "$AGENTS_DIR/$SKILL"

if [[ -d "$HOME/.claude/skills" ]]; then
    link "../../.agents/skills/$SKILL" "$HOME/.claude/skills/$SKILL"
fi

echo
echo "Next: machine/setup.sh (tools), then /project-bootstrap in a new project folder"
