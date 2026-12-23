{
  aurora,
  lib,
  pkgs,
  ...
}:
let
  commit = "f2b63ff4aa9ff6abe5f217d0427720356547aa1f";
  pin = {
    version = "7.4.0";
    inherit commit;
  };
  src =
    (pkgs.fetchurl {
      name = "kernel-aurora-${commit}.tar.gz";
      url = "https://codeload.github.com/aurora-silicon/linux/tar.gz/${commit}";
      hash = "sha256-NxUP6QCIRdyjSm245InyRQhUPGMFYgXdYtsJo+Rqn3U=";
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
    # Audio: headphone jack at 48 / 96 kHz (PR #7016) + 44.1 / 88.2 kHz (PR #7647).
    {
      name = "pr7016-aop-jack-96k";
      patch = ./patches-7.4/pr7016-aop-jack-96k.patch;
    }
    {
      name = "re-audio-jack-44k-88k";
      patch = ./patches-7.4/re-audio-jack-44k-88k.patch;
    }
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
    # Upstream battery & boot wins: brcmfmac ps_nap (PR #7352), v27 mini-LED BLM settle (PR #7539),
    # and J614s/J616s SMC wake-reasons DT table (PR #7418).
    {
      name = "pr7352-brcmfmac-ps-nap";
      patch = ./patches-7.4/pr7352-brcmfmac-ps-nap.patch;
    }
    {
      name = "pr7539-dcp-v27-blm";
      patch = ./patches-7.4/pr7539-dcp-v27-blm.patch;
    }
    {
      name = "pr7418-j614s-smc-wake-reasons";
      patch = ./patches-7.4/pr7418-j614s-smc-wake-reasons.patch;
    }
    # Boot & sleep hygiene: PMP floor warn (PR #7598), T6041 64-bit FAST-DIE-CE (PR #7842),
    # J616s-only SMC temps (PR #7601), T6040 stopped/PERST-asserted GP PCIe sleep skip (PR #7603),
    # disable unused apcie1_piodma (PR #7609).
    {
      name = "pr7598-pmp-floor-skip-clpc-warn";
      patch = ./patches-7.4/pr7598-pmp-floor-skip-clpc-warn.patch;
    }
    {
      name = "w3-t6040-pmp-dvfs";
      patch = ./patches-7.4/w3-t6040-pmp-dvfs.patch;
    }
    {
      name = "pr7601-smc-hwmon-j616s-temps";
      patch = ./patches-7.4/pr7601-smc-hwmon-j616s-temps.patch;
    }
    {
      name = "pr7603-sleep-skip-stopped-gp-port";
      patch = ./patches-7.4/pr7603-sleep-skip-stopped-gp-port.patch;
    }
    {
      name = "pr7609-disable-apcie1-piodma";
      patch = ./patches-7.4/pr7609-disable-apcie1-piodma.patch;
    }
    # M4 CPU PMU (103 verified events + PMUv3, PR #7599) & Stockholm NFC runtime PM (PR #7600).
    {
      name = "pr7599-m4-pmu-events";
      patch = ./patches-7.4/pr7599-m4-pmu-events.patch;
    }
    {
      name = "pr7600-stockholm-runtime-pm";
      patch = ./patches-7.4/pr7600-stockholm-runtime-pm.patch;
    }
    # GL9755 SDXC: power sequencing, full-reset pulse, and DT-driven J614s tuning (PR #7602).
    {
      name = "pr7602-gl9755-tuning";
      patch = ./patches-7.4/pr7602-gl9755-tuning.patch;
    }
    # BCM4388 wireless: BT peripheral sleep (PR #7604), runtime AWDL toggle, & BT MGMT LE Coded PHY fix.
    {
      name = "pr7604-bcm4388-bt-periph-sleep";
      patch = ./patches-7.4/pr7604-bcm4388-bt-periph-sleep.patch;
    }
    {
      name = "re-bcm4388-v2-brcmfmac-runtime-awdl";
      patch = ./patches-7.4/re-bcm4388-v2-brcmfmac-runtime-awdl.patch;
    }
    {
      name = "re-bcm4388-v2-bt-mgmt-le-coded";
      patch = ./patches-7.4/re-bcm4388-v2-bt-mgmt-le-coded.patch;
    }
    # AVD: T6040 Cortex-M3 & Borage native transport (PR #7605) + T6040 H.264/HEVC/VP9/AV1 frame_ops (PR #7655).
    {
      name = "pr7605-avd-borage";
      patch = ./patches-7.4/pr7605-avd-borage.patch;
    }
    {
      name = "re-avd-daisy-codecs";
      patch = ./patches-7.4/re-avd-daisy-codecs.patch;
    }
    # DCP FW 27: default-FB callbacks (PR #7606), CTM wake persistence (PR #7649), & live EDR toggle (PR #7650).
    {
      name = "pr7606-dcp-fw27-dfb-callbacks";
      patch = ./patches-7.4/pr7606-dcp-fw27-dfb-callbacks.patch;
    }
    {
      name = "re-dcp-tt-v27-ctm-persistence";
      patch = ./patches-7.4/re-dcp-tt-v27-ctm-persistence.patch;
    }
    {
      name = "re-dcp-tt-v27-edr-live-restart";
      patch = ./patches-7.4/re-dcp-tt-v27-edr-live-restart.patch;
    }
    # ANE H16: suppress spurious 26A428 preload digest log when later 27.2 profile matches (PR #7607).
    {
      name = "pr7607-ane-h16-preload-match-log";
      patch = ./patches-7.4/pr7607-ane-h16-preload-match-log.patch;
    }
    # TB5 / USB4: DP IN IRQs (PR #7608), port-3 USB3 LPM (PR #7627), & dual-stream DP tunneling.
    {
      name = "pr7608-tb5-t604x-dpin-irqs";
      patch = ./patches-7.4/pr7608-tb5-t604x-dpin-irqs.patch;
    }
    {
      name = "re-tb5-v2-t604x-dwc3-port3-usb3-lpm";
      patch = ./patches-7.4/re-tb5-v2-t604x-dwc3-port3-usb3-lpm.patch;
    }
    {
      name = "re-tb5-v2-t604x-dual-stream-dp-tunnel";
      patch = ./patches-7.4/re-tb5-v2-t604x-dual-stream-dp-tunnel.patch;
    }
    # GPU SKSM: v26B123 telemetry with live power_mw (PR #7610) & S2R ep 0x21 shrink/devctl guard (PR #7642).
    {
      name = "pr7610-gpu-sksm-telemetry";
      patch = ./patches-7.4/pr7610-gpu-sksm-telemetry.patch;
    }
    {
      name = "re-aurora-ep21-s2r";
      patch = ./patches-7.4/re-aurora-ep21-s2r.patch;
    }
    # Godly battery stack (AxxzyWasTaken J614s-active, approved PRs):
    # Display: FW27 24 Hz idle cache (#7409), FB_DAMAGE_CLIPS sub-zone BLM skip (#7637),
    # DP2HDMI rail gate + power status (#7628), drop ps_atc3_common always-on (#7434).
    {
      name = "bat-pr7409-dcp-v27-t6041-idle-cache";
      patch = ./patches-7.4/bat-pr7409-dcp-v27-t6041-idle-cache.patch;
    }
    {
      name = "bat-pr7637-dcp-v27-subzone-blm-skip";
      patch = ./patches-7.4/bat-pr7637-dcp-v27-subzone-blm-skip.patch;
    }
    {
      name = "bat-pr7628-dcp-t6041-ext-idle-hdmi-rail-status";
      patch = ./patches-7.4/bat-pr7628-dcp-t6041-ext-idle-hdmi-rail-status.patch;
    }
    {
      name = "bat-pr7434-t604x-drop-atc3-common-always-on";
      patch = ./patches-7.4/bat-pr7434-t604x-drop-atc3-common-always-on.patch;
    }
    # Wireless, SMC, Thermal & AVD: Wi-Fi PM2 tuning (#7652), SMC 300ms temp cache (#7651),
    # PMP thermal sleep pause (#7354), AVD single-frame VP-done IRQ skip (#7392).
    {
      name = "bat-pr7652-brcmfmac-pm2-idle-thresholds";
      patch = ./patches-7.4/bat-pr7652-brcmfmac-pm2-idle-thresholds.patch;
    }
    {
      name = "bat-pr7651-macsmc-hwmon-temp-ttl-cache";
      patch = ./patches-7.4/bat-pr7651-macsmc-hwmon-temp-ttl-cache.patch;
    }
    {
      name = "bat-pr7354-apple-pmp-thermal-pause-setup-sleep";
      patch = ./patches-7.4/bat-pr7354-apple-pmp-thermal-pause-setup-sleep.patch;
    }
    {
      name = "bat-pr7392-avd-omit-redundant-vp-done-irq";
      patch = ./patches-7.4/bat-pr7392-avd-omit-redundant-vp-done-irq.patch;
    }
    # CPU Scheduler, Cluster-Park & CLPC: AIC IRQ affinity intersection (#7638),
    # psimon E-core steering (#7639), cluster-park deferred unpark + WFI park (#7641/#7427),
    # CLPC Q2 two-sample sustain (#7538), skip no-op cold GPU CLPC wakes (#7464).
    {
      name = "bat-pr7638-apple-aic-intersect-irq-affinity";
      patch = ./patches-7.4/bat-pr7638-apple-aic-intersect-irq-affinity.patch;
    }
    {
      name = "bat-pr7639-sched-psi-psimon-lowest-cap";
      patch = ./patches-7.4/bat-pr7639-sched-psi-psimon-lowest-cap.patch;
    }
    {
      name = "bat-pr7641-cpufreq-defer-unpark-wfi-park";
      patch = ./patches-7.4/bat-pr7641-cpufreq-defer-unpark-wfi-park.patch;
    }
    {
      name = "bat-pr7538-clpc-q2-two-sample-sustain";
      patch = ./patches-7.4/bat-pr7538-clpc-q2-two-sample-sustain.patch;
    }
    {
      name = "bat-pr7464-clpc-skip-noop-cold-gpu-wake";
      patch = ./patches-7.4/bat-pr7464-clpc-skip-noop-cold-gpu-wake.patch;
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
    # PCIe: set the T604x root ports up again after deep sleep, as the boot loader left them.
    # L1.2 policy is unchanged. The debug patch logs the port registers ("L12DBG"); drop it
    # once the J614s sleep tests are done.
    {
      name = "re-t604x-pcie-port-setup";
      patch = ./patches-7.4/re-t604x-pcie-port-setup.patch;
    }
    {
      name = "local-t604x-pcie-port-setup-debug";
      patch = ./patches-7.4/local-t604x-pcie-port-setup-debug.patch;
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
