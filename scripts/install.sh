#!/bin/sh
# Install the skills in this repository into local agent client directories.
# Usage: ./scripts/install.sh [target-dir ...]
# Default targets: ~/.claude/skills ~/.codex/skills ~/.agents/skills
set -eu

REPO_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

if [ "$#" -gt 0 ]; then
  TARGETS="$*"
else
  TARGETS="$HOME/.claude/skills $HOME/.codex/skills $HOME/.agents/skills"
fi

for target in $TARGETS; do
  mkdir -p "$target/remote-exec" "$target/secrets-vault"
  cp "$REPO_DIR/remote-exec/SKILL.md" "$target/remote-exec/SKILL.md"
  cp "$REPO_DIR/secrets-vault/SKILL.md" "$target/secrets-vault/SKILL.md"
  if [ ! -f "$target/remote-exec/config.yaml" ] && [ -f "$REPO_DIR/remote-exec/config.example.yaml" ]; then
    cp "$REPO_DIR/remote-exec/config.example.yaml" "$target/remote-exec/config.example.yaml"
  fi
  echo "installed remote-exec + secrets-vault -> $target"
done

echo
echo "Next:"
echo "  1. Copy remote-exec/config.example.yaml to remote-exec/config.yaml in your skill dir and fill in your hosts/paths."
echo "  2. Install sops + age and create your vault (see README)."
echo "  3. Install the vault wrappers from secrets-vault/scripts/ into ~/bin."
