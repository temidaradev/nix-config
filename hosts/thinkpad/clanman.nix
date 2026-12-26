{ pkgs, system, flakeInputs, hmUsername, ... }:

let
  upstream = flakeInputs.clanman.packages.${system};

  akortProtoSource = (pkgs.lib.findFirst (p: p.name == "akort-proto") null
    (builtins.fromTOML (builtins.readFile "${flakeInputs.clanman}/Cargo.lock")).package).source;

  akortSrc = builtins.fetchGit {
    url = "https://github.com/akort-org/akort";
    rev = pkgs.lib.last (pkgs.lib.splitString "#" akortProtoSource);
    allRefs = true;
  };

  clanmand = upstream.clanmand.overrideAttrs (old: {
    buildInputs = (old.buildInputs or [ ]) ++ [ pkgs.sqlite ];
    # Git integration tests need git before the runtime wrapper is installed.
    nativeCheckInputs = (old.nativeCheckInputs or [ ]) ++ [ pkgs.git ];
    preBuild = (old.preBuild or "") + ''
      cp -r ${akortSrc}/proto "$NIX_BUILD_TOP/proto"
    '';
  });

  clanman = upstream // {
    inherit clanmand;
    default = pkgs.symlinkJoin {
      name = "clanman-${upstream.clanmand.version}";
      paths = [ clanmand upstream.clanman-cli upstream.clanman-sync upstream.clanman-desktop ];
    };
  };

  appId = "dev.clanman.Clanman";

  desktopItem = pkgs.makeDesktopItem {
    name = appId;
    desktopName = "Clanman";
    genericName = "AI Agent Sessions";
    comment = "Run and watch AI coding agents in persistent sessions";
    exec = "${clanman.clanman-desktop}/bin/clanman-desktop";
    icon = appId;
    categories = [ "Development" ];
    startupWMClass = appId;
  };

  icon = pkgs.runCommand "clanman-icon" { } ''
    install -Dm644 ${flakeInputs.clanman}/crates/clanman-desktop/assets/${appId}.svg \
      $out/share/icons/hicolor/scalable/apps/${appId}.svg
  '';
in
{
  environment.systemPackages = [ clanman.default desktopItem icon ];

  hjem.users.${hmUsername}.xdg.data.files."applications/${appId}.desktop".source =
    "${desktopItem}/share/applications/${appId}.desktop";

  systemd.user.services.clanmand = {
    description = "Clanman daemon";
    wantedBy = [ "default.target" ];
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    environment = {
      CLANMAN_AKORT_AUTO_UPDATE = "0";
      CLANMAN_AKORTD_ARGS = "--update-check-interval-secs 0";
    };
    script = ''
      export PATH="$HOME/.local/bin:/etc/profiles/per-user/$USER/bin:/run/wrappers/bin:/run/current-system/sw/bin:$PATH"
      exec ${clanman.clanmand}/bin/clanmand
    '';
    serviceConfig = {
      Restart = "on-failure";
      RestartSec = 3;
    };
  };

  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 7420 ];
}
