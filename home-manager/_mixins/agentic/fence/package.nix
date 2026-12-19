{ inputs, pkgs }:
inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.fence.overrideAttrs (oldAttrs: {
  # Fence has no configuration for macOS sysctl reads. Before it reads a
  # value, the `sysctl` command reads the OID format and the OID name, so
  # without the oidfmt and name rules it fails even for allowed names. The
  # name prefix also covers sysctl.name2oid. Both rules return metadata only,
  # never values. QEMU preflight checks read kern.hv_support to confirm
  # Hypervisor.framework support.
  postPatch = (oldAttrs.postPatch or "") + ''
    substituteInPlace internal/sandbox/runtime_exec_deny.go \
      --replace-fail $'\t"xargs",' $'\t"xargs",\n\t// Determinate Nix exposes legacy commands as aliases of the nix binary.\n\t"nix",'
    substituteInPlace internal/sandbox/macos.go \
      --replace-fail '  (sysctl-name "kern.hostname")' $'  (sysctl-name "kern.hostname")\n  (sysctl-name "kern.hv_support")' \
      --replace-fail '  (sysctl-name "sysctl.proc_cputype")' $'  (sysctl-name "sysctl.proc_cputype")\n  (sysctl-name-prefix "sysctl.name")\n  (sysctl-name-prefix "sysctl.oidfmt.")'
  '';
})
