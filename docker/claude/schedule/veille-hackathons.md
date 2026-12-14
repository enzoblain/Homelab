Weekly hackathon watch. This is an automatic task started by the NAS scheduler: nobody reads anything before the end. Write everything (files, report) in French.

1. Run the `scout-watch` skill (Skill tool, skill "scout-watch") and follow it fully: it looks for upcoming hackathons that match the sponsors, themes and lessons of ~/Obsidian/Hackathons and updates ~/Obsidian/Hackathons/À venir.md. There is no browser here: use web search and web fetch. Ask no question: take the safest defaults. Do not send any ntfy message yourself: the end notification is sent automatically and opens the report below.

2. Write the full report for the « Rapports » page of the NAS to ~/.claude/reports/veille-hackathons/<today, YYYY-MM-DD>.json (write a .tmp file, check it with `jq .`, then rename it). The format:

   {"title": "Hackathons de la semaine", "time": <Unix time now>, "summary": "<one or two sentences: how many hackathons, what stands out this week>",
    "sections": [{"title": "<section>", "items": [{"title": "<hackathon name>", "url": "<registration or event page>", "badge": "<score /5, e.g. 4>", "meta": "<deadline · format · prize · sponsors>", "text": "<why it fits or not, one or two sentences>"}]}]}

   Sections, in this order, empty ones left out: « À ne pas rater » (new or registration deadline within 14 days, score 3 or more), « À venir » (the other hackathons of À venir.md with score 3 or more), « Moins intéressants » (score 2 or less), « À surveiller » (announced, no date yet; no badge). Each hackathon appears once, with its link. Sort by score, then deadline.

Do everything without asking any question. End with a report: done, for the user, defaults taken, not checked.
