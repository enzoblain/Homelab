# Working on the NAS

Read when your task touches the NAS itself, Tailscale, the HTTPS addresses or the nightly updates.

## Access

- `ssh dxp2800gt` goes through the Tailscale container. Anything that restarts it runs as a detached script (`setsid nohup`) that rolls back on failure.
- UGOS turns SSH off after a while. If the connection is refused while the UGOS page (port 9999) still answers, ask the user to turn SSH back on.
- `sudo` needs the user's password: run such commands in a terminal tab the user can type into.
- `apt` has a broken dependency from UGOS (`ctdb`): simulate with `apt-get -s` first and install only named packages. A UGOS update can remove what `apt` installed (git).
- Files on `/volume1` all look executable: `core.filemode` is `false` in the NAS clone; set modes to `644` (scripts `755`) in commits.

## HTTPS on the tailnet

- `tailscale/serve.json` serves every web port over HTTPS: `https://dxp2800gt.tail457da5.ts.net:<port>`, Vaultwarden on 443. Tailscale reads the file at start only: apply a change live with `tailscale serve --bg --https=<port> http://127.0.0.1:<port>` in the container, and update the file too.
- On the tailnet these ports answer HTTPS only; plain HTTP still works from the LAN.
- The apps hold their public address too: Nextcloud `trusted_domains` and `trusted_proxies` (`172.22.0.1`, the `nextcloud_network` gateway); OnlyOffice `DocumentServerUrl` in Nextcloud (`StorageUrl` stays `http://app/`); gogs `DOMAIN` and `EXTERNAL_URL` in `data/gogs/conf/app.ini` (restart gogs after a change); sellio `ORIGIN` in its `.env`.

## Nightly updates

- `auto-update` runs `update.sh` every night at 04:00 through crond, for the stacks in its `.env` (`STACKS`). For each stack whose images changed it backs up (database dumps, or a copy of the SQLite data folder while stopped), redeploys, waits for every container to be healthy plus the stack's own check, and rolls back to the previous images if not. A failed image set is not retried until a new one is published (`.state/failed-<stack>`).
- Reports go to ntfy (`NTFY_TOPIC` in its `.env`); the log is `auto-update/update.log`, backups `auto-update/backups/` (kept `KEEP_DAYS`). The image replaced last is kept as `<repo>:homelab-previous`.
- Left out on purpose: `tailscale` (the SSH access depends on it: update it by hand) and `sellio` (its own `update.sh`). Major versions stay manual: Immich is on `v3`, Nextcloud on `35`; a new major means changing the tag in a PR after a backup.
- Try it without changing anything: `docker exec auto-update sh -c "env -i DRY_RUN=1 NTFY_TOPIC= /bin/sh /volume1/docker/auto-update/update.sh"`. Variables given this way win over `.env`.
- crond ignores a crontab that root does not own, so the container copies `crontab` in at start: run `docker compose restart` after changing it.
