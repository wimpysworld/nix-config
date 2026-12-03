{
  coreutils,
  findutils,
  git,
  lib,
  writeShellApplication,
}:
writeShellApplication {
  name = "fence-audit";
  # Empty on purpose: the fenced wrapper must inherit the caller's PATH
  # unchanged, so this script calls its own helpers by store path.
  runtimeInputs = [ ];
  text = ''
    readonly COREUTILS=${lib.escapeShellArg "${coreutils}/bin"}
    readonly FINDUTILS=${lib.escapeShellArg "${findutils}/bin"}
    readonly GIT=${lib.escapeShellArg (lib.getExe git)}
  ''
  + builtins.readFile ./fence-audit.sh;
}
