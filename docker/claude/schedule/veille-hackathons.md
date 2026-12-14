Weekly hackathon watch. This is an automatic task started by the NAS scheduler: nobody reads anything before the end. Write everything (files, notification, report) in French.

1. Run the `scout-watch` skill (Skill tool, skill "scout-watch") and follow it fully: it looks for upcoming hackathons that match the sponsors, themes and lessons of ~/Obsidian/Hackathons and updates ~/Obsidian/Hackathons/À venir.md. There is no browser here: use web search and web fetch. Ask no question: take the safest defaults.

2. Then send a summary to ntfy:
   - read `NTFY_SERVER` and `NTFY_TOPIC` from ~/.claude/notify/config (never print them);
   - plain text, 6 lines at most: one line per hackathon that is new or whose registration deadline falls in the next 14 days, as « Nom — date limite — pourquoi il te correspond en quelques mots »; if nothing is new, the single line « Rien de nouveau cette semaine. »;
   - command: `set -a; . ~/.claude/notify/config; set +a; curl -s -m 15 -H "Title: Hackathons de la semaine" -H "Tags: trophy" --data-binary "$MESSAGE" "$NTFY_SERVER/$NTFY_TOPIC"` (if it fails, say so in the report).

Do everything without asking any question. End with a report: the same summary, then done, for the user, defaults taken, not checked.
