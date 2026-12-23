# Factory calibration for the mini-LED panel's refresh compensation.
#
# The DCP driver asks for apple/display/adcl.bin and turns the compensation off
# when it is missing. The Aurora handoff (/vendorfw/firmware.cpio on the ESP)
# does not carry that file, but the factory data the installer saved next to it
# does. This copies the one ADCL record into the per-device firmware tree.
#
# The record names this Mac's panel serial. It stays on the ESP and in /run:
# never commit it, never use it as a Nix path, and never log the member name.
#
# Timing. The first request comes at driver bind in the initrd, about 70 ms
# after the ESP handoff, too soon to read the archive without holding up the
# display. The driver tries again after boot reaches SYSTEM_RUNNING and, while
# the file is missing, 1, 3, 7, 15, 31, 63 and 127 s after that. This service
# runs a few seconds into the installed system, so one of those retries picks
# the file up and uploads it. The driver turned compensation off at power-on by
# then and turns it back on at the next display off/on or sleep, not before.
# Installed later than the last retry (such as by a first `switch`), the file
# is only used after a reboot.
{ config, lib, pkgs, ... }:
let
  cfg = config.local.display;
  installCalibration = pkgs.writers.writePython3 "aurora-panel-calibration" {
    flakeIgnore = [ "E501" ];
  } ''
    # usage: aurora-panel-calibration ARCHIVE FIRMWARE_TREE [FALLBACK_TREE...]
    # Always exits 0: without the file the driver only leaves compensation off.
    import gzip
    import os
    import re
    import sys
    import tarfile
    import tempfile

    TARGET = "apple/display/adcl.bin"
    RECORD = re.compile(r"(?:\./)?com\.apple\.factorydata/ADCL-[^/]+")
    MAX_SIZE = 16 << 20
    SEQUENCE, IA5_STRING, OCTET_STRING = 0x30, 0x16, 0x04


    class Skip(Exception):
        """A reason to install nothing. The text must not name the record."""


    def log(level, text):
        print(f"<{level}>Panel calibration: {text}", file=sys.stderr)


    def der(buf, pos, end, tag):
        """Return the start and end of the DER value at pos, as the driver reads it."""
        if end - pos < 2 or buf[pos] != tag:
            raise Skip("the ADCL record has an unexpected envelope")
        size = buf[pos + 1]
        pos += 2
        if size & 0x80:
            count = size & 0x7F
            if not 1 <= count <= 4 or end - pos < count or buf[pos] == 0:
                raise Skip("the ADCL record has a malformed length")
            size = int.from_bytes(buf[pos:pos + count], "big")
            pos += count
            if size < 0x80:
                raise Skip("the ADCL record has a malformed length")
        if size > end - pos:
            raise Skip("the ADCL record is truncated")
        return pos, pos + size


    def check_envelope(buf):
        """Accept IMG4 { "IMG4", IM4P { "IM4P", "ADCL", version, payload }, ... } only."""
        pos, end = der(buf, 0, len(buf), SEQUENCE)
        if end != len(buf):
            raise Skip("the ADCL record has trailing data")
        start, stop = der(buf, pos, end, IA5_STRING)
        if buf[start:stop] != b"IMG4":
            raise Skip("the ADCL record is not an IMG4 file")
        pos, end = der(buf, stop, end, SEQUENCE)
        for want in (b"IM4P", b"ADCL", None):
            start, pos = der(buf, pos, end, IA5_STRING)
            if want is not None and buf[start:pos] != want:
                raise Skip("the ADCL record has the wrong payload type")
        start, stop = der(buf, pos, end, OCTET_STRING)
        if buf[start:min(start + 4, stop)] != b"LCDA":
            raise Skip("the ADCL record has no calibration container")


    def read_record(archive):
        record, found = None, 0
        # gzip.open checks the archive's CRC once it is read to the end; tarfile's
        # own "r|gz" does not.
        with gzip.open(archive) as stream:
            with tarfile.open(fileobj=stream, mode="r|") as tar:
                for member in tar:
                    if not RECORD.fullmatch(member.name):
                        continue
                    found += 1
                    if not member.isreg() or member.size > MAX_SIZE:
                        raise Skip("the ADCL record is not a regular file of a sane size")
                    record = tar.extractfile(member).read()
            while stream.read(1 << 20):
                pass
        if found != 1:
            raise Skip(f"expected one ADCL record in the factory data, found {found}")
        return record


    def install(record, target):
        """Put the file in place whole, and never over an existing one."""
        directory = os.path.dirname(target)
        os.makedirs(directory, exist_ok=True)
        fd, temporary = tempfile.mkstemp(prefix=".adcl.", dir=directory)
        try:
            with os.fdopen(fd, "wb") as out:
                out.write(record)
                os.fchmod(out.fileno(), 0o400)
            os.link(temporary, target)
        finally:
            os.unlink(temporary)


    def main(archive, tree, *fallbacks):
        target = os.path.join(tree, TARGET)
        if os.path.lexists(target) or any(
            os.path.exists(os.path.join(root, TARGET) + suffix)
            for root in (tree, *fallbacks)
            for suffix in ("", ".zst", ".xz")
        ):
            log(6, "already provided, nothing to do")
            return
        if not os.path.isdir(tree):
            raise Skip("there is no per-device firmware tree")
        if not os.path.isfile(archive):
            raise Skip("the factory data archive is missing")
        record = read_record(archive)
        check_envelope(record)
        try:
            install(record, target)
        except FileExistsError:
            log(6, "provided meanwhile, nothing to do")
            return
        log(6, f"installed {TARGET} ({len(record)} bytes)")


    try:
        main(*sys.argv[1:])
    except Skip as reason:
        log(4, f"{reason}; refresh compensation stays off")
    except Exception as error:
        # Only the type and errno text: a message could quote the member name.
        detail = getattr(error, "strerror", None) or "unreadable data"
        log(4, f"{type(error).__name__} ({detail}); refresh compensation stays off")
  '';
in
{
  options.local.display.panelCalibration = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = ''
      Give the display driver this Mac's factory panel calibration
      (apple/display/adcl.bin) from the ESP at boot, so mini-LED refresh
      compensation runs instead of being turned off. Does nothing if the
      Aurora firmware handoff already provides the file.
    '';
  };

  config = lib.mkIf cfg.panelCalibration {
    systemd.services.aurora-panel-calibration = {
      description = "Install the factory panel calibration for the display driver";
      wantedBy = [ "multi-user.target" ];
      # The handoff can unpack the tree again here if the initrd's attempt
      # failed. Run after it so that its copy, if it ever has one, wins.
      after = [ "aurora-vendor-firmware.service" ];
      unitConfig.WantsMountsFor = [ config.boot.loader.efi.efiSysMountPoint ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = lib.concatStringsSep " " [
          "${installCalibration}"
          "${config.boot.loader.efi.efiSysMountPoint}/asahi/all_firmware.tar.gz"
          "/run/aurora-firmware/vendorfw"
          "/lib/firmware"
        ];
      };
    };
  };
}
