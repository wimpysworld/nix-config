# AGENTS.md

## Scope

This repository is a NixOS, nix-darwin, and Home Manager flake for workstations, servers, VMs, macOS systems, and ISO images.

When this file and the code disagree, follow the code and report the difference.

`AGENTS.md` is the canonical agent instruction file. `CLAUDE.md` only imports it; keep vendor-specific shims thin and do not duplicate rules there.

Preserve runnable commands, Nix module patterns, registry semantics, and tool-specific configuration. Never delete files without explicit confirmation.

## Reference tools

Use the NixOS MCP server as the primary reference for NixOS, Home Manager, nix-darwin options, packages, modules, versions, and flakes. Do not rely on training data when an MCP lookup can answer the question.

| Purpose | Tools (`nixos` MCP server) |
| --- | --- |
| NixOS options/packages | `nix` (`action`: `search`/`info`, `source`: `nixos`, `type`: `packages`/`options`/`programs`) |
| Home Manager options | `nix` (`action`: `search`/`info`/`browse`, `source`: `home-manager`) |
| nix-darwin options | `nix` (`action`: `search`/`info`/`browse`, `source`: `darwin`) |
| Flakes, cache, store | `nix` (`action`: `search`/`flake-inputs`/`cache`/`channels`/`store`, `source`: `flakes`/`flakehub`) |
| Package versions | `nix_versions` (`package`, optional `version`) |

## Commands

Run `just --list --unsorted` before inventing commands.

| Task | Command |
| --- | --- |
| Format and lint Nix files | `just format [paths]` or `nix fmt` |
| Validate registries | `just lint-registry` |
| Evaluate flake and configs | `just eval` |
| Run flake checks | `just check` |
| Build current OS and Home configs | `just build` |
| Build one host or Home config | `just build-host <host>`, `just build-home <user> <host>` |
| Build a package | `just build-pkg <pkg> [host]` |
| Switch OS and Home configs | `just switch`, `just switch-host`, `just switch-home` |
| Build and switch OS and Home configs | `just host`, `just home` |
| Push configs to a remote host | `just push <host> [target]`, `just push-host <host> [target]`, `just push-host-boot <host> [target]`, `just push-home <host> [target]` |
| Update flake inputs | `just update` |
| ISO and install | `just iso`, `just inject-tokens <host> [user]`, `just install <host> <target> [keep_disks] [vm_test]` |

`apply`, `apply-home`, and `apply-host` activate configurations published to FlakeHub Cache from a CI release and ignore the local working tree. Do not use them during local iteration; use `build-` and `switch-` commands.

Run `just lint-registry` after editing registry TOML.

## Validation economy

Keep verification proportional to the change. Stop at the lowest step that can catch the failure:

1. Formatting or lint fixes: run `nixfmt <touched-files>` or `just format <touched-files>`.
2. Registry TOML edits: run `just lint-registry`.
3. Scripts, hooks, or companion code: run the script's own unit tests (for example `python3 ...`) or build only its matching check with `nix build --no-link .#checks.<system>.<name>`.
4. Nix module, option, or wiring changes: evaluate only the affected attribute or derivation path with `nix eval`, for example:
   - `nix eval .#nixosConfigurations.<host>.config.<option>`
   - `nix eval .#homeConfigurations."<user>@<host>".config.<option>`
   - `nix eval --raw .#homeConfigurations."<user>@<host>".activationPackage.drvPath`
   - `nix eval --raw .#nixosConfigurations.<host>.config.system.build.toplevel.drvPath`
   Evaluating `.drvPath` checks the full module graph and every `assert` without building derivations.
5. Generated file content: inspect `.text` with `nix eval --raw` or `nix repl :lf .` and `:p`.
6. New or changed packages under `pkgs/` or overlays: build only that package with `just build-pkg <pkg> [host]`.

### Forbidden verification commands

Do not run these commands for verification unless the user explicitly asks for them:

