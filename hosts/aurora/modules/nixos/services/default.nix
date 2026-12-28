{ config, pkgs, ... }:
let
  macos-bt-sync = pkgs.writers.writePython3Bin "macos-bt-sync" {
    flakeIgnore = [ "E501" "E302" "E305" "W503" ];
  } ''
    import configparser
    import os
    import plistlib
    import subprocess
    import sys
    from pathlib import Path

    MACOS_EXPORT_CMD = r"""sudo bash -c '
    python3 - << "PY"
    import json, plistlib, subprocess, sys

    def run(cmd):
        return subprocess.check_output(cmd, stderr=subprocess.DEVNULL)

    out = {"classic": {}, "le": {}, "names": {}}
    # 1) Modern macOS (Sonoma/Sequoia/Tahoe): System Keychain "MobileBluetooth"
    try:
        raw_hex = run(["security", "find-generic-password", "-ga", "MobileBluetooth", "-w"]).strip()
        raw = bytes.fromhex(raw_hex.decode()) if all(c in b"0123456789abcdefABCDEF" for c in raw_hex) else raw_hex
        pl = plistlib.loads(raw)
        # Recursively find classic LinkKeys and LE keys
        def walk(obj):
            if isinstance(obj, dict):
                for k, v in obj.items():
                    kl = str(k).lower()
                    if isinstance(v, bytes) and len(v) == 16 and len(str(k).replace("-", ":").split(":")) == 6:
                        out["classic"][str(k).replace("-", ":").upper()] = v.hex().upper()
                    elif isinstance(v, dict):
                        # Device dict keyed by MAC address
                        mac = str(k).replace("-", ":").upper()
                        if len(mac.split(":")) == 6 and all(len(p) == 2 for p in mac.split(":")):
                            if "LinkKey" in v and isinstance(v["LinkKey"], bytes):
                                out["classic"][mac] = v["LinkKey"].hex().upper()
                            if "LTK" in v and isinstance(v["LTK"], bytes):
                                le = {"LTK": v["LTK"].hex().upper()}
                                if "IRK" in v and isinstance(v["IRK"], bytes):
                                    le["IRK"] = v["IRK"].hex().upper()
                                if "EDIV" in v:
                                    le["EDiv"] = int(v["EDIV"])
                                if "RAND" in v and isinstance(v["RAND"], bytes):
                                    le["Rand"] = int.from_bytes(v["RAND"], "little")
                                out["le"][mac] = le
                        walk(v)
            elif isinstance(obj, list):
                for item in obj:
                    walk(item)
        walk(pl)
    except Exception as e:
        print(f"note: MobileBluetooth keychain read skipped ({e})", file=sys.stderr)

    # 2) Fallback: /var/root/Library/Preferences/com.apple.bluetoothd.plist
    try:
        with open("/var/root/Library/Preferences/com.apple.bluetoothd.plist", "rb") as f:
            btd = plistlib.load(f)
        for adapter, devs in btd.get("LinkKeys", {}).items():
            if isinstance(devs, dict):
                for mac, key in devs.items():
                    if isinstance(key, bytes) and len(key) == 16:
                        out["classic"].setdefault(mac.replace("-", ":").upper(), key.hex().upper())
    except Exception:
        pass

    # 3) Friendly device names from com.apple.Bluetooth.plist
    try:
        with open("/Library/Preferences/com.apple.Bluetooth.plist", "rb") as f:
            bt = plistlib.load(f)
        for mac, info in bt.get("DeviceCache", {}).items():
            if isinstance(info, dict) and "Name" in info:
                out["names"][mac.replace("-", ":").upper()] = str(info["Name"])
    except Exception:
        pass

    with open("/tmp/macos-bt-keys.json", "w") as f:
        json.dump(out, f, indent=2)
    print(f"Exported {len(out[\"classic\"])} classic + {len(out[\"le\"])} LE keys to /tmp/macos-bt-keys.json")
    PY
    '"""

    def rev_hex(h: str) -> str:
        b = bytes.fromhex(h)
        return bytes(reversed(b)).hex().upper()

    def find_adapter() -> Path:
        root = Path("/var/lib/bluetooth")
        adapters = sorted([p for p in root.iterdir() if p.is_dir() and len(p.name.split(":")) == 6])
        if not adapters:
            raise SystemExit("No Bluetooth adapter directory found under /var/lib/bluetooth")
        return adapters[0]

    def cmd_list():
        adapter = find_adapter()
        print(f"Adapter: {adapter.name}")
        for d in sorted(adapter.iterdir()):
            info = d / "info"
            if not info.is_file():
                continue
            cp = configparser.ConfigParser(interpolation=None)
            cp.optionxform = str
            cp.read(info)
            name = cp.get("General", "Name", fallback=d.name)
            has_lk = cp.has_option("LinkKey", "Key")
            has_ltk = cp.has_option("LongTermKey", "Key")
            trusted = cp.get("General", "Trusted", fallback="false")
            print(f"  {d.name}  {name:<32}  classic={has_lk}  le={has_ltk}  trusted={trusted}")

    def cmd_import(path: str, only_dev: str | None, no_reverse: bool):
        import json

        if os.geteuid() != 0:
            raise SystemExit("Run with sudo: sudo macos-bt-sync import <file>")
        adapter = find_adapter()
        raw_bytes = Path(path).read_bytes()
        data = {"classic": {}, "le": {}, "names": {}}
        if raw_bytes.lstrip().startswith(b"{"):
            data = json.loads(raw_bytes.decode())
        else:
            pl = plistlib.loads(raw_bytes)
            for _a, devs in pl.get("LinkKeys", {}).items():
                if isinstance(devs, dict):
                    for mac, key in devs.items():
                        if isinstance(key, bytes) and len(key) == 16:
                            data["classic"][mac.replace("-", ":").upper()] = key.hex().upper()

        want = only_dev.replace("-", ":").upper() if only_dev else None
        names = data.get("names", {})
        updated = 0

        for mac, key_hex in data.get("classic", {}).items():
            mac = mac.replace("-", ":").upper()
            name = names.get(mac, "")
            if want and want != mac and want not in name.upper():
                continue
            dev_dir = adapter / mac
            dev_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
            info = dev_dir / "info"
            cp = configparser.ConfigParser(interpolation=None)
            cp.optionxform = str
            if info.is_file():
                cp.read(info)
            if not cp.has_section("General"):
                cp.add_section("General")
            if name and not cp.has_option("General", "Name"):
                cp.set("General", "Name", name)
            cp.set("General", "Trusted", "true")
            if not cp.has_section("LinkKey"):
                cp.add_section("LinkKey")
            bluez_key = key_hex.upper() if no_reverse else rev_hex(key_hex)
            cp.set("LinkKey", "Key", bluez_key)
            cp.set("LinkKey", "Type", cp.get("LinkKey", "Type", fallback="4"))
            cp.set("LinkKey", "PINLength", cp.get("LinkKey", "PINLength", fallback="0"))
            with info.open("w") as f:
                cp.write(f, space_around_delimiters=False)
            os.chmod(info, 0o600)
            print(f"Synced classic LinkKey for {mac} ({name or 'unnamed'})")
            updated += 1

        for mac, le in data.get("le", {}).items():
            mac = mac.replace("-", ":").upper()
            name = names.get(mac, "")
            if want and want != mac and want not in name.upper():
                continue
            dev_dir = adapter / mac
            dev_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
            info = dev_dir / "info"
            cp = configparser.ConfigParser(interpolation=None)
            cp.optionxform = str
            if info.is_file():
                cp.read(info)
            if not cp.has_section("General"):
                cp.add_section("General")
            if name and not cp.has_option("General", "Name"):
                cp.set("General", "Name", name)
            cp.set("General", "Trusted", "true")
            if "LTK" in le:
                if not cp.has_section("LongTermKey"):
                    cp.add_section("LongTermKey")
                cp.set("LongTermKey", "Key", le["LTK"].upper())
                cp.set("LongTermKey", "Authenticated", "0")
                cp.set("LongTermKey", "EncSize", "16")
                cp.set("LongTermKey", "EDiv", str(le.get("EDiv", 0)))
                cp.set("LongTermKey", "Rand", str(le.get("Rand", 0)))
            if "IRK" in le:
                if not cp.has_section("IdentityResolvingKey"):
                    cp.add_section("IdentityResolvingKey")
                cp.set("IdentityResolvingKey", "Key", le["IRK"].upper())
            with info.open("w") as f:
                cp.write(f, space_around_delimiters=False)
            os.chmod(info, 0o600)
            print(f"Synced LE keys for {mac} ({name or 'unnamed'})")
            updated += 1

        if updated:
            subprocess.run(["systemctl", "restart", "bluetooth.service"], check=True)
            print(f"Restarted bluetooth.service ({updated} device(s) synced).")
        else:
            print("No matching keys found in export file.")

    args = sys.argv[1:]
    if not args or args[0] in ("-h", "--help"):
        print("Usage:")
        print("  macos-bt-sync macos-cmd                             Print export command to run on macOS")
        print("  sudo macos-bt-sync list                             List current BlueZ paired keys on NixOS")
        print("  sudo macos-bt-sync import <file> [--device MAC|NAME] [--no-reverse]")
        sys.exit(0)
    if args[0] == "macos-cmd":
        print(MACOS_EXPORT_CMD)
    elif args[0] == "list":
        cmd_list()
    elif args[0] == "import" and len(args) >= 2:
        only = None
        no_rev = "--no-reverse" in args
        if "--device" in args:
            i = args.index("--device")
            only = args[i + 1] if i + 1 < len(args) else None
        cmd_import(args[1], only, no_rev)
    else:
        raise SystemExit("Invalid arguments. Run `macos-bt-sync --help`.")
  '';
