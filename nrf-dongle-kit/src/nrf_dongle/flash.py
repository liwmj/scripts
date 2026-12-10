"""DFU flashing via nrfutil 5.2's usb-serial transport."""

from __future__ import annotations

import hashlib
import logging
import subprocess
import time
from pathlib import Path

from .config import Firmware
from .device import Device, detect

log = logging.getLogger(__name__)


class FlashError(RuntimeError):
    pass


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with Path(path).open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def verify_asset(path: Path, expected: str, *, label: str) -> None:
    if not expected:
        return
    actual = sha256_file(path)
    if actual != expected.strip().lower():
        raise FlashError(
            f"{label} checksum mismatch: {path}\n"
            f"  expected: {expected.strip().lower()}\n"
            f"  actual:   {actual}"
        )
    log.info("Checksum OK (%s): %s", label, path)


def ensure_dfu_zip(fw: Firmware, *, nrfutil: Path, cache: Path) -> Path:
    """Return a ready DFU zip: use the configured one, or pack the hex on demand."""
    if fw.dfu_zip:
        path = Path(fw.dfu_zip).expanduser()
        if not path.exists():
            raise FlashError(f"DFU zip not found: {path}")
        verify_asset(path, fw.sha256, label="dfu_zip")
        return path

    if fw.hex_file:
        from .pack import make_dfu_zip

        hex_path = Path(fw.hex_file).expanduser()
        if not hex_path.exists():
            raise FlashError(f"Source hex not found: {hex_path}")
        verify_asset(hex_path, fw.sha256, label="hex_file")

        cache.mkdir(parents=True, exist_ok=True)
        out = cache / f"{fw.name.replace(' ', '_').replace('/', '_')}.dfu.zip"
        info = make_dfu_zip(
            hex_path, out,
            nrfutil=nrfutil, hw_version=fw.hw_version, sd_req=fw.sd_req,
        )
        log.info("Packed %s (%d bytes, %d pages)", out, info["bin_size"], info["pages"])
        return out

    raise FlashError(f"Firmware '{fw.name}' has neither dfu_zip nor hex_file")


def flash(
    fw: Firmware,
    *,
    nrfutil: Path,
    port: str,
    zip_path: Path,
    verify_timeout: int = 30,
) -> Device:
    """Flash a firmware and verify the resulting USB ID. Returns the device."""
    cmd = [
        str(nrfutil), "dfu", "usb-serial",
        "-pkg", str(zip_path),
        "-p", port,
        "-b", str(fw.baud),
    ]
    log.info("Flashing %s -> %s", zip_path, port)
    proc = subprocess.run(cmd, capture_output=True, text=True)
    if proc.returncode != 0:
        raise FlashError(
            "DFU failed. Output:\n" + (proc.stdout + proc.stderr)[-2000:]
        )
    if "Device programmed" not in proc.stdout:
        # Some nrfutil versions exit 0 without that exact string; treat as
        # success but warn so the user can verify themselves.
        log.warning("DFU exited 0 but 'Device programmed' not seen in output")

    # Wait for the device to re-enumerate as the target firmware.
    deadline = time.monotonic() + verify_timeout
    while time.monotonic() < deadline:
        dev = detect()
        if dev and fw.matches(dev):
            log.info("Verified: %s (%s)", dev.description, dev.id)
            return dev
        time.sleep(1)
    current = detect()
    raise FlashError(
        f"Flashing completed but device did not become {fw.usb_id} "
        f"(currently: {current.id if current else 'none'})"
    )
