{ pkgs, ... }:

{
  launchd.user.agents.sunbird-update = {
    serviceConfig = {
      ProgramArguments = [
        "${pkgs.sunbird}/bin/sunbird"
        "--update"
      ];
      RunAtLoad = true;
      StartInterval = 3600;
      ProcessType = "Background";
    };
  };
}
