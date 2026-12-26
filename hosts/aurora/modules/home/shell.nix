{ pkgs, ... }:
{
  environment.systemPackages = with pkgs; [
    nushell
    carapace
    zsh
    zsh-autosuggestions
    zsh-syntax-highlighting
  ];
  environment.pathsToLink = [
    "/share/zsh-autosuggestions"
    "/share/zsh-syntax-highlighting"
  ];
  environment.variables.RIPGREP_CONFIG_PATH = pkgs.writeText "ripgrep-config" ''
    --line-number
    --smart-case
  '';
}
