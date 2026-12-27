{ pkgs, ... }:

let
  packages = import ./packages.nix { inherit pkgs; };
  shared = import ../../modules/shared/packages.nix { inherit pkgs; };
in
{
  imports = [
    ./hardware.nix
    ../../modules/nixos
  ];

  networking.hostName = "temidaradev";
  system.stateVersion = "26.05";

  temidaradev.role = "desktop";

  # Ryzen 7 7800X3D (Zen 4, single-CCD 96 MiB 3D V-Cache) + 32 GB DDR5 + B850M
  boot.kernelParams = [ "amd_pstate=active" ];
  boot.kernelModules = [ "tcp_bbr" ];
  powerManagement.cpuFreqGovernor = "performance";

  # Compressed in-RAM swap in 32 GB DDR5 (priority 100 > NVMe swap -1) so cold
  # pages avoid hitting the DRAM-less KIOXIA NVMe.
  zramSwap = {
    enable = true;
    algorithm = "zstd";
    memoryPercent = 25;
    priority = 100;
  };

  boot.tmp.cleanOnBoot = true;

  boot.kernel.sysctl = {
    # Cap dirty writeback to 64/256 MiB instead of 10%/20% of 32 GB (3.2/6.4 GB)
    # to prevent flush stalls on the DRAM-less NVMe.
    "vm.dirty_background_bytes" = 67108864;
    "vm.dirty_bytes" = 268435456;

    # Keep active working sets & VFS caches in 32 GB DDR5; zero readahead for zram/NVMe.
    "vm.swappiness" = 10;
    "vm.vfs_cache_pressure" = 50;
    "vm.page-cluster" = 0;
    "vm.watermark_boost_factor" = 0;
    "vm.watermark_scale_factor" = 125;
    "vm.compaction_proactiveness" = 0;
    "vm.max_map_count" = 2147483642;

    # Gaming / low-latency CPU tuning.
    "kernel.split_lock_mitigate" = 0;
    "kernel.nmi_watchdog" = 0;

    # BBR + FQ and larger socket buffers for RTL8125 2.5GbE.
    "net.core.default_qdisc" = "fq";
    "net.ipv4.tcp_congestion_control" = "bbr";
    "net.ipv4.tcp_fastopen" = 3;
    "net.ipv4.tcp_mtu_probing" = 1;
    "net.core.rmem_max" = 33554432;
    "net.core.wmem_max" = 16777216;
    "net.ipv4.tcp_rmem" = "4096 131072 33554432";
    "net.ipv4.tcp_wmem" = "4096 65536 16777216";
  };

  # Keep THP=madvise (PostgreSQL-safe) while letting khugepaged defrag asynchronously.
  systemd.tmpfiles.rules = [
    "w /sys/kernel/mm/transparent_hugepage/defrag - - - - defer+madvise"
  ];

  environment.systemPackages = packages.system ++ shared;
}
