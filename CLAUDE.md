# Homelab

The Docker Compose stacks of my home server, a UGREEN DXP2800 NAS (UGOS, Debian 12), reached over Tailscale. This repository is the reference copy of what runs there. Personal project, no deadline.

## Where things live

- **Live stacks**: `/volume1/docker/<stack>` on the NAS (`ssh dxp2800gt`, through Tailscale): compose file, `.env`, data folders.
- **This repository**: `docker/<stack>` holds each compose file and its `.env.example`, never `.env` or data. A clone sits at `/volume1/Home Server Enzo/Codelab/Playground/Homelab` (no GitHub key on the NAS: update it with `git pull --ff-only https://github.com/enzoblain/Homelab.git main`).
- A change is made on the NAS first, checked, then the same files are copied here in a pull request. The repository and `/volume1/docker` must always match.
- **Project note** (Obsidian, in French): `~/Obsidian/Projets/Homelab/Projet.md`: goal, state, plan, decision log; ideas in `Idées.md`. When your work decides something (a stack added or removed, a tool, a rule), add a French line to its decision log (`- YYYY-MM-DD — décision — raison`, with the PR number), update the state and plan it changes, tell the user in one line. It is outside the repository: nothing to commit. There is no roadmap.

## Stacks

| Stack | Port | Data |
|---|---|---|
| `gogs` | 39845 (web), 33649 (ssh) | `gogs/data`, `gogs/backup` |
| `immich` | 2283 | `immich/album`, `immich/postgres` |
| `nextcloud` | 8090 | `nextcloud/{data,config,db,redis}` |
| `onlyoffice` | 8070 | `onlyoffice/{data,logs}`, on `nextcloud_network` |
| `sellio` | 2509 | Docker volumes `sellio_nas_*`; deploy with `update.sh` |
| `tailscale` | host network | `tailscale/state` (node identity), `serve.json` |
| `vaultwarden` | 8080 | `vaultwarden/data` |

Every web port is served over HTTPS on the tailnet by `tailscale/serve.json`: `https://dxp2800gt.tail457da5.ts.net:<port>` (Vaultwarden on 443). Apply a change live with `tailscale serve --bg --https=<port> http://127.0.0.1:<port>`. The apps also hold that address: Nextcloud `trusted_domains` and `trusted_proxies` (`172.22.0.1`), OnlyOffice `DocumentServerUrl` (`StorageUrl` stays `http://app/`), gogs `EXTERNAL_URL` in `app.ini`, sellio `ORIGIN`. A scheduled `sellio/update.sh` can redeploy sellio anytime.

## One task per session

- A session handles **one change**: a stack added, updated, moved or removed, a setting, a fix. Other work goes to a new session: say so.
- **End** once the change runs on the NAS, is checked, and its PR is merged. Report what changed, how it was checked, what is left.
- Nothing lives only in the conversation: what the next session needs goes in the PR body or this file.

## Rules

### Language

Everything in the repository is in **English**: compose files, comments, commits, pull requests, this file. Talk to the user always in **French**.

### Data comes first

Losing data is the one thing that must never happen.
- Before changing a stack, back up what it touches: its files, and a dump of each database (`pg_dumpall`, `mariadb-dump --all-databases --single-transaction`). Check the dump is complete; delete the backup only when the user says so.
- Compare `docker compose config` before and after a change; a refactor must resolve to the same configuration.
- Never `docker compose down -v`, `docker volume rm` or delete a data folder without the user's explicit yes for that exact item.
- Before `docker compose up -d`, check that each image tag still points to the running image (`docker inspect -f '{{.Image}}'` against `docker image inspect -f '{{.Id}}'`). If not, `up` upgrades it: tell the user first.
- Prefer changes that do not recreate a container (`docker update` for restart policies). When one must be replaced, keep the old one stopped and renamed until the new one is checked.
- Every service uses `restart: always`, except one-shot jobs (`sellio` `migrate`: `'no'`).

### Secrets

- No secret in this repository: values go in the stack's `.env` on the NAS, names in `.env.example` with `change-me` or `example.com`. The compose file reads them as `${VAR}`.
- Never print a secret in the chat or a log: mask values when reading files, and move them with a script on the NAS. Before opening a PR, check that no `.env` value appears in the files sent.
- New passwords: 32 random letters and digits. A database password is changed inside the database (`ALTER USER`), then in `.env` and in the app's own config (Nextcloud `config.php`).
- If a secret reaches GitHub, stop and tell the user: it must be changed, not just deleted.

### Working on the NAS

- `sudo` needs the user's password: run such commands in a terminal tab the user can type into.
- `apt` has a broken dependency from UGOS (`ctdb`): simulate with `apt-get -s` first and install only named packages.
- The SSH session goes through the Tailscale container: anything that restarts it runs as a detached script (`setsid nohup`) that rolls back on failure.
- Files on `/volume1` all look executable: `core.filemode` is `false` in the clone; set modes to `644` (scripts `755`) in commits.

### Commits and pull requests

[Conventional Commits](https://www.conventionalcommits.org/), enforced by `.githooks/commit-msg` (enabled by the `SessionStart` hook in `.claude/settings.json`): `<type>(<scope>): <subject>`, types `feat fix docs style refactor perf test build ci chore revert`, scope `docker` or the stack name, imperative lowercase subject, no period, 72 characters max.

Never commit or push to `main` (`pre-commit` and `pre-push` block it); `pre-commit` also blocks secrets, `.env` files and passwords written directly in a compose file. Never `--no-verify`: if a hook blocks by mistake, tell the user. One branch per change from fresh `main` (`<type>/<name>`), a pull request with the same title, squash-merged (`gh pr merge <n> --squash --delete-branch`), then the NAS clone pulled. Merges of changes the user asked for are pre-approved.

### Always

- No commented-out services, `.bak` files or scratch scripts left on the NAS or here.
- Update this file and the README in the same PR when a stack, port, path or rule changes.
