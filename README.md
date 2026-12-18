# Homelab

> The self-hosted services of my home NAS, described as Docker Compose stacks.

This repository is the reference copy of what runs on a UGREEN DXP2800 NAS (UGOS, Debian 12), reached over [Tailscale](https://tailscale.com). Each service is a Compose stack with its settings in a `.env` file that stays on the NAS.

## Services

| Stack | What it is | Port (HTTPS on the tailnet) |
|---|---|---|
| [`forgejo`](docker/forgejo) | [Forgejo](https://forgejo.org), a self-hosted Git server with CI (Forgejo Actions) | 39845 (web), 33649 (SSH) |
| [`immich`](docker/immich) | [Immich](https://immich.app), photo and video backup | 2283 |
| [`nextcloud`](docker/nextcloud) | [Nextcloud](https://nextcloud.com) with MariaDB and Redis | 8090 |
| [`onlyoffice`](docker/onlyoffice) | [OnlyOffice Docs](https://www.onlyoffice.com), document editing for Nextcloud | 8070 |
| [`sellio`](docker/sellio) | Sellio, a personal app with PostgreSQL | 2509 |
| [`tailscale`](docker/tailscale) | [Tailscale](https://tailscale.com) node and HTTPS for the tailnet | host network |
| [`auto-update`](docker/auto-update) | Nightly image updates with backups, health checks and rollback | — |
| [`backup`](docker/backup) | Nightly encrypted, versioned backup with restic | — |
| [`syncthing`](docker/syncthing) | [Syncthing](https://syncthing.net), always-on peer for synced folders | 8384, 22000 |
| [`ntfy`](docker/ntfy) | [ntfy](https://ntfy.sh), private push notifications | 8095 |
| [`gatus`](docker/gatus) | [Gatus](https://gatus.io), service checks with ntfy alerts | 8085 |
| [`homepage`](docker/homepage) | [Homepage](https://gethomepage.dev), dashboard of every service | 3100 |
| [`veille`](docker/veille) | [Miniflux](https://miniflux.app) feed reader and a morning digest written by Claude, sent to ntfy | 8180 |
| [`scrutiny`](docker/scrutiny) | [Scrutiny](https://github.com/AnalogJ/scrutiny), SMART health of the disks with ntfy alerts | 8210 |
| [`beszel`](docker/beszel) | [Beszel](https://beszel.dev), CPU, memory, disk and container history with ntfy alerts | 8220 |
| [`khoj`](docker/khoj) | [Khoj](https://khoj.dev), questions to the Obsidian vault, answered by Claude | 8230 |
| [`wakapi`](docker/wakapi) | [Wakapi](https://wakapi.dev), self-hosted WakaTime-compatible coding time statistics | 8250 |
| [`kiwix`](docker/kiwix) | [Kiwix](https://kiwix.org), offline Wikipedia, Stack Overflow and developer docs | 8190 |
| [`vaultwarden`](docker/vaultwarden) | [Vaultwarden](https://github.com/dani-garcia/vaultwarden), a Bitwarden-compatible password manager | 8080 |

Every service restarts on its own after a reboot (`restart: always`). Inside the tailnet, Tailscale serves each web port over HTTPS with a valid certificate: `https://dxp2800gt.tail457da5.ts.net:<port>`, and Vaultwarden at `https://dxp2800gt.tail457da5.ts.net` ([`serve.json`](docker/tailscale/serve.json)).

## Layout

```
docker/<stack>/
├── docker-compose.yaml   # the stack (compose.yml for sellio)
└── .env.example          # every variable the stack reads, with placeholders
```

On the NAS the same folders live in `/volume1/docker/<stack>`, with the real `.env` and the data folders next to the compose file. Data and `.env` files are never committed.

## Running a stack

On the NAS:

```bash
cd /volume1/docker/<stack>
cp .env.example .env    # first time only, then fill in the values
docker compose up -d
```

Passwords and tokens go in `.env` only; generate them with `openssl rand -base64 24`. Before `docker compose up -d` on a running stack, back up its data and database: images on a moving tag (`latest`) are upgraded by `up`.

## Backups

Every night at 03:00, [`backup`](docker/backup) dumps the databases, copies Vaultwarden and Forgejo while they are stopped for a few seconds, and stores everything (`/volume1/docker` and the shared folder) in an encrypted [restic](https://restic.net) repository on the NAS, keeping 7 daily, 4 weekly and 6 monthly snapshots. A failure is reported to ntfy. The repository sits on the same disks as the data: it guards against mistakes and broken updates, not against losing the NAS.

## CI

Forgejo runs GitHub-style workflows (`.forgejo/workflows/` or `.github/workflows/`) with its own runner. Jobs run in a separate Docker daemon, so they cannot touch the other services; `runs-on: ubuntu-latest` uses an image close to GitHub's.

## Updates

Every night at 04:00, [`auto-update`](docker/auto-update) pulls new images for Vaultwarden, Forgejo, OnlyOffice, Immich and Nextcloud. For each stack that changed, it backs up the database or data, redeploys, checks the stack is healthy, and rolls back if it is not. A report goes to [ntfy](https://ntfy.sh). Major versions are pinned (Immich `v3`, Nextcloud `35`), so a major upgrade is always a manual change. Tailscale and sellio are updated separately.

## Contributing

Changes are made on the NAS first, checked, then copied here through a pull request:

- One branch per change from `main` (`<type>/<name>`), squash-merged.
- Commits and pull request titles follow [Conventional Commits](https://www.conventionalcommits.org/), with the stack name or `docker` as scope.
- Git hooks in [`.githooks`](.githooks) check commit messages, block commits and pushes to `main`, and block secrets, including passwords written directly in a compose file. Enable them once after cloning:

```bash
git config core.hooksPath .githooks
```

[`CLAUDE.md`](CLAUDE.md) holds the detailed rules, including how to change a stack without losing data.
