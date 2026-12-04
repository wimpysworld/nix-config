# GoToSocial

This module runs the [GoToSocial](https://gotosocial.org/) instance for `wimpysworld.social` on the host with the `gotosocial` tag, currently `malak`. To move the instance, move the tag in `lib/registry-systems.toml`.

## Services

- GoToSocial listens on `127.0.0.1:8282` and uses SQLite in WAL mode at `/var/lib/gotosocial/database.sqlite`.
- Media lives in the `wimpysworld-gotosocial` R2 bucket, and clients fetch it from `https://media.wimpysworld.social`.
- Caddy proxies `wimpysworld.social`, redirects `www.` to the apex domain, and blocks the `/livez` and `/readyz` health checks from the public.
- Caddy serves the [Phanpy](https://github.com/cheeaun/phanpy) web client from the Nix store on `app.wimpysworld.social`. The `phanpy` package in `pkgs/phanpy/` installs the prebuilt release, and the freshener workflow keeps it current.
- Caddy trusts only Cloudflare as a proxy and sends the visitor IP in `X-Forwarded-For`, so GoToSocial rate limits each client rather than each Cloudflare edge.

## Retention

| Setting | Value | Effect |
| --- | --- | --- |
| `statuses-cleanup-remote-older-than` | `4 months` | Every Sunday at 01:00, GoToSocial deletes remote threads older than 4 months that have no local post, reply, boost, favourite, or bookmark. |
| `media-remote-cache-duration` | `14 days` | The daily media cleanup removes remote media older than 14 days from R2. GoToSocial fetches it again on demand. |
| `instance-expose-public-timeline` | `false` | The public timeline API needs a signed-in account. |

SQLite does not return free pages to the disk on its own. After a large prune, reclaim the space with a manual `VACUUM`, then rebuild the query planner statistics with `ANALYZE`. These commands are for Fish:

```fish
sudo systemctl stop gotosocial
sudo gotosocial-admin statuses prune remote
nix shell nixpkgs#sqlite
sudo -u gotosocial (command -v sqlite3) /var/lib/gotosocial/database.sqlite 'VACUUM;'
set gts (systemctl show gotosocial -p ExecStart --value | string replace -r '.*argv\[\]=([^;]*);.*' '$1' | string split -n ' ')
sudo systemd-run -u gotosocial-analyze -p User=gotosocial -p Group=gotosocial -p EnvironmentFile=/mnt/data/gotosocial/secrets.env -q -t -G --wait $gts[1] --config-path $gts[3] database sqlite analyze
sudo systemctl start gotosocial
```

- `statuses prune remote` has no dry run, and it deletes on the first run.
- `VACUUM` needs free disk space of about twice the database size.
- Never run `ANALYZE` with the `sqlite3` CLI. GoToSocial builds SQLite with `SQLITE_ENABLE_STAT4` and nixpkgs `sqlite3` does not, so a CLI `ANALYZE` replaces the STAT4 statistics and can slow timeline and profile queries. The `gotosocial-admin` wrapper always adds `admin` to the command, so the analyze calls the binary from the service `ExecStart` directly.

To remove expired remote media from R2 at once, run the media prune. Its `--dry-run` defaults to true:

```sh
sudo gotosocial-admin media prune remote
sudo gotosocial-admin media prune remote --dry-run=false
```

## Cloudflare

OpenTofu in [`cloudflare/tofu/`](../../../../cloudflare/tofu/) manages the Cloudflare configuration for `wimpysworld.social`:

- `gotosocial.tf` caches the ActivityPub public keys (`/users/*/main-key`) and the discovery endpoints (webfinger, host-meta, and nodeinfo) at the edge. It also turns Bot Fight Mode off, because it blocks federation traffic and the Free plan cannot exempt it.
- `zones/wimpysworld.social.yaml` holds the DNS records, including the proxied `app` CNAME for Phanpy.
- The `media.wimpysworld.social` custom domain on the `wimpysworld-gotosocial` bucket is listed in [`cloudflare/README.md`](../../../../cloudflare/README.md), because the provider cannot import R2 custom domains.

Run `just cloudflare-plan` to see a change, then `just cloudflare-apply` to apply it.

## Backups

- `noughty.backups.sqlite` stages a `VACUUM INTO` copy of the database and a `gotosocial-admin export` at 03:00 each day for Restic.
- The `gotosocial-media-backup` timer copies local-only persistent media to R2 and IDrive e2 at 04:00 each day.

## Secrets

`secrets/gotosocial.yaml` holds the S3 credentials, which sops renders to `/mnt/data/gotosocial/secrets.env`. A drop-in gives the same environment file to the transient `gotosocial-admin` unit, so the admin commands can reach R2.

## Storage

Keep `/var/lib/gotosocial` on local disk. Do not put the SQLite database on a cloud block volume or a network filesystem, because variable latency degrades SQLite performance and network locking can corrupt the database.
