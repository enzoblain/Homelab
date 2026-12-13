#!/bin/bash
# Prepares the persistent home, then runs the command (Remote Control server
# by default). Runs as the NAS user, without Docker access.
set -e
export PATH="$HOME/.local/bin:$PATH"
mkdir -p "$HOME/Projects"

# Claude Code, native install: lives in the home and updates itself
if ! command -v claude >/dev/null; then
  curl -fsSL https://claude.ai/install.sh | bash
fi

# GitHub: gh reads GH_TOKEN; git uses gh as its credential helper
if [ -n "${GH_TOKEN:-}" ]; then
  gh auth setup-git >/dev/null 2>&1 || true
fi
[ -n "${GIT_NAME:-}" ] && git config --global user.name "$GIT_NAME"
[ -n "${GIT_EMAIL:-}" ] && git config --global user.email "$GIT_EMAIL"

# Skills, the same repository as on the Mac (the SessionStart hook pulls it)
if [ ! -d "$HOME/.claude/skills/.git" ]; then
  git clone -q https://github.com/enzoblain/Skills.git "$HOME/.claude/skills" || true
fi

cd "$HOME/Projects"
exec "$@"
