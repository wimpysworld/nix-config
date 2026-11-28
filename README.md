<!-- tailor:social-header:start -->
<p align="center">
  <a href="https://nix-config.wimpys.world"><picture><source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/wimpysworld/nix-config/social-assets/hero-dark.svg"><img src="https://raw.githubusercontent.com/wimpysworld/nix-config/social-assets/hero-light.svg" alt="Nix Config"></picture></a>
</p>
<!-- tailor:social-header:end -->

<!-- tailor:social-links:start -->
<p align="center">
  <a href="https://bsky.app/profile/wimpys.world"><picture><source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/wimpysworld/nix-config/social-assets/link-bluesky-dark.svg"><img src="https://raw.githubusercontent.com/wimpysworld/nix-config/social-assets/link-bluesky-light.svg" alt="Bluesky"></picture></a>
  <a href="https://wimpysworld.social/@martin"><picture><source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/wimpysworld/nix-config/social-assets/link-mastodon-dark.svg"><img src="https://raw.githubusercontent.com/wimpysworld/nix-config/social-assets/link-mastodon-light.svg" alt="Mastodon"></picture></a>
  <a href="https://linkedin.com/in/martinwimpress"><picture><source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/wimpysworld/nix-config/social-assets/link-linkedin-dark.svg"><img src="https://raw.githubusercontent.com/wimpysworld/nix-config/social-assets/link-linkedin-light.svg" alt="LinkedIn"></picture></a>
</p>
<!-- tailor:social-links:end -->

<!-- tailor:social-community:start -->
<p align="center">
  <a href="https://discord.com/invite/vUsydfP"><picture><source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/wimpysworld/nix-config/social-assets/community-dark.svg"><img src="https://raw.githubusercontent.com/wimpysworld/nix-config/social-assets/community-light.svg" alt="Discord community"></picture></a>
</p>
<!-- tailor:social-community:end -->

