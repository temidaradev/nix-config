{ config, lib, pkgs, ... }:
let
  cfg = config.local.battery;
  battDir = "/sys/class/power_supply/macsmc-battery";
  acOnline = "/sys/class/power_supply/macsmc-ac/online";
  attr = "${battDir}/charge_control_end_threshold";
  behAttr = "${battDir}/charge_behaviour";
  capAttr = "${battDir}/capacity";
  modeDir = "/run/aurora-battery";
  modeFile = "${modeDir}/mode";
  defaultLimit = toString (if cfg.chargeLimit != null then cfg.chargeLimit else 80);
  auroraFocus = pkgs.callPackage ./pkgs/aurora-focus { };
  usbAutosuspend = pkgs.writeShellScript "usb-autosuspend" ''
    dev="$1"
    [ -w "$dev/power/control" ] || exit 0
    for c in "$dev"/*:*/bInterfaceClass; do
      [ -r "$c" ] || continue
      case "$(cat "$c" 2>/dev/null || true)" in
        01|02|03|0a) exit 0 ;;
      esac
    done
    for n in "$dev"/*:*/net; do
      [ -d "$n" ] && exit 0
    done
    case "$(cat "$dev/idVendor" 2>/dev/null || true)" in
      0b95|0bda) exit 0 ;;
    esac
    echo auto > "$dev/power/control" 2>/dev/null || true
  '';
  charge-limit = pkgs.writeShellScriptBin "charge-limit" ''
    # charge-limit                     show current limit, mode, and behaviour
    # charge-limit full                charge to 100% (clears manual source override)
    # charge-limit limit|<50-100>      set charge limit (default ${defaultLimit}%)
    # charge-limit source auto|ac|battery
    #   auto    : charge normally to limit; switch to power brick only once at limit
    #   ac      : run from power brick now (inhibit-charge, hold current %)
    #   battery : run from battery while plugged in (force-discharge)
    set -euo pipefail
    attr=${attr}
    beh=${behAttr}
    cap=${capAttr}
    ac=${acOnline}
    mode_file=${modeFile}

    read_mode() {
      local m=""
      [ -r "$mode_file" ] && m=$(cat "$mode_file" 2>/dev/null || true)
      case "$m" in ac|battery|auto) printf '%s' "$m" ;; *) printf 'auto' ;; esac
    }
    write_mode() {
      mkdir -p ${modeDir} 2>/dev/null || true
      printf '%s\n' "$1" > "$mode_file" 2>/dev/null || true
    }
    apply_auto() {
      local online=0 capacity=0 end=100
      [ -r "$ac" ] && online=$(cat "$ac" 2>/dev/null || echo 0)
      [ -r "$cap" ] && capacity=$(cat "$cap" 2>/dev/null || echo 0)
      [ -r "$attr" ] && end=$(cat "$attr" 2>/dev/null || echo 100)
      if [ "$online" = "1" ] && [ "$end" -lt 100 ] && [ "$capacity" -ge "$end" ]; then
        echo inhibit-charge > "$beh"
      else
        echo auto > "$beh"
      fi
    }

    case "''${1:-}" in
      "")
        echo "charge limit: $(cat "$attr")%"
        echo "source mode:  $(read_mode)"
        echo "behaviour:    $(cat "$beh")"
        ;;
      full)
        write_mode auto
        echo 100 > "$attr"
        echo auto > "$beh"
        echo "charging to 100% (auto)"
        ;;
      limit)
        write_mode auto
        echo ${defaultLimit} > "$attr"
        apply_auto
        echo "charge limit: ${defaultLimit}%"
        ;;
      source)
        case "''${2:-}" in
          auto)
            write_mode auto
            apply_auto
            echo "power source: auto"
            ;;
          ac|brick|power-brick)
            write_mode ac
            echo inhibit-charge > "$beh"
            echo "power source: power brick (inhibit-charge)"
            ;;
          battery)
            write_mode battery
            echo force-discharge > "$beh"
            echo "power source: battery (force-discharge)"
            ;;
          *)
            echo "usage: charge-limit source <auto|ac|battery>" >&2
            exit 2
            ;;
        esac
        ;;
      *[!0-9]*)
        echo "usage: charge-limit [full|limit|50-100|source <auto|ac|battery>]" >&2
        exit 2
        ;;
      *)
        if [ "$1" -ge 50 ] && [ "$1" -le 100 ]; then
          write_mode auto
          echo "$1" > "$attr"
          apply_auto
          echo "charge limit: $1%"
        else
          echo "usage: charge-limit [full|limit|50-100|source <auto|ac|battery>]" >&2
          exit 2
        fi
        ;;
    esac
  '';
