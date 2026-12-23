# Zero-idle-overhead on-demand Apple Wireless Direct Link (AWDL) / AirDrop toggle.
#
# Requires aurora-linux PR #7644 (runtime-writable `/sys/module/brcmfmac/parameters/awdl`,
# 0644, gating `BRCMF_VNDR_AWDL_OP_CREATE` dynamically while keeping `OP_DESTROY` allowed).
#
# Power profile:
# - System continues booting with `brcmfmac.awdl=0` (hosts/aurora/battery.nix),
#   incurring zero BCM4388 radio/firmware overhead at idle.
# - No background daemons, Avahi services, or timers are started automatically.
# - `aurora-awdl on|off|toggle|create-vif|destroy-vif|status` switches AWDL on
#   demand without password prompts via a tightly scoped polkit rule for the
#   active local user.
#
# Note on userspace AirDrop tools:
# - Both `opendrop` and `owl` were removed from nixpkgs on 2026-05-24 as
#   unmaintained upstream (`pkgs/top-level/aliases.nix`). Once AWDL (`awdl0`)
#   is toggled on, external AirDrop/AWDL daemons (e.g. a custom owl/opendrop
#   build or future Rust AirDrop client) can attach directly to `awdl0`.
{ pkgs, ... }:
let
  auroraAwdl = pkgs.writers.writePython3Bin "aurora-awdl" {
    flakeIgnore = [ "E501" "E302" "E305" "W503" "E203" ];
  } ''
    import errno
    import json
    import os
    from pathlib import Path
    import socket
    import struct
    import sys
    import time

    PARAM_PATH = Path("/sys/module/brcmfmac/parameters/awdl")
    BSSID_PATH = Path("/sys/module/brcmfmac/parameters/awdl_bssid")
    AWDL_NET = Path("/sys/class/net/awdl0")

    # Kernel UAPI constants (nl80211.h + brcmfmac/vendor.h)
    NETLINK_GENERIC = 16
    NLM_F_REQUEST = 0x01
    NLM_F_ACK = 0x04
    NLMSG_ERROR = 0x02
    GENL_ID_CTRL = 0x10
    CTRL_CMD_GETFAMILY = 3
    CTRL_ATTR_FAMILY_ID = 1
    CTRL_ATTR_FAMILY_NAME = 2

    NL80211_CMD_VENDOR = 103
    NL80211_ATTR_IFINDEX = 3
    NL80211_ATTR_VENDOR_ID = 195
    NL80211_ATTR_VENDOR_SUBCMD = 196
    NL80211_ATTR_VENDOR_DATA = 197

    BROADCOM_OUI = 0x001018
    BRCMF_VNDR_CMDS_AWDL = 2
    BRCMF_VNDR_AWDL_OP_CREATE = 0
    BRCMF_VNDR_AWDL_OP_DESTROY = 1


    def nla(attr_type: int, payload: bytes) -> bytes:
        length = 4 + len(payload)
        pad = (4 - (length % 4)) % 4
        return struct.pack("<HH", length, attr_type) + payload + (b"\x00" * pad)


    def parse_nlas(buf: bytes) -> dict[int, bytes]:
        out: dict[int, bytes] = {}
        pos = 0
        while pos + 4 <= len(buf):
            length, attr_type = struct.unpack_from("<HH", buf, pos)
            if length < 4 or pos + length > len(buf):
                break
            out[attr_type & 0x3FFF] = buf[pos + 4:pos + length]
            pos += (length + 3) & ~3
        return out


    def nl_exchange(sock: socket.socket, msg_type: int, flags: int, payload: bytes) -> bytes:
        seq = int(time.monotonic_ns() & 0xFFFFFFFF)
        hdr = struct.pack("<IHHII", 16 + len(payload), msg_type, flags, seq, 0)
        sock.send(hdr + payload)
        resp = sock.recv(16384)
        if len(resp) < 16:
            raise OSError(errno.EIO, "short netlink reply")
        _rlen, rtype, _rflags, _rseq, _rpid = struct.unpack_from("<IHHII", resp, 0)
        body = resp[16:]
        if rtype == NLMSG_ERROR:
            err = struct.unpack_from("<i", body, 0)[0]
            if err != 0:
                raise OSError(-err, os.strerror(-err))
            return b""
        return body


    def get_nl80211_family(sock: socket.socket) -> int:
        genl = struct.pack("<BBH", CTRL_CMD_GETFAMILY, 1, 0) + nla(CTRL_ATTR_FAMILY_NAME, b"nl80211\x00")
        body = nl_exchange(sock, GENL_ID_CTRL, NLM_F_REQUEST, genl)
        attrs = parse_nlas(body[4:])
        if CTRL_ATTR_FAMILY_ID not in attrs:
            raise OSError(errno.ENOENT, "nl80211 genetlink family not found")
        return struct.unpack("<H", attrs[CTRL_ATTR_FAMILY_ID][:2])[0]


    def find_primary_wifi_iface() -> str | None:
        net = Path("/sys/class/net")
        for p in sorted(net.iterdir()):
            if p.name == "awdl0":
                continue
            if (p / "wireless").exists() or (p / "phy80211").exists():
                driver = (p / "device/driver").resolve().name if (p / "device/driver").exists() else ""
                if driver == "brcmfmac" or p.name.startswith(("wl", "wlan")):
                    return p.name
        return None


    def send_awdl_vendor_op(op: int) -> None:
        iface = find_primary_wifi_iface()
        if not iface:
            raise SystemExit("No brcmfmac Wi-Fi interface found")
        ifindex = socket.if_nametoindex(iface)
        sock = socket.socket(socket.AF_NETLINK, socket.SOCK_RAW, NETLINK_GENERIC)
        try:
            sock.bind((0, 0))
            fam = get_nl80211_family(sock)
            genl = (
                struct.pack("<BBH", NL80211_CMD_VENDOR, 0, 0)
                + nla(NL80211_ATTR_IFINDEX, struct.pack("<I", ifindex))
                + nla(NL80211_ATTR_VENDOR_ID, struct.pack("<I", BROADCOM_OUI))
                + nla(NL80211_ATTR_VENDOR_SUBCMD, struct.pack("<I", BRCMF_VNDR_CMDS_AWDL))
                + nla(NL80211_ATTR_VENDOR_DATA, struct.pack("<I", op))
            )
            nl_exchange(sock, fam, NLM_F_REQUEST | NLM_F_ACK, genl)
        finally:
            sock.close()


    def read_status() -> dict:
        available = PARAM_PATH.is_file()
        enabled = False
        if available:
            try:
                raw = PARAM_PATH.read_text().strip().lower()
                enabled = raw in ("1", "y", "yes", "true")
            except OSError:
                enabled = False
        bssid = ""
        if BSSID_PATH.is_file():
            try:
                bssid = BSSID_PATH.read_text().strip()
            except OSError:
                bssid = ""
        return {
            "available": available,
            "enabled": enabled,
            "awdl0": AWDL_NET.exists(),
            "bssid": bssid,
            "iface": find_primary_wifi_iface() or "",
        }


    def ensure_root(args: list[str]) -> None:
        if os.geteuid() == 0:
            return
        self_bin = "/run/current-system/sw/bin/aurora-awdl"
        if not os.path.exists(self_bin):
            self_bin = os.path.realpath(sys.argv[0])
        os.execvp("pkexec", ["pkexec", self_bin] + args)


    def set_param(enable: bool) -> None:
        if not PARAM_PATH.is_file():
            raise SystemExit("brcmfmac awdl parameter not present")
        PARAM_PATH.write_text("1\n" if enable else "0\n")


    def cmd_on(with_vif: bool) -> None:
        set_param(True)
        if with_vif and not AWDL_NET.exists():
            try:
                send_awdl_vendor_op(BRCMF_VNDR_AWDL_OP_CREATE)
            except OSError as e:
                if e.errno != errno.EEXIST:
                    raise SystemExit(f"Failed to create awdl0: {e}")
            for _ in range(30):
                if AWDL_NET.exists():
                    break
                time.sleep(0.05)


    def cmd_off() -> None:
        # PR #7644 guarantees DESTROY remains allowed even after awdl=0,
        # tear down active awdl0 cleanly first so no radio state lingers.
        if AWDL_NET.exists():
            try:
                send_awdl_vendor_op(BRCMF_VNDR_AWDL_OP_DESTROY)
            except OSError as e:
                if e.errno != errno.ENODEV:
                    raise SystemExit(f"Failed to destroy awdl0: {e}")
        set_param(False)


    def main() -> int:
        args = sys.argv[1:]
        cmd = args[0] if args else "status"
        if cmd == "status":
            print(json.dumps(read_status()))
            return 0
        if cmd in ("-h", "--help"):
            print("Usage: aurora-awdl [status|on [--vif]|off|toggle|create-vif|destroy-vif]")
            return 0
        if cmd not in ("on", "off", "toggle", "create-vif", "destroy-vif"):
            raise SystemExit(f"Unknown subcommand: {cmd}")
        if cmd == "toggle":
            cur = read_status()["enabled"]
            cmd = "off" if cur else "on"
            args = [cmd] + args[1:]
        ensure_root(args)
        if cmd == "on":
            cmd_on("--vif" in args[1:])
        elif cmd == "off":
            cmd_off()
        elif cmd == "create-vif":
            cmd_on(True)
        elif cmd == "destroy-vif":
            if AWDL_NET.exists():
                try:
                    send_awdl_vendor_op(BRCMF_VNDR_AWDL_OP_DESTROY)
                except OSError as e:
                    if e.errno != errno.ENODEV:
                        raise SystemExit(f"Failed to destroy awdl0: {e}")
        print(json.dumps(read_status()))
        return 0


    if __name__ == "__main__":
        raise SystemExit(main())
  '';
in
{
  environment.systemPackages = [
    auroraAwdl
    pkgs.iw
  ];

  # Allow the active local user to toggle brcmfmac.awdl (0 <-> 1) and
  # create/destroy the on-demand awdl0 VIF without password prompts.
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (action.id == "org.freedesktop.policykit.exec" &&
          subject.user == "temidaradev" &&
          subject.active && subject.local) {
        var prog = String(action.lookup("program") || "");
        if (prog == "/run/current-system/sw/bin/aurora-awdl" ||
            prog == "${auroraAwdl}/bin/aurora-awdl") {
          return polkit.Result.YES;
        }
      }
    });
  '';
}
