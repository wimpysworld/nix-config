# Greybull

Run Greybull Cloud compute, DNS, and domain work through the `greybull` CLI.

## Rules

- **Money needs explicit consent.** `compute create`, `domains register`, `domains transfer`, `apps create`, `apps scale`, `sites plan`, and `publish --plan` charge the account at once. Before running one, state the exact name, plan, image, billing period, and price from `greybull compute plans`, and wait for the user to confirm those values. Pass `--yes` only after that confirmation, because without a terminal the CLI declines its own prompt.
- **Never delete a server.** The managed key has no `compute:delete` scope, by design. Deleting a server and its disk is a dashboard action for the user.
- **Use the saved SSH keys.** The user keeps SSH keys in the dashboard. List them with `greybull ssh-keys list` and pass each with `--ssh-key <name>`, so `create` does not fall back to a local `~/.ssh` key.
- **Keep fleet DNS in Cloudflare.** Greybull sells hosted DNS, but every fleet domain lives in Cloudflare, managed from `cloudflare/` in `wimpysworld/nix-config`. Do not create Greybull zones for those domains.
- **Parse JSON, not tables.** Add `--json` when the output feeds another command. Results go to stdout, and errors and warnings go to stderr.

## Authentication

The `greybull` command on workstations is a wrapper that reads `GREYBULL_API_KEY` from sops, so no login is needed. A non-empty `GREYBULL_API_KEY` in the environment overrides it. The key carries `compute:read`, `compute:create`, and `compute:write`. `compute plans` and `compute images` need no key.

## Commands

| Task | Command |
| --- | --- |
| Plans and prices | `greybull compute plans` |
| Images | `greybull compute images` |
| Servers | `greybull compute list` |
| Saved SSH keys | `greybull ssh-keys list` |
| Create a server | `greybull compute create <name> --user <user> --plan <plan> --image <image> --ssh-key <key>` |
| Power | `greybull compute start\|stop\|restart\|shutdown <name>` |
| SSH, IPv6 first | `greybull ssh <user>@<name> [-- <command>]`, with `--ipv4` to force IPv4 |
| Serial console | `greybull console <name>` |

Run `greybull <command> --help` for flags not listed here.

`create` waits until the server is up, usually a minute or two, and prints its addresses. Interrupting it does not stop the build. Server names are unique within the organisation, so a retried `create` cannot buy a second server.

## New fleet host

1. Use the `nixos-26.05` image, which matches the flake's NixOS release. The server then accepts `just push-host` directly, with no installer image or distribution takeover.
2. Create it with `--user martin` and the saved SSH keys, after the user confirms the plan and price.
3. Read the facts that the host configuration needs over SSH: the boot mode (`test -d /sys/firmware/efi` means UEFI), the disks (`lsblk -o NAME,SIZE,TYPE,FSTYPE,LABEL`), the network addresses, and `nixos-generate-config --show-hardware-config`.
4. Add the host to `lib/registry-systems.toml` and `nixos/<host>/`, then deploy it with the repository's push recipes.
5. When SSH fails, for example after a network change, use `greybull console <name>`.

## Exit codes

| Code | Meaning |
| --- | --- |
| 0 | Success |
| 1 | Unexpected error |
| 2 | Usage or validation error |
| 3 | Authentication: no key, or a scope the key lacks |
| 4 | Not found |
| 5 | Server or network error |

On exit code 3, report the missing scope to the user rather than retrying.
