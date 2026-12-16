{ config, lib, pkgs, flakeInputs, ... }:

{
  imports = [
    flakeInputs.nix-cachyos-kernel.nixosModules.cachyos-eac
    {
      options.temidaradev.eac.xeKernelParams = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
      };
    }
  ];

  # Extra "eac" specialisation with the CachyOS-signed EAC kernel; installed as
  # its own CachyOS-signed boot entry by `sudo cachyos-eac-install`.
  cachyos-eac.enable = true;

  # The prebuilt EAC package set only carries the kernel; borrow userspace
  # tools built from kernel sources (cpupower, used by powerManagement) from
  # the normal kernel set. Priority 40 beats the module's mkForce (50).
  specialisation.eac.configuration.boot.kernelPackages = lib.mkOverride 40
    (pkgs.cachyosKernels.linuxPackages-cachyos-eac.extend (_final: prev: {
      # The rolling mirror serves an HTML page for retired kernels. Try the
      # archive first and keep the flake's checksum and live URLs for new pins.
      kernel = prev.kernel.overrideAttrs (old: {
        src = old.src.overrideAttrs (src: {
          urls = [ "https://archive.cachyos.org/archive/cachyos/${old.src.name}" ] ++ src.urls;
        });
      });
      inherit (pkgs.linuxPackages_latest) cpupower;
    }));
  # Our own systemd-boot can also start the cachyos-eac.conf entry, and
  # cachyos-eac-verify passes either way, but EAC rejects that chain because
  # our db key verified the bootloader. Warn at login when that happened.
  specialisation.eac.configuration.systemd.services.eac-boot-chain-check = {
    wantedBy = [ "multi-user.target" ];
    serviceConfig.Type = "oneshot";
    path = with pkgs; [ efibootmgr gnugrep coreutils util-linux ];
    script = ''
      cur=$(efibootmgr | sed -n 's/^BootCurrent: //p')
      if ! efibootmgr | grep -q "^Boot$cur\* CachyOS EAC"; then
        msg="EAC: booted via firmware entry $cur, not CachyOS EAC; Fortnite will reject this boot. Reboot and pick CachyOS EAC in the firmware boot menu."
        echo "$msg" > /run/eac-wrong-chain
        logger -p user.warning "$msg"
        wall "$msg" || true
      fi
    '';
  };

  # Out-of-tree modules can't load under the EAC kernel (not CachyOS-signed).
  specialisation.eac.configuration.hardware.openrazer.enable = lib.mkForce false;

  environment.systemPackages = [
    # `sudo eac-reboot`: refresh the EAC entry from the current system, then
    # boot the CachyOS-signed systemd-boot once and have it pick the
    # cachyos-eac.conf entry, the only chain EAC accepts. The next reboot
    # after that returns to the normal boot.
    #
    # cachyos-eac-install builds the entry's command line from the
    # specialisation's kernel-params, which lacks the init= that NixOS's own
    # bootloader builder adds, so stage 1 cannot find the system. Add it here.
    # Reinstalling on every run keeps the copied kernel/initrd and the init=
    # path in step with the current generation, even after a GC.
    (pkgs.writeShellApplication {
      name = "eac-reboot";
      runtimeInputs = with pkgs; [ efibootmgr systemd gnused gnugrep coreutils ];
      text = ''
        [ "$(id -u)" -eq 0 ] || { echo "run with sudo" >&2; exit 1; }
        # Use the newest system profile, not /run/current-system: inside the
        # EAC boot the current system is the specialisation itself, and after
        # `nixos-rebuild boot` the new generation is not current yet.
        sys=/nix/var/nix/profiles/system
        spec=$(readlink -f "$sys/specialisation/eac")
        entry=${config.boot.loader.efi.efiSysMountPoint}/loader/entries/cachyos-eac.conf
        "$sys/sw/bin/cachyos-eac-install" --specialisation "$spec" >/dev/null
        grep -q '^options .*init=' "$entry" ||
          sed -i "s|^options |options init=$spec/init |" "$entry"
        grep -q "init=$spec/init" "$entry" || { echo "failed to add init= to $entry" >&2; exit 1; }
        xe_entry=${config.boot.loader.efi.efiSysMountPoint}/loader/entries/cachyos-eac-xe.conf
        xe_params=${lib.escapeShellArg (toString config.temidaradev.eac.xeKernelParams)}
        target=cachyos-eac.conf
        if [ -n "$xe_params" ]; then
          sed -e 's/^title .*/title   CachyOS (EAC, xe)/' \
              -e "s|^options .*|& $xe_params|" "$entry" > "$xe_entry"
          if [ "''${1:-}" = xe ]; then target=cachyos-eac-xe.conf; fi
        else
          rm -f "$xe_entry"
          if [ "''${1:-}" = xe ]; then echo "no xe params configured for this host" >&2; exit 1; fi
        fi
        num=$(efibootmgr | sed -n 's/^Boot\([0-9A-F]\{4\}\)\* CachyOS EAC.*/\1/p' | head -n1)
        [ -n "$num" ] || { echo 'no "CachyOS EAC" firmware entry; run cachyos-eac-install' >&2; exit 1; }
        # ASUS firmware ignores BootNext for an entry missing from BootOrder
        # (cachyos-eac-install creates it with --create-only), then boots our
        # own systemd-boot, which EAC rejects. Append it last so normal boots
        # are unchanged.
        order=$(efibootmgr | sed -n 's/^BootOrder: //p')
        case ",$order," in
          *",$num,"*) ;;
          *) efibootmgr --quiet --bootorder "$order,$num" ;;
        esac
        efibootmgr --quiet --bootnext "$num"
        bootctl set-oneshot "$target"
        echo "Rebooting into CachyOS EAC ($target, firmware entry $num)..."
        systemctl reboot
      '';
    })
  ];
}
