current_hostname := `hostname -s`
current_username := `whoami`
backup_ext := `date +%Y%m%d-%H%M`

# List recipes
default:
    @just --list --unsorted

# Update the tracked assistant catalogue without staging new sources.
update-assistant-catalogue:
    #!/usr/bin/env bash
    set -euo pipefail
    root="home-manager/_mixins/agentic/assistants"
    outputs=(commands agents skills)
    temporaries=()
    trap 'rm -f "${temporaries[@]}"' EXIT
    for output in "${outputs[@]}"; do
        temporary=$(mktemp "${root}/${output}/README.md.XXXXXX")
        temporaries+=("$temporary")
        nix eval --raw "path:$PWD#lib.assistantCatalogue.${output}Markdown" > "$temporary"
        chmod 644 "$temporary"
    done
    for index in "${!outputs[@]}"; do
        mv "${temporaries[$index]}" "${root}/${outputs[$index]}/README.md"
    done

# Check that the tracked assistant catalogue matches its sources.
check-assistant-catalogue:
    #!/usr/bin/env bash
    set -euo pipefail
    system=$(nix eval --impure --raw --expr builtins.currentSystem)
    nix build --no-link "path:$PWD#checks.${system}.assistant-catalogue"

# Export public assistant resources to a review tree.
export-agentic-dots destination="~/Zero/agentic-dots":
    #!/usr/bin/env bash
    set -euo pipefail
    revision=$(git rev-parse HEAD)
    if [[ -n "$(git status --porcelain=v1 --untracked-files=normal)" ]]; then
        revision="${revision}-dirty"
    fi
    nix run "path:$PWD#export-agentic-dots" -- \
        {{ quote(destination) }} --source-revision "${revision}"

# Run the agentic-dots exporter boundary and portability tests.
test-export-agentic-dots:
    #!/usr/bin/env bash
    set -euo pipefail
    system=$(nix eval --impure --raw --expr builtins.currentSystem)
    nix build --no-link "path:$PWD#checks.${system}.export-agentic-dots"

# Check FlakeHub token freshness and warn if expiry is approaching
token-check:
    #!/usr/bin/env bash
    set -euo pipefail

    if ! command -v fh &>/dev/null; then
        exit 0
    fi

    STATUS=$(fh status 2>/dev/null) || exit 0

    EXPIRES=$(echo "${STATUS}" | grep "Token expires at:" | sed 's/Token expires at: //' || true)
    if [[ -z "${EXPIRES}" ]]; then
        exit 0
    fi

    # Parse the expiry date into epoch seconds.
    # fh status format: "2026-03-08 08:14:49 +00:00"
    if date -d "2000-01-01" +%s &>/dev/null; then
        # GNU date (Linux)
        EXPIRY_EPOCH=$(date -d "${EXPIRES}" +%s 2>/dev/null) || exit 0
    else
        # BSD date (macOS) - reformat to a form it accepts
        EXPIRY_EPOCH=$(date -j -f "%Y-%m-%d %H:%M:%S %z" "${EXPIRES}" +%s 2>/dev/null) || exit 0
    fi
    NOW_EPOCH=$(date +%s)
    DAYS_LEFT=$(( (EXPIRY_EPOCH - NOW_EPOCH) / 86400 ))

    RENEW_URL="https://flakehub.com/token/create?description=FlakeHub+Token"

    if [[ "${DAYS_LEFT}" -le 0 ]]; then
        echo -e "FlakeHub  \033[1m\033[31mToken EXPIRED! Update flakehub_token in secrets/secrets.yaml\033[0m"
        echo "   ${RENEW_URL}"
    elif [[ "${DAYS_LEFT}" -le 7 ]]; then
        echo -e "FlakeHub  \033[1mToken expires in ${DAYS_LEFT} days. Update flakehub_token in secrets/secrets.yaml\033[0m"
        echo "   ${RENEW_URL}"
    elif [[ "${DAYS_LEFT}" -le 14 ]]; then
        echo "FlakeHub  Token expires in ${DAYS_LEFT} days. Update flakehub_token in secrets/secrets.yaml"
        echo "   ${RENEW_URL}"
    fi

# Authenticate Determinate Nixd with FlakeHub using the sops-encrypted token
detsys-login:
    #!/usr/bin/env bash
    set -euo pipefail

    SECRETS_FILE="secrets/secrets.yaml"

    if ! command -v sops &>/dev/null; then
        echo "FlakeHub  sops not found; cannot decrypt token"
        exit 1
    fi

    if [[ ! -f "${SECRETS_FILE}" ]]; then
        echo "FlakeHub  ${SECRETS_FILE} not found; cannot decrypt token"
        exit 1
    fi

    if ! command -v determinate-nixd &>/dev/null; then
        echo "FlakeHub  determinate-nixd not found"
        exit 1
    fi

    echo "FlakeHub  Logging in to FlakeHub via Determinate Nixd"

    # Decrypt the FlakeHub token from sops and write to a temporary file.
    TOKEN_FILE=$(mktemp)
    trap 'rm -f "${TOKEN_FILE}"' EXIT
    sops decrypt --extract '["flakehub_token"]' "${SECRETS_FILE}" > "${TOKEN_FILE}"

    sudo determinate-nixd auth login token --token-file "${TOKEN_FILE}"
    echo "FlakeHub 󰸞 Logged in"

# Build OS and Home configurations
build:
    @just build-home
    @just build-host

