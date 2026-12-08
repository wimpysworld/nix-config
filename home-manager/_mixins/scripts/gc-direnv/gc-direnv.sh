#!/usr/bin/env bash
# Remove the nix-direnv GC roots of the project in the current directory, then
# delete the store paths of its dev shell that nothing else still uses.
# Other files in .direnv, such as a Python virtualenv, are left alone.

direnv_dir="$PWD/.direnv"
if [[ ! -d "$direnv_dir" ]]; then
    echo "✘ ERROR! No .direnv in $PWD." >&2
    exit 1
fi

# nix-direnv roots the dev shell environment in flake-profile-<hash> and each
# flake input source in flake-inputs/.
roots=()
while IFS= read -r -d '' link; do
    roots+=("$link")
done < <(find "$direnv_dir" -maxdepth 1 -type l -name 'flake-profile-*' -print0)
if [[ -d "$direnv_dir/flake-inputs" ]]; then
    while IFS= read -r -d '' link; do
        roots+=("$link")
    done < <(find "$direnv_dir/flake-inputs" -maxdepth 1 -type l -print0)
fi

if ((${#roots[@]} == 0)); then
    echo "⊚ No nix-direnv GC roots in $direnv_dir."
    exit 0
fi

paths=()
for root in "${roots[@]}"; do
    target=$(readlink -f -- "$root" || true)
    if [[ "$target" == /nix/store/* && -e "$target" ]]; then
        paths+=("$target")
    fi
done

echo "◍ Removing ${#roots[@]} nix-direnv GC roots from $direnv_dir..."
rm -f -- "${roots[@]}"
rm -f -- "$direnv_dir"/flake-profile-*.rc
rmdir --ignore-fail-on-non-empty -- "$direnv_dir/flake-inputs" 2>/dev/null || true

if ((${#paths[@]} > 0)); then
    echo "◍ Deleting the store paths that nothing else uses..."
    nix store delete --recursive --skip-alive -- "${paths[@]}"
fi

echo "✔ Done. direnv rebuilds the dev shell the next time it loads $PWD."
