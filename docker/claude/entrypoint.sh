#!/bin/bash
# Prepares the persistent home, then runs the command (Remote Control server
# by default). Runs as the NAS user, without Docker access. Each install is
# done once; a failure does not stop the server (Claude can redo it).
set -e
mkdir -p "$HOME/Projects" "$HOME/.local/bin"
try() { "$@" >/dev/null 2>&1 || echo "entrypoint: failed: $*" >&2; }

# Claude Code, native install: lives in the home and updates itself
command -v claude >/dev/null || curl -fsSL https://claude.ai/install.sh | bash

# GitHub: gh reads GH_TOKEN; git uses gh as its credential helper
[ -n "${GH_TOKEN:-}" ] && try gh auth setup-git
[ -n "${GIT_NAME:-}" ] && git config --global user.name "$GIT_NAME"
[ -n "${GIT_EMAIL:-}" ] && git config --global user.email "$GIT_EMAIL"

# How Claude works here (versioned with this stack)
mkdir -p "$HOME/.claude" && cp /usr/local/share/claude/CLAUDE.md "$HOME/.claude/CLAUDE.md"

# Skills, the same repository as on the Mac (the SessionStart hook pulls it)
[ -d "$HOME/.claude/skills/.git" ] || try git clone -q https://github.com/enzoblain/Skills.git "$HOME/.claude/skills"

# Toolchains, as on the Mac
command -v rustup >/dev/null || try sh -c 'curl -fsSL https://sh.rustup.rs | sh -s -- -y --no-modify-path --profile default'
command -v go >/dev/null || try sh -c 'v=$(curl -fsSL "https://go.dev/VERSION?m=text" | head -1) && curl -fsSL "https://go.dev/dl/$v.linux-amd64.tar.gz" | tar -C "$HOME/.local" -xz'
command -v uv >/dev/null || try sh -c 'curl -fsSL https://astral.sh/uv/install.sh | env UV_NO_MODIFY_PATH=1 sh'
command -v forge >/dev/null || try sh -c 'curl -fsSL https://foundry.paradigm.xyz | bash && "$HOME/.foundry/bin/foundryup"'
command -v tectonic >/dev/null || try sh -c 'cd "$HOME/.local/bin" && curl -fsSL https://drop-sh.fullyjustified.net | sh'

# Journal in the vault (claude-journal), runner of the tasks sent from the
# Mac (task-runner) and memory guard (mem-guard): hooks added to the settings
# if missing
s="$HOME/.claude/settings.json"
if [ -f "$s" ]; then
  for pair in "UserPromptSubmit:claude-journal prompt" "Stop:claude-journal stop" "PostToolUse:mem-guard notice"; do
    ev=${pair%%:*} cmd=${pair#*:}
    if ! jq -e --arg e "$ev" --arg c "$cmd" '[.hooks[$e][]?.hooks[]?.command] | index($c)' "$s" >/dev/null; then
      jq --arg e "$ev" --arg c "$cmd" '.hooks[$e] += [{"hooks": [{"type": "command", "command": $c, "timeout": 20}]}]' "$s" > "$s.new"
      mv "$s.new" "$s"
    fi
  done
fi
# A program that fills the memory is killed alone, and Claude is told
# (mem-guard watch, and its PostToolUse hook above)
mem-guard watch >/dev/null 2>&1 &
# The restart cut whatever ran: the journal says so, app conversations are
# notified (a message in the conversation resumes them), the runner relaunches
# the tasks sent from the Mac
for id in $(claude-journal startup 2>/dev/null); do
  [ -f "$HOME/.claude/tasks/$id.dir" ] && continue
  . "$HOME/.claude/notify/config" 2>/dev/null
  n=$(cat "$HOME/.claude/notify/sessions/$id" 2>/dev/null || echo "Une conversation")
  [ -n "${NTFY_TOPIC:-}" ] && curl -s -m 10 -H "Title: $n a été interrompu" \
    --data-binary "Le NAS a redémarré. Envoie un message dans la conversation pour la reprendre." \
    "${NTFY_SERVER:-https://ntfy.sh}/$NTFY_TOPIC" >/dev/null 2>&1 || true
done
task-runner watch >/dev/null 2>&1 &

# Usage of the container, read by the status page (nasrun stack) every few
# seconds; memory is what the programs use (anon), not the file cache that the
# kernel gives back when needed
usage() {
  local dir="$HOME/.claude/status" cg=/sys/fs/cgroup prev now cpu
  mkdir -p "$dir"
  prev=$(awk '/^usage_usec/ {print $2}' $cg/cpu.stat 2>/dev/null || echo 0)
  while sleep 5; do
    now=$(awk '/^usage_usec/ {print $2}' $cg/cpu.stat 2>/dev/null || echo 0)
    cpu=$(awk -v a="$prev" -v b="$now" 'BEGIN {printf "%.2f", (b - a) / 5000000}')
    prev=$now
    printf '{"time": %s, "cpus": %s, "memory": %s, "memoryMax": "%s", "pids": %s}\n' \
      "$(date +%s)" "$cpu" "$(awk '/^anon / {print $2}' $cg/memory.stat 2>/dev/null || echo 0)" \
      "$(cat $cg/memory.max 2>/dev/null)" "$(cat $cg/pids.current 2>/dev/null || echo 0)" > "$dir/usage.json.tmp" \
      && mv "$dir/usage.json.tmp" "$dir/usage.json"
  done
}
usage &

cd "$HOME/Projects"
exec "$@"