in
{
  imports = [
    ./mx-master.nix
    ./mic-beamforming.nix
    ./truetone.nix
    ./airdrop-awdl.nix
    ./airpods-spatial.nix
    ./media-hwaccel.nix
    ./quest.nix
  ];

  services.usbmuxd.enable = true;
  services.tailscale.enable = true;
  networking.firewall.allowedUDPPorts = [ config.services.tailscale.port ];
  environment.systemPackages = [ macos-bt-sync ];

  # Enable BlueZ Battery1 reporting, LE Audio/LC3, faster reconnects, multipoint,
  # Apple Vendor ID (0x004C) so AirPods expose full Apple AAP features, and
  # JustWorksRepairing for smooth iPhone/iPad <-> Linux handoff.
  hardware.bluetooth.settings.General = {
    DeviceID = "bluetooth:004C:0000:0000";
    Experimental = true;
    FastConnectable = true;
    JustWorksRepairing = "always";
    MultiProfile = "multiple";
  };

  # Always keep a BlueZ pairing/authorization agent active in Hyprland so A2DP/AVCTP
  # audio profiles are never rejected with "Authentication attempt without agent".
  systemd.user.services.bluez-agent = {
    description = "BlueZ Bluetooth pairing and profile authorization agent";
    wantedBy = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    serviceConfig = {
      ExecStart = "${pkgs.bluez-tools}/bin/bt-agent --capability=NoInputNoOutput";
      Restart = "on-failure";
      RestartSec = 3;
    };
  };

  # Bridge AirPods/headphone AVRCP stem/media controls (play/pause/next/prev) to MPRIS
  # (upstream bluez already supplies mpris-proxy.service with ExecStart).
  systemd.user.services.mpris-proxy = {
    wantedBy = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    serviceConfig = {
      Restart = "on-failure";
      RestartSec = 3;
    };
  };

  # Keep XM5/AirPods/CMF Buds on LDAC/SBC-XQ/AAC instead of dropping to muffled HFP when
  # apps probe a mic (the MacBook's 3-mic beamforming array handles voice cleanly).
  # Note: fdk-aac bitratemode=0 (CBR) sounds distorted on AirPods; VBR mode 5 gives clean
  # high-bitrate AAC, and SBC-XQ (551 kbps) is also available as an alternative profile.
  # For LDAC over 2.4 GHz Wi-Fi coexistence on BCM4388: negotiate native 48 kHz + ABR
  # ("auto") so LDAC can step down to 330 kbps under congestion, and disable tx-timestamping
  # which stalls on BCM4388's batched/missing HCI completion reports.
  # CMF Buds Pro 2's AVRCP hardware volume echoes back after >300 ms and snaps back rapid
  # volume steps, so disable hw-volume for them and let PipeWire scale in software.
  # Allow PipeWire clock switching up to 384 kHz for USB Hi-Res DACs (e.g. FiiO Q3)
  # and 44.1/48/88.2/96 kHz for the MacBook headphone jack.
  services.pipewire.extraConfig.pipewire."50-hires-rates" = {
    "context.properties" = {
      "default.clock.allowed-rates" = [ 44100 48000 88200 96000 176400 192000 352800 384000 ];
    };
  };

  services.pipewire.wireplumber.extraConfig."51-bluez-quality" = {
    "wireplumber.settings" = {
      "bluetooth.autoswitch-to-headset-profile" = false;
    };
    "monitor.bluez.properties" = {
      "bluez5.enable-sbc-xq" = true;
      "bluez5.enable-hw-volume" = true;
      "bluez5.default.rate" = 48000;
      "bluez5.a2dp.aac.bitratemode" = 5;
      "bluez5.a2dp.ldac.quality" = "auto";
      "bluez5.features.adapter" = "[ { no-features = [ msbc-alt1-rtl, tx-timestamping ] } ]";
    };
    "monitor.bluez.rules" = [
      {
        matches = [
          { "device.name" = "bluez_card.3C_B0_ED_ED_35_26"; }
        ];
        actions = {
          update-props = {
            "bluez5.hw-volume" = [ ];
          };
        };
      }
    ];
  };
}
