#!/bin/sh
# Morning digest, run by crond in the veille_digest container: the entries
# Miniflux fetched since the last digest are summarised by Claude. « Since »
# counts by entry id, not by publication date: arXiv dates its papers 00:00
# New York but its feeds are fetched hours later (Cache-Control near 23 h),
# so a date filter set at the last digest never saw them. The digest
# goes to the « Rapports » page of the NAS (nasrun); ntfy only says it is
# ready and opens that page. Read state is left alone.
set -u
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

HERE=/volume1/docker/veille
cd "$HERE" || exit 1
set -a; [ -f .env ] && . ./.env; set +a
MODEL="${CLAUDE_MODEL:-claude-sonnet-5-5}"
MINIFLUX="http://127.0.0.1:${HTTP_PORT:-8180}"
LOG=$HERE/digest.log
STATE=$HERE/digest.last-id  # Miniflux id of the newest entry already digested
OLD_STATE=$HERE/digest.last # Unix time of the last digest (before digest.last-id)
MAX_ENTRIES=600           # caps the cost of a flood; holds about three missed days
REPORTS=/volume1/docker/nasrun/schedules/reports/veille-digest
PAGE="${REPORTS_URL:-https://dxp2800gt.tail457da5.ts.net:8240/rapports}#veille-digest"

log() { echo "$(date '+%F %T') $*" >> "$LOG"; echo "$*"; }
notify() {  # $1 title, $2 message, $3 page opened by a tap; plain French, no tags
  [ -n "${NTFY_TOPIC:-}" ] || return 0
  curl -sf -m 30 -o /dev/null -H "Title: $1" -H "Click: ${3:-${BASE_URL:-}}" \
    --data-binary "$2" "${NTFY_SERVER:-http://127.0.0.1:8095}/$NTFY_TOPIC" || log "notification failed"
}
die() { log "ERROR: $1"; notify "La veille a échoué" "$1. Détails dans veille/digest.log sur le NAS."; exit 1; }

[ -n "${ANTHROPIC_API_KEY:-}" ] || die "ANTHROPIC_API_KEY manquante dans .env"
now=$(date +%s)
last_id=$(cat "$STATE" 2>/dev/null)
if [ -n "$last_id" ]; then
  filter="after_entry_id=$last_id"
else  # first run: entries added since the last digest, or the last day
  filter="changed_after=$(cat "$OLD_STATE" 2>/dev/null || echo $((now - 86400)))"
fi

# Newest first, so a day over MAX_ENTRIES drops the oldest ones
entries=$(curl -sf -m 60 -u "$ADMIN_USERNAME:$ADMIN_PASSWORD" \
  "$MINIFLUX/v1/entries?$filter&limit=$MAX_ENTRIES&order=id&direction=desc") \
  || die "Miniflux ne répond pas"
count=$(echo "$entries" | jq '.entries | length')
if [ "$count" -eq 0 ]; then
  log "nothing new"
  notify "Pas de veille ce matin" "Aucun nouvel article depuis la veille précédente."
  exit 0
fi
newest=$(echo "$entries" | jq '[.entries[].id] | max')

# One block per entry: category, title, source, link, start of the text
doc=$(echo "$entries" | jq -r '.entries[] |
  "### [\(.feed.category.title)] \(.title)\n\(.feed.title) — \(.url)\n\((.content // "") | gsub("<[^>]*>"; " ") | gsub("\\s+"; " ") | .[0:600])\n"')

system='Tu rédiges la veille du matin d'"'"'un étudiant ingénieur qui s'"'"'intéresse au consensus distribué, à la complexité (P vs NP), à la vérification formelle et aux langages de programmation. On te donne les articles et billets publiés depuis la veille, chacun avec son lien. Choisis les plus importants pour lui, au plus 8, moins s'"'"'il y a moins de sujets qui valent la peine. Réponds uniquement par un tableau JSON, sans Markdown ni texte autour, dont chaque élément est {"sujet": "le sujet en 3 à 8 mots", "texte": "ce qui est nouveau et pourquoi ça compte, en une ou deux phrases", "source": "nom du site ou de l'"'"'auteur", "url": "le lien de l'"'"'article, recopié tel quel"}. En français.'

# The entries go through stdin: Linux refuses any single argument over 128 KB
body=$(printf '%s' "$doc" | jq -Rs --arg model "$MODEL" --arg system "$system" '{
  model: $model, max_tokens: 8000,
  output_config: {effort: "medium"},
  fallbacks: "default",
  system: $system,
  messages: [{role: "user", content: .}]
}') || die "requête à Claude impossible à construire"
response=$(echo "$body" | curl -s -m 900 https://api.anthropic.com/v1/messages \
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

# The page reads the report; if Claude did not answer in JSON, its text is kept
items=$(printf '%s' "$text" | sed -e '1{/^```/d}' -e '${/^```/d}' | jq -c 'if type == "array" then . else error end' 2>/dev/null) \
  || items=$(jq -cn --arg t "$text" '[{texte: $t}]')
kept=$(echo "$items" | jq length)
mkdir -p "$REPORTS"
jq -n --argjson items "$items" --arg title "Veille du $(date +%d/%m)" --argjson time "$now" --argjson count "$count" '{
  title: $title, time: $time,
  summary: "\($items | length) sujet\(if ($items | length) > 1 then "s retenus" else " retenu" end) sur \($count) article\(if $count > 1 then "s publiés" else " publié" end) depuis la veille précédente.",
  sections: [{items: [$items[] | {title: (.sujet // ""), text: (.texte // ""), meta: (.source // ""), url: (.url // "")}]}]
}' > "$REPORTS/$(date +%F).json.tmp" && mv "$REPORTS/$(date +%F).json.tmp" "$REPORTS/$(date +%F).json"
[ "$kept" -gt 1 ] && plural=s || plural=
notify "La veille du $(date +%d/%m) est prête" "$kept sujet$plural. Retrouve-la dans Rapports, sur la page du NAS." "$PAGE"
echo "$newest" > "$STATE"; rm -f "$OLD_STATE"
log "ok: $count entries, $usage, $MODEL"
