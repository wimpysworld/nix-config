{
  config,
  lib,
  noughtyLib,
  pkgs,
  ...
}:
let
  inherit (config.noughty) host;
  username = config.noughty.user.name;
  lanMouseAddresses = {
    ravi = "10.10.30.84";
    zannah = "10.10.30.193";
  };
  isLanMouseHost = noughtyLib.hostHasTag "lan-mouse";
  # Work machines do not announce themselves over mDNS on the local network.
  isWorkHost = noughtyLib.hostHasTag "cg";
  # Home Manager runs Syncthing only on hosts listed here.
  syncDefs = import ../../../home-manager/_mixins/filesync/syncthing-devices.nix;
  isSyncthingServer = host.is.server && builtins.hasAttr host.name syncDefs.devices;
  lanMousePeers = {
    ravi = "zannah";
    zannah = "ravi";
  };
  lanMousePeer = lanMousePeers.${host.name} or null;
  hasLanMouseConfig =
    lanMousePeer != null
    && builtins.hasAttr host.name lanMouseAddresses
    && builtins.hasAttr lanMousePeer lanMouseAddresses;
  lanMouseRoutingRule = "priority 2500 to ${lanMouseAddresses.${lanMousePeer}}/32 lookup main";
  useDoT =
    if host.is.iso then
      "false"
    else if useNetworkManager then
      "opportunistic"
    else
      "true";
  useNetworkManager = if (host.is.iso || !host.is.server) then true else false;
  # Provision iwd network files on hosts where NetworkManager drives iwd.
  useIwdNetworks = config.networking.networkmanager.enable && host.network.wifi;
  iwdSopsFile = ../../../secrets/iwd.yaml;
  # Personal (PSK) Wi-Fi networks. Each SSID maps to its passphrase key in
  # secrets/iwd.yaml.
  iwdPskNetworks = {
    "Automation Grid" = "grid-passphrase";
    "SoroSuub Centroplex" = "centroplex-passphrase";
    "SoroSuub Field Unit" = "fieldunit-passphrase";
    "Sublevel Guest Access" = "guestaccess-passphrase";
  };
  unmanagedInterfaces =
    lib.optionals config.services.tailscale.enable [ "tailscale0" ]
    ++ lib.optionals config.virtualisation.incus.enable [ "incusbr0" ];
  # Trust the incus bridge interface, if incus is enabled
  # Trust the tailscale interface, if tailscale is enabled
  trustedInterfaces =
    lib.optionals config.services.tailscale.enable [ "tailscale0" ]
    ++ lib.optionals config.virtualisation.incus.enable [ "incusbr0" ];

  # Define DNS settings for specific users
  # - https://mullvad.net/en/help/dns-over-https-and-dns-over-tls
  mullvadDns = [
    "194.242.2.2#dns.mullvad.net"
    "2a07:e340::2#dns.mullvad.net"
  ];
  # adblock.dns.mullvad.net; ads, trackers
  # deadnix: skip -- kept as a documented DNS tier, switched in per host as needed.
  mullvadAdblockDns = [
    "194.242.2.3#adblock.dns.mullvad.net"
    "2a07:e340::3#adblock.dns.mullvad.net"
  ];
  # base.dns.mullvad.net; ads, trackers, malware
  mullvadBlockmalwareDns = [
    "194.242.2.4#base.dns.mullvad.net"
    "2a07:e340::4#base.dns.mullvad.net"
  ];
  # family.dns.mullvad.net; ads, trackers, malware, adult, gambling
  mullvadFamilyDns = [
    "194.242.2.6#family.dns.mullvad.net"
    "2a07:e340::6#family.dns.mullvad.net"
  ];
  # https://adguard-dns.io/en/public-dns.html
  adguardDns = [
    "94.140.14.140#unfiltered.adguard-dns.com"
    "94.140.14.141#unfiltered.adguard-dns.com"
    "2a10:50c0::1:ff#unfiltered.adguard-dns.com"
    "2a10:50c0::2:ff#unfiltered.adguard-dns.com"
  ];
  adguardBlockmalwareDns = [
    "94.140.14.14#dns.adguard-dns.com"
    "94.140.15.15#dns.adguard-dns.com"
    "2a10:50c0::ad1:ff#dns.adguard-dns.com"
    "2a10:50c0::ad2:ff#dns.adguard-dns.com"
  ];
  adguardFamilyDns = [
    "94.140.14.15#family.adguard-dns.com"
    "94.140.15.16#family.adguard-dns.com"
    "2a10:50c0::bad1:ff#family.adguard-dns.com"
    "2a10:50c0::bad2:ff#family.adguard-dns.com"
  ];

  # Servers use unfiltered resolvers, so a blocklist false positive never breaks
  # a service. The filtering tiers below are for workstations and laptops.
  # - https://developers.cloudflare.com/1.1.1.1/encryption/dns-over-tls/
  cloudflareDns = [
    "1.1.1.1#cloudflare-dns.com"
    "1.0.0.1#cloudflare-dns.com"
    "2606:4700:4700::1111#cloudflare-dns.com"
    "2606:4700:4700::1001#cloudflare-dns.com"
  ];

  fallbackDns = if useDoT == "true" then mullvadDns else adguardDns;
  userDns = {
    martin = if useDoT == "true" then mullvadBlockmalwareDns else adguardBlockmalwareDns;
    louise = if useDoT == "true" then mullvadBlockmalwareDns else adguardBlockmalwareDns;
    agatha = if useDoT == "true" then mullvadFamilyDns else adguardFamilyDns;
  };
