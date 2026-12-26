{
  aurora,
  lib,
  pkgs,
  ...
}:
let
  commit = "254276e77f20803341483fb4e711ba84b1a31934";
  pin = {
    version = "7.4.0";
    inherit commit;
  };
  src =
    (pkgs.fetchurl {
      name = "kernel-aurora-${commit}.tar.gz";
      url = "https://codeload.github.com/aurora-silicon/linux/tar.gz/${commit}";
      hash = "sha256-Ug0dnb/Ze2IanrkT1ao3DrR4ZBFkmemWCykdhBtMbQ8=";
    })
    // {
      rev = commit;
    };

  # Apply upstream aurora-silicon/apfs#214 (commit 65e54ae3b0) to kmod C glue for Linux 7.4.
  apfsEngine74 = pkgs.runCommand "apfs-engine-7.4" { } ''
    mkdir -p "$out/lib" "$out/share"
    cp -r "${pkgs.aurora-apfs-engine}/lib/." "$out/lib/"
    cp -r "${pkgs.aurora-apfs-engine}/share/kmod" "$out/share/kmod"
    chmod -R u+w "$out/share/kmod"
    ${pkgs.patch}/bin/patch -d "$out/share/kmod" -p2 --fuzz=0 --batch < ${./patches-7.4/apfs-linux-7.4.patch}
  '';

  patches = [
    # Merged into 254276e77f20 (dropped):
    # - Audio: #7016 (96 kHz jack), #7647 (44.1/88.2 kHz jack)
    # - Wireless/BT/SD: #7352 (ps_nap), #7652 (PM2 idle), #7604 (BT periph sleep),
    #   #7646 (LE Coded PHY), #7648 (hci_bcm4377 D3hot), #7700 (GL9755 D3hot)
    # - Sleep/PCIe/PMU/AVD/DCP: #7418 (SMC wake reasons), #7603 (stopped GP PCIe sleep),
    #   #7599 (M4 PMU events), #7655 (AVD T6040 codecs), #7606/#7649/#7650 (DCP FW27),
    #   #7937 (T604x PCIe restore), #7434 (ps_atc3_common), #7354 (PMP thermal),
    #   #7392 (AVD VP-done IRQ), #7638 (AIC affinity), #7639 (psimon), #7427 (DVFS park),
    #   #7464 (CLPC cold GPU wake), #8253 (ClpcBusyShare 1ms storm), #8263 (CLPC slow limiter),
    #   #8214 (WKDM page compression)

    # Audio: CS42L84 automatic Low Impedance / HiCap output modes + regcache drop (PR #7117).
    {
      name = "pr7117-cs42l84-auto-hiz";
      patch = ./patches-7.4/pr7117-cs42l84-auto-hiz.patch;
    }
    # Battery: power empty GL9755 SDXC reader down (PR #1998) + J614s/J616s SMC card-detect.
    {
      name = "pr1998-pcie-sd-reader-card-detect";
      patch = ./patches-7.4/pr1998-pcie-sd-reader-card-detect.patch;
    }
    {
      name = "t604x-j614-j616-sd-card-detect";
      patch = ./patches/t604x-j614-j616-sd-card-detect.patch;
    }
    # s2idle battery: honor PMGR domain holds (PR #6755) + release direct Type-C display links (PR #6955).
    {
      name = "apple-sleep-s2idle-pmgr-holds";
      patch = ./patches/apple-sleep-s2idle-pmgr-holds.patch;
    }
    {
      name = "appledrm-s2idle-typec-link-release";
      patch = ./patches/appledrm-s2idle-typec-link-release.patch;
    }
    # GL9755 SDXC: power sequencing, full-reset pulse, and DT-driven J614s tuning (PR #7602).
    {
      name = "pr7602-gl9755-tuning";
      patch = ./patches-7.4/pr7602-gl9755-tuning.patch;
    }
    # J614s SMC fan guard keys (TCMz + 7 GPU die sensors, 100 C / 10 C hyst) to re-enable manual fan control after #8103.
    {
      name = "j614s-fan-guard-keys";
      patch = ./patches-7.4/j614s-fan-guard-keys.patch;
    }
    # TB5 / USB4: port-3 USB3 LPM (PR #7627) & dual-stream DP tunneling (PR #7643).
    {
      name = "re-tb5-v2-t604x-dwc3-port3-usb3-lpm";
      patch = ./patches-7.4/re-tb5-v2-t604x-dwc3-port3-usb3-lpm.patch;
    }
    {
      name = "re-tb5-v2-t604x-dual-stream-dp-tunnel";
      patch = ./patches-7.4/re-tb5-v2-t604x-dual-stream-dp-tunnel.patch;
    }
    # Battery & Display stack (AxxzyWasTaken J614s/T6040-active PRs):
    # Display: v27 mini-LED BLM settle (#7539), FW27 24 Hz idle cache (#7409),
    # IOMFB recv_message_early batching ring (#7636), v27 PRC cal S2R re-upload (#7536),
    # FB_DAMAGE_CLIPS sub-zone BLM skip (#7637), DP2HDMI rail gate + power status (#7628).
    {
      name = "pr7539-dcp-v27-blm";
      patch = ./patches-7.4/pr7539-dcp-v27-blm.patch;
    }
    {
      name = "bat-pr7409-dcp-v27-t6041-idle-cache";
      patch = ./patches-7.4/bat-pr7409-dcp-v27-t6041-idle-cache.patch;
    }
    {
      name = "bat-pr7636-dcp-iomfb-recv-message-early-ring";
      patch = ./patches-7.4/bat-pr7636-dcp-iomfb-recv-message-early-ring.patch;
    }
    {
      name = "bat-pr7536-dcp-v27-reupload-prc-cal-s2r";
      patch = ./patches-7.4/bat-pr7536-dcp-v27-reupload-prc-cal-s2r.patch;
    }
    {
      name = "bat-pr7637-dcp-v27-subzone-blm-skip";
      patch = ./patches-7.4/bat-pr7637-dcp-v27-subzone-blm-skip.patch;
    }
    {
      name = "bat-pr7628-dcp-t6041-ext-idle-hdmi-rail-status";
      patch = ./patches-7.4/bat-pr7628-dcp-t6041-ext-idle-hdmi-rail-status.patch;
    }
    # SMC, Cluster-Park & CLPC: SMC 300ms temp cache (#7651),
    # deferred cluster unpark past IRQ-only idle wakes (#7641),
    # CLPC Q2 two-sample sustain (#7538).
    {
      name = "bat-pr7651-macsmc-hwmon-temp-ttl-cache";
      patch = ./patches-7.4/bat-pr7651-macsmc-hwmon-temp-ttl-cache.patch;
    }
    {
      name = "bat-pr7641-cpufreq-defer-unpark-wfi-park";
      patch = ./patches-7.4/bat-pr7641-cpufreq-defer-unpark-wfi-park.patch;
    }
    {
      name = "bat-pr7538-clpc-q2-two-sample-sustain";
      patch = ./patches-7.4/bat-pr7538-clpc-q2-two-sample-sustain.patch;
    }
    # GPU light-load CLPC effort: clear GPU effort 2ms after drain (#7362),
    # gate feed boost & skip E-clusters (#7363), lower asymmetric P-core uclamp_min (#7537).
    {
      name = "bat-pr7362-aurora-clear-gpu-effort-after-drain";
      patch = ./patches-7.4/bat-pr7362-aurora-clear-gpu-effort-after-drain.patch;
    }
    {
      name = "bat-pr7363-aurora-gate-feed-boost-skip-ecluster";
      patch = ./patches-7.4/bat-pr7363-aurora-gate-feed-boost-skip-ecluster.patch;
    }
    {
      name = "bat-pr7537-aurora-lower-pcore-uclamp-min";
      patch = ./patches-7.4/bat-pr7537-aurora-lower-pcore-uclamp-min.patch;
    }
  ];

  kernel74 = import "${aurora}/pkgs/kernel.nix" {
    inherit (pkgs)
      lib
      callPackage
      path
      writeText
      openssl
      binutils
      aurora-bindgen
      ;
    apfsEngine = apfsEngine74;
    configDir = ./kernel-7.4;
    kernelCtxrExecmem = true;
    kernelDtbAbi = 1;
    llvmPackages = pkgs.llvmPackages_22;
    inherit src pin;
    kernelPatches = patches;
  };
in
{
  boot.kernelPackages = lib.mkForce (pkgs.linuxPackagesFor kernel74);
}
