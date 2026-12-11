# NixOS hosts and services

This table lists every service that the fleet runs. Host tags in [`lib/registry-systems.toml`](../lib/registry-systems.toml) select most services, so moving a service to another host is usually a registry edit. [`cloudflare/`](../cloudflare/) holds the DNS records, tunnels, and R2 buckets that the public services use, and [`nixos/_mixins/server/backup-sqlite/`](_mixins/server/backup-sqlite/) holds the Restic backups.

## Public services

| Service | Host | Tag | Reached through | Data | Backup |
| --- | --- | --- | --- | --- | --- |
| GoToSocial | vader | `gotosocial` | `wimpysworld.social`, proxied by Cloudflare to Caddy | SQLite in `/var/lib/gotosocial`, media in R2 `wimpysworld-gotosocial` | Restic, plus `rclone` copies of local media |
| Phanpy web client | vader | `gotosocial` | `app.wimpysworld.social`, proxied by Cloudflare to Caddy | None | Not needed |
| Owncast | revan | `owncast` | `wimpysworld.live`, Cloudflare tunnel `librechat` | SQLite and uploads in `/var/lib/owncast`, HLS segments in R2 `wimpysworld-owncast` | Restic |
| Private Matrix (Tuwunel) | atrius | `matrix` | `matrix.wimpys.world`, DNS only, to Caddy | RocksDB and media in `/var/lib/tuwunel` | Restic, with a short stop |
| Syncthing discovery | atrius, vader | `syncthing-discovery` | `syncthing-atrius.wimpys.world` and `syncthing-vader.wimpys.world`, DNS only, to Caddy. Vader also answers on `syncthing.wimpys.world` for older clients | `/var/lib/syncthing-discovery` | Not needed |
| Syncthing relay | atrius, vader | `syncthing-relay` | Port 22067 on the same hostnames, with one shared identity | Keys in sops | Not needed |
| LibreChat | revan | `librechat` | `ai.wimpys.world`, Cloudflare tunnel `librechat` | MongoDB, uploads in `/var/lib/librechat` | Restic (`mongodump` and the data directory) |
| Weave notes | revan | `weave` | `notes.wimpys.world`, Cloudflare tunnel `weave` | `~/Notes` | Syncthing |
| Gatus 🌷 | vader | `gatus` | `gatus-vader.wimpys.world`, DNS only, to Caddy | SQLite history in `/var/lib/gatus` | Not needed |
| Gatus 🍕 | atrius | `gatus` | `gatus-atrius.wimpys.world`, DNS only, to Caddy | SQLite history in `/var/lib/gatus` | Not needed |
| Roamgate (Herdr web terminal) | skrye, zannah | `roamgate` | `herdr-<host>.wimpys.world`, Cloudflare tunnels `herdr-<host>` | None | Not needed |

## Tailnet services

| Service | Host | Tag | Address | Data | Backup |
| --- | --- | --- | --- | --- | --- |
| Silo media server | revan | `silo` | `:8090`, Jellyfin API `:8096`, Audiobookshelf API `:13378` | PostgreSQL `silo`, files in `/var/lib/silo` | Silo nightly backup, kept by Restic |
| PostgreSQL | revan | `postgres` | Local socket | `/var/lib/postgresql` | Through Silo's backup, plus a local `pg_dump` |
| MongoDB | revan | `mongodb` | `127.0.0.1:27017` | `/var/lib/mongodb` | Through LibreChat's `mongodump` |
| Meilisearch | revan | `librechat` | Local | `/var/lib/meilisearch` | Not needed, LibreChat rebuilds the index |
| Soju IRC bouncer | revan | `irc-bouncer` | `:6667`, web at `https://revan.<tailnet>` | SQLite `/var/lib/soju/soju.db` | Restic |
| Homepage dashboard | revan | `homepage` | `https://revan.<tailnet>` | None | Not needed |
| Beszel host metrics | hub on vader, agents in `lib/beszel.nix` | none | Hub at `http://vader.<tailnet>:8090`, agents on `:45876` | 30 days of metrics and the hub's SSH key pair in `/var/lib/beszel-hub` | Not needed, but a new key pair means a new `key` in `lib/beszel.nix` for every agent |
| llama-swap inference router | maul, revan, skrye, zannah | `inference` | `:8080`, web UI `https://<host>.<tailnet>:18443` through Caddy | Models in the model cache | Not needed, models download again |
| Gufo 24-hour summary | skrye, zannah | `inference` and `strix-halo` | `https://<host>.<tailnet>/gufo-status` and `/gufo-health` | Counter samples in `/var/lib/gufo-status` | Not needed |
| ReFrame noVNC | skrye, zannah | `reframe` | `https://<host>.<tailnet>/novnc` | None | Not needed |
| Moltis agent, no password | skrye, traya, zannah | `moltis` | `https://<host>.<tailnet>:13443`, proxied to `127.0.0.1:13131` by Caddy, behind Tailscale Serve on traya | `~/.moltis` | None |
| Flood and Transmission | skrye | none | `:9091`, Flood `https://skrye.<tailnet>:19091` through Caddy | Downloads | Not needed |
| Syncthing | Devices in `home-manager/_mixins/filesync/syncthing-devices.nix` | Home Manager | `https://<host>.<tailnet>/syncthing/` | Synced folders | The other devices |

## Hosts

| Host | Kind | Role |
| --- | --- | --- |
| malak | Server | Hetzner server decommissioned. The name is kept for a Greybull VPS that will run PeerTube. |
| revan | Server | Home server: AI, media, notes, IRC, live streaming, PostgreSQL, MongoDB, and dashboard |
| maul | Server | Inference |
| atrius | Server | External VPS for Gatus 🍕, private Matrix, Syncthing discovery, and Syncthing relay |
| vader | Server | External VPS for GoToSocial, Gatus 🌷, the Beszel hub, Syncthing discovery, and Syncthing relay |
| cognus | Server | Test VPS, with no services |
| skrye, zannah | Workstations | Studio workstations with inference, ReFrame, Roamgate, Moltis, and Borg backups |
| bane, ravi, felkor, shaa, sidious, tanis | Workstations | Laptops |
| nihilus | ISO | Installer image |

Keep these tables current. When a service is added, moved, or removed, update this file, the Homepage entries in [`_mixins/server/homepage/`](_mixins/server/homepage/), and any Cloudflare change in [`cloudflare/`](../cloudflare/).
