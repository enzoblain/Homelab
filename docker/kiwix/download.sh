#!/bin/sh
# Downloads the newest version of each file in zims.txt into ./zim, resuming
# an interrupted download, drops older versions and restarts kiwix after each
# new file (the small ones are listed first, so they are served sooner).
# Run by hand (or again to update): sh download.sh, logs to download.log.
set -u
HERE=/volume1/docker/kiwix
MIRROR=https://download.kiwix.org/zim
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
  if curl -sfL -C - -o "zim/$file.part" "$MIRROR/$dir/$file"; then
    mv "zim/$file.part" "zim/$file"
    for old in zim/"${name}"_*.zim; do [ "$old" = "zim/$file" ] || rm -f "$old"; done
    echo "ok: $file"
    docker compose up -d kiwix >/dev/null 2>&1 && docker restart kiwix >/dev/null
  else
    echo "ERROR: $file (run again to resume)"
  fi
done
echo "$(date '+%F %T') done"
