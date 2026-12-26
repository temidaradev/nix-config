# Meta Quest 2 integration:
# - WiVRn + WayVR: wireless or USB-C OpenXR VR with floating curved Linux Wayland screens
# - Sunshine: low-latency desktop/monitor streaming to Moonlight on Quest 2 (VA-API / KMS)
# - ADB + scrcpy + `quest` helper CLI: sideloading, 120 Hz/res tuning, 1-eye 16:9 mirroring
# Both WiVRn and Sunshine have autoStart = false so they draw zero power when unused.
{ aurora, pkgs, ... }:
let
  # Use nixpkgs's binary-cached wayvr so it doesn't trigger a local Rust rebuild
  # when aurora overlays mesa/wlroots.
  wayvrPkg = aurora.inputs.nixpkgs.legacyPackages.${pkgs.stdenv.hostPlatform.system}.wayvr;

  questDisplay = pkgs.writeShellApplication {
    name = "quest-display";
    runtimeInputs = with pkgs; [
      coreutils
      hyprland
      jq
    ];
    text = ''
      set -euo pipefail
      mode="''${1:-3440x1440@72}"
      scale="''${2:-1.25}"

      if [ "$mode" = "off" ]; then
        hyprctl eval 'hl.monitor({ output = "HDMI-A-1", disabled = false, mode = "highrr", position = "0x0", scale = "1", vrr = 0 })' >/dev/null 2>&1 || true
        sleep 0.2
        hyprctl eval 'hl.monitor({ output = "eDP-1", disabled = true })' >/dev/null 2>&1 || true
        hyprctl output remove QUEST-1 >/dev/null 2>&1 || true
        exit 0
      fi

      hyprctl output remove QUEST-1 >/dev/null 2>&1 || true
      hyprctl output create headless QUEST-1 >/dev/null
      sleep 0.2
      hyprctl eval "hl.monitor({ output = \"QUEST-1\", mode = \"$mode\", position = \"0x0\", scale = \"$scale\" })" >/dev/null
      sleep 0.2
      # Verify QUEST-1 exists before disabling physical displays so we never leave 0 monitors
      if hyprctl monitors -j | jq -e '.[] | select(.name == "QUEST-1")' >/dev/null 2>&1; then
        hyprctl eval 'hl.monitor({ output = "HDMI-A-1", disabled = true })' >/dev/null 2>&1 || true
        hyprctl eval 'hl.monitor({ output = "eDP-1", disabled = true })' >/dev/null 2>&1 || true
      fi
    '';
  };
  quest = pkgs.writeShellApplication {
    name = "quest";
    runtimeInputs = with pkgs; [
      android-tools
      coreutils
      curl
      gawk
      gnugrep
      hyprland
      iproute2
      jq
      procps
      scrcpy
      systemd
      wayvrPkg
      wivrn
    ];
    text = ''
      set -euo pipefail

      lan_ip() {
        local ip_addr dev
        ip_addr=$(ip -4 route show table main default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src") {print $(i+1); exit}}' || true)
        if [ -z "$ip_addr" ]; then
          dev=$(ip -4 route show table main default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev") {print $(i+1); exit}}' || true)
          if [ -n "$dev" ]; then
            ip_addr=$(ip -4 -br addr show dev "$dev" 2>/dev/null | awk '{split($3, a, "/"); print a[1]; exit}' || true)
          fi
        fi
        if [ -n "$ip_addr" ]; then
          echo "$ip_addr"
        else
          ip -4 -br addr 2>/dev/null | awk '$1 !~ /^(lo|tailscale)/ && $2 == "UP" {split($3, a, "/"); print a[1]; exit}' || true
        fi
      }

      has_adb_device() {
        adb devices 2>/dev/null | awk 'NR>1 && $2=="device" {found=1} END{exit !found}'
      }

      usage() {
        cat <<'EOF'
Usage: quest <command> [args...]

Commands:
  status                    Show Quest ADB state, LAN IP, WiVRn and Sunshine status
  vr [--usb]                Start WiVRn (+ adb reverse if plugged in) with WayVR floating screens
  vr-stop                   Stop WiVRn and WayVR
  screens <N>               Create N extra 2560x1440@72 virtual Hyprland monitors for VR (0 removes them)
  stream [--virtual]        Start Sunshine for Moonlight (--virtual adds a 2560x1440@90 headless display)
  stream-stop               Stop Sunshine and remove any virtual Quest display
  mirror [--full] [--fps N] Mirror Quest 2 right eye (cropped 16:9) + audio into Hyprland via scrcpy
  wireless                  Switch USB ADB to wireless TCP/IP (port 5555) so you can unplug USB-C
  sideload <file.apk>       Install an APK onto Quest 2 over ADB
  fetch-apks                Download latest official WiVRn & Moonlight Android APKs to ~/Downloads/quest-apks
  tune [hz] [scale]         Set Quest 2 refresh rate (72/90/120, default 90) & render scale (e.g. 1.0/1.25/1.5)
EOF
      }

      cmd="''${1:-help}"
      shift || true

      case "$cmd" in
        status)
          echo "LAN IP:    $(lan_ip || echo unknown)"
          echo "WiVRn:     $(systemctl --user is-active wivrn.service 2>/dev/null || true)"
          echo "Sunshine:  $(systemctl --user is-active sunshine.service 2>/dev/null || true)"
          echo "ADB:"
          adb devices -l 2>/dev/null || true
          ;;

        vr)
          usb_mode=0
          if [ "''${1:-}" = "--usb" ]; then
            usb_mode=1
          fi
          systemctl --user start wivrn.service
          host_ip=$(lan_ip || true)
          if [ "$usb_mode" -eq 1 ]; then
            if ! has_adb_device; then
              echo "No Quest 2 connected over USB-C for --usb mode." >&2
              exit 1
            fi
            echo "USB mode: forwarding TCP 9757 & launching WiVRn over USB-C..."
            adb reverse tcp:9757 tcp:9757 || true
            pin=$(wivrnctl pair 2>/dev/null | awk '/PIN:/ {print $2}' || true)
            adb shell am force-stop org.meumeu.wivrn.github 2>/dev/null || true
            sleep 0.3
            if [ -n "$pin" ]; then
              adb shell am start -a android.intent.action.VIEW -d "wivrn+tcp://''${pin}@127.0.0.1:9757" org.meumeu.wivrn.github >/dev/null
            else
              adb shell am start -a android.intent.action.VIEW -d "wivrn+tcp://127.0.0.1:9757" org.meumeu.wivrn.github >/dev/null
            fi
            echo "WiVRn launched over USB-C."
          else
            if has_adb_device && [ -n "$host_ip" ]; then
              echo "Launching WiVRn on Quest 2 over LAN ($host_ip:9757 — you can unplug USB-C once connected)..."
              adb shell am force-stop org.meumeu.wivrn.github 2>/dev/null || true
              sleep 0.3
              adb shell am start -a android.intent.action.VIEW -d "wivrn://''${host_ip}:9757" org.meumeu.wivrn.github >/dev/null
            else
              echo "WiVRn started (WayVR floating screens auto-launch on connect)."
              echo "Open WiVRn on Quest 2 and connect to aurora ($host_ip:9757)."
            fi
          fi
          ;;

        vr-stop)
          pkill -x wayvr 2>/dev/null || true
          systemctl --user stop wivrn.service || true
          if has_adb_device; then
            adb reverse --remove tcp:9757 2>/dev/null || true
          fi
          echo "WiVRn and WayVR stopped."
          ;;

        screens)
          n="''${1:-1}"
          for m in $(hyprctl monitors -j 2>/dev/null | jq -r '.[] | select(.name | startswith("VR-")) | .name'); do
            hyprctl output remove "$m" >/dev/null 2>&1 || true
          done
          if [ "$n" -gt 0 ]; then
            for i in $(seq 1 "$n"); do
              hyprctl output create headless "VR-$i" >/dev/null
              sleep 0.2
              hyprctl eval "hl.monitor({ output = \"VR-$i\", mode = \"2560x1440@72\", position = \"auto\", scale = \"1.25\" })" >/dev/null 2>&1 || true
            done
            echo "Created $n virtual VR monitor(s) (2560x1440@72, scale 1.25). Reconnect or restart WayVR to pick them up."
          else
            echo "Removed all virtual VR monitors."
          fi
          ;;

        stream)
          mode="3440x1440@72"
          scale="1.25"
          if [ "''${1:-}" = "--dual" ]; then
            mode="3840x1080@72"
            scale="1"
          elif [ "''${1:-}" = "--1080p" ]; then
            mode=""
          fi
          for m in $(hyprctl monitors -j 2>/dev/null | jq -r '.[] | select(.name | startswith("QUEST-")) | .name'); do
            hyprctl output remove "$m" >/dev/null 2>&1 || true
          done
          if [ -n "$mode" ]; then
            hyprctl output create headless QUEST-1 >/dev/null
            sleep 0.3
            hyprctl eval "hl.monitor({ output = \"QUEST-1\", mode = \"$mode\", position = \"auto\", scale = \"$scale\" })" >/dev/null 2>&1 || true
            echo "Created virtual display QUEST-1 ($mode, scale $scale) for Quest 2."
          fi
          systemctl --user restart sunshine.service
          echo "Sunshine started."
          echo "  Web UI (PIN pairing): https://localhost:47990"
          echo "  Moonlight host IP:    $(lan_ip)"
          ;;

        stream-stop)
          systemctl --user stop sunshine.service || true
          ${questDisplay}/bin/quest-display off || true
          echo "Sunshine stopped and physical display restored."
          ;;

        mirror)
          full=0
          fps=60
          while [ $# -gt 0 ]; do
            case "$1" in
              --full) full=1 ;;
              --fps) fps="''${2:-60}"; shift ;;
            esac
            shift || true
          done
          if ! has_adb_device; then
            echo "No Quest 2 found via ADB. Plug in USB-C and accept the USB debugging prompt inside the headset." >&2
            exit 1
          fi
          args=(--window-title "Meta Quest 2" --max-fps "$fps" --video-bit-rate 16M --no-control)
          if [ "$full" -eq 0 ]; then
            # Right-eye 16:9 crop for Quest 2 (3664x1920 stereo feed)
            args+=(--crop 1600:900:2017:510)
          fi
          exec scrcpy "''${args[@]}"
          ;;

        wireless)
          if ! has_adb_device; then
            echo "Connect Quest 2 via USB-C first." >&2
            exit 1
          fi
          qip=$(adb shell ip route | awk '/wlan0/ {for(i=1;i<=NF;i++) if($i=="src") {print $(i+1); exit}}')
          if [ -z "$qip" ]; then
            echo "Could not determine Quest 2 Wi-Fi IP (is Wi-Fi connected on Quest 2?)." >&2
            exit 1
          fi
          adb tcpip 5555
          sleep 1
          adb connect "$qip:5555"
          echo "Wireless ADB connected at $qip:5555 — you can unplug USB-C now."
          ;;

        sideload)
          apk="''${1:-}"
          if [ -z "$apk" ] || [ ! -f "$apk" ]; then
            echo "Usage: quest sideload <path/to/app.apk>" >&2
            exit 1
          fi
          adb install -r "$apk"
          ;;

        fetch-apks)
          dir="$HOME/Downloads/quest-apks"
          mkdir -p "$dir"
          echo "Fetching latest WiVRn Quest APK..."
          wivrn_url=$(curl -fsSL https://api.github.com/repos/WiVRn/WiVRn/releases/latest \
            | jq -r '.assets[] | select(.name | test("WiVRn-release\\.apk$|standard-release\\.apk$|quest.*\\.apk$"; "i")) | .browser_download_url' | head -n 1)
          if [ -n "$wivrn_url" ]; then
            wivrn_out="$dir/$(basename "$wivrn_url")"
            curl -fL "$wivrn_url" -o "$wivrn_out"
            echo "Saved: $wivrn_out"
          else
            echo "Could not locate WiVRn APK asset automatically (check https://github.com/WiVRn/WiVRn/releases)."
          fi
          echo "Fetching latest Moonlight Android APK..."
          moon_url=$(curl -fsSL https://api.github.com/repos/moonlight-stream/moonlight-android/releases/latest \
            | jq -r '.assets[] | select(.name | test("\\.apk$"; "i")) | .browser_download_url' | head -n 1)
          if [ -n "$moon_url" ]; then
            moon_out="$dir/$(basename "$moon_url")"
            curl -fL "$moon_url" -o "$moon_out"
            echo "Saved: $moon_out"
          else
            echo "Could not locate Moonlight APK asset automatically."
          fi
          echo "Fetching latest Moonlight-XR (native Quest VR) APK..."
          xr_url=$(curl -fsSL https://api.github.com/repos/Gilleece/moonlight-android-xr/releases/latest \
            | jq -r '.assets[] | select(.name | test("\\.apk$"; "i")) | .browser_download_url' | head -n 1)
          if [ -n "$xr_url" ]; then
            xr_out="$dir/$(basename "$xr_url")"
            curl -fL "$xr_url" -o "$xr_out"
            echo "Saved: $xr_out"
          else
            echo "Could not locate Moonlight-XR APK asset automatically."
          fi
          echo "Sideload with: quest sideload <apk>"
          ;;

        tune)
          hz="''${1:-72}"
          scale="''${2:-1.42}"
          if ! has_adb_device; then
            echo "No Quest 2 connected via ADB." >&2
            exit 1
          fi
          w=$(awk -v s="$scale" 'BEGIN{printf "%d", int(1440*s + 0.5)}')
          h=$(awk -v s="$scale" 'BEGIN{printf "%d", int(1584*s + 0.5)}')
          adb shell setprop debug.oculus.refreshRate "$hz"
          adb shell setprop debug.oculus.textureWidth "$w"
          adb shell setprop debug.oculus.textureHeight "$h"
          adb shell setprop debug.oculus.foveation.level 0
          adb shell setprop debug.oculus.foveation.dynamic 0
          adb shell setprop debug.oculus.cpuLevel 4
          adb shell setprop debug.oculus.gpuLevel 4
          echo "Applied Quest 2 tuning: ''${hz} Hz, per-eye texture ''${w}x''${h} (scale ''${scale}x), foveation off, CPU/GPU lvl 4."
          ;;

        *)
          usage
          ;;
      esac
    '';
  };