in
{
  options.local.battery.chargeLimit = lib.mkOption {
    type = lib.types.nullOr (lib.types.ints.between 50 100);
    default = 80;
    description = ''
      Percentage the battery stops charging at, set at boot; the SMC resumes
      charging 5 points below. `charge-limit full` (or KDE's charge limit
      setting) overrides it until the next boot. null leaves it to the SMC.
    '';
  };

  options.local.battery.lowPowerOnBattery = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = ''
      Switch aurora-power-modes automatically to Power Saver on battery
      (macOS "Low Power Mode: Only on Battery"), engaging CLPC's 2616 MHz CPU
      ceiling, SMC Low Power notice, GPU cap, and PCIe ASPM powersupersave.
    '';
  };

  options.local.battery.extDisplayIdlePowerOff = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = ''
      Enable appledrm.t6041_ext_idle=1 so disconnected external display
      coprocessors (dcpext0/dcpext1), HDMI PHY, and display crossbar power off
      after 5 s instead of drawing idle SoC power on battery.
    '';
  };

  options.local.battery.wifiPowerSave = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = ''
      Enable NetworkManager Wi-Fi power saving and disable unused Broadcom AWDL
      (brcmfmac.awdl=0) to cut BCM4388 idle draw on P3F2.
    '';
  };

  options.local.battery.usbAutosuspend = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = ''
      Enable USB runtime autosuspend via udev for non-HID, non-audio USB
      devices (hubs, Ethernet adapters, storage) while leaving keyboards, mice,
      and USB audio devices always on to avoid wake lag or pops.
    '';
  };

  options.local.battery.disableBluetoothWakeup = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = ''
      Disable PCIe wakeup on the BCM4388 Bluetooth function (0000:01:00.1) so
      BLE mice/headphones cannot wake the laptop while the lid is closed.
    '';
  };

  options.local.battery.pinWorkqueuesToEcores = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = ''
      Steer unbound kernel workqueues (workqueue/cpumask and writeback/cpumask)
      to the E-cores (lowest cpu_capacity CPUs, e.g. CPUs 1-4 / 0x1e on J614s)
      so background kernel housekeeping does not wake P-clusters out of idle.
    '';
  };

  options.local.battery.focusEcoreSteering = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = ''
      Run axxzywastaken/aurora-focus to keep hidden/off-screen desktop apps on
      the efficiency cores (via cgroup v2 cpu.uclamp.max + cpu.weight) while
      leaving visible apps, hidden audio/calls, and sustained compiles untouched.
    '';
  };

  options.local.battery.s2idleWorkaround = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = ''
      Default to s2idle sleep instead of firmware deep sleep. Disabled now that
      t6040-aurora-s2r (PR #6569) passes 3/3 live-client deep-sleep cycles cleanly.
    '';
  };

  config = lib.mkMerge [
    (lib.mkIf (cfg.chargeLimit != null) {
      # Only when the battery appears: later changes (charge-limit, KDE) stay.
      services.udev.extraRules = ''
        ACTION=="add", SUBSYSTEM=="power_supply", KERNEL=="macsmc-battery", ATTR{charge_control_end_threshold}="${toString cfg.chargeLimit}", RUN+="${pkgs.coreutils}/bin/chgrp wheel ${attr}", RUN+="${pkgs.coreutils}/bin/chmod g+w ${attr}", RUN+="${pkgs.coreutils}/bin/chgrp wheel /sys/class/power_supply/macsmc-battery/charge_behaviour", RUN+="${pkgs.coreutils}/bin/chmod g+w /sys/class/power_supply/macsmc-battery/charge_behaviour"
      '';
      environment.systemPackages = [ charge-limit ];
    })
    (lib.mkIf cfg.lowPowerOnBattery {
      environment.etc."aurora/power-modes.conf".text = lib.mkForce ''
        # Managed by hosts/aurora/battery.nix (local.battery.lowPowerOnBattery).
        # Switch to Power Saver automatically on battery, restoring Balanced/Performance on AC.
        low_power_mode = battery
        # Power down ready secondary P-clusters on battery when cluster_power_down=Y
        # (re-onlined automatically before suspend via logind delay inhibitor).
        secondary_clusters.power-saver.battery = offline
      '';
    })
    (lib.mkIf cfg.extDisplayIdlePowerOff {
      boot.kernelParams = [
        "appledrm.t6041_ext_idle=1"
        "appledrm.t6041_ext_idle_hdmi_rail=1"
      ];
    })
    (lib.mkIf (cfg.chargeLimit != null) {
      systemd.tmpfiles.rules = [
        "d /run/aurora-battery 0775 root wheel -"
        "f /run/aurora-battery/mode 0664 root wheel - auto"
      ];
      systemd.services.aurora-battery-hold = {
        description = "Manage battery charge limit and manual AC/battery power source";
        wantedBy = [ "multi-user.target" ];
        after = [ "multi-user.target" ];
        serviceConfig = {
          Type = "simple";
          Restart = "always";
          RestartSec = 5;
          ExecStartPre = pkgs.writeShellScript "aurora-battery-hold-prep" ''
            mkdir -p ${modeDir}
            chgrp wheel ${modeDir} && chmod 0775 ${modeDir}
            [ -e ${modeFile} ] || printf 'auto\n' > ${modeFile}
            chgrp wheel ${modeFile} && chmod 0664 ${modeFile}
            for f in ${attr} ${behAttr}; do
              [ -e "$f" ] && chgrp wheel "$f" && chmod 0664 "$f" || true
            done
          '';
          ExecStart = pkgs.writeShellScript "aurora-battery-hold" ''
            set -u
            BATT=${battDir}
            AC=${acOnline}
            MODE_FILE=${modeFile}
            while :; do
              if [ -r "$BATT/charge_control_end_threshold" ] && [ -r "$BATT/charge_behaviour" ] && [ -r "$AC" ]; then
                online=$(cat "$AC" 2>/dev/null || echo 0)
                capacity=$(cat "$BATT/capacity" 2>/dev/null || echo 0)
                end=$(cat "$BATT/charge_control_end_threshold" 2>/dev/null || echo 100)
                beh=$(cat "$BATT/charge_behaviour" 2>/dev/null || echo)
                mode="auto"
                [ -r "$MODE_FILE" ] && mode=$(cat "$MODE_FILE" 2>/dev/null || echo auto)
                want="auto"
                case "$mode" in
                  ac)
                    if [ "$online" = "1" ]; then want="inhibit-charge"; else want="auto"; fi
                    ;;
                  battery)
                    if [ "$online" = "1" ] && [ "$capacity" -gt 10 ]; then
                      want="force-discharge"
                    else
                      # Safety release at <=10% or when unplugged
                      [ "$online" = "1" ] && [ "$capacity" -le 10 ] && printf 'auto\n' > "$MODE_FILE" 2>/dev/null || true
                      want="auto"
                    fi
                    ;;
                  *)
                    # Auto: switch to power brick ONLY once charge is at/above the limit
                    if [ "$online" = "1" ] && [ -n "$end" ] && [ "$end" -lt 100 ] && [ "$capacity" -ge "$end" ]; then
                      want="inhibit-charge"
                    else
                      want="auto"
                    fi
                    ;;
                esac
                case "$beh" in
                  *"[$want]"*) ;;
                  *) echo "$want" > "$BATT/charge_behaviour" 2>/dev/null || true ;;
                esac
              fi
              sleep 60
            done
          '';
        };
      };
    })
    (lib.mkIf cfg.wifiPowerSave {
      boot.kernelParams = [ "brcmfmac.awdl=0" ];
      networking.networkmanager.wifi.powersave = true;
    })
    (lib.mkIf cfg.usbAutosuspend {
      services.udev.extraRules = ''
        ACTION=="add", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", TEST=="power/control", RUN+="${usbAutosuspend} %S%p"
      '';
    })
    (lib.mkIf cfg.disableBluetoothWakeup {
      # BCM4388 Wi-Fi (01:00.0) and BT (01:00.1) share the SMC wifibt wake line (MBSW 0x20).
      # Disable PCIe wakeup on both, clear BlueZ WakeAllowed on audio headsets (e.g. WH-1000XM5
      # exposes a HID sensor hub that BlueZ marks WakeAllowed=yes), and cleanly disconnect BT
      # audio right before deep sleep (reconnecting on wake once the lid is open).
      aurora.systemFixes.wakeForNetwork = lib.mkDefault "never";
      services.udev.extraRules = ''
        ACTION=="add", SUBSYSTEM=="pci", KERNEL=="0000:01:00.0", ATTR{power/wakeup}="disabled"
        ACTION=="add", SUBSYSTEM=="pci", KERNEL=="0000:01:00.1", ATTR{power/wakeup}="disabled"
        ACTION=="add|change", SUBSYSTEM=="bluetooth", KERNEL=="hci0", RUN+="${pkgs.bash}/bin/sh -c 'echo disabled > /sys/bus/pci/devices/0000:01:00.1/power/wakeup 2>/dev/null || true'"
      '';
      systemd.tmpfiles.rules = [
        "w /sys/bus/pci/devices/0000:01:00.0/power/wakeup - - - - disabled"
        "w /sys/bus/pci/devices/0000:01:00.1/power/wakeup - - - - disabled"
      ];
      powerManagement.powerDownCommands = ''
        echo disabled > /sys/bus/pci/devices/0000:01:00.0/power/wakeup 2>/dev/null || true
        echo disabled > /sys/bus/pci/devices/0000:01:00.1/power/wakeup 2>/dev/null || true
        rm -f /run/aurora-bt-sleep-audio
        for mac in $(${pkgs.bluez}/bin/bluetoothctl devices Connected 2>/dev/null | ${pkgs.gawk}/bin/awk '/^Device / {print $2}'); do
          info=$(${pkgs.bluez}/bin/bluetoothctl info "$mac" 2>/dev/null || true)
          if echo "$info" | ${pkgs.gnugrep}/bin/grep -qE 'Icon: audio-(headset|headphones)'; then
            dev_path="/org/bluez/hci0/dev_''${mac//:/_}"
            ${pkgs.systemd}/bin/busctl set-property org.bluez "$dev_path" org.bluez.Device1 WakeAllowed b false 2>/dev/null || true
            echo "$mac" >> /run/aurora-bt-sleep-audio
            ${pkgs.bluez}/bin/bluetoothctl disconnect "$mac" >/dev/null 2>&1 || true
          fi
        done
        if [ -s /run/aurora-bt-sleep-audio ]; then
          sleep 0.3
        fi
      '';
      powerManagement.resumeCommands = ''
        if [ -s /run/aurora-bt-sleep-audio ]; then
          ${pkgs.systemd}/bin/systemd-run --no-block --unit=aurora-bt-audio-reconnect ${pkgs.bash}/bin/bash -c '
            sleep 3
            if ${pkgs.systemd}/bin/busctl get-property org.freedesktop.UPower /org/freedesktop/UPower org.freedesktop.UPower LidIsClosed 2>/dev/null | ${pkgs.gnugrep}/bin/grep -q true; then
              exit 0
            fi
            while read -r mac; do
              [ -n "$mac" ] && ${pkgs.bluez}/bin/bluetoothctl connect "$mac" >/dev/null 2>&1 || true
            done < /run/aurora-bt-sleep-audio
            rm -f /run/aurora-bt-sleep-audio
          ' >/dev/null 2>&1 || true
        fi
      '';
    })
    (lib.mkIf cfg.pinWorkqueuesToEcores {
      # On J614s M4 Pro, E-cores (cpu_capacity 383) are CPUs 1-4 (CPU 0 is a P-core).
      # Pairs with PR #7638 (apple-aic IRQ affinity intersection) to keep threaded IRQs off P-cores.
      boot.kernelParams = [ "irqaffinity=1-4" ];
      systemd.services.aurora-ecore-workqueues = {
        description = "Pin unbound kernel workqueues to Apple Silicon E-cores";
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = pkgs.writeShellScript "aurora-ecore-workqueues" ''
            set -euo pipefail
            min_cap=""
            for f in /sys/devices/system/cpu/cpu[0-9]*/cpu_capacity; do
              [ -r "$f" ] || continue
              cap=$(cat "$f" 2>/dev/null || true)
              [ -n "$cap" ] || continue
              if [ -z "$min_cap" ] || [ "$cap" -lt "$min_cap" ]; then
                min_cap="$cap"
              fi
            done
            [ -n "$min_cap" ] || exit 0
            mask=0
            for d in /sys/devices/system/cpu/cpu[0-9]*; do
              [ -r "$d/cpu_capacity" ] || continue
              cap=$(cat "$d/cpu_capacity" 2>/dev/null || true)
              if [ "$cap" = "$min_cap" ]; then
                cpu=''${d##*/cpu}
                mask=$((mask | (1 << cpu)))
              fi
            done
            [ "$mask" -gt 0 ] || exit 0
            hex=$(printf '%x' "$mask")
            for target in /sys/devices/virtual/workqueue/cpumask /sys/devices/virtual/workqueue/writeback/cpumask; do
              [ -w "$target" ] && printf '%s\n' "$hex" > "$target" 2>/dev/null || true
            done
          '';
        };
      };
    })
    (lib.mkIf cfg.focusEcoreSteering {
      environment.systemPackages = [ auroraFocus ];

      # Ensure systemd delegates cpu.weight / cpu.uclamp.max on user app/dbus units.
      systemd.user.units = {
        "app-.scope" = {
          overrideStrategy = "asDropin";
          text = ''
            [Scope]
            CPUWeight=100
          '';
        };
        "app-.service" = {
          overrideStrategy = "asDropin";
          text = ''
            [Service]
            CPUWeight=100
          '';
        };
        "dbus-.scope" = {
          overrideStrategy = "asDropin";
          text = ''
            [Scope]
            CPUWeight=100
          '';
        };
        "dbus-.service" = {
          overrideStrategy = "asDropin";
          text = ''
            [Service]
            CPUWeight=100
          '';
        };
      };

      systemd.user.services.aurora-focus = {
        description = "Keep off-screen desktop apps on Apple Silicon efficiency cores";
        partOf = [ "graphical-session.target" ];
        after = [ "graphical-session.target" ];
        wantedBy = [ "graphical-session.target" ];
        serviceConfig = {
          ExecStart = "${auroraFocus}/bin/aurora-focus run";
          ExecStopPost = "${auroraFocus}/bin/aurora-focus reset";
          Restart = "always";
          RestartSec = 2;
          TimeoutStopSec = 5;
          Slice = "session.slice";
          NoNewPrivileges = true;
        };
      };
    })
    (lib.mkIf cfg.s2idleWorkaround {
      boot.kernelParams = [ "mem_sleep_default=s2idle" ];
      systemd.tmpfiles.rules = [
        "w /sys/power/mem_sleep - - - - s2idle"
      ];
    })
    (lib.mkIf (!cfg.s2idleWorkaround) {
      boot.kernelParams = [ "mem_sleep_default=deep" ];
      systemd.tmpfiles.rules = [
        "w /sys/power/mem_sleep - - - - deep"
      ];
    })
  ];
}
