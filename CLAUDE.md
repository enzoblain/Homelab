# Homelab

The Docker Compose stacks of my home server, a UGREEN DXP2800 NAS (UGOS, Debian 12), reached over Tailscale. This repository is the reference copy of what runs there. Personal project, no deadline.

## Where things live

- **Live stacks**: `/volume1/docker/<stack>` on the NAS (`ssh dxp2800gt`, through Tailscale): compose file, `.env`, data folders.
- **This repository**: `docker/<stack>` holds each compose file and its `.env.example`, never `.env` or data. A clone sits at `/volume1/Home Server Enzo/Codelab/Playground/Homelab` (no GitHub key on the NAS: update it with `git pull --ff-only https://github.com/enzoblain/Homelab.git main`).
- A change is made on the NAS first, checked, then the same files are copied here in a pull request. The repository and `/volume1/docker` must match for the stacks below. Other folders there belong to other projects: never copy or name them here; never copy `tailscale/serve.json` from the NAS, edit it here.
- **Project note** (Obsidian, French): `~/Obsidian/Projets/Homelab/Projet.md`, ideas in `Idées.md`. When your work decides something, add a French line to its decision log (`- YYYY-MM-DD — décision — raison`, with the PR number), update the state it changes, tell the user in one line. Outside the repository; no roadmap.

## Stacks

| Stack | Port | Data |
|---|---|---|
| `forgejo` | 39845 (web), 33649 (ssh) | `forgejo/{data,runner}`; CI in its own Docker |
| `immich` | 2283 | `immich/album`, `immich/postgres` |
| `nextcloud` | 8090 | `nextcloud/{data,config,db,redis}` |
| `onlyoffice` | 8070 | `onlyoffice/{data,logs}` |
| `sellio` | 2509 | Docker volumes `sellio_nas_*`; deploy with `update.sh` |
| `tailscale` | host | `tailscale/state`, `serve.json` |
| `vaultwarden` | 8080 | `vaultwarden/data` |
| `auto-update` | none | `auto-update/{backups,update.log}`; nightly updates |
| `backup` | none | `/volume1/backups/{restic,dumps}`; nightly restic backup |
| `syncthing` | 8384, 22000 | `syncthing/{config,data}`; Obsidian vault peer |
| `ntfy` | 8095 | `ntfy/cache`; every notification goes here |
| `gatus` | 8085 | `gatus/{config,data}`; checks and ntfy alerts |
| `homepage` | 3100 | `homepage/config`; dashboard |
| `veille` | 8180 | `veille/db`; Miniflux, morning digest by Claude |
| `wakapi` | 8250 | `wakapi/data` (SQLite); coding time of every computer, WakaTime plugins pointed at it |
| `kiwix` | 8190 | `kiwix/zim`, not backed up (`download.sh`) |
| `scrutiny` | 8210 | `scrutiny/{config,influxdb}`; disk SMART |
| `beszel` | 8220 | `beszel/data`; NAS metrics and alerts |
| `khoj` | 8230 | `khoj/db`; questions to the Obsidian vault |
| `nasrun` | 8240 | `nasrun/{bin,jobs,requests,hidden}`, written by the `nas-run` skill; `nasrun/schedules`; « Vigie », status page of Claude on the NAS, of the jobs and of the scheduled tasks, and `/rapports`, the full results of the scheduled tasks |
| `claude` | none | `claude/home` (login, settings, skills, projects), `claude/schedule`; Claude Code driven from the Claude apps by Remote Control, and scheduled tasks |

Every web port is served over HTTPS on the tailnet (`https://dxp2800gt.tail457da5.ts.net:<port>`, Vaultwarden on 443). Everything is backed up every night at 03:00 by `backup`, then images are updated at 04:00 by `auto-update`, except `tailscale` and `sellio`.

**Detailed rules**, read only when your task needs them:

| Read | When your task... |
|---|---|
| [`docs/agents/nas.md`](docs/agents/nas.md) | uses SSH, sudo or apt, or touches Tailscale, HTTPS, image tags, updates, backups, Forgejo, CI, Syncthing, ntfy or Gatus |

