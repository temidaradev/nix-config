{ pkgs, ... }:
{
  environment.systemPackages = [
    (pkgs.writeShellScriptBin "aurora-restore-layout" ''
      exec bash ${./dotfiles}/apply.sh
    '')
    (pkgs.writeShellScriptBin "aurora-workspaces" ''
      exec bash ${./dotfiles}/workspaces.sh
    '')
  ];
}