in
{
  # mDNS discovery so WiVRn and Sunshine appear automatically on Quest 2.
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    settings.publish = {
      disable-publishing = false;
      disable-user-service-publishing = false;
      publish-addresses = true;
    };
  };

  # OpenXR wireless/USB-C VR streaming to Quest 2 + automatic WayVR floating desktop.
  # WiVRn 26.11 opens 3 concurrent encoder streams (left eye, right eye, alpha);
  # Apple AVE (/dev/video18) caps at 2 concurrent V4L2 encoder sessions (EBUSY on
  # stream 2), so use ultrafast zerolatency x264 on M4 Pro's 10 P-cores.
  services.wivrn = {
    enable = true;
    openFirewall = true;
    autoStart = false;
    highPriority = true;
    config = {
      enable = true;
      json = {
        scale = 1.0;
        bitrate = 100000000;
        encoder = "x264";
        codec = "h264";
        bit-depth = 8;
        application = [ wayvrPkg ];
      };
    };
  };

  # Low-latency desktop/monitor streaming to Moonlight / Moonlight-XR on Quest 2.
  services.sunshine = {
    enable = true;
    autoStart = false;
    capSysAdmin = true;
    openFirewall = true;
    settings = {
      adapter_name = "/dev/dri/renderD128";
      capture = "wlr";
      encoder = "vaapi";
      output_name = 1;
    };
    applications = {
      env = {
        PATH = "$(PATH):$(HOME)/.local/bin";
      };
      apps = [
        {
          name = "Ultrawide Tall (3440x1440)";
          image-path = "desktop.png";
          prep-cmd = [
            {
              do = "${questDisplay}/bin/quest-display 3440x1440@72 1.25";
              undo = "${questDisplay}/bin/quest-display off";
            }
          ];
        }
        {
          name = "Tall Cinema (2560x1440)";
          image-path = "desktop.png";
          prep-cmd = [
            {
              do = "${questDisplay}/bin/quest-display 2560x1440@72 1.25";
              undo = "${questDisplay}/bin/quest-display off";
            }
          ];
        }
        {
          name = "Main Monitor (HDMI-A-1 1080p)";
          image-path = "desktop.png";
          prep-cmd = [
            {
              do = "${questDisplay}/bin/quest-display off";
              undo = "";
            }
          ];
        }
      ];
    };
  };

  # Allow unprivileged ADB/scrcpy access to Meta/Oculus Quest 2 (2833:*),
  # keep USB autosuspend off while the headset is plugged in, and grant
  # WayVR uaccess to /dev/uinput for VR mouse/keyboard input on Hyprland.
  hardware.uinput.enable = true;
  services.udev.extraRules = ''
    SUBSYSTEM=="usb", ATTR{idVendor}=="2833", MODE="0666", TAG+="uaccess", ATTR{power/control}="on"
    KERNEL=="uinput", SUBSYSTEM=="misc", TAG+="uaccess"
  '';

  environment.systemPackages = with pkgs; [
    android-tools
    scrcpy
    wayvrPkg
    xrgears
    quest
    questDisplay
  ];
}
