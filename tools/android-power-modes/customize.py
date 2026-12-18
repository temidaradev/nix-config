#!/usr/bin/env python3
import argparse
import json
import os
from pathlib import Path
import shlex
import subprocess
import time


parser = argparse.ArgumentParser(description="Reversible appearance preset for the tested A059 Evolution X 17 build")
parser.add_argument("--serial", required=True)
actions = parser.add_mutually_exclusive_group(required=True)
actions.add_argument("--apply", action="store_true")
actions.add_argument("--restore", action="store_true")
arguments = parser.parse_args()
adb = Path(os.environ.get("ANDROID_HOME", Path.home() / "Android/Sdk")) / "platform-tools/adb"
state_directory = Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state")) / "evox-power-modes"
state_file = state_directory / "appearance-before.json"


def shell(*parts):
    return subprocess.check_output(
        [str(adb), "-s", arguments.serial, "shell", shlex.join(parts)], text=True
    ).strip()


def read(entry):
    namespace, key = entry.split(":", 1)
    value = shell("settings", "get", namespace, key)
    return None if value == "null" else value


def write(entry, value):
    namespace, key = entry.split(":", 1)
    if value is None:
        shell("settings", "delete", namespace, key)
    elif key == "sysui_qs_tiles":
        shell("cmd", "statusbar", "set-tiles", value)
    else:
        shell("settings", "put", namespace, key, value)


if arguments.restore:
    snapshot = json.loads(state_file.read_text())
    if snapshot["serial"] != arguments.serial:
        raise SystemExit("Backup belongs to a different device.")
    for entry, value in snapshot["settings"].items():
        write(entry, value)
    original_tiles = snapshot["settings"]["secure:sysui_qs_tiles"].split(",")
    shell("cmd", "statusbar", "set-large-tiles", ",".join([
        tile for tile in original_tiles if tile != "custom(dev.temidara.powermodes/.PowerTile)"
    ]))
    print("Appearance restored. Power modes app remains installed.")
else:
    if shell("getprop", "ro.product.model") != "A059" or shell("getprop", "ro.evolution.version") != "17.0":
        raise SystemExit("This preset is only validated for the connected A059 Evolution X 17.0 build.")
    preset = {
        "system:qs_show_volume_slider": "0",
        "system:qs_show_data_usage": "0",
        "system:qs_tile_animation_style": "0",
        "system:network_traffic_autohide": "1",
        "system:lockscreen_show_carrier": "0",
        "system:lockscreen_battery_info": "0",
        "secure:lock_screen_notification_minimalism": "1",
        "secure:lock_screen_custom_clock_face": json.dumps({
            "clockId": "DIGITAL_CLOCK_INFLATE", "axes": []
        }, separators=(",", ":")),
    }
    theme_key = "secure:theme_customization_overlay_packages"
    theme = json.loads(read(theme_key) or "{}")
    theme["android.theme.customization.theme_style"] = "EXPRESSIVE"
    theme["_applied_timestamp"] = int(time.time() * 1000)
    preset[theme_key] = json.dumps(theme, separators=(",", ":"))
    tile_key = "secure:sysui_qs_tiles"
    tile = "custom(dev.temidara.powermodes/.PowerTile)"
    original_tiles = (read(tile_key) or "").split(",")
    first_page = ["wifi", "bt", tile, "flashlight", "cell", "rotation", "dnd", "night"]
    remaining = [entry for entry in original_tiles if entry and entry not in first_page and entry not in ("battery", "wallet")]
    preset[tile_key] = ",".join(first_page + remaining + (["wallet"] if "wallet" in original_tiles else []))
    before = {entry: read(entry) for entry in preset}
    state_directory.mkdir(parents=True, exist_ok=True, mode=0o700)
    if not state_file.exists():
        with os.fdopen(os.open(state_file, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600), "w") as output:
            json.dump({"serial": arguments.serial, "settings": before}, output, indent=2)
    elif json.loads(state_file.read_text())["serial"] != arguments.serial:
        raise SystemExit("Existing backup belongs to a different device.")
    try:
        for entry, value in preset.items():
            write(entry, value)
        shell("cmd", "statusbar", "set-large-tiles", preset[tile_key])
    except Exception:
        for entry, value in before.items():
            write(entry, value)
        raise
    print(f"Appearance applied. Original settings: {state_file}")
