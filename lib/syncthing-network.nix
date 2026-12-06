rec {
  # Each host that runs a discovery server and a relay, with its DNS-only
  # hostname. Clients announce to every discovery server and listen on every
  # relay, so any one host can serve the fleet alone.
  hostnames = {
    atrius = "syncthing-atrius.wimpys.world";
    vader = "syncthing-vader.wimpys.world";
  };
  # Clients configured before the move from malak use this name, so vader
  # answers to it as well. Remove it when every client lists the names above.
  legacy = {
    host = "vader";
    hostname = "syncthing.wimpys.world";
  };
  # Every relay uses the same identity from secrets/syncthing-relay.yaml.
  relayId = "35KI52U-STWISJP-HQ7WJB7-LDKSRG2-HA6FLJG-5HXEEGL-SN3QWIR-6TDAFQR";
  relayUrls = map (hostname: "relay://${hostname}:22067/?id=${relayId}") (
    builtins.attrValues hostnames
  );
  discoveryUrls = map (hostname: "https://${hostname}/") (builtins.attrValues hostnames);
}