# Check current-platform configurations and per-system outputs
check:
    #!/usr/bin/env bash
    set -euo pipefail

    # `nix flake check` deep-evaluates the flat *Configurations attrsets for
    # every platform regardless of --systems (flat attrsets are not per-system),
    # which triggers cross-platform catppuccin IFD on this host. Scope the check
    # to the native platform's configurations plus this system's per-system
    # outputs instead. Foreign-platform configurations are covered by CI runners.
    system=$(nix eval --impure --raw --expr 'builtins.currentSystem')
    echo "Flake 󱄅 Check: ${system}"

    # Check NixOS configurations (native platform only)
    echo "󱄅 NixOS configurations:"
    if [[ "$(grep ^ID= /etc/os-release | cut -d'=' -f2)" == "nixos" ]]; then
        for config in $(nix eval .#nixosConfigurations --apply builtins.attrNames --json | jq -r '.[]'); do
            echo "    Checking nixosConfigurations.${config}..."
            nix eval .#nixosConfigurations.${config}.config.system.build.toplevel.drvPath --raw >/dev/null
        done
    else
        echo "    Skipping NixOS configurations (not on NixOS)"
    fi

    # Check Darwin configurations (native platform only)
    echo " Darwin configurations:"
    if [[ "$(uname -s)" == "Darwin" ]]; then
        for config in $(nix eval .#darwinConfigurations --apply builtins.attrNames --json | jq -r '.[]'); do
            echo "    Checking darwinConfigurations.${config}..."
            nix eval .#darwinConfigurations.${config}.system.drvPath --raw >/dev/null
        done
    else
        echo "    Skipping Darwin configurations (not on macOS)"
    fi

    # Check Home Manager configurations for native-platform systems
    echo " Home Manager configurations:"
    nixos_configs=$(nix eval .#nixosConfigurations --apply builtins.attrNames --json | jq -r '.[]' | tr '\n' ' ')
    darwin_configs=$(nix eval .#darwinConfigurations --apply builtins.attrNames --json | jq -r '.[]' | tr '\n' ' ')

    for config in $(nix eval .#homeConfigurations --apply builtins.attrNames --json | jq -r '.[]'); do
        hostname=$(echo "$config" | sed 's/.*@//')
        should_check=false

        if [[ "$(uname -s)" == "Darwin" ]]; then
            if echo "$darwin_configs" | grep -q "\b$hostname\b"; then
                should_check=true
            fi
        else
            if echo "$nixos_configs" | grep -q "\b$hostname\b"; then
                should_check=true
            fi
        fi

        if $should_check; then
            echo "    Checking homeConfigurations.${config}..."
            nix eval .#homeConfigurations.${config}.activationPackage.drvPath --raw >/dev/null
        else
            echo "    Skipping homeConfigurations.${config} (cross-platform)"
        fi
    done

    # Check this system's per-system outputs (checks, packages, devShells, formatter)
    echo " Per-system outputs (${system}):"
    nix eval .#formatter.${system}.drvPath --raw >/dev/null
    for check in $(nix eval .#checks.${system} --apply builtins.attrNames --json | jq -r '.[]'); do
        nix build .#checks.${system}.${check} --no-link
    done
    for shell in $(nix eval .#devShells.${system} --apply builtins.attrNames --json | jq -r '.[]'); do
        nix eval .#devShells.${system}.${shell}.drvPath --raw >/dev/null
    done
    for pkg in $(nix eval .#packages.${system} --apply builtins.attrNames --json | jq -r '.[]'); do
        nix eval .#packages.${system}.${pkg}.drvPath --raw >/dev/null
    done

    echo "󰸞 Flake check passed for ${system}"

# Run the declarative ReFrame module regression test
test-reframe:
    #!/usr/bin/env bash
    set -euo pipefail
    system=$(nix eval --impure --raw --expr builtins.currentSystem)
    nix build --no-link ".#checks.${system}.reframe"

# Test Codex launcher arguments and Herdr layouts without live agent sessions
test-codex-launchers:
    #!/usr/bin/env bash
    set -euo pipefail
    python3 home-manager/_mixins/agentic/codex/service-tier.test.py
    system=$(nix eval --impure --raw --expr builtins.currentSystem)
    nix build --no-link ".#packages.${system}.herdr-work-layout.tests.work-layout" ".#packages.${system}.herdr-home-layout.tests.home-layout"

# Evaluate configurations without building
eval:
    @just eval-flake
    @just eval-configs

# Evaluate flake syntax and structure
eval-flake:
    #!/usr/bin/env bash
    set -euo pipefail

    # `nix flake show` force-traverses every config across all platforms, which
    # triggers cross-platform catppuccin IFD on this host. Enumerate the output
    # structure lazily (attrnames only, no deep eval) for the foreign-platform
    # *Configurations, and validate this system's per-system outputs directly.
    system=$(nix eval --impure --raw --expr 'builtins.currentSystem')
    echo "Flake 󱄅 Evaluation: syntax and structure"

    echo "󱄅 NixOS configurations:"
    nix eval .#nixosConfigurations --apply builtins.attrNames --json | jq -r '.[] | "    " + .'

    echo " Darwin configurations:"
    nix eval .#darwinConfigurations --apply builtins.attrNames --json | jq -r '.[] | "    " + .'

    echo " Home Manager configurations:"
    nix eval .#homeConfigurations --apply builtins.attrNames --json | jq -r '.[] | "    " + .'

    echo " Per-system outputs (${system}):"
    nix eval .#packages.${system} --apply builtins.attrNames --json | jq -r '.[] | "    packages." + .'
    nix eval .#checks.${system} --apply builtins.attrNames --json | jq -r '.[] | "    checks." + .'
    nix eval .#devShells.${system} --apply builtins.attrNames --json | jq -r '.[] | "    devShells." + .'
    nix eval .#formatter.${system}.name --raw | sed 's/^/    formatter: /'
    echo

    echo "󰸞 Flake structure evaluated successfully"

# Evaluate all configurations for syntax errors
eval-configs:
    #!/usr/bin/env bash
    set -euo pipefail

    echo "Configurations 󱄅 Evaluation: all systems"

    # Evaluate NixOS configurations
    echo "󱄅 NixOS configurations:"
    if [[ "$(grep ^ID= /etc/os-release | cut -d'=' -f2)" == "nixos" ]]; then
        for config in $(nix eval .#nixosConfigurations --apply builtins.attrNames --json | jq -r '.[]'); do
            echo "    Evaluating nixosConfigurations.${config}..."
            nix eval .#nixosConfigurations.${config}.config.system.name --quiet >/dev/null
        done
    else
        echo "    Skipping NixOS configurations (not on NixOS)"
        for config in $(nix eval .#nixosConfigurations --apply builtins.attrNames --json | jq -r '.[]'); do
            echo "    Found nixosConfigurations.${config} (evaluation skipped on non-NixOS)"
        done
    fi

    # Evaluate Darwin configurations (only on macOS or with --impure for cross-evaluation)
    echo " Darwin configurations:"
    if [[ "$(uname -s)" == "Darwin" ]]; then
        for config in $(nix eval .#darwinConfigurations --apply builtins.attrNames --json | jq -r '.[]'); do
            echo "    Evaluating darwinConfigurations.${config}..."
            nix eval .#darwinConfigurations.${config}.config.networking.hostName --quiet >/dev/null
        done
    else
        echo "    Skipping Darwin configurations (not on macOS)"
        for config in $(nix eval .#darwinConfigurations --apply builtins.attrNames --json | jq -r '.[]'); do
            echo "    Found darwinConfigurations.${config} (evaluation skipped on Linux)"
        done
    fi

    # Evaluate Home Manager configurations
    echo " Home Manager configurations:"

    # Get lists of available system configurations for filtering
    nixos_configs=$(nix eval .#nixosConfigurations --apply builtins.attrNames --json | jq -r '.[]' | tr '\n' ' ')
    darwin_configs=$(nix eval .#darwinConfigurations --apply builtins.attrNames --json | jq -r '.[]' | tr '\n' ' ')

    for config in $(nix eval .#homeConfigurations --apply builtins.attrNames --json | jq -r '.[]'); do
        # Extract hostname from home config (e.g., "martin@bane" -> "bane")
        hostname=$(echo "$config" | sed 's/.*@//')

        # Check if this home config is for a system we can evaluate on this platform
        should_evaluate=false

        if [[ "$(uname -s)" == "Darwin" ]]; then
            # On macOS, evaluate home configs for Darwin systems
            if echo "$darwin_configs" | grep -q "\b$hostname\b"; then
                should_evaluate=true
            fi
        else
            # On Linux, evaluate home configs for NixOS systems
            if echo "$nixos_configs" | grep -q "\b$hostname\b"; then
                should_evaluate=true
            fi
        fi

        if $should_evaluate; then
            echo "    Evaluating homeConfigurations.${config}..."
            nix eval .#homeConfigurations.${config}.config.home.username --quiet >/dev/null
        else
            echo "    Skipping homeConfigurations.${config} (cross-platform)"
        fi
    done

    echo "󰸞 All configurations evaluated successfully"

# Switch OS and Home configurations
switch:
    @just switch-home
    @just switch-host

# Resolve FlakeHub Cache store paths for host and home configurations
resolve username=current_username hostname=current_hostname:
    #!/usr/bin/env bash
    set -euo pipefail

    FLAKEREF="wimpysworld/nix-config/*"

    if [ "$(uname)" = "Linux" ]; then
      CONFIG_PATH="nixosConfigurations"
      HOST_LABEL="NixOS 󱄅"
    elif [ "$(uname)" = "Darwin" ]; then
      CONFIG_PATH="darwinConfigurations"
      HOST_LABEL="nix-darwin 󰀵"
    else
      echo "Unsupported OS: $(uname)"
      exit 1
    fi

    echo "${HOST_LABEL} Resolving: {{ hostname }}"
    fh resolve "${FLAKEREF}#${CONFIG_PATH}.{{ hostname }}" 2>/dev/null || echo "  Not found on FlakeHub"

    echo "Home Manager 󰋜 Resolving: {{ username }}@{{ hostname }}"
    fh resolve "${FLAKEREF}#homeConfigurations.{{ username }}@{{ hostname }}" 2>/dev/null || echo "  Not found on FlakeHub"

# Apply OS and Home configurations from FlakeHub Cache
apply:
    @just apply-home
    @just apply-host

# Apply Home configuration from FlakeHub Cache
apply-home username=current_username hostname=current_hostname:
    #!/usr/bin/env bash
    set -euo pipefail

    FLAKEREF="wimpysworld/nix-config/*"
    LABEL="Home Manager 󰋜"
    CURRENT_LINK="${HOME}/.local/state/home-manager/gcroots/current-home"

    echo "${LABEL} Applying: {{ username }}@{{ hostname }}"

    # Check availability
    if ! RESOLVED=$(fh resolve "${FLAKEREF}#homeConfigurations.{{ username }}@{{ hostname }}" 2>/dev/null); then
      echo " ${LABEL} configuration for {{ username }}@{{ hostname }} not found on FlakeHub"
      echo "   Has the flake been published with 'include-output-paths: true'?"
      exit 1
    fi

    # Capture the current generation store path for diffing
    BEFORE=""
    if [[ -L "${CURRENT_LINK}" ]]; then
      BEFORE=$(readlink -f "${CURRENT_LINK}")
    fi

    fh apply home-manager "${FLAKEREF}#homeConfigurations.{{ username }}@{{ hostname }}"

    # Show what changed
    if [[ -n "${BEFORE}" ]] && [[ -L "${CURRENT_LINK}" ]]; then
      AFTER=$(readlink -f "${CURRENT_LINK}")
      if [[ "${BEFORE}" != "${AFTER}" ]] && command -v nvd >/dev/null 2>&1; then
        nvd diff "${BEFORE}" "${AFTER}"
      fi
    fi

# Apply OS configuration from FlakeHub Cache
apply-host hostname=current_hostname:
    #!/usr/bin/env bash
    set -euo pipefail

    FLAKEREF="wimpysworld/nix-config/*"
    SYSTEM_PROFILE="/nix/var/nix/profiles/system"

    if [ "$(uname)" = "Linux" ]; then
      CONFIG_TYPE="nixos"
      CONFIG_PATH="nixosConfigurations"
      LABEL="NixOS 󱄅"
    elif [ "$(uname)" = "Darwin" ]; then
      CONFIG_TYPE="nix-darwin"
      CONFIG_PATH="darwinConfigurations"
      LABEL="nix-darwin 󰀵"
    else
      echo "Unsupported OS: $(uname)"
      exit 1
    fi

    echo "${LABEL} Applying: {{ hostname }}"

    # Check availability
    if ! RESOLVED=$(fh resolve "${FLAKEREF}#${CONFIG_PATH}.{{ hostname }}" 2>/dev/null); then
      echo " ${LABEL} configuration for {{ hostname }} not found on FlakeHub"
      echo "   Has the flake been published with 'include-output-paths: true'?"
      exit 1
    fi

    # Capture the current generation store path for diffing
    BEFORE=""
    if [[ -L "${SYSTEM_PROFILE}" ]]; then
      BEFORE=$(readlink -f "${SYSTEM_PROFILE}")
    fi

    sudo fh apply "${CONFIG_TYPE}" "${FLAKEREF}#${CONFIG_PATH}.{{ hostname }}"

    # Show what changed
    if [[ -n "${BEFORE}" ]] && [[ -L "${SYSTEM_PROFILE}" ]]; then
      AFTER=$(readlink -f "${SYSTEM_PROFILE}")
      if [[ "${BEFORE}" != "${AFTER}" ]] && command -v nvd >/dev/null 2>&1; then
        nvd diff "${BEFORE}" "${AFTER}"
      fi
    fi

    # Check if a reboot is needed after activation
    if [ "$(uname)" = "Linux" ]; then
      if command -v nixos-needsreboot >/dev/null 2>&1; then
        nixos-needsreboot || true
      fi
    fi

# Build and Switch Home configuration
home:
    @just build-home
    @just switch-home

# Build and Switch Host configuration
host:
    @just build-host
    @just switch-host

# Build ISO
iso:
    @echo "ISO 󰗮 Building: nihilus"
    @nom build .#nixosConfigurations.nihilus.config.system.build.isoImage
    @mkdir -p "${HOME}/Quickemu/nihilus" 2>/dev/null
    cp "result/iso/$(head -n1 result/nix-support/hydra-build-products | cut -d'/' -f6)" "${HOME}/Quickemu/nihilus/nixos.iso"
    @chown "${USER}": "${HOME}/Quickemu/nihilus/nixos.iso"
    @chmod 644 "${HOME}/Quickemu/nihilus/nixos.iso"

# Nix Garbage Collection. The nh wrapper in overlays/default.nix adds
# --no-direnv, so project dev shells survive.
gc:
    @echo "Garbage 󰩹 Collection"
    nh clean all --keep 5

# Update inputs, refresh the lock, or repair one pin: just update INPUT true URL.
update input="" lock_only="false" override_url="":
    #!/usr/bin/env bash
    set -euo pipefail
    if [[ {{ quote(lock_only) }} != "true" && {{ quote(lock_only) }} != "false" ]]; then
      echo "lock_only must be true or false" >&2
      exit 1
    fi
    if [[ -n {{ quote(override_url) }} && ( {{ quote(lock_only) }} != "true" || -z {{ quote(input) }} ) ]]; then
      echo "override_url requires lock_only=true and an input" >&2
      exit 1
    fi
    if [[ {{ quote(lock_only) }} == "true" && -n {{ quote(input) }} && -z {{ quote(override_url) }} ]]; then
      echo "lock_only with an input requires override_url" >&2
      exit 1
    fi
    echo "flake.lock 󰈡 Updating"
    if [[ -n {{ quote(override_url) }} ]]; then
      nix flake lock --override-input {{ quote(input) }} {{ quote(override_url) }}
    elif [[ {{ quote(lock_only) }} == "true" ]]; then
      nix flake lock
    elif [[ -n {{ quote(input) }} ]]; then
      nix flake update {{ quote(input) }}
    else
      nix flake update
    fi

# Build a specific package
build-pkg pkg hostname=current_hostname:
    #!/usr/bin/env bash
    set -euo pipefail

    # Validate input argument
    if [ -z "{{ pkg }}" ]; then
        echo "Usage: just build-pkg <pkg>"
        echo "Example: just build-pkg firefox"
        exit 1
    fi

    # Detect platform
    case "$(uname -s)" in
        Linux)
            platform="nixos";;
        Darwin)
            platform="darwin";;
        *)
            echo "Unsupported OS: $(uname -s)"
            exit 1;;
    esac

    echo "{{ pkg }} 󰏗 Building: for ${platform} on {{ hostname }}"
    nom build .#"${platform}"Configurations."{{ hostname }}".pkgs."{{ pkg }}"

# Build Home configuration
build-home username=current_username hostname=current_hostname: token-check
    @echo "Home Manager  Building: {{ username }}@{{ hostname }}"
    @nh home build . --configuration "{{ username }}@{{ hostname }}"

# Switch Home configuration
switch-home username=current_username hostname=current_hostname: token-check
    #!/usr/bin/env bash
    set -euo pipefail
    echo "Home Manager  Switching: {{ username }}@{{ hostname }}"
    result_directory=$(mktemp -d)
    trap 'rm -rf "${result_directory}"' EXIT
    nh home switch . --configuration "{{ username }}@{{ hostname }}" --backup-extension {{ backup_ext }} --show-activation-logs --out-link "${result_directory}/result"
    just check-home-generation "${result_directory}/result"

# Check that the last Home Manager activation recorded its generation gcroot
[private]
check-home-generation generation current_link="":
    #!/usr/bin/env bash
    set -euo pipefail
    # Home Manager records the current-home gcroot as the last activation
    # step, so a missing or older gcroot means that the activation stopped
    # early. The next switch then restarts every user unit.
    expected=$(readlink -f {{ quote(generation) }})
    current_link={{ quote(current_link) }}
    current_link="${current_link:-${XDG_STATE_HOME:-${HOME}/.local/state}/home-manager/gcroots/current-home}"
    current=""
    if [[ -L "${current_link}" ]]; then
      current=$(readlink -f "${current_link}")
    fi
    if [[ "${current}" != "${expected}" ]]; then
      echo "Home Manager  Warning: ${current_link} does not point to ${expected}." >&2
      echo "   The activation stopped before its last step. The likely cause is an activation entry that exits early." >&2
      exit 1
    fi

# Build OS configuration
build-host hostname=current_hostname: token-check
    #!/usr/bin/env bash
    set -euo pipefail
    if [ "$(uname)" = "Linux" ]; then
      echo "NixOS 󱄅 Building: {{ hostname }}"
      nh os build . --hostname "{{ hostname }}"
    elif [ "$(uname)" = "Darwin" ]; then
      echo "nix-darwin 󰀵 Building: {{ hostname }}"
      if [ -e /run/current-system ]; then
        nh darwin build . --hostname "{{ hostname }}"
      else
        nh darwin build . --hostname "{{ hostname }}" --diff never
      fi
    else
      echo "Unsupported OS: $(uname)"
    fi

# Push NixOS and Home Manager configurations to a remote host
push hostname target=("root@" + hostname):
    @just push-host {{ quote(hostname) }} {{ quote(target) }}
    @just push-home {{ quote(hostname) }} {{ quote(target) }}

# Push NixOS configuration to a remote host
push-host hostname target=("root@" + hostname):
    #!/usr/bin/env bash
    set -euo pipefail

    hostname={{ quote(hostname) }}
    target={{ quote(target) }}

    echo "NixOS 󱄅 Pushing: ${hostname} to ${target}"
    # The target downloads paths that a binary cache holds, rather than this
    # host uploading them, which is faster for a distant VPS.
    nixos-rebuild switch --flake ".#${hostname}" --target-host "${target}" --build-host "" --use-substitutes --print-build-logs

# Push NixOS configuration to activate on the remote host's next boot
push-host-boot hostname target=("root@" + hostname):
    #!/usr/bin/env bash
    set -euo pipefail

    hostname={{ quote(hostname) }}
    target={{ quote(target) }}

    echo "NixOS ♺  Pushing: ${hostname} to ${target}"
    nixos-rebuild boot --flake ".#${hostname}" --target-host "${target}" --build-host "" --use-substitutes --print-build-logs

# Push Home Manager configuration to a remote host
push-home hostname target=("root@" + hostname):
    #!/usr/bin/env bash
    set -euo pipefail

    hostname={{ quote(hostname) }}
    target={{ quote(target) }}

    username=$(nix eval --raw ".#nixosConfigurations.\"${hostname}\".config.noughty.user.name")
    home_directory="/home/${username}"
    activation_path=$(nix build --no-link --print-out-paths ".#homeConfigurations.\"${username}@${hostname}\".activationPackage")

    echo "Home Manager  Pushing: ${username}@${hostname} to ${target}"
    nix copy --substitute-on-destination --to "ssh://${target}" "${activation_path}"

    printf -v quoted_username '%q' "${username}"
    printf -v quoted_home_directory '%q' "${home_directory}"
    printf -v quoted_profile_directory '%q' "/nix/var/nix/profiles/per-user/${username}"
    printf -v quoted_state_directory '%q' "${home_directory}/.local/state/nix/profiles"
    printf -v quoted_data_directory '%q' "${home_directory}/.local/share/home-manager"
    printf -v quoted_activation_path '%q' "${activation_path}"
    # The user creates the home directories, so that every missing parent
    # belongs to the user and not to root.
    activation_command=$(printf 'mkdir -p %s %s && target_uid=$(id -u) && cd %s && env -u DBUS_SESSION_BUS_ADDRESS USER=%s LOGNAME=%s HOME=%s XDG_STATE_HOME=%s/.local/state XDG_RUNTIME_DIR="/run/user/${target_uid}" HOME_MANAGER_BACKUP_EXT=backup %s/activate --driver-version 1' \
        "${quoted_state_directory}" \
        "${quoted_data_directory}" \
        "${quoted_home_directory}" \
        "${quoted_username}" \
        "${quoted_username}" \
        "${quoted_home_directory}" \
        "${quoted_home_directory}" \
        "${quoted_activation_path}")
    printf -v quoted_activation_command '%q' "${activation_command}"

    remote_command="install -d -o ${quoted_username} -g users ${quoted_profile_directory} && su -s /bin/sh ${quoted_username} -c ${quoted_activation_command}"
    printf '%s\n' "${remote_command}" | ssh -- "${target}" bash

# Switch OS configuration
switch-host hostname=current_hostname: token-check
    #!/usr/bin/env bash
    set -euo pipefail
    if [ "$(uname)" = "Linux" ]; then
      echo "NixOS 󱄅 Switching: {{ hostname }}"
      nh os switch . --hostname "{{ hostname }}"
      # Check if a reboot is needed after activation
      if command -v nixos-needsreboot >/dev/null 2>&1; then
        nixos-needsreboot || true
      fi
    elif [ "$(uname)" = "Darwin" ]; then
      echo "nix-darwin 󰀵 Switching: {{ hostname }}"
      nh darwin switch . --hostname "{{ hostname }}"
    else
      echo "Unsupported OS: $(uname)"
    fi

# Boot OS configuration (activate on next reboot)
boot-host hostname=current_hostname:
    #!/usr/bin/env bash
    set -euo pipefail
    if [ "$(uname)" = "Linux" ]; then
      echo "NixOS ♺  Booting: {{ hostname }}"
      nh os boot . --hostname "{{ hostname }}"
    elif [ "$(uname)" = "Darwin" ]; then
      echo "nix-darwin does not support boot activation. Use 'just switch-host' instead."
    else
      echo "Unsupported OS: $(uname)"
    fi

# Check if NixOS needs a reboot after activation
needs-reboot:
    #!/usr/bin/env bash
    if [ "$(uname)" != "Linux" ]; then
      echo "needs-reboot is only supported on NixOS"
      exit 0
    fi
    if command -v nixos-needsreboot >/dev/null 2>&1; then
      nixos-needsreboot || true
    else
      echo "nixos-needsreboot is not installed"
    fi

# Validate TOML registry files against their JSON Schemas
lint-registry:
    @echo "Registry  Linting: systems"
    @taplo lint --schema "file://$(pwd)/lib/registry-systems-schema.json" lib/registry-systems.toml
    @echo "Registry  Linting: users"
    @taplo lint --schema "file://$(pwd)/lib/registry-users-schema.json" lib/registry-users.toml

# Format and lint Nix files
# Keep this in lockstep with the `formatter` in flake.nix. The deadnix flag
# `--no-lambda-pattern-names` stops it stripping function arguments whose call
# sites it cannot see, which breaks strict `{ }:` patterns.
format *paths:
    #!/usr/bin/env bash
    set -euo pipefail

    if [ $# -eq 0 ]; then
      echo "Nix 󰉼 Formatting: all files"
      deadnix --no-lambda-pattern-names --edit .
      statix fix .
      treefmt
    else
      echo "Nix 󰉼 Formatting: $*"
      deadnix --no-lambda-pattern-names --edit "$@"
      for target in "$@"; do
        statix fix "$target"
      done
      nixfmt "$@"
    fi

# Install NixOS on a remote target via nixos-anywhere
install host remote keep_disks="false" vm_test="false":
    #!/usr/bin/env bash
    set -euo pipefail

    HOST="{{ host }}"
    REMOTE_ADDRESS="{{ remote }}"
    KEEP_DISKS="{{ keep_disks }}"
    VM_TEST="{{ vm_test }}"

    DISKO_MODE="disko"
    EXTRA=""
    EXTRA_FILES=0
    LUKS_KEY=""
    LUKS_PASS=""

    if [[ -z "${HOST}" ]] || [[ -z "${REMOTE_ADDRESS}" ]]; then
        echo "Usage: just install <host> <remote> [keep_disks=false] [vm_test=false]"
        echo "  host:       NixOS configuration to install"
        echo "  remote:     Remote address to install NixOS on"
        echo "  keep_disks: Keep existing disks (default: false)"
        echo "  vm_test:    Test in VM (default: false)"
        exit 1
    fi

    if [[ -z "${USER:-}" ]] || [[ "${USER}" == "root" ]]; then
        echo "ERROR: install should be run as a regular user, not root."
        exit 1
    fi

    if [[ "${KEEP_DISKS}" == "true" ]]; then
        DISKO_MODE="mount"
    fi

    # Create a temporary directory for extra files
    FILES=$(mktemp -d)

    # Cleanup temporary directory and sensitive files on exit
    cleanup() {
        rm -rf "${FILES}" /tmp/data.passwordFile /tmp/luks.key
    }
    trap cleanup EXIT

    echo "Installing NixOS ${HOST} configuration on root@${REMOTE_ADDRESS}..."

    if [[ "${VM_TEST}" == "true" ]]; then
        echo "- INFO: Testing in VM"
        EXTRA+=" --vm-test"
    else
        echo "- WARN! Production install"
    fi

    if [[ "${KEEP_DISKS}" == "true" ]]; then
        echo "- INFO: Keeping disks"
        EXTRA+=" --disko-mode mount"
    else
        echo "- WARN! Wiping disks"
    fi

    sudo true

    # https://github.com/nix-community/nixos-anywhere/blob/main/docs/howtos/secrets.md
    # --- SOPS user age keys ---
    # Sourced from the standard location on the running workstation.
    USER_AGE_KEYS="${HOME}/.config/sops/age/keys.txt"
    if [[ -f "${USER_AGE_KEYS}" ]]; then
        install -d -m755 "${FILES}/${HOME}/.config/sops/age"
        cp "${USER_AGE_KEYS}" "${FILES}/${HOME}/.config/sops/age/keys.txt"
        chmod 600 "${FILES}/${HOME}/.config/sops/age/keys.txt"
        chown -R 1000:100 "${FILES}/${HOME}/.config"
        echo "- INFO: Sending SOPS user keys"
        EXTRA_FILES=1
    else
        echo "- WARN! No SOPS user keys found at ${USER_AGE_KEYS}"
    fi

    # --- SOPS host age keys ---
    # Sourced from the standard location on the running workstation.
    HOST_AGE_KEYS="/var/lib/private/sops/age/keys.txt"
    if sudo test -f "${HOST_AGE_KEYS}"; then
        install -d -m755 "${FILES}/var/lib/private/sops/age"
        sudo cp "${HOST_AGE_KEYS}" "${FILES}/var/lib/private/sops/age/keys.txt"
        sudo chown "${USER}": "${FILES}/var/lib/private/sops/age/keys.txt"
        chmod 600 "${FILES}/var/lib/private/sops/age/keys.txt"
        echo "- INFO: Sending SOPS host keys"
        EXTRA_FILES=1
    else
        echo "- WARN! No SOPS host keys found at ${HOST_AGE_KEYS}"
    fi

    # --- Initrd SSH keys ---
    # Extracted from sops-encrypted secrets/ssh.yaml.
    SSH_SECRETS="secrets/ssh.yaml"
    if [[ -f "${SSH_SECRETS}" ]]; then
        install -d -m755 "${FILES}/etc/ssh"
        sops decrypt --extract '["initrd_ssh_host_ed25519_key"]' "${SSH_SECRETS}" \
            >"${FILES}/etc/ssh/initrd_ssh_host_ed25519_key"
        chmod 600 "${FILES}/etc/ssh/initrd_ssh_host_ed25519_key"
        sops decrypt --extract '["initrd_ssh_host_ed25519_key_pub"]' "${SSH_SECRETS}" \
            >"${FILES}/etc/ssh/initrd_ssh_host_ed25519_key.pub"
        chmod 644 "${FILES}/etc/ssh/initrd_ssh_host_ed25519_key.pub"
        echo "- INFO: Sending initrd SSH keys"
        EXTRA_FILES=1
    else
        echo "- WARN! No initrd SSH secrets found at ${SSH_SECRETS}"
    fi

    # --- Host SSH keys ---
    # Extracted from sops-encrypted secrets/host-<hostname>.yaml.
    HOST_SECRETS="secrets/host-${HOST}.yaml"
    if [[ -f "${HOST_SECRETS}" ]]; then
        install -d -m755 "${FILES}/etc/ssh"
        sops decrypt --extract '["ssh_host_ed25519_key"]' "${HOST_SECRETS}" \
            >"${FILES}/etc/ssh/ssh_host_ed25519_key"
        chmod 600 "${FILES}/etc/ssh/ssh_host_ed25519_key"
        sops decrypt --extract '["ssh_host_ed25519_key_pub"]' "${HOST_SECRETS}" \
            >"${FILES}/etc/ssh/ssh_host_ed25519_key.pub"
        chmod 644 "${FILES}/etc/ssh/ssh_host_ed25519_key.pub"
        sops decrypt --extract '["ssh_host_rsa_key"]' "${HOST_SECRETS}" \
            >"${FILES}/etc/ssh/ssh_host_rsa_key"
        chmod 600 "${FILES}/etc/ssh/ssh_host_rsa_key"
        sops decrypt --extract '["ssh_host_rsa_key_pub"]' "${HOST_SECRETS}" \
            >"${FILES}/etc/ssh/ssh_host_rsa_key.pub"
        chmod 644 "${FILES}/etc/ssh/ssh_host_rsa_key.pub"
        echo "- INFO: Sending host SSH keys"
        EXTRA_FILES=1
    else
        echo "- WARN! No host SSH secrets found at ${HOST_SECRETS}"
    fi

    # --- LUKS password and keyfile ---
    if [[ "${KEEP_DISKS}" != "true" ]]; then
        if grep -q "data.passwordFile" "nixos/${HOST}/disks.nix"; then
            # If the machine we're provisioning expects a password to unlock a disk, prompt for it.
            while true; do
                # Prompt for the password, input is hidden
                read -rsp "Enter disk encryption password:   " password
                echo
                # Prompt for the password again for confirmation
                read -rsp "Confirm disk encryption password: " password_confirm
                echo
                # Check if both entered passwords match
                if [[ "${password}" == "${password_confirm}" ]]; then
                    break
                else
                    echo "Passwords do not match, please try again."
                    continue
                fi
            done

            # Write the password to /tmp/data.passwordFile with no trailing newline
            echo -n "$password" >/tmp/data.passwordFile
            chmod 600 /tmp/data.passwordFile
            LUKS_PASS=" --disk-encryption-keys /tmp/data.passwordFile /tmp/data.passwordFile"
        fi

        # shellcheck disable=2086
        if grep -q "keyFile" nixos/${HOST}/disk*.nix; then
            # Check if the machine we're provisioning expects a keyfile to unlock a disk.
            # If it does, generate a new key, and write to a known location.
            dd if=/dev/urandom of=/tmp/luks.key bs=4096 count=1 iflag=fullblock
            chmod 600 /tmp/luks.key
            install -d -m700 "${FILES}/etc"
            cp "/tmp/luks.key" "${FILES}/etc/luks.key"
            chmod 400 "${FILES}/etc/luks.key"
            echo "- INFO: Sending LUKS key"
            LUKS_KEY=" --disk-encryption-keys /tmp/luks.key /tmp/luks.key"
        fi
    fi

    if [[ "${EXTRA_FILES}" -eq 1 ]]; then
        EXTRA+=" --extra-files ${FILES}"
        tree -a "${FILES}"
    fi

    REPLY=""
    read -p "Proceed with remote install? [y/N] " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        echo "Installation aborted."
        exit 1
    fi

    # shellcheck disable=2086
    nix run github:nix-community/nixos-anywhere -- \
        $LUKS_PASS $LUKS_KEY --print-build-logs --flake ".#$HOST" --target-host "root@$REMOTE_ADDRESS" --disko-mode "${DISKO_MODE}" --phases kexec,disko

    # shellcheck disable=2086
    nix run github:nix-community/nixos-anywhere -- \
        $EXTRA --print-build-logs --chown "/home/${USER}/.config" 1000:100 --flake ".#$HOST" --target-host "root@$REMOTE_ADDRESS" --disko-mode mount --phases disko,install

# Inject tokens and keys to a remote ISO host for install
inject-tokens remote user="nixos":
    #!/usr/bin/env bash
    set -euo pipefail

    REMOTE_ADDRESS="{{ remote }}"
    REMOTE_USER="{{ user }}"
    INJECTED_DIR="/tmp/injected-tokens"

    if [[ -z "${REMOTE_ADDRESS}" ]]; then
        echo "Usage: just inject-tokens <remote-ip> [user]"
        echo "  remote-ip: IP address of the ISO host"
        echo "  user:      SSH user on the ISO (default: nixos)"
        exit 1
    fi

    # Build the staging directory locally
    STAGING=$(mktemp -d)
    trap 'rm -rf "${STAGING}"' EXIT
    STAGED=0

    # User SOPS age key
    USER_AGE_KEYS="${HOME}/.config/sops/age/keys.txt"
    if [[ -f "${USER_AGE_KEYS}" ]]; then
        cp "${USER_AGE_KEYS}" "${STAGING}/user-age-keys.txt"
        echo "- INFO: Staged user SOPS age key"
        STAGED=$((STAGED + 1))
    else
        echo "- WARN! User SOPS age key not found at ${USER_AGE_KEYS}"
    fi

    # Host SOPS age key (root-owned on workstation, needs sudo to read)
    HOST_AGE_KEYS="/var/lib/private/sops/age/keys.txt"
    if sudo test -f "${HOST_AGE_KEYS}"; then
        sudo cp "${HOST_AGE_KEYS}" "${STAGING}/host-age-keys.txt"
        sudo chown "${USER}": "${STAGING}/host-age-keys.txt"
        echo "- INFO: Staged host SOPS age key"
        STAGED=$((STAGED + 1))
    else
        echo "- WARN! Host SOPS age key not found at ${HOST_AGE_KEYS}"
    fi

    if [[ "${STAGED}" -eq 0 ]]; then
        echo "ERROR! Nothing to inject."
        exit 1
    fi

    echo ""
    echo "Injecting ${STAGED} file(s) to ${REMOTE_USER}@${REMOTE_ADDRESS}:${INJECTED_DIR}..."

    # Create the injection directory and transfer files in one go
    ssh "${REMOTE_USER}@${REMOTE_ADDRESS}" "mkdir -p ${INJECTED_DIR} && chmod 700 ${INJECTED_DIR}"
    scp "${STAGING}"/* "${REMOTE_USER}@${REMOTE_ADDRESS}:${INJECTED_DIR}/"

    echo "Token injection complete. Run install-system on the ISO host to continue."

# Deploy the ip.wimpys.world Cloudflare Worker (pass dry_run=true to validate without uploading)
deploy-ip-worker dry_run="false":
    #!/usr/bin/env bash
    set -euo pipefail
    if [[ {{ quote(dry_run) }} != "true" && {{ quote(dry_run) }} != "false" ]]; then
        echo "dry_run must be true or false" >&2
        exit 1
    fi
    args=(deploy --cwd cloudflare/ip-wimpys-world)
    if [[ {{ quote(dry_run) }} == "true" ]]; then
        args+=(--dry-run)
    fi
    wrangler "${args[@]}"

# Show the Cloudflare changes that OpenTofu would make
cloudflare-plan: (_cloudflare-tofu "plan")

# Apply the Cloudflare configuration with OpenTofu, after confirmation
cloudflare-apply: (_cloudflare-tofu "apply")

_cloudflare-tofu action:
    #!/usr/bin/env bash
    set -euo pipefail
    secrets="${XDG_CONFIG_HOME:-$HOME/.config}/sops-nix/secrets"
    read_secret() { tr -d '\n' < "${secrets}/$1"; }
    export CLOUDFLARE_API_TOKEN TF_VAR_account_id TF_VAR_email_routing_rules
    export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
    CLOUDFLARE_API_TOKEN=$(read_secret CLOUDFLARE_API_TOKEN)
    TF_VAR_account_id=$(read_secret CLOUDFLARE_ACCOUNT_ID)
    TF_VAR_email_routing_rules=$(< "${secrets}/CLOUDFLARE_EMAIL_ROUTING")
    # R2 accepts an API token as S3 credentials: the access key is the token ID
    # and the secret is the SHA-256 of the token value.
    # curl reads the header from stdin, so the token never appears in a process listing.
    AWS_ACCESS_KEY_ID=$(printf 'header = "Authorization: Bearer %s"\n' "${CLOUDFLARE_API_TOKEN}" |
        curl -fsS -K - "https://api.cloudflare.com/client/v4/accounts/${TF_VAR_account_id}/tokens/verify" |
        jq -r .result.id)
    AWS_SECRET_ACCESS_KEY=$(printf '%s' "${CLOUDFLARE_API_TOKEN}" | sha256sum | cut -d' ' -f1)
    cd cloudflare/tofu
    tofu init -input=false >/dev/null
    tofu {{ action }}
