#!/bin/sh
# Sends the vault's Markdown notes to Khoj: those changed since the last run,
# or all of them with `full` (Khoj then drops the notes that are gone).
set -u
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
HERE=/volume1/docker/khoj
VAULT=/vault
cd "$HERE" || exit 1
set -a; . ./.env; set +a
# One run at a time (a full run can outlast the hour)
exec 9> /tmp/khoj-sync.lock
flock -n 9 || exit 0
URL="http://127.0.0.1:${HTTP_PORT}/api/content?client=obsidian"
STAMP=$HERE/sync.last
LOG=$HERE/sync.log
log() { echo "$(date '+%F %T') $*" >> "$LOG"; }

mode=${1:-changed}
list=$(mktemp); trap 'rm -f "$list" "$list".*' EXIT
cd "$VAULT" || exit 1
if [ "$mode" = full ] || [ ! -f "$STAMP" ]; then
  method=PUT; find . -name '*.md' -not -path './.obsidian/*' -not -path './.trash/*' > "$list"
else
  method=PATCH; find . -name '*.md' -not -path './.obsidian/*' -not -path './.trash/*' -newer "$STAMP" > "$list"
fi
touch "$STAMP.new"
n=$(wc -l < "$list")
if [ "$n" -eq 0 ]; then mv "$STAMP.new" "$STAMP"; exit 0; fi

# 40 notes per request; a full run sends the first batch with PUT, the rest with PATCH
split -l 40 "$list" "$list."
ok=1
for part in "$list".*; do
  set --
  # Names are quoted (curl would split them on , and ;), with \ and " escaped
  while IFS= read -r f; do
    q=$(printf '%s' "${f#./}" | sed 's/[\\"]/\\&/g')
    set -- "$@" -F "files=@\"$q\";filename=\"$q\";type=text/markdown"
  done < "$part"
  # Up to 3 tries: Khoj may be starting or busy
  for try in 1 2 3; do
    code=$(curl -s -o /dev/null -w '%{http_code}' -X "$method" "$URL" "$@")
    [ "$code" = 200 ] && break
    sleep 30
  done
  [ "$code" = 200 ] || { ok=0; log "ERROR: $method returned $code"; }
  method=PATCH
done
if [ $ok = 1 ]; then mv "$STAMP.new" "$STAMP"; log "ok: $n notes ($mode)"; else rm -f "$STAMP.new"; fi
