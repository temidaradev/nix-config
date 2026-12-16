{ pkgs, ... }:

{
  systemd.user.services.sunbird-update = {
    description = "Force-update Sunbird loader";
    after = [ "network-online.target" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.sunbird}/bin/sunbird --update";
    };
  };

  systemd.user.timers.sunbird-update = {
    description = "Periodically force-update Sunbird loader";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "2m";
      OnUnitActiveSec = "1h";
      Persistent = true;
    };
  };
}
