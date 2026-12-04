# GoToSocial

This module runs the [GoToSocial](https://gotosocial.org/) instance for `wimpysworld.social` on `malak`, and prepares `cognus` as its migration target.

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

SQLite does not return free pages to the disk on its own. After a large prune, reclaim the space with a manual `VACUUM`:

```sh
sudo systemctl stop gotosocial
sudo gotosocial-admin statuses prune remote
nix shell nixpkgs#sqlite
sudo -u gotosocial "$(command -v sqlite3)" /var/lib/gotosocial/database.sqlite 'VACUUM; ANALYZE;'
sudo systemctl start gotosocial
```

`VACUUM` needs free disk space of about twice the database size. `statuses prune remote` has no dry run, and it deletes on the first run.

To remove expired remote media from R2 at once, run the media prune. Its `--dry-run` defaults to true:

```sh
sudo gotosocial-admin media prune remote
sudo gotosocial-admin media prune remote --dry-run=false
```

## Cloudflare

The `cloudflare/` directory records the Cloudflare configuration for the zone as JSON:

- `cache-rules.json` caches the ActivityPub public keys (`/users/*/main-key`) and the discovery endpoints (webfinger, host-meta, and nodeinfo) at the edge.
- `dns-app.json` is the proxied `app` CNAME for Phanpy.
- `bot-management.json` turns Bot Fight Mode off, because it blocks federation traffic and the Free plan cannot skip it.

To apply a change, edit the JSON and run the recipe. It shows a diff against the live zone and asks for confirmation:

```sh
just gotosocial-cloudflare
```

The recipe reads `CLOUDFLARE_API_TOKEN` from `~/.config/sops-nix/secrets/CLOUDFLARE_API_TOKEN` when the variable is unset.

## Backups

- `noughty.backups.sqlite` stages a `VACUUM INTO` copy of the database and a `gotosocial-admin export` at 03:00 each day for Restic.
- The `gotosocial-media-backup` timer copies local-only persistent media to R2 and IDrive e2 at 04:00 each day.

## Secrets

`secrets/gotosocial.yaml` holds the S3 credentials, which sops renders to `/mnt/data/gotosocial/secrets.env`. A drop-in gives the same environment file to the transient `gotosocial-admin` unit, so the admin commands can reach R2.

## Migration to cognus

On `cognus`, the database will live on a dedicated volume mounted at `/var/lib/gotosocial`. The module makes the service wait for that mount, so it never writes the database to the root disk. GoToSocial is not enabled on `cognus` yet.
