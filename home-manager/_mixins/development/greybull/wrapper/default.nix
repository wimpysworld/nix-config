{
  greybull,
  lib,
  writeShellApplication,
  apiKeyPath,
}:
writeShellApplication {
  name = "greybull";
  text =
    builtins.replaceStrings
      [
        "@apiKeyPath@"
        "@greybull@"
      ]
      (map lib.escapeShellArg [
        apiKeyPath
        (lib.getExe greybull)
      ])
      (builtins.readFile ./greybull.sh);
}