- Never build a NixOS, nix-darwin, or Home Manager configuration for any host other than the current machine (`just build-host <other>`, `just build-home <user> <other>`).
- Never run a full NixOS, nix-darwin, or Home Manager build even for the current host (`just build`, `just build-host`, `just build-home`, `just host`, `just home`) as a verification step. Evaluate `.drvPath` or run a targeted check instead.
- Never run whole-flake gates (`just eval`, `just check`). CI runs those gates.
- Never activate or push configurations (`just switch*`, `just host`, `just home`, `just push*`) without explicit user approval.

## Tests

Add a test only when it catches a class of defect that evaluation, builds, and linting do not already catch. Every test needs a maintainer forever.

- Test a boundary, not a value. Assert behaviour, ordering, wiring, and structural properties, not derived constants. Constant pins (exact versions, formatted numbers, store paths, message strings) turn every routine bump into test churn.
- Prefer eval-time assertions for pure Nix. `runCommand`-based checks under `lib/tests/` and module `assert` statements catch silent fallbacks and contract violations at zero activation cost. Reserve VM tests for service behaviour that static evaluation cannot reach.
- A test that no gate runs is a liability. Wire every new or changed test into a `checks.*` attribute, a `just` recipe, or CI, and state which gate runs it in the test's header comment. If no gate fits, justify that in the change.
- Gate checks that import real host configurations to `x86_64-linux` instead of re-running identical asserts on every system.
- When a test fails after an intended behaviour change, update the test in the same change, and say so in the commit message. Do not delete a failing test without user confirmation.
- Remove a test with the module it guards. A test that outlives its subject is a defect.

## Nix style

- British English spelling; comments use full sentences with proper punctuation.
- Format with `nixfmt` via `nix fmt` or `just format`.
- Prefer `lib.mkDefault` and `lib.mkForce` over plain values for overridability.
- Use `lib.optional` and `lib.optionals` for conditional lists, explicit `inherit` statements, and `"${variable}"` string interpolation.
- Use camelCase for Nix attributes and functions, and kebab-case for files and directories.
- Use `stdenv.hostPlatform.isLinux`, not the deprecated `stdenv.isLinux`.
- Use `home.packages` in Home Manager and `environment.systemPackages` in NixOS. Never use `environment.systemPackages` in Home Manager.
- Hostnames follow themes: Sith Lords for workstations/servers, TIE fighters for VMs.

## Module gating patterns

Use the flat pattern for leaf modules without `imports`: `lib.mkIf condition { ... }`. Use the long-form pattern for hub modules with `imports`: `{ imports = [ ... ]; config = lib.mkIf condition { ... }; }`.

Keep `imports` unconditional so each sub-module gates itself. Never use `lib.optional config.noughty.* ./foo` in `imports`, because it causes infinite recursion.

## Registries and noughty

All systems live in `lib/registry-systems.toml` (schema `lib/registry-systems-schema.json`), and users live in `lib/registry-users.toml` (schema `lib/registry-users-schema.json`). Run `just lint-registry` after edits.

- System entries require `kind` and `platform`. ISO hosts use `tags = ["iso"]` (implies `desktop = null` and `username = "nixos"`, with ISO host `nihilus`). Home-only Linux hosts use `wsl`, `steamdeck`, or `generic-linux` (`host.is.nixos` is false, with no NixOS configuration).
- `resolveEntry` in `lib/flake-builders.nix` merges four layers in order: baseline username, kind+OS derived desktop, ISO defaults, then explicit registry values. Data flows into `config.noughty.*`.
- Read host and user metadata from `config.noughty.*` and helpers from `noughtyLib.*`, not `specialArgs`. Only four `specialArgs` are expected: `inputs`, `outputs`, `stateVersion`, `catppuccinPalette`. Read `lib/noughty/README.md` for the full option and gate reference.

## Agentic configuration

- Edit shared assistant sources under `home-manager/_mixins/agentic/assistants/`, never installed client files.
- Load the matching `write-assistant`, `write-command`, `write-skill`, or `write-agents-md` skill before changing those artefacts. Keep authoring guidance in those skills, not copied into agent prompts.
- After additions, removals, metadata changes, or routing changes, run `just update-assistant-catalogue`, then `just check-assistant-catalogue`.
- Read `home-manager/_mixins/agentic/assistants/README.md` for source layout, routing, client delivery, secret markers, and validation rules (including temporary-home tests in `owned-files/README.md`).

