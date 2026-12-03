{
  coreutils,
  jq,
  lib,
  writeShellApplication,
}:
writeShellApplication {
  name = "fence-audit-probe";
  # Empty on purpose: the probe must see the agent's PATH unchanged, so its
  # own helpers are called by store path instead.
  runtimeInputs = [ ];
  text = ''
    readonly JQ=${lib.escapeShellArg (lib.getExe jq)}
    readonly COREUTILS=${lib.escapeShellArg "${coreutils}/bin"}
  ''
  + builtins.readFile ./fence-audit-probe.sh;
}
