{
  config,
  lib,
  noughtyLib,
  pkgs,
  ...
}:
let
  isDeveloper = noughtyLib.userHasTag "developer";
  isWorkHost = noughtyLib.hostHasTag "cg";
  chainctlConfigDir =
    if pkgs.stdenv.hostPlatform.isDarwin then
      "${config.home.homeDirectory}/Library/Application Support/chainctl"
    else
      "${config.xdg.configHome}/chainctl";
  chainguardPaths = import ./paths.nix { inherit config; };
  # Internal endpoints stay in sops, not in this public repository.
  endpointSecrets = [
    "work_mcp_url_1"
    "work_mcp_url_2"
    "work_mcp_url_2_stage"
    "work_stage_env"
  ];
in
lib.mkIf (isDeveloper && isWorkHost) {
  home.activation.chainctlSkipVersionCheck = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    chainctl_config=${lib.escapeShellArg "${chainctlConfigDir}/config.yaml"}
    if [[ ! -e "$chainctl_config" && -f ${lib.escapeShellArg "${config.home.homeDirectory}/.chainguard/config.yaml"} ]]; then
      chainctl_config=${lib.escapeShellArg "${config.home.homeDirectory}/.chainguard/config.yaml"}
    fi
    if [[ ! -e "$chainctl_config" ]]; then
      run ${pkgs.coreutils}/bin/install -Dm600 /dev/null "$chainctl_config"
    fi
    run ${pkgs.yq-go}/bin/yq -i '.default.skip-version-check = true' "$chainctl_config"
  '';

  sops = {
    secrets = lib.genAttrs endpointSecrets (_: {
      sopsFile = ../../../../secrets/work.yaml;
    });
    # cg-mcp-proxy reads each MCP server's URL from this map by server name.
    templates."chainguard-mcp-endpoints.json" = {
      path = chainguardPaths.mcpEndpoints;
      content = builtins.toJSON {
        cg-apk = "https://apk.cgr.dev/mcp";
        cg-oci = "https://cgr.dev/mcp";
        cg-versions = "https://versions.cgr.dev/mcp";
        cg-build-logs = config.sops.placeholder.work_mcp_url_1;
        agent-trace-mcp = config.sops.placeholder.work_mcp_url_2;
        agent-trace-mcp-stage = config.sops.placeholder.work_mcp_url_2_stage;
      };
    };
  };

  home.packages = [
    pkgs.apko
    pkgs.chainctl
    pkgs.cosign
    pkgs.melange
    pkgs.wolfictl
    pkgs.yam
  ];
}
