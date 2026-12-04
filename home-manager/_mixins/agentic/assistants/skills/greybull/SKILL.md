# Greybull

Run Greybull Cloud compute, DNS, and domain work through the `greybull` CLI.

## Rules

- **Money needs explicit consent.** `compute create`, `domains register`, `domains transfer`, `apps create`, `apps scale`, `sites plan`, and `publish --plan` charge the account at once. Before running one, state the exact name, plan, image, billing period, and price from `greybull compute plans`, and wait for the user to confirm those values. Pass `--yes` only after that confirmation, because without a terminal the CLI declines its own prompt.
- **Never delete a server.** The managed key has no `compute:delete` scope, by design. Deleting a server and its disk is a dashboard action for the user.
- **Use the saved SSH keys.** The user keeps SSH keys in the dashboard. List them with `greybull ssh-keys list` and pass each with `--ssh-key <name>`, so `create` does not fall back to a local `~/.ssh` key.
- **Keep fleet DNS in Cloudflare.** Greybull sells hosted DNS, but every fleet domain lives in Cloudflare, managed from `cloudflare/` in `wimpysworld/nix-config`. Do not create Greybull zones for those domains.
- **Parse JSON, not tables.** Add `--json` when the output feeds another command. Results go to stdout, and errors and warnings go to stderr.

## Authentication

The `greybull` command on workstations is a wrapper that reads `GREYBULL_API_KEY` from sops, so no login is needed. A non-empty `GREYBULL_API_KEY` in the environment overrides it. The key carries `compute:read`, `compute:create`, and `compute:write`. DNS, domain, contact, app, site, and publishing commands need scopes that the managed key does not carry, so they exit with code 3. To run them, the user must issue a key with those scopes. `compute plans` and `compute images` need no key.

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

`vader` is the worked example: copy `nixos/vader/default.nix` and `nixos/_mixins/network/vader.nix`.

1. Use the `nixos-26.05` image, which matches the flake's NixOS release, so the server accepts a push with no installer image. The image boots BIOS GRUB from `/dev/sda` on an MBR disk with no EFI system partition, so the host must force GRUB and disable systemd-boot. The root filesystem is labelled `nixos`, and `net.ifnames=0` keeps the interface name `eth0`.
2. Create the server with `--user martin` and the saved SSH keys, after the user confirms the plan and price. `create` fails when the account has no credit, and the CLI cannot add credit, so the user tops up under Billing in the dashboard.
3. The agent sandbox masks the user's private SSH keys, so the user runs every SSH command. Give each one in Fish, with `-o UserKnownHostsFile=/tmp/<host>-known-hosts`, so the provider's temporary host key stays out of the user's `known_hosts`.
4. Survey the server: the boot mode (`test -d /sys/firmware/efi` means UEFI), `lsblk`, `ip -br addr`, the routes, `/etc/nixos/configuration.nix`, `/etc/systemd/network/*.network`, and `nixos-generate-config --show-hardware-config`. cloud-init writes static addresses, so declare them in `nixos/_mixins/network/<host>.nix`.
5. Add the host to `lib/registry-systems.toml`, `nixos/<host>/`, and the hosts table in `nixos/README.md`. Add DNS-only A and AAAA records for `<host>` in `cloudflare/tofu/zones/wimpys.world.yaml`.
6. Prepare the server before the first push, while cloud-init's passwordless sudo for `martin` still works:
   - Set the user's password with `sudo passwd martin`. cloud-init creates the account with a locked password, and `users.mutableUsers` keeps that shadow entry, so without this step the user cannot log in on the console or use sudo-rs.
   - Copy `/home/martin/.ssh/authorized_keys` to `/root/.ssh/authorized_keys`, because cloud-init blocks `root` logins and `just push-host-boot` connects as `root`.
   - Pipe the host age key from a workstation into `/var/lib/private/sops/age/keys.txt` (directories `0700`, file `0600`). Without it, sops cannot install the SSH host keys or the Tailscale auth key.
   - Rename `/etc/systemd/network/10-cloud-init-eth0.network` to `90-cloud-init-eth0.network`. networkd applies the first matching file in lexical order, so the old name overrides the host's unit and adds the provider's DNS servers. The renamed file keeps the network working if the user rolls back to `system-1`.
7. Deploy with `NIX_SSHOPTS="-o UserKnownHostsFile=/tmp/<host>-known-hosts" just push-host-boot <host> root@<host>.wimpys.world`, never a first `switch`. Have the user open `greybull console <host>`, then reboot. If the boot fails, the user picks `system-1` in the GRUB menu. After a good boot, SSH works with the normal `known_hosts`, because sops installs the host keys from `secrets/host-<host>.yaml`.
8. Remove the cloud-init leftovers: `/etc/sudoers.d/90-cloud-init-users`, `/etc/nixos/configuration.nix`, `/var/lib/swapfile`, and `/var/lib/cloud`. Once the host is stable, remove `90-cloud-init-eth0.network`, run `nix-collect-garbage -d`, then `/run/current-system/bin/switch-to-configuration boot` to drop `system-1` from GRUB.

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