## One task per session

- A session handles **one change** (a stack, a setting, a fix). Other work goes to a new session: say so.
- **End** once the change runs on the NAS, is checked, and its PR is merged. Report what changed, how it was checked, what is left.
- Nothing lives only in the conversation: it goes in the PR body or this file.

## Rules

### Language

Everything in the repository is in **English**: compose files, comments, commits, pull requests, this file. Talk to the user always in **French**.

### Data comes first

Losing data is the one thing that must never happen.
- Before changing a stack, take a backup: `docker exec backup sh -c "env -i NTFY_TOPIC= /bin/sh /volume1/docker/backup/backup.sh"` (dumps every database, then a restic snapshot; check `backup.log` ends with `ok`). Never delete a snapshot or `/volume1/backups` without the user's yes.
- Compare `docker compose config` before and after a change; a refactor must resolve to the same configuration.
- Never `docker compose down -v`, `docker volume rm` or delete a data folder without the user's explicit yes for that exact item.
- Before `docker compose up -d`, check that each image tag still points to the running image (`docker inspect -f '{{.Image}}'` against `docker image inspect -f '{{.Id}}'`). If not, `up` upgrades it: tell the user first.
- Prefer changes that do not recreate a container (`docker update` for restart policies). When one must be replaced, keep the old one stopped and renamed until the new one is checked.
- Every service uses `restart: always`, except one-shot jobs (`sellio` `migrate`: `'no'`). Major versions are pinned (`v3`, `35`): never move them without a backup and the user's yes.

### Secrets

- No secret in this repository: values go in the stack's `.env` on the NAS, names in `.env.example` with `change-me` or `example.com`. The compose file reads them as `${VAR}`.
- Never print a secret in the chat or a log: mask values when reading files, and move them with a script on the NAS. Before opening a PR, check that no `.env` value appears in the files sent.
- New passwords: 32 random letters and digits. A database password is changed inside the database (`ALTER USER`), then in `.env` and in the app's own config (Nextcloud `config.php`).
- If a secret reaches GitHub, stop and tell the user: it must be changed, not just deleted.

### Commits and pull requests

[Conventional Commits](https://www.conventionalcommits.org/), enforced by `.githooks/commit-msg` (enabled by the `SessionStart` hook in `.claude/settings.json`): `<type>(<scope>): <subject>`, types `feat fix docs style refactor perf test build ci chore revert`, scope `docker` or the stack name, imperative lowercase subject, no period, 72 characters max.

Never commit or push to `main` (`pre-commit` and `pre-push` block it); `pre-commit` also blocks secrets, `.env` files and passwords written directly in a compose file. Never `--no-verify`: if a hook blocks by mistake, tell the user. One branch per change from fresh `main` (`<type>/<name>`), a pull request with the same title, squash-merged (`gh pr merge <n> --squash --delete-branch`), then the NAS clone pulled. Merges of changes the user asked for are pre-approved.

### Always

- No commented-out services, `.bak` files or scratch scripts left on the NAS or here.
- Update this file, `docs/agents/` and the README in the same PR when a stack, port, path or rule changes.
- A new stack with a page the user opens also goes in the user's bookmarks: Helium on the Mac, bookmark bar, folder `Homelab`, named as on Homepage, with its tailnet address. Edit `~/Library/Application Support/net.imput.helium/Default/Bookmarks` only while Helium is closed (it rewrites the file on exit; if it is open, ask the user to quit it), keep a copy until checked, and drop the `checksum` key. Remove the bookmark when a stack goes away. Stacks without a page (`backup`, `auto-update`, `claude`) get none.
- Every crontab line runs through `/volume1/docker/nasrun/schedules/run <id> <command>` and its `<id>` is listed in `docker/nasrun/schedules/schedules.json` (name, description, `when`, `cron` for the next run), so it shows on the status page and can be paused there. The container needs `/volume1/docker/nasrun/schedules` mounted at the same path. A task that produces content (a digest, a watch) writes its full result as a report for `/rapports` and keeps its ntfy notification short: done, and « Retrouve-la dans Rapports », with a `Click` header that opens the report.
