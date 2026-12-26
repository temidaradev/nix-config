{ flakeInputs, ... }:

{
  imports = [ flakeInputs.akort.nixosModules.default ];

  services.akort = {
    enable = true;
    extraArgs = [
      "--update-check-interval-secs"
      "0"
    ];
  };
}
