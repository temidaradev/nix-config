#!/usr/bin/env python3
"""Reassign the thumb trigger of a Razer Basilisk V3 X HyperSpeed (1532:00b9).

The mouse handles that trigger itself (by default it is the Hypershift key, which
switches the other buttons to a second layer) and never tells the computer. This stores F13 on it in the mouse's own memory, so it
survives replugging and works on any computer.

    basilisk-thumb show       what the trigger does now
    basilisk-thumb set        back up, ask, store F13, read it back
    basilisk-thumb restore    put the backed-up action back

Message format: OpenRazer (90-byte feature report) and geezmolycos/razerqdhid
(commands 0x028c read, 0x020c write: profile, button, layer, type, length, data).
"""
import fcntl
import glob
import json
import os
import pwd
import sys
import time

VENDOR_PRODUCT = "00001532:000000B9"
TRANSACTION = 0x1F
PROFILE, LAYER = 1, 0
CANDIDATES = (0x39, 0x0F)            # the trigger here, and on the larger Basilisk V3
F13 = bytes([0x02, 0x02, 0x00, 0x68, 0, 0, 0])   # keyboard, 2 bytes: no modifier, F13
FACTORY = {0x06: "DPI / sensitivity clutch", 0x0C: "Hypershift key"}   # what a trigger does by default
OK, BUSY = 0x02, 0x01
STATUS = {0: "no answer", 1: "busy", 3: "failed", 4: "mouse asleep or off", 5: "not supported"}


def ioc(number, size=91):            # HIDIOCSFEATURE / HIDIOCGFEATURE
    return (3 << 30) | (size << 16) | (ord("H") << 8) | number


def find():
    for node in sorted(glob.glob("/sys/class/hidraw/hidraw*")):
        with open(node + "/device/uevent") as f:
            info = f.read()
        if VENDOR_PRODUCT in info and "/input0\n" in info + "\n":
            return "/dev/" + os.path.basename(node)
    sys.exit("No Basilisk V3 X HyperSpeed receiver found.")


def ask(fd, command, args, resend=True):
    body = bytearray(90)
    body[1] = TRANSACTION
    body[5], body[6], body[7] = 0x0A, command >> 8, command & 0xFF
    body[8:8 + len(args)] = args
    for b in body[2:88]:
        body[88] ^= b
    status = 0
    fcntl.ioctl(fd, ioc(0x06), b"\0" + bytes(body))
    for _ in range(12):
        time.sleep(0.06)
        reply = bytearray(91)
        fcntl.ioctl(fd, ioc(0x07), reply)
        status = reply[1]
        # skip leftovers that answer some other request
        if status == OK and reply[7] == command >> 8 and reply[8] == command & 0xFF:
            return bytes(reply[9:19])
        if status not in (OK, BUSY, 0):
            break
    raise OSError(STATUS.get(status, f"status {status}"))


def read(fd, button):
    r = ask(fd, 0x028C, bytes([PROFILE, button, LAYER]))
    if r[1] != button:
        raise OSError("answered for another button")
    return r[3:10]


def describe(a):
    if a == F13:
        return "F13"
    if a[0] in FACTORY:
        return FACTORY[a[0]]
    return {0: "disabled", 1: "mouse button", 2: "keyboard key"}.get(a[0], f"type {a[0]:#04x}")


def backup_path():
    home = pwd.getpwnam(os.environ.get("SUDO_USER") or "root").pw_dir
    return os.path.join(home, ".local/state/basilisk-thumb.json")


def write(fd, button, action):
    # A write is sent once and then checked by reading, never blindly repeated.
    ask(fd, 0x020C, bytes([PROFILE, button, LAYER]) + action)
    time.sleep(0.15)
    now = read(fd, button)
    if now != action:
        sys.exit(f"The mouse kept {now.hex(' ')} instead of {action.hex(' ')}.")


def main():
    verb = sys.argv[1] if len(sys.argv) == 2 else ""
    if verb not in ("show", "set", "restore"):
        sys.exit(__doc__)
    fd = os.open(find(), os.O_RDWR)
    path = backup_path()

    if verb == "restore":
        with open(path) as f:
            saved = json.load(f)
        write(fd, saved["button"], bytes.fromhex(saved["action"]))
        print("Restored:", describe(bytes.fromhex(saved["action"])))
        return

    found = {}
    for button in CANDIDATES:
        try:
            found[button] = read(fd, button)
            print(f"button {button:#04x}: {found[button].hex(' ')}  ({describe(found[button])})")
        except OSError as e:
            print(f"button {button:#04x}: {e}")
    if verb == "show":
        return
    if F13 in found.values():
        print("The trigger already sends F13. Nothing to do.")
        return
    trigger = [b for b, a in found.items() if a[0] in FACTORY]
    if len(trigger) != 1:
        sys.exit("Could not tell which button is the trigger. Nothing was changed.")
    button = trigger[0]
    if input(f"Store F13 on button {button:#04x} in the mouse's memory? [y/N] ").strip().lower() != "y":
        sys.exit("Nothing was changed.")
    if not os.path.exists(path):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as f:
            json.dump({"button": button, "action": found[button].hex()}, f)
        os.chmod(path, 0o644)
    write(fd, button, F13)
    print("Done. The trigger now sends F13. Old action saved in", path)


main()
