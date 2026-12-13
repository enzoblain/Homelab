#!/bin/sh
# Morning digest, run by crond in the veille_digest container: the entries
# Miniflux fetched since the last digest are summarised by Claude in a few
# lines and sent to ntfy. Read state is left alone.
set -u
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

HERE=/volume1/docker/veille
cd "$HERE" || exit 1
set -a; [ -f .env ] && . ./.env; set +a
MODEL="${CLAUDE_MODEL:-claude-sonnet-5-5}"
MINIFLUX="http://127.0.0.1:${HTTP_PORT:-8180}"
LOG=$HERE/digest.log
STATE=$HERE/digest.last   # Unix time of the last digest sent
MAX_ENTRIES=300           # caps the cost of a day with a flood of papers

log() { echo "$(date '+%F %T') $*" >> "$LOG"; echo "$*"; }
notify() {  # $1 title, $2 message; plain French, no tags (they show as emoji)
  [ -n "${NTFY_TOPIC:-}" ] || return 0
  curl -sf -o /dev/null -H "Title: $1" -H "Click: ${BASE_URL:-}" \
    --data-binary "$2" "${NTFY_SERVER:-http://127.0.0.1:8095}/$NTFY_TOPIC" || log "notification failed"
}
die() { log "ERROR: $1"; notify "La veille a échoué" "$1. Détails dans veille/digest.log sur le NAS."; exit 1; }

[ -n "${ANTHROPIC_API_KEY:-}" ] || die "ANTHROPIC_API_KEY manquante dans .env"
now=$(date +%s)
since=$(cat "$STATE" 2>/dev/null || echo $((now - 86400)))

entries=$(curl -sf -u "$ADMIN_USERNAME:$ADMIN_PASSWORD" \
  "$MINIFLUX/v1/entries?after=$since&limit=$MAX_ENTRIES&order=published_at&direction=desc") \
  || die "Miniflux ne répond pas"
count=$(echo "$entries" | jq '.entries | length')
if [ "$count" -eq 0 ]; then
  log "nothing new"; echo "$now" > "$STATE"; exit 0
fi

# One block per entry: category, title, source, link, start of the text
doc=$(echo "$entries" | jq -r '.entries[] |
  "### [\(.feed.category.title)] \(.title)\n\(.feed.title) — \(.url)\n\((.content // "") | gsub("<[^>]*>"; " ") | gsub("\\s+"; " ") | .[0:600])\n"')

system='Tu rédiges la veille du matin d'"'"'un étudiant ingénieur qui s'"'"'intéresse au consensus distribué, à la complexité (P vs NP), à la vérification formelle et aux langages de programmation. On te donne les articles et billets publiés depuis la veille. Choisis les plus importants pour lui et écris au plus 5 lignes en français, une par sujet (moins s'"'"'il y a moins de sujets qui valent la peine) : ce qui est nouveau et pourquoi ça compte, en une phrase, suivie de la source entre parenthèses. Pas de titre, pas de liste numérotée, pas de Markdown.'

body=$(jq -n --arg model "$MODEL" --arg system "$system" --arg doc "$doc" '{
  model: $model, max_tokens: 8000,
  output_config: {effort: "medium"},
  fallbacks: "default",
  system: $system,
  messages: [{role: "user", content: $doc}]
}')
response=$(echo "$body" | curl -s https://api.anthropic.com/v1/messages \
  -H "content-type: application/json" \
  -H "x-api-key: $ANTHROPIC_API_KEY" \
  -H "anthropic-version: 2026-10-21" \
  -H "anthropic-beta: server-side-fallback-2026-07-01" \
  --data-binary @-) || die "API Claude injoignable"

err=$(echo "$response" | jq -r '.error.message // empty')
[ -z "$err" ] || die "API Claude : $err"
stop=$(echo "$response" | jq -r '.stop_reason')
[ "$stop" = end_turn ] || die "réponse de Claude interrompue ($stop)"
text=$(echo "$response" | jq -r '[.content[] | select(.type == "text") | .text] | join("\n")')
usage=$(echo "$response" | jq -r '"\(.usage.input_tokens) in, \(.usage.output_tokens) out"')

notify "Veille du $(date +%d/%m), $count articles" "$text"
echo "$now" > "$STATE"
log "ok: $count entries, $usage, $MODEL"
