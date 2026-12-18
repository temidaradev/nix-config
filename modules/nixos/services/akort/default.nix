{ flakeInputs, ... }:

{
  imports = [ flakeInputs.akort.nixosModules.default ];

  services.akort.enable = true;
}
