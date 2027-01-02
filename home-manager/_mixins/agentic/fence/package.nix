{ inputs, pkgs }:
inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.fence.overrideAttrs (oldAttrs: {
  # Fence has no configuration for macOS sysctl reads. Before it reads a
  # value, the `sysctl` command reads the OID format and the OID name, so
  # without the oidfmt and name rules it fails even for allowed names. The
  # name prefix also covers sysctl.name2oid. Both rules return metadata only,
  # never values. QEMU preflight checks read kern.hv_support to confirm
  # Hypervisor.framework support.
  postPatch =
    (oldAttrs.postPatch or "")
    + ''
      substituteInPlace internal/sandbox/runtime_exec_deny.go \
        --replace-fail $'\t"xargs",' $'\t"xargs",\n\t// Determinate Nix exposes legacy commands as aliases of the nix binary.\n\t"nix",'
      # Chromium's user namespace sandbox writes /proc/self/setgroups, uid_map,
      # and gid_map. This is the sandbox's own /proc in a private PID namespace.
      substituteInPlace internal/sandbox/linux_landlock.go \
        --replace-fail 'ruleset.AllowReadWrite("/tmp"); err != nil && debug {' 'ruleset.AllowReadWrite("/proc"); err != nil && debug {
          fencelog.Printf("[fence:landlock] Warning: failed to add /proc write path: %v\n", err)
        }
        if err := ruleset.AllowReadWrite("/tmp"); err != nil && debug {'
      substituteInPlace internal/sandbox/macos.go \
        --replace-fail '  (sysctl-name "kern.hostname")' $'  (sysctl-name "kern.hostname")\n  (sysctl-name "kern.hv_support")' \
        --replace-fail '  (sysctl-name "sysctl.proc_cputype")' $'  (sysctl-name "sysctl.proc_cputype")\n  (sysctl-name-prefix "sysctl.name")\n  (sysctl-name-prefix "sysctl.oidfmt.")'
    ''
    # Fence 0.1.70 can add global Mach names, but not IOKit classes or XPC
    # service names. Keep the accelerator and surface services separate from
    # their user clients, as in Apple's Metal and WebKit sandbox profiles.
    + pkgs.lib.optionalString (pkgs.stdenv.hostPlatform.system == "aarch64-darwin") ''
      substituteInPlace internal/sandbox/macos.go \
        --replace-fail '(allow iokit-get-properties)' '(allow iokit-get-properties)

      ; Metal compute and shared image buffers.
      (allow iokit-open-service
        (iokit-registry-entry-class-prefix "AGXAcceleratorG")
        (iokit-registry-entry-class "IOSurfaceRoot"))
      (allow iokit-open-user-client
        (iokit-user-client-class "AGXDeviceUserClient" "IOSurfaceRootUserClient"))
      (allow mach-lookup (xpc-service-name "com.apple.MTLCompilerService"))

      ; AppKit presents open and save panels through remote views.
      (allow mach-lookup
        (xpc-service-name "com.apple.appkit.xpc.openAndSavePanelService")
        (xpc-service-name "com.apple.ViewBridgeAuxiliary")
        (xpc-service-name "com.apple.hiservices-xpcservice")
        (xpc-service-name "com.apple.TextInputUI.xpc.CursorUIViewService"))

      ; Test and control desktop apps: open apps, send Apple Events, post input
      ; events, and read or drive UI elements through Accessibility. Apps
      ; started through Launch Services run outside this sandbox.
      (allow lsopen)
      (allow appleevent-send)
      (allow hid-control)
      (allow iokit-open-user-client (iokit-user-client-class "IOHIDParamUserClient"))
      (allow mach-lookup (local-name-prefix "com.apple.axserver"))
      (allow mach-register
        (local-name "com.apple.axserver")
        (local-name "com.apple.tsm.portname")
        (local-name "com.apple.coredrag"))

      ; VideoToolbox encodes through a separate XPC service.
      (allow mach-lookup (xpc-service-name "com.apple.coremedia.videoencoder"))' \
        --replace-fail 'normalized := NormalizePath(tmpdirParent)' 'normalized := NormalizePath(tmpdirParent)
          // Metal compiles new shaders in a separate service. Pass it only the
          // two compiler caches beside the Darwin temporary directory.
          for _, cache := range []string{"com.apple.metalfe", "com.apple.gpuarchiver"} {
              dir := filepath.Join(normalized, "C", cache)
              builder.addRule(fmt.Sprintf(`(allow file-issue-extension (require-all (extension-class "com.apple.app-sandbox.read-write") (subpath %s)))`, escapePath(dir)))
          }'
    '';
})
