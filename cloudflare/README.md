# Cloudflare

This directory is the durable record of the Cloudflare account. Change Cloudflare here, not in the dashboard.

| Path | Tool | Manages |
| --- | --- | --- |
| [`tofu/`](tofu/) | OpenTofu | Zones, DNS, SSL mode, Email Routing, tunnels, fleet R2 buckets, GoToSocial rules |
| [`ip-wimpys-world/`](ip-wimpys-world/) | Wrangler | The `ip.wimpys.world` Worker and its custom domain |

## Everyday use

Run the recipes from the repository root, inside the development shell:

```sh
just cloudflare-plan
just cloudflare-apply
```

`cloudflare-apply` shows the plan and asks for confirmation before it changes anything. Deploy the Worker with `just deploy-ip-worker`.

## What OpenTofu manages

- **DNS:** one file for each zone in [`tofu/zones/`](tofu/zones/). Each file sets the SSL mode, turns Email Routing on where it is used, and lists every DNS record that Cloudflare does not mark read-only. Email Routing, Worker custom domains, and R2 custom domains create read-only records, and their owners manage those records.
- **Email Routing:** [`tofu/zones.tf`](tofu/zones.tf) holds the forwarding rules. The addresses are private, so they come from the `CLOUDFLARE_EMAIL_ROUTING` sops secret, a JSON map keyed by `<zone>/<local part>`.
- **Tunnels:** [`tofu/tunnels.tf`](tofu/tunnels.tf) holds the four tunnels and their ingress rules. Each public hostname also needs a proxied CNAME to `<tunnel id>.cfargotunnel.com` in its zone file.
- **R2:** [`tofu/r2.tf`](tofu/r2.tf) holds the fleet's buckets and the Owncast lifecycle and CORS rules.
- **GoToSocial:** [`tofu/gotosocial.tf`](tofu/gotosocial.tf) holds the `wimpysworld.social` cache rules and Bot Fight Mode setting.

## What OpenTofu does not manage

These resources exist in the account but are deliberately outside OpenTofu.

| Resource | Reason | Recreate with |
| --- | --- | --- |
| `media.wimpysworld.social` custom domain on `wimpysworld-gotosocial`, minimum TLS 1.2 | The provider cannot import R2 custom domains | `wrangler r2 bucket domain add wimpysworld-gotosocial --domain media.wimpysworld.social --zone-id <id> --min-tls 1.2` |
| `r2.wimpysworld.live` custom domain on `wimpysworld-owncast` | The provider cannot import R2 custom domains | `wrangler r2 bucket domain add wimpysworld-owncast --domain r2.wimpysworld.live --zone-id <id>` |
| `jive-testdata.wimpys.world` custom domain on `jive-testdata`, which the `linuxmatters/jive-*` integration tests read | The provider cannot import R2 custom domains | `wrangler r2 bucket domain add jive-testdata --domain jive-testdata.wimpys.world --zone-id <id>` |
| `wimpysworld-tofu-state` bucket | It holds this configuration's state | `wrangler r2 bucket create wimpysworld-tofu-state` |
| Email Routing destination addresses | They are private, and Cloudflare verifies them by email | The Email Routing page in the dashboard |
| `baxendaleco` Pages project on `baxendale.co` | A blank page, kept on purpose at the family's request | Not needed |

## Resources other repositories own

This table is the ownership map for the whole account. Each repository has its own `cloudflare/` directory with the same `just cloudflare-plan` and `just cloudflare-apply` recipes, and a state key of its own in `wimpysworld-tofu-state`. Local clones live in `~/Development/<owner>/<repository>`. OpenTofu here leaves their resources alone, including the read-only DNS records that their custom domains create. When a new project needs Cloudflare resources, give it a `cloudflare/` directory in the same form and add a row here.

| Repository | Owns |
| --- | --- |
| `flexiondotorg/flexiondotorg` | The `wimpys-world` Worker on `wimpys.world`, the `wimpys.world` redirect rules, and the redirects for `wimpysworld.info`, `wimpysworld.io`, and `wimpysworld.link` |
| `flexiondotorg/blog` | The `wimpys-world-blog` Worker, and the legacy redirects for `flexion.org`, `wimpress.com`, `wimpress.org`, `wimpress.io`, `wimpress.co.uk`, `wimpysworld.com`, `wimpysworld.net`, and `wimpysworld.org` |
| `noughtylinux/website` | The `noughtylinux` Pages project, the `noughtylinux.org` `www` redirect, and the redirects for the seven parked `naughty`/`noughty` domains |
| `Oval-Tutu/oval-tutu.com` | The `oval-tutu-com` Pages project, and the redirects on `oval-tutu.com` and `ovaltutu.com` |
| `Oval-Tutu/FiveHorizons` | The `fivehorizons-insiders` and `fivehorizons-relay` Workers, the `fivehorizons-insiders` bucket, and the `ovaltutubot` KV namespace |
| `flexiondotorg/reaper-studio`, cloned at `~/Studio/Reaper` | The `reaper-tracks` Worker on `tracks.wimpys.world`, and the `reaper-tracks` bucket |
| `wimpysworld/Haberdasher` | The eight `haberdasher-*` buckets and their custom domains, and the `wimpys.world` transform and cache rules for the package repositories |
| `FawneyDoodles/links` (local only, no GitHub repository yet) | The `fawneydoodles-links` Worker on `fawneydoodles.com`, and the redirects on `fawneydoodles.com` and `fawneydoodles.co.uk` |
| `wimpysworld/extra-life` | The `extralife-ota` bucket and its custom domain |

## Secrets

The recipes use the workstation's Cloudflare secrets, which [`home-manager/_mixins/development/cloudflare/`](../home-manager/_mixins/development/cloudflare/README.md) declares. To change the Email Routing rules, edit them with `sops secrets/cloudflare-email-routing.yaml`, then run `just switch-home` and `just cloudflare-plan`.

## History

The configuration was generated from the live account and adopted with import blocks on 4 December 2026. The first apply imported 310 resources with no changes.
