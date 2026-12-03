{
  coreutils,
  curl,
  diffutils,
  jq,
  writeShellApplication,
}:
writeShellApplication {
  name = "gotosocial-cloudflare";
  runtimeInputs = [
    coreutils
    curl
    diffutils
    jq
  ];
  text = builtins.readFile ./gotosocial-cloudflare.sh;
}
