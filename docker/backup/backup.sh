#!/bin/sh
# Nightly backup of the homelab, run by crond in the backup container.
# Dumps the databases, copies the SQLite services while they are stopped, then
# stores everything in an encrypted, versioned restic repository and prunes it.
set -u
# crond starts jobs with a minimal PATH; docker is in /usr/local/bin
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

HERE=/volume1/docker/backup
cd "$HERE" || exit 1
# Values given in the environment win over .env (manual runs and tests)
for v in BACKUP_ROOT KEEP_DAILY KEEP_WEEKLY KEEP_MONTHLY NTFY_TOPIC; do eval "_env_$v=\${$v-__unset__}"; done
set -a; [ -f .env ] && . ./.env; set +a
for v in BACKUP_ROOT KEEP_DAILY KEEP_WEEKLY KEEP_MONTHLY NTFY_TOPIC; do
  eval "x=\$_env_$v"; [ "$x" != __unset__ ] && eval "$v=\$x"
done
BACKUP_ROOT="${BACKUP_ROOT:-/volume1/backups}"
RESTIC_IMAGE="${RESTIC_IMAGE:-restic/restic:0.20.0}"
SHARE="/volume1/Home Server Enzo"
REPO=$BACKUP_ROOT/restic
DUMPS=$BACKUP_ROOT/dumps
LOG=$HERE/backup.log
export RESTIC_PASSWORD
mkdir -p "$REPO" "$DUMPS" "$BACKUP_ROOT/cache"

exec 9>"$BACKUP_ROOT/lock"
flock -n 9 || exit 0

log() { echo "$(date '+%F %T') $*" >> "$LOG"; echo "$*"; }
notify() {  # $1 title, $2 message; plain French, no tags (they show as emoji)
  [ -n "${NTFY_TOPIC:-}" ] || return 0
  wget -q -O /dev/null --header "Title: $1" --post-data "$2" \
    "${NTFY_SERVER:-https://ntfy.sh}/$NTFY_TOPIC" || log "notification failed"
}
restic() {
  docker run --rm -i -e RESTIC_PASSWORD -e RESTIC_REPOSITORY=/repo \
    -v "$REPO":/repo -v "$BACKUP_ROOT/cache":/root/.cache/restic \
    -v /etc/localtime:/etc/localtime:ro \
    -v /volume1/docker:/data/docker:ro -v "$SHARE":/data/share:ro -v "$DUMPS":/data/dumps:ro \
    "$RESTIC_IMAGE" "$@"
}
errors=""
fail() { log "ERROR: $*"; errors="$errors; $*"; }

# A dump replaces the previous one only once it is complete
dump() {  # $1 name, $2 container, $3 command, $4 text the end of a full dump holds
  if docker exec "$2" sh -c "$3" > "$DUMPS/$1.sql.tmp" 2>> "$LOG" \
    && tail -c 300 "$DUMPS/$1.sql.tmp" | grep -q "$4"; then
    mv "$DUMPS/$1.sql.tmp" "$DUMPS/$1.sql"
  else
    rm -f "$DUMPS/$1.sql.tmp"; fail "$1 dump"
  fi
}
# SQLite services are copied while stopped, a few seconds
copy_stopped() {  # $1 stack
  (cd "/volume1/docker/$1" && docker compose stop -t 30 >/dev/null 2>&1) || { fail "$1 stop"; return; }
  rm -rf "$DUMPS/$1-data.tmp"
  if cp -a "/volume1/docker/$1/data" "$DUMPS/$1-data.tmp"; then
    rm -rf "$DUMPS/$1-data"; mv "$DUMPS/$1-data.tmp" "$DUMPS/$1-data"
  else
    rm -rf "$DUMPS/$1-data.tmp"; fail "$1 copy"
  fi
  (cd "/volume1/docker/$1" && docker compose start >/dev/null 2>&1) || fail "$1 restart"
}

log "start"
[ -n "${RESTIC_PASSWORD:-}" ] || { fail "RESTIC_PASSWORD is empty"; notify "La sauvegarde a échoué" "Erreur : ${errors#; }."; exit 1; }
if [ ! -f "$REPO/config" ]; then
  restic init >> "$LOG" 2>&1 || { fail "restic init"; notify "La sauvegarde a échoué" "Erreur : ${errors#; }."; exit 1; }
fi

dump immich immich_postgres 'pg_dumpall -U "$POSTGRES_USER"' "dump complete"
dump sellio sellio-nas-db-1 'pg_dumpall -U "$POSTGRES_USER"' "dump complete"
dump veille veille_db 'pg_dumpall -U "$POSTGRES_USER"' "dump complete"
dump khoj khoj_db 'pg_dumpall -U "$POSTGRES_USER"' "dump complete"
dump nextcloud nextcloud_db \
  'mariadb-dump -uroot -p"$MYSQL_ROOT_PASSWORD" --all-databases --single-transaction --routines --events' \
  "Dump completed"
copy_stopped vaultwarden
copy_stopped forgejo
copy_stopped beszel
copy_stopped wakapi

# Live database files are left out: the dumps above replace them. Kiwix files
# are left out too (download.sh fetches them again), and so are the Scrutiny
# history (its settings in scrutiny/config are kept) and Khoj's models
# (downloaded again at start).
if restic backup --host dxp2800gt --tag nightly \
    --exclude /data/docker/immich/postgres --exclude /data/docker/nextcloud/db \
    --exclude /data/docker/nextcloud/redis --exclude /data/docker/vaultwarden/data \
    --exclude /data/docker/forgejo/data --exclude /data/docker/auto-update/backups \
    --exclude /data/docker/veille/db --exclude /data/docker/kiwix/zim \
    --exclude /data/docker/beszel/data --exclude /data/docker/scrutiny/influxdb \
    --exclude /data/docker/khoj/db --exclude /data/docker/khoj/models \
    --exclude /data/docker/wakapi/data \
    --exclude '/data/share/#recycle' --exclude '._*' \
    /data/docker /data/share /data/dumps >> "$LOG" 2>&1; then
  restic forget --host dxp2800gt --prune --keep-daily "${KEEP_DAILY:-7}" \
    --keep-weekly "${KEEP_WEEKLY:-4}" --keep-monthly "${KEEP_MONTHLY:-6}" >> "$LOG" 2>&1 || fail "restic forget"
else
  fail "restic backup"
fi
# Sundays: read back a tenth of the stored data to catch corruption
if [ "$(date +%u)" = 7 ]; then
  restic check --read-data-subset=10% >> "$LOG" 2>&1 || fail "restic check"
fi

size=$(du -sh "$REPO" | cut -f1)
if [ -n "$errors" ]; then
  log "end with errors${errors} (repository $size)"
  notify "La sauvegarde a échoué" "Erreurs : ${errors#; }. Détails dans backup/backup.log sur le NAS."
else
  log "end, ok (repository $size)"
fi
