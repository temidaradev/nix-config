{ flakeInputs, ... }:

{
  imports = [ flakeInputs.akort.darwinModules.default ];

  services.akort.enable = true;
}
