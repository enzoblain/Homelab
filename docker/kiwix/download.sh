#!/bin/sh
# Downloads the newest version of each file in zims.txt into ./zim, checks its
# MD5, drops older versions and restarts kiwix after each new file (the small
# ones are listed first, so they are served sooner). A cut or stalled download
# is resumed by itself; ntfy tells when a file is given up.
# Run by hand (or again to update): sh download.sh, logs to download.log.
set -u
HERE=/volume1/docker/kiwix
MIRROR=https://download.kiwix.org/zim   # file list and checksums
# Files come from a fast mirror (about 10 MB/s, against 0.4 MB/s through the
# official redirect), with the official one as fallback
FAST=https://ftp.fau.de/kiwix/zim
MAX_TRIES=30     # tries in a row that bring nothing before giving up
RETRY_WAIT=60    # seconds between two tries
cd "$HERE" || exit 1
. ./.env
mkdir -p zim
exec >> download.log 2>&1

log() { echo "$(date '+%F %T') $*"; }
notify() { # title, message
  [ -n "${NTFY_TOPIC:-}" ] || return 0
  curl -sf -m 20 -o /dev/null -H "Title: $1" --data-binary "$2" \
    "${NTFY_SERVER:-http://127.0.0.1:8095}/$NTFY_TOPIC" || log "notification failed"
}
bytes() { stat -c %s "$1" 2>/dev/null || echo 0; }
remote_size() { curl -sfIL -m 60 "$1" | tr -d '\r' | awk 'tolower($1) == "content-length:" { n = $2 } END { print n }'; }
# Resumes $2 from $1; a transfer under 10 kB/s for a minute counts as cut
get() { curl -sSfL --connect-timeout 30 --speed-limit 10000 --speed-time 60 -C - -o "$2" "$1"; }

fetch() { # <dir>/<file>, part: succeeds once the part is complete
  idle=0
  while [ "$idle" -lt "$MAX_TRIES" ]; do
    before=$(bytes "$2")
    size=$(remote_size "$FAST/$1")
    [ -n "$size" ] && [ "$before" = "$size" ] && return 0
    get "$FAST/$1" "$2" && return 0
    if [ "$(bytes "$2")" -gt "$before" ]; then idle=0; else idle=$((idle + 1)); fi
    log "cut at $(bytes "$2") of ${size:-?} bytes, trying again: $1"
    sleep "$RETRY_WAIT"
  done
  log "fast mirror given up, trying the official one: $1"
  get "$MIRROR/$1" "$2"
}

# One run at a time: two would write to the same part
exec 9>> .download.lock
flock -n 9 || { log "already running"; exit 1; }
log "start"
grep -v '^#' zims.txt | while read -r dir name; do
  [ -n "$name" ] || continue
  file=$(curl -sL "$MIRROR/$dir/" | grep -oE "\"${name}_[0-9]{4}-[0-9]{2}\.zim\"" | tr -d '"' | sort | tail -1)
  [ -n "$file" ] || { log "not found: $name"; continue; }
  [ -f "zim/$file" ] && continue
  # Download beside the library, keep the old version until the new one is complete
  part="zim/$file.part"
  if ! fetch "$dir/$file" "$part"; then
    log "ERROR: $file cut (run again to resume)"
    notify "Téléchargement Kiwix interrompu" "$name n'a pas pu être téléchargé. Relance download.sh pour reprendre où il s'est arrêté."
    continue
  fi
  sum=$(curl -sfL --retry 5 "$MIRROR/$dir/$file.md5" | cut -d' ' -f1)
  if [ -z "$sum" ]; then
    log "ERROR: $file has no checksum to compare, kept as .part"
    notify "Téléchargement Kiwix à vérifier" "$name est téléchargé, mais sa somme de contrôle est introuvable. Relance download.sh."
    continue
  fi
  if [ "$sum" != "$(md5sum "$part" | cut -d' ' -f1)" ]; then
    rm -f "$part"
    log "ERROR: $file wrong checksum, dropped"
    notify "Téléchargement Kiwix abîmé" "$name était corrompu et a été supprimé. Relance download.sh pour le reprendre à zéro."
    continue
  fi
  mv "$part" "zim/$file"
  for old in zim/"${name}"_*.zim; do [ "$old" = "zim/$file" ] || rm -f "$old"; done
  log "ok: $file"
  docker compose up -d kiwix >/dev/null 2>&1 && docker restart kiwix >/dev/null
done
log "done"
