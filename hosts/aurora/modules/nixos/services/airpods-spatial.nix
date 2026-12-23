# Zero-idle-overhead SOFA HRTF provisioning for AirPods Spatial Audio.
#
# PipeWire 1.6 in nixpkgs ships `libspa-filter-graph-plugin-sofa.so` built
# against `libmysofa`. Rather than registering a permanent virtual sink at
# boot, this module only installs the KEMAR SOFA HRTF dataset at a stable path
# (`/etc/airpods/MIT_KEMAR_normal_pinna.sofa`).
#
# When the user explicitly enables Fixed or Head-Tracked Spatial Audio in
# `pkgs/airpods` (or Quickshell's AirPods popup), `airpods` launches an
# on-demand `pipewire -c` filter-chain client using `type = sofa`,
# `label = spatializer` and streams real-time AAP 0x17 head-tracking IMU
# orientation into `spFL:Azimuth`, `spFL:Elevation`, `spFR:Azimuth`,
# `spFR:Elevation` via a single persistent `pw-cli` pipe. When turned off or
# disconnected, the filter-chain exits cleanly with zero idle CPU or sink clutter.
{ pkgs, ... }:
{
  environment.systemPackages = [ pkgs.libmysofa ];

  environment.etc."airpods/MIT_KEMAR_normal_pinna.sofa".source =
    "${pkgs.libmysofa}/share/libmysofa/MIT_KEMAR_normal_pinna.sofa";
}
