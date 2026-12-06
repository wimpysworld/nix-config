# Custom packages, that can be defined similarly to ones from nixpkgs
# You can build them using 'nix build .#example'
pkgs: {
  # Local packages
  blender-agent-bridge = pkgs.callPackage ./blender-agent-bridge { };
  brave = pkgs.callPackage ./brave { };
  cg-mcp-proxy = pkgs.callPackage ./cg-mcp-proxy { };
  chainctl = pkgs.callPackage ./chainctl { };
  claude-themes-catppuccin = pkgs.callPackage ./claude-themes-catppuccin { };
  davinci-resolve = pkgs.callPackage ./davinci-resolve { };
  davinci-resolve-studio = pkgs.callPackage ./davinci-resolve { studioVariant = true; };
  export-agentic-dots = pkgs.callPackage ./export-agentic-dots { };
  freepats-synthesizer-percussion = pkgs.callPackage ./freepats-synthesizer-percussion { };
  fuzzel-emoji-data = pkgs.callPackage ./fuzzel-emoji-data { };
  go-linear = pkgs.callPackage ./go-linear { };
  greybull = pkgs.callPackage ./greybull { };
  herdr-ctx-bar = pkgs.callPackage ./herdr-ctx-bar { };
  herdr-disp-model = pkgs.callPackage ./herdr-disp-model { };
  herdr-integrations = pkgs.callPackage ./herdr-integrations { };
  herdr-home-layout = pkgs.callPackage ./herdr-layout { };
  herdr-work-layout = pkgs.callPackage ./herdr-layout { work = true; };
  karoryfer-big-rusty-drums = pkgs.callPackage ./karoryfer-big-rusty-drums { };
  karoryfer-black-and-blue-basses = pkgs.callPackage ./karoryfer-black-and-blue-basses { };
  karoryfer-black-and-green-guitars = pkgs.callPackage ./karoryfer-black-and-green-guitars { };
  karoryfer-growlybass = pkgs.callPackage ./karoryfer-growlybass { };
  karoryfer-pastabass = pkgs.callPackage ./karoryfer-pastabass { };
  kuna-bin = pkgs.callPackage ./kuna-bin { };
  manuscript = pkgs.callPackage ./manuscript { };
  modern-web-guidance = pkgs.callPackage ./modern-web-guidance { };
  moltis = pkgs.callPackage ./moltis { };
  openhue-cli = pkgs.callPackage ./openhue-cli { };
  openusage = pkgs.callPackage ./openusage { };
  phanpy = pkgs.callPackage ./phanpy { };
  piper-voices = pkgs.callPackage ./piper-voices { };
  private-matrix-bootstrap = pkgs.callPackage ./private-matrix-bootstrap { };
  project16-rickenbacker-4001 = pkgs.callPackage ./project16-rickenbacker-4001 { };
  roamgate = pkgs.callPackage ./roamgate { };
  saike-jsfx = pkgs.callPackage ./saike-jsfx { };
  silo-server = pkgs.callPackage ./silo-server { };
  tcount = pkgs.callPackage ./tcount { };
  tchackpoum-ludwig-black-cortex = pkgs.callPackage ./tchackpoum-ludwig-black-cortex { };
  twelvetake-reaper-mcp = pkgs.callPackage ./twelvetake-reaper-mcp { };
  unreal-engine = pkgs.callPackage ./unreal-engine { };
  unreal-the-slapper = pkgs.callPackage ./unreal-the-slapper { };
  vecdecor = pkgs.callPackage ./vecdecor { };
  virtuosity-drums = pkgs.callPackage ./virtuosity-drums { };
  weave = pkgs.callPackage ./weave { };
  defold = pkgs.callPackage ./defold { };
  defold-bob = pkgs.callPackage ./defold-bob { };
  defold-gdc = pkgs.callPackage ./defold-gdc { };
  obs-urlsource = pkgs.qt6Packages.callPackage ./obs-plugins/obs-urlsource.nix { };
  obs-vertical-canvas = pkgs.qt6Packages.callPackage ./obs-plugins/obs-vertical-canvas.nix { };
  obs-webkitgtk = pkgs.callPackage ./obs-plugins/obs-webkitgtk.nix { };
  yam = pkgs.callPackage ./yam { };

  # Local package overrides
  catppuccin-gtk = pkgs.callPackage ./catppuccin-gtk { };
  wolfictl = pkgs.callPackage ./wolfictl { };

  # Local fonts
  # - https://yildiz.dev/posts/packing-custom-fonts-for-nixos/
  bebas-neue-2014-font = pkgs.callPackage ./fonts/bebas-neue-2014-font { };
  bebas-neue-2018-font = pkgs.callPackage ./fonts/bebas-neue-2018-font { };
  bebas-neue-pro-font = pkgs.callPackage ./fonts/bebas-neue-pro-font { };
  bebas-neue-rounded-font = pkgs.callPackage ./fonts/bebas-neue-rounded-font { };
  bebas-neue-semi-rounded-font = pkgs.callPackage ./fonts/bebas-neue-semi-rounded-font { };
  boycott-font = pkgs.callPackage ./fonts/boycott-font { };
  bw-fusiona-font = pkgs.callPackage ./fonts/bw-fusiona-font { };
  commodore-64-pixelized-font = pkgs.callPackage ./fonts/commodore-64-pixelized-font { };
  digital-7-font = pkgs.callPackage ./fonts/digital-7-font { };
  dirty-ego-font = pkgs.callPackage ./fonts/dirty-ego-font { };
  fixedsys-core-font = pkgs.callPackage ./fonts/fixedsys-core-font { };
  fixedsys-excelsior-font = pkgs.callPackage ./fonts/fixedsys-excelsior-font { };
  impact-label-font = pkgs.callPackage ./fonts/impact-label-font { };
  mocha-mattari-font = pkgs.callPackage ./fonts/mocha-mattari-font { };
  poppins-font = pkgs.callPackage ./fonts/poppins-font { };
  spaceport-2006-font = pkgs.callPackage ./fonts/spaceport-2006-font { };
  zx-spectrum-7-font = pkgs.callPackage ./fonts/zx-spectrum-7-font { };
}
