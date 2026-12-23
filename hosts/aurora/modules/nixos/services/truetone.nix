# Hardware True Tone for Apple Silicon MacBooks with a color ALS (ST VD6286 on
# `iio:device*: aop-sensors-als`).
#
# Reads ambient correlated color temperature (`in_colortemp_input`) and
# illuminance (`in_illuminance_input`) on a calm 2 s cadence (5 s when DPMS is
# off) and smoothly adapts the built-in panel (`eDP-1`) white point through
# Hyprland's `hyprland_ctm_control_manager_v1` hardware 3x3 CTM protocol.
#
# - Optional / toggleable: defaults to disabled unless enabled in
#   `~/.local/state/quickshell/truetone.json` (`{"enabled": true}`), so it uses
#   0 CPU/RAM and holds no Wayland CTM lock when turned off.
# - Respects Night Light (`~/.local/state/quickshell/night.json`): never fights
#   or double-warms on top of `wlsunset`.
# - Pauses cleanly when `eDP-1` DPMS is off or ambient illuminance < 1 lux.
{ pkgs, ... }:
let
  aurora-truetone = pkgs.writers.writePython3Bin "aurora-truetone" {
    flakeIgnore = [ "E501" "E302" "E305" "W503" ];
  } ''
    import glob
    import json
    import os
    import select
    import signal
    import socket
    import struct
    import subprocess
    import sys
    import time
    from pathlib import Path

    DEFAULT_STRENGTH = 0.45
    DEFAULT_MIN_K = 4800.0
    DEFAULT_MAX_K = 6600.0
    DEFAULT_OUTPUT = "eDP-1"
    D65_K = 6500.0
    D65_LOCUS_K = 6504.0
    POLL_ACTIVE_S = 2.0
    POLL_IDLE_S = 5.0
    MIN_LUX = 1.0
    LUX_FULL_CONF = 15.0
    DEADBAND_K = 25.0
    MAX_STEP_K = 180.0
    EMA_ALPHA = 0.28


    def state_dir() -> Path:
        base = os.environ.get("XDG_STATE_HOME") or str(Path.home() / ".local/state")
        return Path(base) / "quickshell"


    def state_path() -> Path:
        return state_dir() / "truetone.json"


    def night_path() -> Path:
        return state_dir() / "night.json"


    def status_path() -> Path:
        rt = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
        return Path(rt) / "aurora-truetone-status.json"


    def atomic_write_json(path: Path, data: dict, mode: int = 0o600) -> None:
        path.parent.mkdir(parents=True, exist_ok=True)
        tmp = path.with_name(f".{path.name}.{os.getpid()}.tmp")
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, mode)
        try:
            with os.fdopen(fd, "w") as f:
                json.dump(data, f, separators=(",", ":"))
                f.write("\n")
            os.replace(tmp, path)
        except Exception:
            try:
                tmp.unlink(missing_ok=True)
            except OSError:
                pass
            raise


    def read_json(path: Path, default: dict) -> dict:
        try:
            data = json.loads(path.read_text())
            return data if isinstance(data, dict) else dict(default)
        except (OSError, ValueError):
            return dict(default)


    def load_config() -> dict:
        raw = read_json(state_path(), {})
        enabled = bool(raw.get("enabled", False))
        try:
            strength = max(0.0, min(1.0, float(raw.get("strength", DEFAULT_STRENGTH))))
        except (TypeError, ValueError):
            strength = DEFAULT_STRENGTH
        try:
            min_k = max(3500.0, min(6500.0, float(raw.get("min_kelvin", DEFAULT_MIN_K))))
        except (TypeError, ValueError):
            min_k = DEFAULT_MIN_K
        try:
            max_k = max(min_k, min(7500.0, float(raw.get("max_kelvin", DEFAULT_MAX_K))))
        except (TypeError, ValueError):
            max_k = DEFAULT_MAX_K
        output = str(raw.get("output", DEFAULT_OUTPUT) or DEFAULT_OUTPUT)
        return {
            "enabled": enabled,
            "strength": strength,
            "min_kelvin": min_k,
            "max_kelvin": max_k,
            "output": output,
        }


    def active_night_temp() -> int:
        data = read_json(night_path(), {})
        try:
            temp = int(data.get("temperature", 6500))
        except (TypeError, ValueError):
            return 6500
        if temp >= 6500:
            return 6500
        pid = data.get("pid")
        if isinstance(pid, int) and pid > 1:
            try:
                comm = Path(f"/proc/{pid}/comm").read_text().strip()
                if comm != "wlsunset":
                    return 6500
            except OSError:
                return 6500
        return max(2500, min(6500, temp))


    def find_color_als() -> Path | None:
        preferred = None
        fallback = None
        for entry in sorted(glob.glob("/sys/bus/iio/devices/iio:device*")):
            p = Path(entry)
            if not (p / "in_colortemp_input").is_file():
                continue
            try:
                name = (p / "name").read_text().strip()
            except OSError:
                name = ""
            if name == "aop-sensors-als":
                preferred = p
                break
            if fallback is None:
                fallback = p
        return preferred or fallback


    def read_als(als_dir: Path) -> tuple[float, float] | None:
        try:
            cct = float((als_dir / "in_colortemp_input").read_text().strip())
            lux_file = als_dir / "in_illuminance_input"
            lux = float(lux_file.read_text().strip()) if lux_file.is_file() else 100.0
            if cct <= 0 or lux < 0:
                return None
            return cct, lux
        except (OSError, ValueError):
            return None


    def output_dpms_on(output_name: str) -> bool:
        paths = glob.glob(f"/sys/class/drm/card*-{output_name}/dpms")
        if not paths:
            return True
        for p in paths:
            try:
                if Path(p).read_text().strip() == "On":
                    return True
            except OSError:
                continue
        return False


    def cie_daylight_xy(temp_k: float) -> tuple[float, float]:
        t = max(4000.0, min(25000.0, float(temp_k)))
        if t <= 7000.0:
            x = -4.6070e9 / (t**3) + 2.9678e6 / (t**2) + 0.09911e3 / t + 0.244063
        else:
            x = -2.0064e9 / (t**3) + 1.9018e6 / (t**2) + 0.24748e3 / t + 0.237040
        y = -3.000 * (x**2) + 2.870 * x - 0.275
        return x, y


    def xy_to_linear_srgb(x: float, y: float) -> tuple[float, float, float]:
        X = x / y
        Y = 1.0
        Z = (1.0 - x - y) / y
        r = 3.2404542 * X - 1.5371385 * Y - 0.4985314 * Z
        g = -0.9692660 * X + 1.8760108 * Y + 0.0415560 * Z
        b = 0.0556434 * X - 0.2040259 * Y + 1.0572252 * Z
        return r, g, b


    D65_LINEAR = xy_to_linear_srgb(*cie_daylight_xy(D65_LOCUS_K))


    def temp_to_ctm_gains(temp_k: float) -> tuple[float, float, float]:
        if abs(temp_k - D65_K) < 5.0:
            return (1.0, 1.0, 1.0)
        r, g, b = xy_to_linear_srgb(*cie_daylight_xy(temp_k))
        r /= D65_LINEAR[0]
        g /= D65_LINEAR[1]
        b /= D65_LINEAR[2]
        peak = max(r, g, b)
        if peak <= 0.0:
            return (1.0, 1.0, 1.0)
        return (
            max(0.1, min(1.0, r / peak)),
            max(0.1, min(1.0, g / peak)),
            max(0.1, min(1.0, b / peak)),
        )


    def compute_target_temp(ambient_k: float, lux: float, cfg: dict) -> float:
        cct = max(2200.0, min(9000.0, ambient_k))
        conf = max(0.0, min(1.0, (lux - MIN_LUX) / (LUX_FULL_CONF - MIN_LUX)))
        m_d65 = 1e6 / D65_K
        m_amb = 1e6 / cct
        m_tgt = m_d65 + (cfg["strength"] * conf) * (m_amb - m_d65)
        return max(cfg["min_kelvin"], min(cfg["max_kelvin"], 1e6 / m_tgt))


    def apply_night_light_budget(target_k: float, night_k: int) -> tuple[float, str]:
        """Avoid fighting or double-warming when Night Light (wlsunset) is active."""
        if night_k >= 6500:
            return target_k, ""
        if night_k <= target_k:
            return D65_K, "night-light"
        # Night Light is active at a milder temp than True Tone wants: apply only
        # the residual mired shift so combined output lands at target_k.
        m_d65 = 1e6 / D65_K
        m_delta = (1e6 / target_k) - (1e6 / float(night_k))
        eff_k = 1e6 / max(1e6 / 7500.0, m_d65 + m_delta)
        return eff_k, ""


    def wl_fixed(val: float) -> int:
        return int(round(val * 256.0))


    def pack_wl_str(text: str) -> bytes:
        raw = text.encode("utf-8") + b"\x00"
        pad = (4 - (len(raw) % 4)) % 4
        return struct.pack("<I", len(raw)) + raw + (b"\x00" * pad)


    def discover_wayland_socket() -> str | None:
        rt = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
        disp = os.environ.get("WAYLAND_DISPLAY")
        if disp:
            cand = disp if os.path.isabs(disp) else os.path.join(rt, disp)
            if os.path.exists(cand):
                return cand
        for cand in sorted(glob.glob(os.path.join(rt, "wayland-*"))):
            if not cand.endswith(".lock"):
                return cand
        return None


    class HyprlandCtmClient:
        """Minimal pure-Python Wayland client for hyprland_ctm_control_manager_v1."""

        def __init__(self, target_output: str = DEFAULT_OUTPUT):
            self.target_output = target_output
            self.sock: socket.socket | None = None
            self.buf = b""
            self.next_id = 2
            self.reg_id = 0
            self.ctm_id = 0
            self.blocked = False
            self.outputs_by_global: dict[int, int] = {}
            self.output_names: dict[int, str] = {}
            self.last_fixed: tuple[int, int, int] | None = None

        def _alloc_id(self) -> int:
            oid = self.next_id
            self.next_id += 1
            return oid

        def _send(self, obj_id: int, opcode: int, payload: bytes = b"") -> None:
            if not self.sock:
                raise ConnectionError("Wayland socket closed")
            self.sock.sendall(struct.pack("<IHH", obj_id, opcode, 8 + len(payload)) + payload)

        def _bind_global(self, gname: int, iface: str, version: int) -> int:
            new_id = self._alloc_id()
            payload = struct.pack("<I", gname) + pack_wl_str(iface) + struct.pack("<II", version, new_id)
            self._send(self.reg_id, 0, payload)
            return new_id

        def _process_events(self, wait_cb: int | None = None, timeout: float = 2.0) -> None:
            deadline = time.monotonic() + timeout
            while True:
                while len(self.buf) >= 8:
                    obj, op, size = struct.unpack_from("<IHH", self.buf, 0)
                    if size < 8 or len(self.buf) < size:
                        break
                    payload = self.buf[8:size]
                    self.buf = self.buf[size:]
                    if obj == 1 and op == 0:
                        err_obj, code, slen = struct.unpack_from("<III", payload, 0)
                        msg = payload[12:12 + max(0, slen - 1)].decode(errors="replace")
                        raise RuntimeError(f"wl_display::error obj={err_obj} code={code}: {msg}")
                    elif obj == self.reg_id and op == 0:
                        gname, slen = struct.unpack_from("<II", payload, 0)
                        iface = payload[8:8 + max(0, slen - 1)].decode(errors="replace")
                        pad = (4 - (slen % 4)) % 4
                        ver = struct.unpack_from("<I", payload, 8 + slen + pad)[0]
                        if iface == "hyprland_ctm_control_manager_v1" and not self.ctm_id:
                            self.ctm_id = self._bind_global(gname, iface, min(ver, 2))
                        elif iface == "wl_output":
                            oid = self._bind_global(gname, iface, min(ver, 4))
                            self.outputs_by_global[gname] = oid
                            self.output_names[oid] = ""
                    elif obj == self.reg_id and op == 1:
                        gname = struct.unpack_from("<I", payload, 0)[0]
                        oid = self.outputs_by_global.pop(gname, None)
                        if oid is not None:
                            self.output_names.pop(oid, None)
                            self.last_fixed = None
                    elif obj == self.ctm_id and op == 0:
                        self.blocked = True
                    elif obj in self.output_names and op == 4:
                        slen = struct.unpack_from("<I", payload, 0)[0]
                        self.output_names[obj] = payload[4:4 + max(0, slen - 1)].decode(errors="replace")
                    elif wait_cb is not None and obj == wait_cb and op == 0:
                        return
                if wait_cb is None:
                    r, _, _ = select.select([self.sock], [], [], 0.0)
                    if not r:
                        return
                else:
                    rem = deadline - time.monotonic()
                    if rem <= 0:
                        raise TimeoutError("Wayland sync timed out")
                    r, _, _ = select.select([self.sock], [], [], rem)
                    if not r:
                        raise TimeoutError("Wayland sync timed out")
                chunk = self.sock.recv(65536)
                if not chunk:
                    raise EOFError("Wayland compositor disconnected")
                self.buf += chunk

        def roundtrip(self) -> None:
            cb = self._alloc_id()
            self._send(1, 0, struct.pack("<I", cb))
            self._process_events(wait_cb=cb)

        def connect(self) -> bool:
            self.close()
            path = discover_wayland_socket()
            if not path:
                return False
            self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            self.sock.connect(path)
            self.buf = b""
            self.next_id = 2
            self.ctm_id = 0
            self.blocked = False
            self.outputs_by_global.clear()
            self.output_names.clear()
            self.last_fixed = None
            self.reg_id = self._alloc_id()
            self._send(1, 1, struct.pack("<I", self.reg_id))
            self.roundtrip()
            if not self.ctm_id:
                self.close()
                return False
            # Second roundtrip catches wl_output::name and blocked events.
            self.roundtrip()
            return True

        def target_output_id(self) -> int | None:
            for oid, name in self.output_names.items():
                if name == self.target_output:
                    return oid
            return None

        def apply_gains(self, gains: tuple[float, float, float], force: bool = False) -> bool:
            if not self.sock or not self.ctm_id or self.blocked:
                return False
            self._process_events(wait_cb=None)
            if self.blocked:
                return False
            oid = self.target_output_id()
            if oid is None:
                return False
            rf, gf, bf = wl_fixed(gains[0]), wl_fixed(gains[1]), wl_fixed(gains[2])
            if not force and self.last_fixed == (rf, gf, bf):
                return True
            mat = (rf, 0, 0, 0, gf, 0, 0, 0, bf)
            self._send(self.ctm_id, 0, struct.pack("<I9i", oid, *mat))
            self._send(self.ctm_id, 1)
            self.roundtrip()
            self.last_fixed = (rf, gf, bf)
            return True

        def close(self, reset_identity: bool = False) -> None:
            if self.sock:
                try:
                    if reset_identity and self.ctm_id and not self.blocked:
                        self.apply_gains((1.0, 1.0, 1.0), force=True)
                    if self.ctm_id:
                        self._send(self.ctm_id, 2)
                except Exception:
                    pass
                try:
                    self.sock.close()
                except OSError:
                    pass
            self.sock = None
            self.ctm_id = 0
            self.last_fixed = None


    def smooth_ramp(client: HyprlandCtmClient, start_k: float, end_k: float, steps: int = 8, duration: float = 0.28) -> None:
        if abs(end_k - start_k) < 15.0:
            client.apply_gains(temp_to_ctm_gains(end_k), force=True)
            return
        dt = duration / max(1, steps)
        for i in range(1, steps + 1):
            frac = i / steps
            k = start_k + (end_k - start_k) * frac
            client.apply_gains(temp_to_ctm_gains(k))
            if i < steps:
                time.sleep(dt)


    def write_status(payload: dict) -> None:
        try:
            atomic_write_json(status_path(), payload, mode=0o644)
        except OSError:
            pass


    def clear_status() -> None:
        try:
            status_path().unlink(missing_ok=True)
        except OSError:
            pass


    def cmd_once(apply_and_restore: bool = False) -> int:
        cfg = load_config()
        als_dir = find_color_als()
        if not als_dir:
            print(json.dumps({"ok": False, "error": "No IIO color ALS (in_colortemp_input) found"}))
            return 1
        reading = read_als(als_dir)
        if not reading:
            print(json.dumps({"ok": False, "error": f"Failed to read {als_dir}"}))
            return 1
        cct, lux = reading
        dpms = output_dpms_on(cfg["output"])
        night_k = active_night_temp()
        raw_target = compute_target_temp(cct, lux, cfg) if lux >= MIN_LUX else D65_K
        eff_k, paused = apply_night_light_budget(raw_target, night_k)
        if not dpms:
            paused = "dpms-off"
        elif lux < MIN_LUX:
            paused = "low-lux"
        gains = temp_to_ctm_gains(eff_k)
        out = {
            "ok": True,
            "als": str(als_dir),
            "output": cfg["output"],
            "enabled": cfg["enabled"],
            "dpms_on": dpms,
            "ambient_k": round(cct, 1),
            "lux": round(lux, 1),
            "night_k": night_k,
            "target_k": round(raw_target, 1),
            "applied_k": round(eff_k, 1),
            "paused_reason": paused,
            "ctm_gains": [round(v, 4) for v in gains],
        }
        if apply_and_restore:
            client = HyprlandCtmClient(cfg["output"])
            if not client.connect():
                out["ok"] = False
                out["error"] = "Failed to connect to hyprland_ctm_control_manager_v1"
                print(json.dumps(out))
                return 1
            try:
                ok = client.apply_gains(gains, force=True)
                time.sleep(0.15)
                client.close(reset_identity=True)
                out["ctm_test"] = "ok" if ok else ("blocked" if client.blocked else "no-output")
            except Exception as exc:
                client.close(reset_identity=False)
                out["ok"] = False
                out["error"] = str(exc)
                print(json.dumps(out))
                return 1
        print(json.dumps(out))
        return 0


    def cmd_toggle_cli(mode: str) -> int:
        raw = read_json(state_path(), {})
        cur = bool(raw.get("enabled", False))
        nxt = (not cur) if mode == "toggle" else (mode == "enable")
        raw["enabled"] = nxt
        atomic_write_json(state_path(), raw)
        action = "start" if nxt else "stop"
        subprocess.run(["systemctl", "--user", action, "aurora-truetone.service"], check=False)
        print(json.dumps({"enabled": nxt}))
        return 0


    def run_daemon(force_enable: bool = False) -> int:
        cfg = load_config()
        if not force_enable and not cfg["enabled"]:
            clear_status()
            return 0

        als_dir = find_color_als()
        if not als_dir:
            print("aurora-truetone: no IIO color ALS found, exiting", file=sys.stderr)
            clear_status()
            return 0

        stop = False

        def handle_signal(_sig, _frame):
            nonlocal stop
            stop = True

        signal.signal(signal.SIGTERM, handle_signal)
        signal.signal(signal.SIGINT, handle_signal)

        client = HyprlandCtmClient(cfg["output"])
        ema_mired: float | None = None
        current_k = D65_K
        blocked_logged = False
        first_apply = True
        last_status: dict | None = None

        try:
            while not stop:
                cfg = load_config()
                if not force_enable and not cfg["enabled"]:
                    break
                if client.target_output != cfg["output"]:
                    client.close(reset_identity=True)
                    client.target_output = cfg["output"]
                    current_k = D65_K
                    first_apply = True

                if not output_dpms_on(cfg["output"]):
                    st = {
                        "enabled": True,
                        "output": cfg["output"],
                        "applied_k": round(current_k),
                        "paused_reason": "dpms-off",
                    }
                    if st != last_status:
                        write_status(st)
                        last_status = st
                    time.sleep(POLL_IDLE_S)
                    continue

                if client.sock is None:
                    try:
                        if not client.connect():
                            time.sleep(POLL_IDLE_S)
                            continue
                        blocked_logged = False
                        first_apply = True
                    except Exception:
                        client.close()
                        time.sleep(POLL_IDLE_S)
                        continue

                if client.blocked:
                    if not blocked_logged:
                        print("aurora-truetone: CTM manager blocked by another client (e.g. hyprsunset)", file=sys.stderr)
                        blocked_logged = True
                    st = {
                        "enabled": True,
                        "output": cfg["output"],
                        "applied_k": 6500,
                        "paused_reason": "blocked",
                    }
                    if st != last_status:
                        write_status(st)
                        last_status = st
                    time.sleep(POLL_IDLE_S)
                    continue

                if not (als_dir / "in_colortemp_input").is_file():
                    als_dir = find_color_als()
                    if not als_dir:
                        time.sleep(POLL_IDLE_S)
                        continue

                reading = read_als(als_dir)
                if not reading:
                    time.sleep(POLL_ACTIVE_S)
                    continue

                cct, lux = reading
                night_k = active_night_temp()
                paused = ""

                if lux < MIN_LUX:
                    # Hold current white point in pitch darkness / covered sensor.
                    desired_k = current_k
                    paused = "low-lux"
                else:
                    cct_clamped = max(2200.0, min(9000.0, cct))
                    m_sample = 1e6 / cct_clamped
                    if ema_mired is None:
                        ema_mired = m_sample
                    else:
                        ema_mired = ema_mired + EMA_ALPHA * (m_sample - ema_mired)
                    raw_target = compute_target_temp(1e6 / ema_mired, lux, cfg)
                    desired_k, paused = apply_night_light_budget(raw_target, night_k)

                try:
                    if first_apply:
                        smooth_ramp(client, current_k, desired_k, steps=8, duration=0.28)
                        current_k = desired_k
                        first_apply = False
                    else:
                        delta = desired_k - current_k
                        if abs(delta) >= DEADBAND_K or (desired_k == D65_K and current_k != D65_K):
                            if abs(delta) > MAX_STEP_K:
                                step_k = current_k + (MAX_STEP_K if delta > 0 else -MAX_STEP_K)
                            else:
                                step_k = desired_k
                            if client.apply_gains(temp_to_ctm_gains(step_k)):
                                current_k = step_k
                except Exception:
                    client.close()
                    first_apply = True
                    time.sleep(POLL_ACTIVE_S)
                    continue

                st = {
                    "enabled": True,
                    "output": cfg["output"],
                    "ambient_k": round(cct),
                    "lux": round(lux, 1),
                    "night_k": night_k,
                    "target_k": round(desired_k),
                    "applied_k": round(current_k),
                    "paused_reason": paused,
                }
                if st != last_status:
                    write_status(st)
                    last_status = st

                time.sleep(POLL_ACTIVE_S)
        finally:
            if client.sock is not None and not client.blocked:
                try:
                    smooth_ramp(client, current_k, D65_K, steps=6, duration=0.20)
                except Exception:
                    pass
            client.close(reset_identity=True)
            clear_status()
        return 0


    def main() -> int:
        args = sys.argv[1:]
        if not args:
            return run_daemon(force_enable=False)
        cmd = args[0]
        if cmd in ("--once", "--dry-run"):
            return cmd_once(apply_and_restore=False)
        if cmd == "--test-ctm":
            return cmd_once(apply_and_restore=True)
        if cmd == "--force":
            return run_daemon(force_enable=True)
        if cmd == "status":
            cfg = load_config()
            st = read_json(status_path(), {})
            print(json.dumps({"config": cfg, "status": st}))
            return 0
        if cmd in ("enable", "disable", "toggle"):
            return cmd_toggle_cli(cmd)
        if cmd in ("-h", "--help"):
            print("Usage: aurora-truetone [--once|--dry-run|--test-ctm|--force|status|enable|disable|toggle]")
            return 0
        print(f"Unknown argument: {cmd}", file=sys.stderr)
        return 2


    sys.exit(main())
  '';
in
{
  environment.systemPackages = [ aurora-truetone ];

  systemd.user.services.aurora-truetone = {
    description = "Hardware True Tone white-point adaptation (VD6286 ALS to Hyprland CTM)";
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    wantedBy = [ "graphical-session.target" ];
    unitConfig = {
      ConditionPathExistsGlob = "/sys/bus/iio/devices/iio:device*/in_colortemp_input";
    };
    serviceConfig = {
      ExecStart = "${aurora-truetone}/bin/aurora-truetone";
      Restart = "on-failure";
      RestartSec = 5;
      Slice = "background.slice";
      NoNewPrivileges = true;
      LockPersonality = true;
      RestrictRealtime = true;
    };
  };
}
