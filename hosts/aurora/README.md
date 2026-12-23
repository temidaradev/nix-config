# Aurora on the M4 Pro MacBook Pro

This flake targets temidaradev's J614s only. The installer UUIDs in
`hardware.nix` belong to this Mac. Keep the original
`/etc/nixos` as a fallback. The testing channel, Apple Silicon modules,
overlays and installer layout come from the installed Aurora flake.

## Build and activate

From this folder, stage newly created files with Git before building.
Nix skips untracked files in Git flakes.

```sh
nix build .#nixosConfigurations.aurora.config.system.build.toplevel
nix store diff-closures /run/current-system ./result
sudo nixos-rebuild switch --flake "$HOME/nix-config?dir=hosts/aurora#aurora"
```

Use `sudo nixos-rebuild switch --rollback` to return to the previous system
generation. The installer configuration remains available with
`sudo nixos-rebuild switch --flake /etc/nixos#aurora`.
System rollback leaves personal files alone.

For Aurora updates use the signed channel updater with the explicit target
`sudo aurora-update --flake "$HOME/nix-config?dir=hosts/aurora#aurora"`. Review and commit
the lockfile afterwards. The configured path is in machine.nix.

## Where to edit

- packages.nix holds everyday tools. development.nix is shared
  with `nix develop` and includes Go, Rust, Node, Python, uv, GCC and Helix.
- modules/home contains the Claude Code package exception, shell setup,
  Helix settings and editable terminal files. Claude credentials and personal
  permissions are outside Git. Zsh runs in Kitty. The login shell stays Bash.
- modules/nixos contains fonts, USB pairing support and the optional
  foreground fan command. No fan speed changes run at login.
- modules/home/dotfiles contains the adapted ThinkPad layout, fonts,
  wallpaper and shortcuts from temidaradev/nix-config (bc89f07 and f03dedf).
  The Mac keeps Aurora Plasma and its hardware defaults. ThinkPad firmware,
  Niri, x86-specific apps, remote services and model servers are excluded.

## Personal settings

The user service aurora-dotfiles seeds Kitty, Zsh, btop and Helix at login.
It updates unchanged files and preserves manual edits. To refresh manually
after changing the sources, run from this checkout

```sh
bash modules/home/install.sh "$(nix build .#home --no-link --print-out-paths)"
```

Plasma remains editable. Only run `aurora-restore-layout` to replace the
panel and widget layout, seed the wallpaper and terminal settings, and
restart Plasma. It saves a backup under ~/.local/state/aurora-dotfiles.
Restore with `bash modules/home/dotfiles/restore.sh YYYYMMDD-HHMMSS`.
The saved 42 logical pixel top bar matches the live panel at 150% scaling.
True fullscreen windows can cover the panel.

Run `aurora-workspaces` to bind Meta+1–7 for switching, Meta+Ctrl+1–7
for moving windows and Meta+Alt+1–7 for pinned apps. These are independent
of the panel restore command. Neither runs automatically during a rebuild.

## Desktop applications

Edit `apps.nix` for Helium, Sunbird, Ghostty, Microsoft VS Code
and Zed. The unfree allowlist covers VS Code and Claude Code. Kitty remains
the default terminal. Tailscale is enabled in `modules/nixos/services`.
After switching, use `sudo tailscale up` to sign in if needed. No account,
route advertisement or exit node is configured by this flake.

Helium uses the [upstream ARM64 AppImage](https://github.com/imputnet/helium-linux/releases).
Sunbird adapts the ThinkPad launcher to the development distribution listed
under linux-aarch64 in [Sunbird's manifest](https://assets.sunbird.tools/discord.json).
Both the client and plugin loader are hash-pinned. The loader URL is mutable,
so a future clean rebuild may require refreshing the loader hash after verifying
the new version. These two custom packages are maintained separately from
the Aurora input. No background plugin updater is installed.

Kopuz is built from the revision used by the ThinkPad flake. It includes
kopuzd and kopuzctl. The first native ARM64 build compiles Rust dependencies.

## Manual fan commands

Run `sudo fans-max` after activation, or `sudo bash ~/dotfiles/modules/nixos/system/fans-max.sh`
directly. For 5200 RPM use `sudo fans-5200` or pass `5200` to the script.
Keep one controller open at a time. Press Ctrl+C to request automatic control.

The script reads the RPM limits from macsmc_hwmon. It renews both targets
at a quarter of the kernel lease interval, capped at 30 seconds. If writes
fail, it stops and requests automatic mode. The kernel thermal guard takes
priority. No changes are made to the lease timeout or guard limits.

### Kopuz on Apple Silicon

Borealis advertises a Vulkan conformance version of 0.0.0.0. The pinned
GPUI version normally excludes it and picks the CPU renderer. The patch in
`pkgs/kopuz.nix` lets GPUI test the hardware adapter, retaining software
fallback. When bumping Kopuz check the vendored gpui-pre-wgpu version.
Verify the renderer with `journalctl --user -b | grep 'Selected GPU adapter' | tail`.