in
{
  imports = [
    ./captive-portal
    ./nullmailer
    ./ssh
    ./tailscale
    ./wifi-handover
    ./atrius.nix
    ./malak.nix
    ./revan.nix
    ./skrye.nix
    ./vader.nix
  ];

  assertions = lib.optional isLanMouseHost {
    assertion = hasLanMouseConfig;
    message = "The lan-mouse tag on ${host.name} requires a peer mapping and LAN addresses for both hosts in nixos/_mixins/network/default.nix.";
  };

  networking = {
    hosts = lib.mkIf isLanMouseHost (
      lib.mapAttrs' (name: address: lib.nameValuePair address [ "${name}-lanmouse" ]) lanMouseAddresses
    );
    extraHosts = ''
      127.0.0.3      k3d-k3d.localhost
      10.10.10.1     router
      10.10.10.2     re550
      10.10.10.3     tv-living-room
      10.10.10.4     tv-main-bedroom
      10.10.10.6     echo-kitchen
      10.10.10.7     echo-office
      10.10.10.8     echo-agatha
      10.10.10.12    Vonage-HT801 vonage
      10.10.10.13    LaMetric-LM2144 lametric
      10.10.10.15    chimeraos
      10.10.10.19    Hue-Bridge-Office hue-bridge-office
      10.10.10.20    Elgato_Key_Light_Air_DAD4 keylight-left key-left
      10.10.10.21    Elgato_Key_Light_Air_EEE9 keylight-right key-right
      10.10.10.23    small-lamp-bulb
    '';
    firewall = {
      enable = true;
      # Syncthing ports are opened globally on servers that run Syncthing, so
      # LAN devices (phones, tablets) can sync without Tailscale active. On
      # workstations, Tailscale covers Syncthing access via trustedInterfaces.
      allowedTCPPorts = lib.optionals isSyncthingServer [ 22000 ];
      allowedUDPPorts = lib.optionals isSyncthingServer [
        22000
        21027
      ];
      extraCommands = lib.mkIf (isLanMouseHost && hasLanMouseConfig) ''
        iptables -A nixos-fw -s ${lanMouseAddresses.${lanMousePeer}}/32 \
          -d ${lanMouseAddresses.${host.name}}/32 -p udp --dport 4242 -j nixos-fw-accept
      '';
      inherit trustedInterfaces;
    };
    hostName = host.name;
    # The live installer never installs over a cellular modem, and ModemManager
    # pulls libqmi (~90 MiB closure) onto the ISO. NetworkManager only enables
    # ModemManager via mkDefault, so a plain false is sufficient here.
    modemmanager = lib.mkIf host.is.iso {
      enable = false;
    };
    nameservers =
      if host.is.server then
        cloudflareDns
      else if builtins.hasAttr username userDns then
        userDns.${username}
      else
        fallbackDns;
    networkmanager = lib.mkIf useNetworkManager {
      # Use resolved for DNS resolution; tailscale MagicDNS requires it
      dns = "systemd-resolved";
      enable = true;
      unmanaged = unmanagedInterfaces;
      wifi.backend = lib.mkIf host.network.wifi "iwd";
      wifi.powersave = lib.mkIf host.network.wifi host.is.laptop;
      # sops-nix owns the iwd network files. Stop NetworkManager from copying
      # its profiles into /var/lib/iwd. When iwd stops, NetworkManager drops
      # the profiles that it made from iwd networks, and it then deletes the
      # matching iwd files. A restart of iwd thus removed every network.
      settings.main.iwd-config-path = lib.mkIf useIwdNetworks "";
    };
    # https://wiki.nixos.org/wiki/Incus
    nftables.enable = lib.mkIf config.virtualisation.incus.enable true;
    useDHCP = lib.mkDefault true;
    # Do not disable networking.wireless when NetworkManager is active: the
    # NetworkManager module sets it in D-Bus-controlled mode to provide the
    # wpa_supplicant it drives. Forcing it off here left the live ISO with no
    # supplicant and therefore no Wi-Fi.
  };
  services = {
    avahi = lib.mkIf (host.is.workstation && !isWorkHost) {
      enable = true;
      nssmdns4 = true;
      settings.publish = {
        disable-publishing = false;
        publish-addresses = true;
        publish-workstation = host.is.workstation;
      };
    };
    # Use resolved for DNS resolution; tailscale MagicDNS requires it
    resolved = {
      enable = true;
      settings.Resolve = {
        Domains = [ "~." ];
        DNSOverTLS = useDoT;
        DNSSEC = "false";
        # Resolution uses DNS-over-TLS and MagicDNS, so no host needs LLMNR.
        LLMNR = "false";
        FallbackDNS = fallbackDns;
      };
    };
  };

  sops = lib.mkIf (!host.is.iso) {
    secrets = lib.mkIf useIwdNetworks (
      lib.genAttrs
        (
          lib.attrValues iwdPskNetworks
          ++ [
            "bizspace-identity"
            "bizspace-password-hash"
          ]
        )
        (_: {
          sopsFile = iwdSopsFile;
        })
    );
    templates =
      let
        # iwd reads a network file when the file appears, and it does not read
        # it again if the read fails while sops replaces the file. Restart iwd
        # when a file changes, so that it loads the new content. The restart
        # drops Wi-Fi for a few seconds.
        restartUnits = [ "iwd.service" ];
      in
      lib.mkIf useIwdNetworks (
        lib.mapAttrs' (
          ssid: key:
          lib.nameValuePair "iwd-${key}" {
            mode = "0600";
            path = "/var/lib/iwd/${ssid}.psk";
            inherit restartUnits;
            # iwd derives the pre-shared key from the passphrase. A passphrase
            # also works for WPA3 (SAE), where a derived key alone does not.
            content = ''
              [Security]
              Passphrase=${config.sops.placeholder.${key}}
            '';
          }
        ) iwdPskNetworks
        // {
          # NetworkManager's iwd backend accepts an 802.1X network only when
          # iwd already has a provisioning file for it.
          # TODO: Add EAP-PEAP-ServerDomainMask and a CA check when the RADIUS
          # server certificate details are known.
          "iwd-bizspace-8021x" = {
            mode = "0600";
            path = "/var/lib/iwd/Bizspace Basingstoke Customer.8021x";
            inherit restartUnits;
            content = ''
              [Security]
              EAP-Method=PEAP
              EAP-Identity=${config.sops.placeholder.bizspace-identity}
              EAP-PEAP-Phase2-Method=MSCHAPV2
              EAP-PEAP-Phase2-Identity=${config.sops.placeholder.bizspace-identity}
              EAP-PEAP-Phase2-Password-Hash=${config.sops.placeholder.bizspace-password-hash}
            '';
          };
        }
      );
  };

  # Workaround https://github.com/NixOS/nixpkgs/issues/180175
  systemd.services.NetworkManager-wait-online.enable = lib.mkIf config.networking.networkmanager.enable false;

  systemd.services.lan-mouse-peer-route = lib.mkIf (isLanMouseHost && hasLanMouseConfig) {
    description = "Prefer the local route to the Lan-mouse peer";
    after = [ "network.target" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      # Select the peer's LAN route before Tailscale's overlapping subnet routes.
      ExecStart = "${pkgs.iproute2}/bin/ip -4 rule add ${lanMouseRoutingRule}";
      ExecStop = "${pkgs.iproute2}/bin/ip -4 rule del ${lanMouseRoutingRule}";
    };
  };

  systemd.tmpfiles.rules = lib.optionals (!config.networking.useNetworkd) [
    "R /run/systemd/netif - - - - -"
  ];

  users.users.${username}.extraGroups = lib.optionals config.networking.networkmanager.enable [
    "networkmanager"
  ];
}
