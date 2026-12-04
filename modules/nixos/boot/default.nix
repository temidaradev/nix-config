{ config, lib, pkgs, ... }:

let
  # Remove once these packages generate module certificates in nixpkgs.
  # Their custom install phases bypass Kbuild's module signing rule.
  withModuleCertificates = package: package.overrideAttrs (old: {
    postFixup = (old.postFixup or "") + ''
      while IFS= read -r -d $'\0' module; do
        if [[ ! -e "$module.cer" ]]; then
          ${lib.getExe pkgs.buildPackages.kmodigest} "$module"
        fi
      done < <(find "$out/lib/modules" -type f -name '*.ko' -print0)
    '';
  });

  esp = config.boot.loader.efi.efiSysMountPoint;
  xbootldr =
    if config.boot.loader.systemd-boot.xbootldrMountPoint != null
    then config.boot.loader.systemd-boot.xbootldrMountPoint
    else esp;

  # Secure Boot: sign systemd-boot and the NixOS kernels with our own sbctl db
  # key on every bootloader install. A no-op until `sbctl create-keys` has run.
  # Files that already carry any signature are left alone, so vendor-signed
  # binaries (Windows' bootmgr, the CachyOS EAC kernel and systemd-boot) are
  # never re-signed. Initrds are not PE files and are skipped.
  signBootFiles = ''
    keys=/var/lib/sbctl/keys/db
    if [ -e "$keys/db.key" ]; then
      for f in ${esp}/EFI/systemd/systemd-bootx64.efi \
               ${esp}/EFI/systemd/systemd-boot-fallbackx64.efi \
               ${esp}/EFI/BOOT/BOOTX64.EFI \
               ${xbootldr}/EFI/nixos/*.efi; do
        [ -e "$f" ] || continue
        case "$f" in *initrd*) continue ;; esac
        if ! ${pkgs.sbsigntool}/bin/sbverify --list "$f" 2>/dev/null | ${pkgs.gnugrep}/bin/grep -q '^signature'; then
          echo "sbsign: $f"
          ${pkgs.sbsigntool}/bin/sbsign --key "$keys/db.key" --cert "$keys/db.pem" \
            --output "$f" "$f"
        fi
      done
    fi
  '';
in
{
  boot.loader.efi.canTouchEfiVariables = true;
  
  boot.kernelPackages = pkgs.linuxPackages_latest.extend (_final: prev: {
    openrazer = withModuleCertificates prev.openrazer;
    vmware = withModuleCertificates prev.vmware;
  });


  boot.loader = {
    timeout = 10;

    efi = {
      efiSysMountPoint = lib.mkDefault "/boot";
    };

    grub.enable = false;
    systemd-boot = {
      enable = true;
      configurationLimit = 3;
      extraInstallCommands = signBootFiles;
    };
  };

  environment.systemPackages = [ pkgs.sbctl pkgs.sbsigntool pkgs.efibootmgr ];
}
