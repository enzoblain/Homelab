#!/bin/sh
# Nightly image updates for the homelab stacks, run by crond in the auto-update
# container. For each stack whose images changed: back up its data, redeploy,
# check it is healthy, and roll back to the previous images if it is not.
# The previous image of each tag is kept as <repo>:homelab-previous.
set -u
# crond starts jobs with a minimal PATH; docker is in /usr/local/bin
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

ROOT=/volume1/docker
HERE=$ROOT/auto-update
cd "$HERE" || exit 1
# Values given in the environment win over .env (manual runs and tests)
for v in STACKS DRY_RUN HEALTH_TIMEOUT KEEP_DAYS NTFY_TOPIC; do eval "_env_$v=\${$v-__unset__}"; done
set -a; [ -f .env ] && . ./.env; set +a
for v in STACKS DRY_RUN HEALTH_TIMEOUT KEEP_DAYS NTFY_TOPIC; do
  eval "x=\$_env_$v"; [ "$x" != __unset__ ] && eval "$v=\$x"
done
STACKS="${STACKS:-vaultwarden forgejo onlyoffice immich nextcloud syncthing ntfy gatus homepage veille kiwix scrutiny beszel khoj wakapi}"
KEEP_DAYS="${KEEP_DAYS:-7}"
HEALTH_TIMEOUT="${HEALTH_TIMEOUT:-600}"   # seconds to wait for a stack to be healthy
DRY_RUN="${DRY_RUN:-0}"
LOG=$HERE/update.log
STATE=$HERE/.state
mkdir -p "$STATE" backups

exec 9>"$STATE/lock"
flock -n 9 || exit 0

log() { echo "$(date '+%F %T') $*" >> "$LOG"; echo "$*"; }
notify() {  # $1 title, $2 message; plain French, no tags (they show as emoji)
  [ -n "${NTFY_TOPIC:-}" ] || return 0
  wget -q -O /dev/null --header "Title: $1" --post-data "$2" \
    "${NTFY_SERVER:-https://ntfy.sh}/$NTFY_TOPIC" || log "notification failed"
}

# Backs up what a stack keeps, before its containers are replaced.
backup() {  # $1 stack, $2 folder
  case "$1" in
    immich)
      docker exec immich_postgres sh -c 'pg_dumpall -U "$POSTGRES_USER"' | gzip > "$2/immich.sql.gz" \
        && zcat "$2/immich.sql.gz" | tail -c 300 | grep -q "dump complete" ;;
    nextcloud)
      docker exec nextcloud_db sh -c 'mariadb-dump -uroot -p"$MYSQL_ROOT_PASSWORD" --all-databases --single-transaction --routines --events' \
        | gzip > "$2/nextcloud.sql.gz" \
        && zcat "$2/nextcloud.sql.gz" | tail -c 300 | grep -q "Dump completed" \
        && docker cp nextcloud_app:/var/www/html/config/config.php "$2/nextcloud-config.php" ;;
    veille)
      docker exec veille_db sh -c 'pg_dumpall -U "$POSTGRES_USER"' | gzip > "$2/veille.sql.gz" \
        && zcat "$2/veille.sql.gz" | tail -c 300 | grep -q "dump complete" ;;
    khoj)
      docker exec khoj_db sh -c 'pg_dumpall -U "$POSTGRES_USER"' | gzip > "$2/khoj.sql.gz" \
        && zcat "$2/khoj.sql.gz" | tail -c 300 | grep -q "dump complete" ;;
    vaultwarden|forgejo|beszel|wakapi)
      # Small SQLite-based data folders: copied while the stack is stopped
      (cd "$ROOT/$1" && docker compose stop -t 30 >/dev/null 2>&1) \
        && tar -czf "$2/$1-data.tar.gz" -C "$ROOT/$1" data ;;
    *) true ;;
  esac
}

# Waits until every container of the stack runs and is healthy, then runs the
# stack's own check.
healthy() {  # $1 stack
  i=0
  while [ $i -lt $((HEALTH_TIMEOUT / 5)) ]; do
    ok=1
    for c in $(cd "$ROOT/$1" && docker compose ps -aq); do
      st=$(docker inspect -f '{{.State.Status}} {{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "$c")
      case "$st" in "running healthy"|"running none") ;; *) ok=0 ;; esac
    done
    if [ $ok = 1 ]; then
      case "$1" in
        nextcloud)
          docker exec -u www-data nextcloud_app php occ status --output=json 2>/dev/null \
            | grep -q '"maintenance":false,"needsDbUpgrade":false' && return 0 ;;
        immich)
          wget -q -O - http://127.0.0.1:2283/api/server/ping 2>/dev/null | grep -q pong && return 0 ;;
        *) return 0 ;;
      esac
    fi
    i=$((i + 1)); sleep 5
  done
  return 1
}