## Wayland compositors

- Treat `lib/wayland-compositors.nix` as the canonical pure-data contract selected by `config.noughty.host.desktop`. Route shared configuration through `home-manager/_mixins/desktop/compositor/default.nix`, and never write `wayland.windowManager.mango` or `wayland.windowManager.wayfire` from shared components.
- Let `kanshi` arrange displays from `wdisplays` layouts. Never generate compositor output rules or kanshi profiles from the registry.
- Read `home-manager/_mixins/desktop/compositor/README.md` (and `components/compositor-query/README.md`) before changing compositors, session targets, queries, or blur and shadow rules.

## Scripts, packages, and secrets

- Write shell scripts with `pkgs.writeShellApplication`, never `writeShellScriptBin`. Give each script its own directory with `default.nix` and `script-name.sh`, list runtime tools in `runtimeInputs` (shellcheck runs automatically), and copy `home-manager/_mixins/scripts/_template/` for new scripts.
- Give a systemd unit that runs a long job `Type = "exec"`, so `systemctl start` returns at once, and set no `RuntimeMaxSec` without a stated need, because it kills the job mid-flight. Keep `Type = "oneshot"` only where a later unit must wait for the job to finish, because its `TimeoutStartSec` limits the whole run.
- Put custom packages under `pkgs/<name>/default.nix` and register them in `pkgs/default.nix`.
- Encrypt secrets with sops-nix using age keys: user key `~/.config/sops/age/keys.txt` and host key `/var/lib/private/sops/age/keys.txt`. Edit with `sops secrets/secrets.yaml` or `sops secrets/host-<hostname>.yaml`, and rekey with `sops updatekeys secrets/secrets.yaml`.
- `just inject-tokens` sends both age keys to `/tmp/injected-tokens/` on ISO media. Both keys are required for `install-system`.

## Server backups

- Register every stateful server service through `noughty.backups.sqlite.databases.<name>` in `nixos/_mixins/server/backup-sqlite/default.nix`, from the module that owns the service; never write per-service `sqlite3` or `rsync` backup scripts. Set `path` for a SQLite database, `extraStageScript` to dump or copy other state into `$STAGE_DIR` (for example `mongodump`, or a short service stop for RocksDB), and `paths` for directories that Restic reads in place. Make a failed dump or copy log a warning and continue, so one service never stops the other backups.
- Enable `noughty.backups.sqlite.enable` on hosts that run daily Restic snapshots to local disk (`--keep-daily 7`) and to `wimpysworld-backups/<host>` on both Cloudflare R2 and IDrive e2 (`14d/8w/12m/3y` retention, monthly 5% data check).
- Stage uncompressed SQLite snapshots for Restic, because pre-compressing with `gzip` breaks Restic chunk deduplication while Restic already compresses with `zstd`.
- Back up persistent S3/R2 media with `rclone copy` directly from the live bucket to matching private backup buckets on Cloudflare R2 and IDrive e2, rather than pulling media back onto the host.
- Keep shared backup credentials in `secrets/cloudflare.yaml`, `secrets/idrive.yaml`, and `secrets/restic.yaml`, and render per-service repository and environment files with `sops.templates` at mode `0400`.

## Observability

Gatus on vader and atrius sends the alerts, Homepage on revan is the at-a-glance view, and Beszel, with its hub on vader, holds host metrics. Change them together, because each one silently misses a service that the others know about.

