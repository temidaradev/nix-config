{ pkgs }:

# Laptop-only packages (shared NixOS packages live in modules/nixos/packages.nix,
# and laptop power/hardware tools live in modules/nixos/laptop/default.nix).
with pkgs; {
  system = [ ];
}
