# Working on the NAS

Read when your task touches the NAS itself, Tailscale, the HTTPS addresses, the nightly updates, the backups, Forgejo and its CI, or the tools (Syncthing, ntfy, Gatus, Homepage, Miniflux, Kiwix, Khoj, Scrutiny, Beszel).

## Access

- `ssh dxp2800gt` goes through the Tailscale container. Anything that restarts it runs as a detached script (`setsid nohup`) that rolls back on failure.
- UGOS turns SSH off after a while. If the connection is refused while the UGOS page (port 9999) still answers, ask the user to turn SSH back on.
- `sudo` needs the user's password: run such commands in a terminal tab the user can type into.
- `apt` has a broken dependency from UGOS (`ctdb`): simulate with `apt-get -s` first and install only named packages. A UGOS update can remove what `apt` installed (git).
- Files on `/volume1` all look executable: `core.filemode` is `false` in the NAS clone; set modes to `644` (scripts `755`) in commits.
- Every `.env` is `600`. `sed -i` on `/volume1` resets a file to `777`: run `chmod 600` on a `.env` after editing it.

## HTTPS on the tailnet

- `tailscale/serve.json` serves every web port over HTTPS: `https://dxp2800gt.tail457da5.ts.net:<port>`, Vaultwarden on 443. Tailscale reads the file at start only: apply a change live with `tailscale serve --bg --https=<port> http://127.0.0.1:<port>` in the container, and update the file too.
- On the tailnet these ports answer HTTPS only; plain HTTP still works from the LAN.
- The NAS is an exit node (`TS_EXTRA_ARGS: --advertise-exit-node`), approved in the Tailscale admin console. Containerboot passes these flags to `tailscale up` at every start: set node options there, not only with `tailscale set`.
- The apps hold their public address too: Nextcloud `trusted_domains` and `trusted_proxies` (`172.22.0.1`, the `nextcloud_network` gateway); OnlyOffice `DocumentServerUrl` in Nextcloud (`StorageUrl` stays `http://app/`); Forgejo `DOMAIN` and `ROOT_URL` in `forgejo/.env`; sellio `ORIGIN` in its `.env`.

## Nightly updates

- `auto-update` runs `update.sh` every night at 04:00 through crond, for the stacks in its `.env` (`STACKS`). For each stack whose images changed it backs up (database dumps (Immich, Nextcloud, veille), or a copy of the SQLite data folder while stopped), redeploys, waits for every container to be healthy plus the stack's own check, and rolls back to the previous images if not. A failed image set is not retried until a new one is published (`.state/failed-<stack>`).
- Reports go to ntfy (`NTFY_TOPIC` in its `.env`); the log is `auto-update/update.log`, backups `auto-update/backups/` (kept `KEEP_DAYS`). The image replaced last is kept as `<repo>:homelab-previous`.
- Left out on purpose: `tailscale` (the SSH access depends on it: update it by hand) and `sellio` (its own `update.sh`). Major versions stay manual: Immich is on `v3`, Nextcloud on `35`; a new major means changing the tag in a PR after a backup.
- Try it without changing anything: `docker exec auto-update sh -c "env -i DRY_RUN=1 NTFY_TOPIC= /bin/sh /volume1/docker/auto-update/update.sh"`. Variables given this way win over `.env`.
- crond ignores a crontab that root does not own, so the container copies `crontab` in at start: run `docker compose restart` after changing it.

## Backups

- `backup` runs `backup.sh` every night at 03:00 through crond. It dumps Immich, sellio, veille and khoj (`pg_dumpall`) and Nextcloud (`mariadb-dump`), copies Vaultwarden, Forgejo and Beszel while they are stopped (a few seconds), then backs up `/volume1/docker`, the `Home Server Enzo` share and the dumps with restic (`restic/restic`, pinned). Live database folders are left out: the dumps replace them. So are the Kiwix files, which `download.sh` fetches again.
- The repository is `/volume1/backups/restic` (root only), encrypted with `RESTIC_PASSWORD` from `backup/.env`; the latest dumps stay in `/volume1/backups/dumps`. Kept: 7 daily, 4 weekly, 6 monthly snapshots. On Sundays `restic check` reads back 10% of the data. Failures go to ntfy; the log is `backup/backup.log`.
- It is on the same RAID volume as the data: it protects from mistakes and broken updates, not from losing the NAS.
- Run restic by hand: `cd /volume1/docker/backup && set -a && . ./.env && set +a && docker run --rm -e RESTIC_PASSWORD -e RESTIC_REPOSITORY=/repo -v /volume1/backups/restic:/repo -v /volume1/backups:/out restic/restic:0.20.0 snapshots` (`restore latest --target /out/restore --include <path>` to get files back, then remove `/out/restore`). Snapshot paths start with `/data/docker`, `/data/share` and `/data/dumps`.
- To restore a database, load its dump into the stopped stack's fresh database (`psql -f`, `mariadb <`); a `role "postgres" already exists` error is expected.

## Forgejo and CI