A [Nix Flake](https://zero-to-nix.com/concepts/flakes) managing [NixOS], [nix-darwin] (macOS), and [Home Manager] across all my systems from a single repo.
The interesting bit is the architecture: every module is imported everywhere, and each module decides for itself whether to activate based on host metadata.
No import lists to maintain, no per-host module selections - just drop a self-gating module in a directory and every relevant host picks it up automatically.
If you're starting your own Nix configuration, I'd recommend <https://github.com/Misterio77/nix-starter-configs> as a foundation. 👍️
This repo is the deep end.

These computers are managed by this Nix flake ❄️

|  Hostname   |             Board             |              CPU               |  RAM  |         Primary GPU         |      Secondary GPU       |  Role  | OS  | State |
| :---------: | :---------------------------: | :----------------------------: | :---: | :-------------------------: | :----------------------: | :----: | :-: | :---: |
|  `skrye`    | [Framework Desktop Mainboard] |    [AMD Ryzen AI Max+ 395]     | 128GB |     [AMD Radeon 8060S]      |                          |   🖥️  | ❄️  |  ✅   |
|  `zannah`   | [Framework Desktop Mainboard] |    [AMD Ryzen AI Max+ 395]     | 128GB |     [AMD Radeon 8060S]      |                          |   🖥️   | ❄️  | ✅   |
|   `ravi`    |        [Framework 13]         |    [AMD Ryzen AI 9 HX 370]     | 96GB  |       AMD Radeon 890M       |                          |  💻️   | ❄️  |  ✅   |
|   `bane`    |        [Framework 16]         |      [AMD Ryzen 7 7940HS]      | 96GB  |       AMD Radeon 780M       |                          |  💻️   | ❄️  |  ✅   |
|   `tanis`   |     [ThinkPad Z13 Gen 1]      |    [AMD Ryzen 5 PRO 6650U]     | 32GB  |       AMD Radeon 660M       |                          |  💻️   | ❄️  |  ✅   |
|  `felkor`   |     [ThinkPad X13 Gen 2]      |    [AMD Ryzen 5 PRO 5650U]     | 16GB  |      AMD Radeon Vega 7      |                          |  💻️   | ❄️  |  🚧   |
|   `shaa`    |     [ThinkPad T14s Gen 1]     |    [AMD Ryzen 5 PRO 4650U]     | 16GB  |    AMD Radeon RX Vega 6     |                          |  💻️   | ❄️  |  ✅   |
|  `nihilus`  |               -               |               -                |   -   |              -              |            -             |   💿   | ❄️  |  ✅   |
|   `traya`   | [Mac Mini M2 Pro]     |       Apple M2 Pro chip        | 32GB  |      Apple M2 Pro GPU       |                          |   🖥️  | 🍏  |  ✅   |
|   `revan`   |       [Z390-DESIGNARE]        |     [Intel Core i9-9900K]      | 64GB  |   Intel UHD Graphics 630    |      [NVIDIA T1000]      |   ☁️   | ❄️  |  🚧   |
|   `malak`   |        [B360 HD3P-LM]         |      [Intel Core i7-8700]      | 128GB |   Intel UHD Graphics 630    |            -             |   ☁️   | ❄️  |  ✅   |
|  `cognus`   |          GandiCloud           |               -                |   -   |              -              |            -             |  🐄☁️  | ❄️  |  ✅   |
|   `maul`    |       [TRX40-DESIGNARE]       | [AMD Ryzen Threadripper 3970X] | 256GB |       NVIDIA RTX 3090       | NVIDIA RTX 2080Ti (22GB) |   ☁️   | ❄️  |  🚧   |

Workstation and server host names are Sith Lords and the virtual machines are named after TIE fighter series.
Dual boot systems have the NixOS install named a Sith Lord and the _"other"_ OS named after their public-facing persona.

**Key**

- 🎭️ : Dual boot
- 🖥️ : Desktop
- 💻️ : Laptop
- 🎮️ : Games Machine
- 🐄 : Virtual Machine
- 💿 : ISO image
- ☁️ : Server
- 🧟 : Not in service

**As featured on [Linux Matters](https://linuxmatters.sh) podcast!** 🎙️ I am a presenter on Linux Matters and this configuration was featured in [Episode 7 - Immutable Desktop Linux for Anyone](https://linuxmatters.sh/7/).

<div align="center">
  <a href="https://linuxmatters.sh" target="_blank"><img src="assets/linuxmatters.png" alt="Linux Matters Podcast"/></a>
  <br />
  <em>Linux Matters Podcast</em>
</div>

## How It Works 🧠

Most NixOS configurations use **selective imports** - each host cherry-picks which modules to include. This flake does the opposite.

**Every module is imported by every host.** Modules decide _internally_ whether to activate, based on typed host metadata. I call this the "broadcast-and-gate" pattern, and it changes how you think about composing NixOS configurations.

### Self-gating modules

The `_mixins` directories contain modules that are imported universally. Each module uses `lib.mkIf` with metadata from the [noughty module system](./lib/noughty/README.md) to decide whether it should do anything:

```nix
# This module activates itself on workstations. Servers and VMs ignore it.
{ config, lib, ... }:
lib.mkIf config.noughty.host.is.workstation {
  boot.plymouth.enable = true;
}
```

A module whose condition is false evaluates to nothing - zero cost, zero side effects. The Nix module system handles this natively.

Conditions can be as specific as you need: workstation vs server, laptop vs desktop, GPU vendor, display layout, user identity, freeform tags. Modules can combine conditions too - "only on Martin's workstations that have an NVIDIA GPU" is a one-liner.

### What noughty provides

Every host is registered in the system registry (`lib/registry-systems.toml`, read by `flake.nix`) with its properties: what kind of system it is, its platform, form factor, GPU vendors, displays, and freeform tags. The [noughty module system](./lib/noughty/README.md) turns this registry into typed, overridable NixOS options under `config.noughty.*`, with derived booleans like `host.is.workstation`, `host.is.laptop`, and `host.gpu.hasNvidia` computed automatically.

### Why this matters

**Adding a new feature** = drop a directory containing a self-gating module. No import lists to edit. No other files to touch. Every host that matches the condition picks it up on next build.

**Adding a new host** = add a registry entry to `lib/registry-systems.toml` and create a hardware config. That's it. The new host automatically gets the right desktop, GPU drivers, services, shell, everything - because the modules gate themselves based on the host's properties, not its name.

**Host-specific directories** (`nixos/skrye/`, `nixos/malak/`, etc.) contain _only_ hardware: disk layouts and kernel modules. All behaviour lives in the self-gating modules reacting to host properties.

The full noughty option reference, helper functions, and usage patterns are documented in [`lib/noughty/README.md`](./lib/noughty/README.md).

<!-- tailor:social-stats:start -->
<p align="center">
  <a href="https://github.com/wimpysworld/nix-config/pulse"><picture><source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/wimpysworld/nix-config/social-assets/stats-dark.svg"><img src="https://raw.githubusercontent.com/wimpysworld/nix-config/social-assets/stats-light.svg" alt="Nix Config statistics"></picture></a>
</p>
<!-- tailor:social-stats:end -->

<!-- tailor:social-sponsors:start -->
<p align="center">
  <a href="https://github.com/sponsors/flexiondotorg"><picture><source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/wimpysworld/nix-config/social-assets/sponsors-dark.svg"><img src="https://raw.githubusercontent.com/wimpysworld/nix-config/social-assets/sponsors-light.svg" alt="Nix Config sponsors"></picture></a>
</p>
<!-- tailor:social-sponsors:end -->

## Structure 📦

<details>
<summary>Directory tree</summary>

```
.
├── common
│  └── default.nix
├── darwin
│  ├── _mixins
│  │  ├── desktop
│  │  └── features
│  ├── traya
│  └── default.nix
├── home-manager
│  ├── _mixins
│  │  ├── desktop
│  │  ├── development
│  │  ├── filesync
│  │  ├── scripts
│  │  ├── services
│  │  ├── terminal
│  │  └── users
│  └── default.nix
├── lib
│  ├── noughty
│  │  └── default.nix
│  ├── default.nix
│  ├── flake-builders.nix
│  ├── noughty-helpers.nix
│  ├── registry-systems.toml
│  └── registry-users.toml
├── nixos
│  ├── _mixins
│  │  ├── console
│  │  ├── desktop
│  │  ├── hardware
│  │  ├── network
│  │  ├── policy
│  │  ├── scripts
│  │  ├── server
│  │  ├── users
│  │  └── virtualisation
│  ├── bane
│  ├── cognus
│  ├── felkor
│  ├── malak
│  ├── maul
│  ├── nihilus
│  ├── ravi
│  ├── revan
│  ├── shaa
│  ├── sidious
│  ├── skrye
│  ├── tanis
│  ├── zannah
│  └── default.nix
├── overlays
│  └── default.nix
├── pkgs
│  └── default.nix
├── secrets
│  └── secrets.yaml
├── flake.nix
└── justfile
```

</details>

| Directory | Purpose |
| :--- | :--- |
| `common/` | Shared configuration imported by both NixOS and nix-darwin: overlays, system packages, environment variables, shell settings |
| `darwin/` | macOS system configuration and `_mixins` for Darwin-specific features |
| `home-manager/` | Home Manager configuration and `_mixins` for user-level programs, dotfiles, and scripts |
| `nixos/` | NixOS system configuration, `_mixins` for self-gating modules, and per-host hardware directories |
| `lib/` | The [noughty module system](./lib/noughty/README.md), `flake-builders.nix` for generating configs from the system registry, `registry-systems.toml` and `registry-users.toml` for host and user definitions, and pure helper functions |
| `overlays/` | Custom overlays: local packages, modified packages, and nixpkgs-unstable access |
| `pkgs/` | Custom local packages |
| `secrets/` | Encrypted secrets managed by [sops-nix] |

CI/CD workflows in [.github] are Nix ❄️ supercharged ⚡️ by [**Determinate Systems**](https://determinate.systems): [Install Determinate Nix](https://github.com/marketplace/actions/install-determinate-nix), [FlakeHub Cache](https://github.com/marketplace/actions/flakehub-cache), [Flake Checker](https://github.com/marketplace/actions/nix-flake-checker), and [Update Flake Lock](https://github.com/marketplace/actions/update-nix-flake-lock).

### The Shell 🐚

A fully _"oxidised"_ 🦀 [Modern Unix] shell experience is provided by [Fish shell](https://fishshell.com/) 🐟️ with [Starship](https://starship.rs/) 🚀 and a collection of tools that deliver a contemporary UX to my terminal ‍🧑‍💻

The base system has a firewall enabled and also includes [OpenSSH], [sops-nix] for secret management, [Tailscale], and a [Fresh] terminal editor configuration.
Useful shell scripts I used to keep in muddle of git repos are now migrated to [NixOS scripts](./nixos/_mixins/scripts) and [Home Manager scripts](./home-manager/_mixins/scripts) to provide a declarative, reproducible and `shellcheck` validated toolbox 🧰

![fastfetch](assets/fastfetch.png)

### The Desktop 🖥️

Wayfire 🔥 and Mango 🥭 desktop options are available.
The font configuration is common for all desktops using [Work Sans](https://fonts.google.com/specimen/Work+Sans) and [Fira Code](https://fonts.google.com/specimen/Fira+Code).
The usual creature comforts you'd expect to find in a Linux Desktop are integrated such as Pipewire, Bluetooth, Avahi, CUPS, SANE and NetworkManager.

|  Desktops   |      NixOS       |      Home Manager       |      Theme       |
| :---------: | :--------------: | :---------------------: | :--------------: |
| 🔥 Wayfire  | [Wayfire NixOS]  | [Wayfire Home Manager]  | Catppuccin Mocha |
| 🥭 Mango   |  [Mango NixOS]   |  [Mango Home Manager]   | Catppuccin Mocha |

## Eye Candy 👀🍬

A Mango screenshot will follow.

## Installing 💾

- Boot off an .iso image created by this flake using `just iso` (_see below_) 💿
- Put the .iso image on a USB drive, I use [USBImager](https://bztsrc.gitlab.io/usbimager/)
- Boot the target computer from the USB drive
- From a trusted workstation, inject tokens to the ISO host:

  ```bash
  just inject-tokens <ip-address>
  ```

  This sends the SOPS age keys to the live environment. Both age keys are hard requirements - the install will abort without them. FlakeHub authentication is handled interactively during install via `determinate-nixd login`.
  If `determinate-nixd` is authenticated, the installer uses FlakeHub Cache for a faster install; otherwise it builds locally.
- SSH into the ISO host and run the installer:

  ```bash
  ssh nixos@<ip-address>
  install-system <hostname> [username]
  ```

  The install script uses [Disko] to partition and format the disks, installs NixOS via `nixos-install`, copies the flake to `~/Zero/nix-config`, and chroots into the new system to activate the Home Manager configuration.
- Make a cuppa 🫖
- Reboot 🥾

See [install-system documentation](./nixos/_mixins/scripts/install-system/README.md) for the full reference.

### Installing to a remote host 🌍

Use `just install` for the first installation of a remote NixOS host. It wraps [nixos-anywhere] and uses the [Disko] layout declared by the host configuration.
For example, `malak` is a Hetzner dedicated server.
To install it, enable the Hetzner Rescue system and then run the following from one of my workstations:

```bash
just install malak <ip-address>
```

Optional parameters: `keep_disks="true"` preserves existing disk partitions, and `vm_test="true"` runs a local VM test instead of deploying.

When the installation is complete, the remote host will be automatically rebooted.
The `just install` recipe handles SOPS age keys (user and host), initrd SSH keys, and per-host SSH host keys automatically, decrypting them from sops secrets and injecting them into the target.

I keep my Home Manager configuration separate from my NixOS configuration, so after the NixOS configuration has been deployed, I SSH in to the remote host and activate the Home Manager configuration:

```bash
git clone https://github.com/wimpysworld/nix-config "$HOME/Zero/nix-config"
cd "$HOME/Zero/nix-config"
just switch-home
```

For later configuration changes, use the remote push recipes from the workstation instead of running the installer again.

## Applying Changes ✨

I clone this repo to `~/Zero/nix-config`. NixOS and Home Manager changes are applied separately because I tend to iterate on the Home Manager configuration more frequently than the NixOS configuration.

```bash
gh repo clone wimpysworld/nix-config "$HOME/Zero/nix-config"
cd "$HOME/Zero/nix-config"
```

This flake includes a [justfile](./justfile) that provides convenient commands for building and applying configurations.

- ❄️ **NixOS & macOS:** Use `just host` to build and switch the NixOS or nix-darwin configuration.
  - `just build-host` to only build.
  - `just switch-host` to only switch.
- 🏠️ **Home Manager:** Use `just home` to build and switch the Home Manager configuration.
  - `just build-home` to only build.
  - `just switch-home` to only switch.
- 🌍️ **All:**
  - `just build` to build both NixOS/nix-darwin and Home Manager configurations.
  - `just switch` to switch to both NixOS/nix-darwin and Home Manager configurations.

For day-to-day changes on a remote NixOS host, the push recipes build on the workstation and copy the closures to the target. The target defaults to `root@<hostname>`; pass the target as the second argument to override it:

```bash
just push cognus
just push cognus root@<ip-address>
```

- `just push <hostname> [target]` switches NixOS, then activates Home Manager.
- `just push-host <hostname> [target]` switches NixOS immediately.
- `just push-host-boot <hostname> [target]` selects the NixOS generation for the next boot without activating it on the live system.
- `just push-home <hostname> [target]` activates Home Manager only.

#### The fast path: FlakeHub Cache

Every push to `main` builds all configurations in CI and publishes them to [FlakeHub Cache](https://docs.determinate.systems/flakehub/cache/) with full output paths. The `apply` commands pull these pre-built closures directly using the `fh` CLI, completely skipping local Nix evaluation and compilation. No flake evaluation, no derivation realisation, just fetch and activate.

- ⚡️ **From FlakeHub Cache:**
  - `just apply` to apply both NixOS/nix-darwin and Home Manager from FlakeHub Cache.
  - `just apply-home` to apply Home Manager only.
  - `just apply-host` to apply NixOS/nix-darwin only.

The tradeoff: you get whatever was last published from `main`. If you have local uncommitted changes, use `just host`/`just home` instead.

### ISO 📀

**Daily ISO builds are available for download from [this project's Releases](https://github.com/wimpysworld/nix-config/releases)**, built automatically via [GitHub Actions](./.github/workflows).
If you'd rather build your own, `just iso` builds the `nihilus` ISO image from this flake. It includes `install-system` for automated installation.

Live images will be left in `result/iso/` and also copied to `~/Quickemu/nihilus/nixos.iso`.

### Building without just

If `nh`, `nom`, and `just` are not available, here are the traditional ways to build and switch.

**NixOS**

```shell
sudo nixos-rebuild boot --flake $HOME/Zero/nix-config
sudo nixos-rebuild switch --flake $HOME/Zero/nix-config
nix build .#nixosConfigurations.{hostname}.config.system.build.toplevel
nix run github:nix-community/nixos-anywhere -- --flake '.#{hostname}' root@{ip-address}
```

**nix-darwin**

```shell
nix run nix-darwin -- switch --flake ~/Zero/nix-config
nix build .#darwinConfigurations.{hostname}.config.system.build.toplevel
```

**Home Manager**

```shell
nix build .#homeConfigurations.{username}@{hostname}.activationPackage
./result/activate
```

**ISO**

```shell
nix build .#nixosConfigurations.nihilus.config.system.build.isoImage
```

## Post-install Checklist

Things I currently need to do manually after installation.

### Secrets

- [ ] 1Password - authenticate
- [ ] LastPass - authenticate
- [ ] Run `just detsys-login`
- [ ] Run `gh auth login`
- [ ] Keybase - `keybase login`

### Accounts

- [ ] Atuin
  - `atuin login`
  - `atuin sync`
- [ ] Brave - enroll sync
- [ ] Google Chrome - authenticate
- [ ] Discord - authenticate
- [ ] Harper - review browser extension settings
- [ ] Maestral - `maestral_qt`
- [ ] Matrix - authenticate
- [ ] Slack - authenticate
- [ ] Telegram - authenticate

### System

- [ ] On macOS run (optional)
  - Run Docker Desktop to complete the setup.

### Themes

Some applications require manual configuration to apply the correct theme.

- [ ] Enable [Stylus](https://github.com/openstyles/stylus) Sync to Dropbox in Brave to get [Catppuccin userstyles](https://github.com/catppuccin/userstyles/releases/tag/all-userstyles-export) and **Enable Patch CSP**
- [ ] Discord OpenAsar
  - [ ] Add Catppuccin CSS

```css
/* mocha */
@import url("https://catppuccin.github.io/discord/dist/catppuccin-mocha.theme.css");
@import url("https://catppuccin.github.io/discord/dist/catppuccin-mocha-blue.theme.css");
```

[NixOS]: https://nixos.org/
[nix-darwin]: https://github.com/LnL7/nix-darwin
[Home Manager]: https://github.com/nix-community/home-manager
[Disko]: https://github.com/nix-community/disko
[nixos-anywhere]: https://github.com/nix-community/nixos-anywhere
[sops-nix]: https://github.com/Mic92/sops-nix
[Framework Desktop Mainboard]: https://frame.work/gb/en/products/framework-desktop-mainboard-amd-ryzen-ai-max-300-series
[TRX40-DESIGNARE]: https://www.gigabyte.com/Motherboard/TRX40-DESIGNARE-rev-10
[Z390-DESIGNARE]: https://www.gigabyte.com/Motherboard/Z390-DESIGNARE-rev-10#kf
[B360 HD3P-LM]: https://www.gigabyte.com/Motherboard/B360-HD3P-rev-10
[Framework 13]: https://frame.work/gb/en/laptop13
[Framework 16]: https://frame.work/gb/en/laptop16
[ThinkPad P1 Gen 1]: https://www.lenovo.com/gb/en/p/laptops/thinkpad/thinkpadp/thinkpad-p1/22ws2wpp101
[ThinkPad Z13 Gen 1]: https://www.lenovo.com/gb/en/p/laptops/thinkpad/thinkpadz/thinkpad-z13-(13-inch-amd)/21d20012uk
[ThinkPad X13 Gen 2]: https://www.lenovo.com/us/en/p/coming-soon/x13-amd-g2/22tpx13x3a1
[ThinkPad T14s Gen 1]: https://www.lenovo.com/gb/en/p/laptops/thinkpad/thinkpadt/t14s-amd-g1/22tpt144sa2
[ThinkPad T495s]: https://www.lenovo.com/us/en/p/laptops/thinkpad/thinkpadt/t495s/22tp2tt495s
[Mac Mini M2 Pro]: https://support.apple.com/en-gb/111837
[Steam Deck 64GB LCD]: https://store.steampowered.com/steamdeck
[Intel Core i9-9900K]: https://www.intel.com/content/www/us/en/products/sku/186605/intel-core-i99900k-processor-16m-cache-up-to-5-00-ghz/specifications.html
[Intel Core i7-8700]: https://www.intel.com/content/www/us/en/products/sku/126686/intel-core-i78700-processor-12m-cache-up-to-4-60-ghz/specifications.html
[Intel Xeon E-2176M]: https://ark.intel.com/content/www/us/en/ark/products/134867/intel-xeon-e-2176m-processor-12m-cache-up-to-4-40-ghz.html
[AMD Ryzen Threadripper 3970X]: https://www.amd.com/en/newsroom/press-releases/2019-11-7-amd-introduces-world-s-fastest-high-end-desktop-pr.html
[AMD Ryzen AI Max+ 395]: https://www.amd.com/en/products/processors/laptop/ryzen/ai-300-series/amd-ryzen-ai-max-plus-395.html
[AMD Ryzen 7 7940HS]: https://www.amd.com/en/products/processors/laptop/ryzen/7000-series/amd-ryzen-9-7940hs.html
[AMD Ryzen AI 9 HX 370]: https://www.amd.com/en/products/processors/laptop/ryzen/ai-300-series/amd-ryzen-ai-9-hx-370.html
[AMD Ryzen 5 PRO 6650U]: https://www.amd.com/en/products/apu/amd-ryzen-5-pro-6650u
[AMD Ryzen 5 PRO 5650U]: https://www.techpowerup.com/cpu-specs/ryzen-5-pro-5650u.c2773
[AMD Ryzen 5 PRO 4650U]: https://www.amd.com/en/support/downloads/drivers.html/processors/ryzen-pro/ryzen-pro-4000-series/amd-ryzen-5-pro-4650u.html
[AMD Ryzen 7 3700U]: https://www.amd.com/en/support/downloads/drivers.html/processors/ryzen/ryzen-3000-series/amd-ryzen-7-3700u.html#amd_support_product_spec
[AMD Radeon 8060S]: https://www.techpowerup.com/gpu-specs/radeon-8060s.c4270
[NVIDIA Quadro P2000 Max-Q]: https://www.nvidia.com/content/dam/en-zz/Solutions/design-visualization/productspage/quadro/quadro-desktop/quadro-pascal-p2000-data-sheet-us-nvidia-704443-r2-web.pdf
[NVIDIA T1000]: https://www.nvidia.com/content/dam/en-zz/Solutions/design-visualization/productspage/quadro/quadro-desktop/proviz-print-nvidia-T1000-datasheet-us-nvidia-1670054-r4-web.pdf
[.github]: ./.github/workflows
[Modern Unix]: ./home-manager/default.nix
[OpenSSH]: ./nixos/_mixins/network/ssh/default.nix
[Fresh]: https://github.com/sinelaw/fresh
[Tailscale]: https://tailscale.com/
[Wayfire NixOS]: ./nixos/_mixins/desktop/wayfire/default.nix
[Mango NixOS]: ./nixos/_mixins/desktop/mango/default.nix
[Wayfire Home Manager]: ./home-manager/_mixins/desktop/compositor/wayfire/default.nix
[Mango Home Manager]: ./home-manager/_mixins/desktop/compositor/mango/default.nix

<!-- tailor:social-stars:start -->
<p align="center">
  <a href="https://github.com/wimpysworld/nix-config"><picture><source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/wimpysworld/nix-config/social-assets/stars-dark.svg"><img src="https://raw.githubusercontent.com/wimpysworld/nix-config/social-assets/stars-light.svg" alt="Nix Config star history"></picture></a>
</p>
<!-- tailor:social-stars:end -->

<!-- tailor:social-contributors:start -->
<p align="center">
  <a href="https://github.com/wimpysworld/nix-config/graphs/contributors"><picture><source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/wimpysworld/nix-config/social-assets/contributors-dark.svg"><img src="https://raw.githubusercontent.com/wimpysworld/nix-config/social-assets/contributors-light.svg" alt="Nix Config contributors"></picture></a>
</p>
<!-- tailor:social-contributors:end -->

<!-- tailor:social-footer:start -->
<p align="center">
  <a href="https://tailor.wimpys.world"><picture><source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/wimpysworld/nix-config/social-assets/footer-dark.svg"><img src="https://raw.githubusercontent.com/wimpysworld/nix-config/social-assets/footer-light.svg" alt="Fitted by Tailor"></picture></a>
</p>
<!-- tailor:social-footer:end -->
