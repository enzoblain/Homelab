#!/bin/sh
# Weekly hackathon watch (scout-watch skill), run by the schedule service every
# hour. It sends veille-hackathons.md to Claude as a task-runner task (the same
# way as the nas-claude skill's nas-task start), once per ISO week: on Monday
# from 07:00 first, or at the first hour the NAS is up after that. Exit code
# 200 tells ../../nasrun/schedules/run that the run was not due.
set -eu
D=/volume1/docker/claude/schedule
S=$D/.state
NAME="Veille hackathons"
mkdir -p "$S"
week=$(date +%G-W%V)
[ "$(cat "$S/veille-hackathons.week" 2>/dev/null)" = "$week" ] && exit 200
[ "$(date +%u)" = 1 ] && [ "$(date +%H)" -lt 7 ] && exit 200
[ "$(docker inspect -f '{{.State.Running}}' claude 2>/dev/null)" = true ] || exit 200

# The previous run's follow-up goes: its result is in Hackathons/À venir.md
prev=$(cat "$S/veille-hackathons.id" 2>/dev/null || true)
[ -n "$prev" ] && docker exec claude task-runner done "$prev" >/dev/null 2>&1 || true

id=$(cat /proc/sys/kernel/random/uuid)
# Written inside the container, so the files belong to Claude's user
docker exec -i claude sh -c "mkdir -p ~/.claude/tasks ~/.claude/notify/sessions \
  && cat > ~/.claude/tasks/$id.md \
  && printf %s '$NAME' > ~/.claude/notify/sessions/$id \
  && echo ~/Obsidian/Hackathons > ~/.claude/tasks/$id.dir" < "$D/veille-hackathons.md"
docker exec -d claude task-runner run "$id"
echo "$id" > "$S/veille-hackathons.id"
echo "$week" > "$S/veille-hackathons.week"
echo "$(date '+%F %T') veille-hackathons $week: task $id"
