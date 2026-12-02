# Wayland Compositor Architecture

Shared Home Manager compositor configuration for Linux workstations. `lib/wayland-compositors.nix` defines the pure-data contract selected by `config.noughty.host.desktop`, and `default.nix` in this directory routes shared components and compositor-specific modules.

## Contract and module boundaries

- Treat `lib/wayland-compositors.nix` as the canonical pure-data contract selected by `config.noughty.host.desktop`.
- Route compositor configuration through the shared Home Manager compositor hub (`default.nix`).
- Keep Mango as the default compositor and support Wayfire as an explicit alternative.
- Put generic packages, configuration, scripts, styles, and services in shared `components/`.
- Keep bindings, native settings, portals, workspace modules, session adapters, and other compositor syntax in compositor-owned modules (`mango/`, `wayfire/`).
- Never write `wayland.windowManager.mango` or `wayland.windowManager.wayfire` from shared components.
- When adding a compositor, add its contract entry in `lib/wayland-compositors.nix`, NixOS and Home Manager modules, bindings, session adapter, portal and service metadata, capability gates, and forced evaluation when no registry host selects it.
- Preserve valid upstream names exactly, such as `hyprpicker`.
- Keep generic fallbacks for unsupported compositors. Gamescope must use the generic fallback.

## Session lifecycle and displays

- Derive session targets and lifecycle environments from `lib/wayland-compositors.nix`.
- Attach session services to the selected compositor target with both `WantedBy` and `PartOf`.
- Keep recovery best-effort, and fail session startup when environment import or target startup fails.
- Run recovery in the launch wrapper before the compositor starts. Any future non-NixOS launch path must do the same.
- When a compositor starts its own session target, set `compositorStartsSessionTarget`. The compositor owns that start, so startup failure handling is best-effort. Add drop-ins to its packaged target, and never define the full unit.
- Let `kanshi` arrange displays from the layouts that `wdisplays` saves. Never generate compositor output rules or kanshi profiles from the registry.
- Run logout orchestration outside the compositor target so target shutdown cannot end it early.

## Compositor query contract

When adding a compositor, extend the shared compositor query component in [`components/compositor-query/`](components/compositor-query/README.md):

- Add detection, monitor, focused-output, output-scale, window, and window-focus queries to `compositor-query.sh`. Detection must work from the runtime directory alone, with no session environment. Shared components call these queries through the `compositor-query` command.
- Return the output name and logical layout geometry from monitor queries. Divide physical sizes by scale and swap axes for 90 and 270 degree transforms where the compositor reports physical pixels.
- Isolate unstable or compositor-specific IPC behind one function or helper, as `compositor-wayfire-ipc` in `components/compositor-query/` does for Wayfire IPC.

## Transparency, shadows, and blur

`catppuccinPalette.alpha` (defined in `lib/flake-builders.nix`) holds the shared transparency levels:

| Level | Value | Use |
| --- | --- | --- |
| `scrim` | `0.6` | Full-screen backgrounds behind modal menus, such as wleave and the Rofi window, and the SwayOSD OSD |
| `surface` | `0.85` | Blurred menus, launchers, and bar pills |
| `surfaceStrong` | `0.95` | Unblurred surfaces and tooltips, such as SwayNC |
| `opaque` | `1.0` | Lock screen, greeter, terminals, selections, and all text |
| `muted` | `0.55` | De-emphasised accent text only: the Mango inactive tab text |
| `tint` | `0.33` | Drop target |
| `dim` | `0.025` | Unfocused window dim |

Render colours with `catppuccinPalette.mkHexA name alpha` (`#rrggbbaa`) or `catppuccinPalette.mkRgba` (CSS `rgba()`). Mango's `toMangoColor` renders `0xrrggbbaa` and stays in the Mango module.

- Read alpha from `catppuccinPalette.alpha`. Never write literal alpha values in components or compositor modules.
- Keep text at `opaque`. For secondary text, use a Catppuccin text colour such as `overlay1` or `subtext0`, and reserve `muted` for the Mango inactive tab text.
- Fade a surface with an alpha background, not widget-level CSS `opacity`, because `opacity` fades the text as well.
- Keep translucent blurred surfaces at `0.25` or above, because Wayfire 0.10 scales blur strength with `clamp(4 * alpha)`.
- Shadows are not a shared level because each renderer draws them differently: Wayfire `winshadows` glow black at `0.45` on the focused window, Mango scenefx `crust` at `0.55` with its current geometry, and SwayNC CSS `0 4px 24px` in `crust` at `0.55`. Change them together and compare the compositors side by side.
- Both compositors blur the translucent shell layer surfaces (Fuzzel `launcher`, `rofi`, `swayosd`, `wleave`). Keep SwayNC, slurp `selection`, and wpaperd unblurred, because a transparent shadow margin blurs into a halo. Keep Waybar unblurred too, because its pills are small and 85 per cent opaque. Wayfire lists blurred layer namespaces in `blur_by_default`, and Mango blurs every layer that has no `layer_rule` with `no_blur`. Keep the two lists in step.
