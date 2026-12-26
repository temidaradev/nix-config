{ flakeInputs, ... }:

{
  imports = [ flakeInputs.akort.darwinModules.default ];

  services.akort = {
    enable = true;
    extraArgs = [
      "--update-check-interval-secs"
      "0"
    ];
  };
}
