# Beszel host metrics: one hub and an agent on each listed server. The hub
# connects to each agent over the tailnet with SSH, so no agent needs a
# token, and the agents need only the hub's public key.
{
  hub = "vader";
  port = 8090;
  agentPort = 45876;
  agents = [
    "atrius"
    "revan"
    "skrye"
    "traya"
    "vader"
    "zannah"
  ];
  # Virtual machines have no real temperature sensors, so their agents
  # collect none and their cards show disk and network instead.
  virtualMachines = [
    "atrius"
    "vader"
  ];
  # The hub's public key, from "Add System" in the hub UI. The hub creates
  # its key pair on first start, so a new hub needs this value replaced.
  key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFRUy/4oDHSs/+VV67o7vT7v5AyNWageaQL9q7EeNIZF";
}
