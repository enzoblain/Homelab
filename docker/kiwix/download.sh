#!/bin/sh
# Downloads the newest version of each file in zims.txt into ./zim, resuming
# an interrupted download, checks its MD5, drops older versions and restarts
# kiwix after each new file (the small ones are listed first, so they are
# served sooner).
# Run by hand (or again to update): sh download.sh, logs to download.log.
set -u
HERE=/volume1/docker/kiwix
MIRROR=https://download.kiwix.org/zim   # file list and checksums
# Files come from a fast mirror (about 10 MB/s, against 0.4 MB/s through the
# official redirect), with the official one as fallback
FAST=https://ftp.fau.de/kiwix/zim
cd "$HERE" || exit 1
mkdir -p zim
exec >> download.log 2>&1
echo "$(date '+%F %T') start"
grep -v '^#' zims.txt | while read -r dir name; do
  [ -n "$name" ] || continue
  file=$(curl -sL "$MIRROR/$dir/" | grep -oE "\"${name}_[0-9]{4}-[0-9]{2}\.zim\"" | tr -d '"' | sort | tail -1)
  [ -n "$file" ] || { echo "not found: $name"; continue; }
  [ -f "zim/$file" ] && continue
  # Download beside the library, keep the old version until the new one is complete
  part="zim/$file.part"
  size=$(curl -sfIL "$FAST/$dir/$file" | tr -d '\r' | awk 'tolower($1) == "content-length:" { n = $2 } END { print n }')
  if [ "$(stat -c %s "$part" 2>/dev/null || echo 0)" != "$size" ]; then
    curl -sfL -C - -o "$part" "$FAST/$dir/$file" || curl -sfL -C - -o "$part" "$MIRROR/$dir/$file" \
      || { echo "ERROR: $file cut (run again to resume)"; continue; }
  fi
  if [ "$(curl -sfL "$MIRROR/$dir/$file.md5" | cut -d' ' -f1)" != "$(md5sum "$part" | cut -d' ' -f1)" ]; then
    rm -f "$part"; echo "ERROR: $file wrong checksum, dropped"; continue
  fi
  mv "$part" "zim/$file"
  for old in zim/"${name}"_*.zim; do [ "$old" = "zim/$file" ] || rm -f "$old"; done
  echo "ok: $file"
  docker compose up -d kiwix >/dev/null 2>&1 && docker restart kiwix >/dev/null
done
echo "$(date '+%F %T') done"
