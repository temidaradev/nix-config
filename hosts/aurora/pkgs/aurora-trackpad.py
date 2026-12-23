#!/run/current-system/sw/bin/python3 -I
"""Read and apply Apple Force Touch trackpad click feel (hid_magicmouse).

Commands:
  aurora-trackpad read
  aurora-trackpad set <light|medium|firm> [strength 0..255]
"""

import json
import os
import sys
from pathlib import Path

PARAMS = Path("/sys/module/hid_magicmouse/parameters")
LEVEL_PATH = PARAMS / "haptic_click_level"
STRENGTH_PATH = PARAMS / "haptic_strength"
PRESS_PATH = PARAMS / "haptic_press"
VALID_LEVELS = ("light", "medium", "firm")


def read_text(path: Path, default: str = "") -> str:
    try:
        return path.read_text(encoding="utf-8").strip()
    except OSError:
        return default


def read_state(error: str = "") -> dict:
    present = LEVEL_PATH.is_file() and STRENGTH_PATH.is_file()
    level = read_text(LEVEL_PATH, "medium")
    if level not in VALID_LEVELS:
        level = "medium"
    try:
        strength = int(read_text(STRENGTH_PATH, "0") or "0")
    except ValueError:
        strength = 0
    haptic_press = read_text(PRESS_PATH, "Y").upper() in ("Y", "1", "TRUE")
    return {
        "present": present,
        "level": level,
        "strength": max(0, min(255, strength)),
        "haptic_press": haptic_press,
        "error": error,
    }


def apply_as_root(level: str, strength: int) -> None:
    if PRESS_PATH.is_file() and read_text(PRESS_PATH, "Y").upper() not in ("Y", "1", "TRUE"):
        PRESS_PATH.write_text("Y\n", encoding="utf-8")
    LEVEL_PATH.write_text(f"{level}\n", encoding="utf-8")
    STRENGTH_PATH.write_text(f"{strength}\n", encoding="utf-8")


def main() -> int:
    argv = sys.argv[1:]
    if not argv or argv[0] == "read":
        print(json.dumps(read_state()))
        return 0

    if argv[0] == "set" and len(argv) in (2, 3):
        level = argv[1].strip().lower()
        if level not in VALID_LEVELS:
            print(json.dumps(read_state(f"Invalid level: {level}")))
            return 2
        try:
            strength = int(argv[2]) if len(argv) == 3 else 0
        except ValueError:
            print(json.dumps(read_state("Invalid strength")))
            return 2
        if not 0 <= strength <= 255:
            print(json.dumps(read_state("Strength must be 0..255")))
            return 2

        if not (LEVEL_PATH.is_file() and STRENGTH_PATH.is_file()):
            print(json.dumps(read_state("Trackpad haptics unavailable")))
            return 1

        if os.geteuid() != 0:
            script = str(Path(__file__).resolve())
            os.execv("/run/wrappers/bin/pkexec", ["/run/wrappers/bin/pkexec", script, "set", level, str(strength)])

        try:
            apply_as_root(level, strength)
        except OSError as exc:
            print(json.dumps(read_state(str(exc))))
            return 1

        print(json.dumps(read_state()))
        return 0

    print(json.dumps(read_state("Usage: aurora-trackpad read | set <light|medium|firm> [0..255]")))
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
