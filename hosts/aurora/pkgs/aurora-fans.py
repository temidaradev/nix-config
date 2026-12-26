#!/run/current-system/sw/bin/python3 -I
"""Aurora macsmc controller. Only the authorized worker opens targets for writing."""
import errno
import fcntl
import json
import os
from pathlib import Path
import signal
import socket
import struct
import subprocess
import sys
import time

SYS = Path('/sys')
SOCKET = '/run/aurora-fan-control.sock'
LOCK = '/run/aurora-manual-fans.lock'
clock = time.monotonic


def number(p):
    return int(p.read_text().strip())


def device():
    for d in (SYS / 'class/hwmon').glob('hwmon*'):
        try:
            if (d / 'name').read_text().strip() == 'macsmc_hwmon':
                return d
        except OSError:
            continue
    raise ValueError('Apple SMC fan sensors unavailable')


def limits(d, i):
    low, high = (number(d / f'fan{i}_{k}') for k in ('min', 'max'))
    if not 0 < low <= high:
        raise ValueError('Invalid fan limits')
    return low, high


def snapshot():
    d = device()
    fans = []
    for i in (1, 2):
        low, high = limits(d, i)
        fans.append(dict(low=low, high=high, rpm=number(d / f'fan{i}_input'),
                         target=number(d / f'fan{i}_target'),
                         label=(d / f'fan{i}_label').read_text().strip()))
    temps = {}
    for label in d.glob('temp*_label'):
        try:
            key = label.read_text().split('-')[0]
            if key in ('P', 'E'):
                value = number(label.with_name(label.name.replace('label','input')))
                if 0 < value < 150000:
                    temps[key] = max(temps.get(key, 0), round(value / 1000))
        except (ValueError, OSError):
            continue
    return dict(fans=fans, temps=temps)


def lease():
    seconds = number(SYS / 'module/macsmc_hwmon/parameters/fan_lease_s')
    if not 10 <= seconds <= 3600:
        raise ValueError('Unsupported manual fan lease')
    return min(25, seconds / 5)


def check(d, i, rpm):
    low, high = limits(d, i)
    if rpm and not low <= rpm <= high:
        raise ValueError(f'Fan {i} requires {low}–{high} RPM')
    path = d / f'fan{i}_target'
    if not (path.stat().st_mode & 0o200):
        raise ValueError('Manual fan control is read-only in this kernel')


def write(d, i, rpm):
    if (d / 'name').read_text().strip() != 'macsmc_hwmon':
        raise ValueError('SMC device changed')
    check(d, i, rpm)
    path = d / f'fan{i}_target'
    data = f'{rpm}\n'
    if path.write_text(data) != len(data):
        raise OSError('Incomplete SMC write')
    if not rpm:
        # In Auto this is the firmware setpoint, which can be nonzero.
        number(path)


def verify_targets(d, values, deadline):
    # Check both setpoints together after issuing both commands. During
    # startup the SMC can initially report the minimum. Never rewrite to
    # force convergence, and never wait for the physical tachometers.
    while True:
        mismatches = []
        for i, rpm in enumerate(values, 1):
            if rpm:
                actual = number(d / f'fan{i}_target')
                if abs(actual - rpm) > 25:
                    mismatches.append(f'Fan {i} target {actual}, requested {rpm} RPM')
        if not mismatches:
            return
        remaining = deadline - clock()
        if remaining <= 0:
            raise ValueError('Target did not settle. ' + '. '.join(mismatches))
        time.sleep(min(.1, remaining))


class Controller:
    def __init__(self):
        self.active = [0, 0]
        self.pending = set()
        self.error = ''
        self.guard = False
        self.next = 0
        self.backoff = 1
        self.last = clock()

    def release(self):
        for i in sorted(self.pending):
            try:
                write(device(), i, 0)
                self.pending.remove(i)
                self.active[i-1] = 0
            except BlockingIOError:
                self.guard = True
                self.error = 'Thermal guard active. Leaving control to the kernel.'
                return
            except (OSError, ValueError) as e:
                self.error = f'Auto failed on fan {i}. Retrying. If stuck, fully power off. {e}'
        self.next = clock() + self.backoff
        self.backoff = min(30, self.backoff * 2)

    def apply(self, values):
        if self.guard:
            return
        if not any(values):
            self.release()
            return
        try:
            d = device()
            interval = lease()
            started = clock()
            for i, rpm in enumerate(values, 1):
                check(d, i, rpm)
            for i, rpm in enumerate(values, 1):
                if not rpm and i not in self.pending:
                    continue
                write(d, i, rpm)
                if rpm:
                    self.pending.add(i)
                else:
                    self.pending.discard(i)
            verify_targets(d, values, started + min(8, interval * .75))
            self.active = values.copy()
            self.next = started + interval
        except BlockingIOError:
            self.guard = True
            self.error = 'Thermal guard active. Leaving control to the kernel.'
        except (OSError, ValueError) as e:
            self.error = f'Manual control stopped. {e}'
            self.release()

    def tick(self):
        if self.guard:
            return
        if clock() - self.last > 30 and not self.error:
            self.release()
        elif clock() >= self.next:
            if self.error:
                self.release()
            else:
                self.apply(self.active.copy())

    def handle(self, request):
        if request in ('read', 'ping'):
            self.last = clock()
        elif not self.error:
            self.apply(parse(request))
            self.last = clock()
        return dict(active=self.active if not self.error else [], error=self.error)


