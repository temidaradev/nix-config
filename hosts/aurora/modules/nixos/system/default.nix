{ pkgs, ... }:
let
  fans = pkgs.writeShellScriptBin "fans-max" (builtins.readFile ./fans-max.sh);
in
{
  environment.systemPackages = [
    fans
    (pkgs.writeShellScriptBin "fans-5200" "exec ${fans}/bin/fans-max 5200")
  ];
}
