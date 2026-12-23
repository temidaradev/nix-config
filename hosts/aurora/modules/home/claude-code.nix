{ lib, pkgs, ... }:
{
  # Track Claude Code releases ahead of nixpkgs. To bump:
  #   curl -fsSL https://downloads.claude.ai/claude-code-releases/$(curl -fsSL https://downloads.claude.ai/claude-code-releases/latest)/manifest.zst.json \
  #     -o pkgs/claude-code/manifest.zst.json
  nixpkgs.overlays = [
    (final: prev: {
      claude-code = prev.claude-code.override {
        manifest = lib.importJSON ../../pkgs/claude-code/manifest.zst.json;
      };
    })
  ];
  environment.systemPackages = [ pkgs.claude-code ];
}