def parse(request):
    values = request.split(',')
    if len(values) != 2 or not all(v.isdecimal() and len(v) <= 6 for v in values):
        raise ValueError('Expected two RPM targets')
    return list(map(int, values))


def serve(values):
    uid = int(os.environ['PKEXEC_UID'])
    with open(LOCK, 'a') as lock, socket.socket(socket.AF_UNIX) as server:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise ValueError('Another fan controller is running')
        Path(SOCKET).unlink(missing_ok=True)
        server.bind(SOCKET)
        os.chown(SOCKET, uid, -1)
        os.chmod(SOCKET, 0o600)
        server.listen(4)
        server.settimeout(.2)
        c = Controller()
        def stop(*args):
            raise SystemExit()
        for sig in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
            signal.signal(sig, stop)
        try:
            if not any(values):
                c.pending.update((1, 2))
            detached = False
            c.apply(values)
            c.last = clock()
            if c.pending and not c.guard:
                print(json.dumps(dict(active=c.active, error=c.error)), flush=True)
                if os.fork():
                    os._exit(0)
                detached = True
                os.setsid()
                with open('/dev/null', 'rb+', buffering=0) as null:
                    for fd in range(3):
                        os.dup2(null.fileno(), fd)
                server_fd = server.fileno()
                lock_fd = lock.fileno()
                for fd in range(3, 256):
                    if fd not in (server_fd, lock_fd):
                        try:
                            os.close(fd)
                        except OSError:
                            pass
            while c.pending and not c.guard:
                c.tick()
                if not c.pending or c.guard:
                    break
                next_due = min(c.last + 30.0, c.next) if not c.error else c.next
                server.settimeout(max(0.25, min(5.0, next_due - clock())))
                try:
                    conn, _ = server.accept()
                    with conn:
                        conn.settimeout(.25)
                        peer = conn.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, 12)
                        if struct.unpack('3i', peer)[1] != uid:
                            continue
                        with conn.makefile('rb') as stream:
                            line = stream.readline(64)
                            if line.endswith(b'\n'):
                                reply = c.handle(line.decode().strip())
                                conn.sendall(json.dumps(reply).encode())
                except (OSError, ValueError):
                    continue
            if detached and c.error:
                # Keep the error visible to the next widget poll.
                deadline = clock() + 5
                while clock() < deadline:
                    try:
                        conn, _ = server.accept()
                        with conn:
                            conn.settimeout(.25)
                            conn.recv(64)
                            conn.sendall(json.dumps(dict(error=c.error)).encode())
                        break
                    except OSError:
                        pass
            return dict(error=c.error)
        finally:
            if c.pending and not c.guard:
                c.release()
            Path(SOCKET).unlink(missing_ok=True)


def client(request):
    state = {}
    if request not in ('read', 'ping'):
        values = parse(request)
        for i, rpm in enumerate(values, 1):
            check(device(), i, rpm)
    if request in ('read', 'ping') and not Path(SOCKET).exists():
        return snapshot() if request == 'read' else {}
    with socket.socket(socket.AF_UNIX) as s:
        s.settimeout(12)
        try:
            s.connect(SOCKET)
        except (FileNotFoundError, ConnectionRefusedError):
            if request in ('read', 'ping'):
                return snapshot() if request == 'read' else {}
            # Authenticate an immutable copy. If already in the Nix store, use
            # the store path directly so polkit rules matching the package match.
            resolved = str(Path(__file__).resolve())
            if resolved.startswith('/nix/store/'):
                path = resolved
            else:
                path = subprocess.check_output(['/run/current-system/sw/bin/nix-store',
                                                '--add', resolved],
                                               text=True).strip()
            if not path.startswith('/nix/store/') or not os.access(path, os.X_OK):
                raise ValueError('Unable to prepare the Nix helper')
            os.execv('/run/wrappers/bin/pkexec',
                     ['pkexec', '--disable-internal-agent', path, 'serve', request])
        try:
            s.sendall((request+'\n').encode())
            with s.makefile('rb') as stream:
                state.update(json.loads(stream.read(4096)))
        except (ConnectionResetError, BrokenPipeError):
            if request != 'read':
                raise
        if request == 'read':
            # Sample after the worker finishes any queued speed change.
            state.update(snapshot())
    return state


if __name__ == '__main__':
    try:
        if len(sys.argv) == 3 and sys.argv[1] == 'serve' and os.geteuid() == 0:
            result = serve(parse(sys.argv[2]))
        else:
            result = client(sys.argv[1])
    except (ValueError, OSError, subprocess.SubprocessError, KeyError) as exc:
        result = dict(error=str(exc))
    print(json.dumps(result))