updated=""; failed=""; date_dir=$(date +%Y%m%d-%H%M)
if [ "$DRY_RUN" = 1 ]; then log "start, dry run (stacks: $STACKS)"; else log "start (stacks: $STACKS)"; fi

for s in $STACKS; do
  dir=$ROOT/$s
  [ -d "$dir" ] || { log "$s: no folder, skipped"; continue; }

  # Pull every image that is not pinned by digest
  for img in $(cd "$dir" && docker compose config --images 2>/dev/null | grep -v '@sha256:' | sort -u); do
    docker pull -q "$img" >/dev/null 2>&1 || log "$s: pull failed for $img"
  done

  # A container is out of date when its tag now points to another image
  pairs=""
  for c in $(cd "$dir" && docker compose ps -aq); do
    tag=$(docker inspect -f '{{.Config.Image}}' "$c"); case "$tag" in *@sha256:*) continue ;; esac
    old=$(docker inspect -f '{{.Image}}' "$c"); new=$(docker image inspect -f '{{.Id}}' "$tag" 2>/dev/null)
    [ -n "$new" ] && [ "$old" != "$new" ] && pairs="$pairs $tag=$old=$new"
  done
  [ -n "$pairs" ] || continue

  news=$(for p in $pairs; do echo "${p##*=}"; done | sort | tr '\n' ' ')
  if [ -f "$STATE/failed-$s" ] && [ "$(cat "$STATE/failed-$s")" = "$news" ]; then
    log "$s: these images failed before, skipped (delete $STATE/failed-$s to retry)"; continue
  fi
  log "$s: update available:$(for p in $pairs; do printf ' %s' "${p%%=*}"; done)"
  [ "$DRY_RUN" = 1 ] && continue

  bdir=$HERE/backups/$date_dir; mkdir -p "$bdir"
  if ! backup "$s" "$bdir"; then
    log "$s: backup failed, not updated"; failed="$failed $s(backup)"
    (cd "$dir" && docker compose up -d >/dev/null 2>&1); continue
  fi

  (cd "$dir" && docker compose up -d >> "$LOG" 2>&1)
  if healthy "$s"; then
    for p in $pairs; do  # keep the replaced image for a manual rollback
      tag=${p%%=*}; rest=${p#*=}; old=${rest%%=*}
      docker tag "$old" "${tag%:*}:homelab-previous" 2>/dev/null
    done
    [ "$s" = nextcloud ] && docker exec -u www-data nextcloud_app php occ app:update --all >> "$LOG" 2>&1
    rm -f "$STATE/failed-$s"; updated="$updated $s"; log "$s: updated"
  else
    log "$s: not healthy after the update, rolling back"
    for p in $pairs; do tag=${p%%=*}; rest=${p#*=}; docker tag "${rest%%=*}" "$tag"; done
    (cd "$dir" && docker compose up -d >> "$LOG" 2>&1)
    if healthy "$s"; then r="rolled back"; else r="ROLLBACK ALSO UNHEALTHY"; fi
    echo "$news" > "$STATE/failed-$s"; failed="$failed $s($r)"; log "$s: $r"
  fi
done

# Untagged images are older than the kept previous version; old backups go
docker image prune -f >/dev/null 2>&1
find "$HERE/backups" -mindepth 1 -maxdepth 1 -type d -mtime +"$KEEP_DAYS" -exec rm -rf {} +
rmdir "$HERE/backups/$date_dir" 2>/dev/null

log "end (updated:${updated:- none}; failed:${failed:- none})"
if [ -n "$failed" ]; then
  list() { echo $1 | sed 's/ /, /g'; }
  msg="Échec pour $(list "$failed"), remis à la version précédente."
  [ -n "$updated" ] && msg="$msg Mis à jour : $(list "$updated")."
  notify "La mise à jour a échoué" "$msg Détails dans auto-update/update.log sur le NAS."
elif [ -n "$updated" ]; then
  notify "Services mis à jour" "Nouvelles versions installées : $(echo $updated | sed 's/ /, /g')."
fi
