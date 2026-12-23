{ kopuz, system }:
# Upstream Kopuz (>= 495fa0e5b80b, PR #1279) now applies the Apple Silicon
# Vulkan noncompliant-adapter patch itself in packaging/nix/kopuz.nix.
kopuz.packages.${system}.default
