# Runtime files that sops-nix renders from secrets/chainguard.yaml. Other
# modules refer to these paths without depending on the template definitions.
{ config }:
{
  mcpEndpoints = "${config.xdg.configHome}/chainguard/mcp-endpoints.json";
  tokensEnv = "${config.xdg.configHome}/chainguard/tokens.env";
}