- Forgejo replaced Gogs on the same ports and SSH host keys (the old ones are in `forgejo/data/ssh/original`). Registration is closed and every page needs a login.
- Forgejo Actions runs workflows from `.forgejo/workflows/` or `.github/workflows/`; `uses:` actions come from GitHub. The `nas` runner (`forgejo-runner`) runs jobs in the `forgejo-docker` daemon (docker-in-docker), never in the NAS's own Docker. Labels: `ubuntu-latest` (`catthehacker/ubuntu:act-24.04`, close to GitHub's) and `docker` (`node:22-bookworm`), set in `forgejo/runner/config.yml` (`docker compose restart runner` after a change).
- CI images: the Forgejo repository `enzoblain/ci-images` builds `lean` (elan, stable Lean 4) and `tla` (Apalache, TLC) on push and every Monday, inside the dind daemon as `ci-images/<image>:latest`, then tests them; the runner labels `lean` and `tla` use them without pulling (`force_pull` is off). Forgejo's container registry cannot take them: its login redirects to the HTTPS address, which the NAS cannot reach. Lean jobs may mount the `lean-cache` volume (the only one in `valid_volumes`) for Mathlib's cache; examples in that repository's README.
- Jobs reach Forgejo at `http://server:3000`: the NAS cannot reach its own tailnet HTTPS address (userspace Tailscale).
- Another runner registers with `RUNNER_SECRET` from `forgejo/.env`: `forgejo-runner create-runner-file --instance <ROOT_URL> --secret <secret> --name <name>`.

## Tools

- **ntfy** (8095): every notification goes to this private server, reached only on the tailnet: `backup` and `auto-update` post to `http://127.0.0.1:8095/<NTFY_TOPIC>`. iPhone push goes through ntfy.sh (`upstream-base-url`), which only relays a wake-up; the app then fetches the message here, so the phone needs Tailscale on. Every message is a short plain sentence in French, with no `Tags` header (ntfy shows tags as emoji): the title says what happened, the message gives the detail.
- **Gatus** (8085): checks each service every minute on `127.0.0.1` and alerts ntfy after 3 failures, then when it is back, through the `custom` provider (the built-in `ntfy` one sends English text and emoji): use `alerts: [{type: custom}]`. Every `.yaml` in `gatus/config` is merged and reloaded on change: `homelab.yaml` is in this repository; other files are NAS-only checks of other projects, never copied here. Add a check to `homelab.yaml` with each new stack.
- **Homepage** (3100): links and status in `homepage/config/services.yaml`; `bookmarks.yaml` is NAS-only. It mounts `/volume1` read-only for the disk widget and has no Docker socket.
- **Veille** (8180): Miniflux reads the feeds of `veille/feeds.opml` (imported once; later changes are made in Miniflux). Every day at 07:30 `veille_digest` runs `digest.sh`: the entries published since the last digest (`digest.last`, Unix time) go to Claude (`CLAUDE_MODEL`, key `ANTHROPIC_API_KEY` in `veille/.env`), whose 5 lines are posted to ntfy; log in `digest.log`. Read state is left alone. Test with `docker exec veille_digest sh /volume1/docker/veille/digest.sh` (it bills the API). Miniflux has no major-version tag: its version is bumped by hand. The feeds are arXiv (cs.DC, cs.CC, cs.LO, cs.PL) and two theory blogs; the AI lab blogs were dropped as too noisy.
- **Kiwix** (8190): serves every `.zim` in `kiwix/zim`, listed in `kiwix/zims.txt`. `sh /volume1/docker/kiwix/download.sh` (on the host, in the background) fetches the newest version of each from ftp.fau.de (the official redirect gives 0.4 MB/s), resumes a cut download, checks the MD5 from download.kiwix.org, drops the old version and restarts kiwix; log in `download.log`. The files (about 130 GB) are not backed up. Runs as `PUID:PGID`: the image user cannot read `/volume1`. Version bumped by hand.
- **Scrutiny** (8210): reads SMART from `/dev/sda` and `/dev/sdb` (daily, and at start), alerts ntfy through `notify.sh` (`script://` notifier, French text) over the `ntfy_default` network; test it with `curl -X POST http://127.0.0.1:8210/api/health/notify` on the NAS. The status threshold is set to SMART only in its settings (stored in `scrutiny/config`): its own Backblaze-based check flags these Seagate disks as failed because of their packed raw counters, while SMART is clean. The history (`influxdb`) is not backed up.
- **Beszel** (8220): hub and agent on the host network, both on 127.0.0.1; the agent trusts the hub's public key (`HUB_KEY` in `beszel/.env`, from `data/id_ed25519`). Login and first user in `beszel/.env`. Alerts (down, CPU and memory 90 %, disk 85 %, temperature 90 °C, each for 10 min) go to ntfy, set in the hub's settings. `data` is copied while stopped, like Vaultwarden.
- **Khoj** (8230): answers questions on the Obsidian vault. Anonymous mode (no login, tailnet only); admin panel at `/server/admin` with the login in `khoj/.env`. Khoj sends `temperature`, `budget_tokens` and prefill, which current Claude models refuse, so its one chat model is `claude-haiku-4-5` (set in the admin panel, key `ANTHROPIC_API_KEY` from `veille/.env`); embeddings run on the CPU (`khoj/models`, not backed up). `khoj_sync` runs `sync.sh` from `./crontab`: changed notes every hour, every note at 02:40 (drops deleted ones); log in `sync.log`. Version bumped by hand.
- **nasrun** (8240): status page of the programs launched from the Mac with the `nas-run` Claude Code skill (`enzoblain/Skills`, `nas-run/scripts`). The skill installs its supervisor in `nasrun/bin` and a systemd user timer (`nasrun-recover.timer`, lingering on) that relaunches interrupted jobs; each job runs in its own locked-down container and its folder `nasrun/jobs/<id>` is deleted at the end. The page (`app/app.py`, Python standard library) reads `jobs` read-only, with no Docker access: the supervisor writes `stats.json` every few seconds, and the stop button drops `requests/<id>.stop`, which the supervisor acts on.
- **Syncthing** (8384 web, 22000 sync): always-on peer of the Obsidian vault (`syncthing/data/Obsidian`), so devices sync without the Mac and the nightly backup holds the vault. Web login in `syncthing/.env`; its API key is in `syncthing/config/config.xml`.