- When a service or host is added, moved, or removed, update its Gatus endpoint in `nixos/_mixins/server/gatus/default.nix`, its Homepage card in `nixos/_mixins/server/homepage/default.nix`, and the services table in `nixos/README.md` in the same change. Add a server or workstation to `agents` in `lib/beszel.nix`, and a VPS also to `virtualMachines`, because a virtual machine reports no real temperatures.
- Edit the shared host lists, not their consumers. `lib/backup-hosts.nix`, `lib/snapraid-hosts.nix`, `lib/smart-hosts.nix`, `lib/beszel.nix`, and `lib/syncthing-network.nix` drive Gatus and Homepage together. The backup and SnapRAID modules assert that every host they run on is listed, and the SMART status module asserts that every listed host runs smartd.
- Serve status data as JSON on the host's tailnet name with a Caddy `handle /<name>-status` route behind the `@notTailscale` 403 guard, because the public interface also accepts that name. Gatus conditions cannot compute a time difference, so a `/<name>-health` route adds the age with a Caddy template.
- Keep the Homepage catch-all route last with `lib.mkAfter`, because Caddy never sorts a path route past it and a later status route then returns Homepage's 404.
- Send every alert to the one Telegram chat, through the Gatus `alerting.custom` provider or `notify-telegram`. Every host except laptops and ISO images sends a message when any system service fails and when the kernel logs disk, filesystem or out-of-memory errors, so a new service needs no alert wiring. Keep Beszel alerts off, because they live in its database, not in Nix.
- Prove an observability change by evaluating the `toplevel.drvPath` of revan for Homepage, vader and atrius for Gatus, and vader for the Beszel hub.

## Cloudflare

- Make every Cloudflare change in code, never in the dashboard. `cloudflare/tofu/` (OpenTofu) holds the zones, DNS, SSL mode, Email Routing, tunnels, and fleet R2 buckets. `cloudflare/ip-wimpys-world/` (Wrangler) holds the `ip.wimpys.world` Worker. Run `just cloudflare-plan`, check that it shows only the intended change, then `just cloudflare-apply`.
- Add a DNS record to `cloudflare/tofu/zones/<zone>.yaml`. Records that Cloudflare marks read-only (Email Routing, Worker, and R2 custom domains) belong to the service that created them; do not add them.
- Read `cloudflare/README.md` before a change: other repositories own some Workers, Pages projects, buckets, and redirect rules, and the provider cannot import R2 custom domains.

## Catppuccin and overlays

- Catppuccin Mocha is available through `catppuccinPalette`: `getColor "base"` includes `#`, `colors` is the raw palette, `isDark = true`, `preferShade = "prefer-dark"`.
- Read shared transparency levels from `catppuccinPalette.alpha` (`mkHexA`, `mkRgba`) and never write literal alpha values. Read `home-manager/_mixins/desktop/compositor/README.md#transparency-shadows-and-blur` for the alpha table and shadow and blur rules.
- Overlays apply in order: `localPackages`, `modifiedPackages`, `unstablePackages`.
- Patch Nixpkgs software through overlays only as a last resort for debugging or adding a feature. A patch invalidates cached output and rebuilds the package and its dependents from source, which is slow locally and expensive in CI for heavy toolchains such as Rust. Resolve the problem with configuration, options, modules, environment, or version selection first. When patching is the only route, present the need and the proposed patch, and apply it only after the user approves.

## CI

Read `.github/workflows/` before changing CI assumptions. Auto-merge of update PRs requires every build job to pass.

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| Infinite recursion | Move `config.noughty.*` out of `imports`; use long-form `config = lib.mkIf`. |
| Home Manager activation file conflict | Run `home-manager switch -b backup --flake .`. |
| Secrets unavailable | Verify both age keys, check `.sops.yaml` recipients, run `sops updatekeys`. |
| Package not found | Confirm registration in `pkgs/default.nix`, then check the name with NixOS MCP search. |
| Shellcheck failure | Use `writeShellApplication` and add missing tools to `runtimeInputs`. |

## Constraints

- Never run Session Obliterate.
- Never run graphical checks that lock, suspend, log out, or disrupt the active desktop.
- Never run checks that restart portals, start or stop compositors, capture, or record.
- For compositor changes, stop agent validation after static evaluation and builds, and leave graphical runtime checks to the user.
- Never edit `flake.lock` directly; use `just update`.
- Never change `stateVersion` on existing systems.
- Never commit unencrypted secrets outside `secrets/`.
