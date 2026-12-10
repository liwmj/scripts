"""Cross-platform detection of the nRF52840 Dongle by VID:PID.

Known VID:PID values:
  1915:521f  Open DFU Bootloader (nRF5 SDK legacy secure DFU)
  1915:522a  nRF Sniffer for Bluetooth LE
  1915:154b  nRF Sniffer for 802.15.4 / Zigbee
  f055:9802  MicroPython (MicroPython generic VID/PID, not Nordic's)
"""

from __future__ import annotations

import platform
import re
import subprocess
import time
from dataclasses import dataclass

VID_NORDIC = "1915"
PID_DFU = "521f"
PID_BLE = "522a"
PID_ZIGBEE = "154b"
VID_MICROPYTHON = "f055"
PID_MICROPYTHON = "9802"

WATCHED = {
    f"{VID_NORDIC}:{PID_DFU}": "Open DFU Bootloader",
    f"{VID_NORDIC}:{PID_BLE}": "BLE Sniffer",
    f"{VID_NORDIC}:{PID_ZIGBEE}": "Zigbee/802.15.4 Sniffer",
    f"{VID_MICROPYTHON}:{PID_MICROPYTHON}": "MicroPython REPL",
}
DFU_ID = f"{VID_NORDIC}:{PID_DFU}"


@dataclass(frozen=True)
class Device:
    vid: str
    pid: str
    port: str | None = None

    @property
    def id(self) -> str:
        return f"{self.vid}:{self.pid}"

    @property
    def description(self) -> str:
        return WATCHED.get(self.id, "Unknown firmware")

    @property
    def in_dfu(self) -> bool:
        return self.id == DFU_ID


def _run(cmd: list[str]) -> str:
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=10).stdout
    except Exception:
        return ""


def _vid_pid_from_pyserial() -> list[tuple[str, str, str | None]]:
    """Preferred path: pyserial maps VID/PID to the actual serial port."""
    try:
        from serial.tools import list_ports  # type: ignore
    except ImportError:
        return []

    result: list[tuple[str, str, str | None]] = []
    try:
        for info in list_ports.comports():
            if info.vid is None or info.pid is None:
                continue
            vid = f"{info.vid:04x}"
            pid = f"{info.pid:04x}"
            result.append((vid, pid, info.device or None))
    except Exception:
        return []
    return result


def _serial_ports() -> list[str]:
    """Fallback serial-port enumeration when pyserial is unavailable."""
    system = platform.system()
    if system in ("Linux", "Darwin"):
        out = _run(["ls", "/dev"])
        prefixes = (
            ("ttyACM", "ttyUSB") if system == "Linux"
            else ("cu.usbmodem", "tty.usbmodem")
        )
        return sorted(f"/dev/{n}" for n in out.split() if n.startswith(prefixes))
    return []


def _ids_from_system() -> list[tuple[str, str]]:
    """Fallback VID/PID enumeration when pyserial is unavailable."""
    system = platform.system()
    ids: list[tuple[str, str]] = []

    if system == "Linux":
        out = _run(["lsusb"])
        ids = [
            (m.group(1).lower(), m.group(2).lower())
            for m in re.finditer(r"ID\s+([0-9a-fA-F]{4}):([0-9a-fA-F]{4})", out)
        ]

    elif system == "Darwin":
        out = _run(["system_profiler", "SPUSBDataType"])
        # Pair each ID with the nearest opposite ID in following lines.
        events: list[tuple[str, str]] = []
        for line in out.splitlines():
            m_vid = re.search(r"Vendor ID:\s*0x([0-9a-fA-F]{4})", line)
            m_pid = re.search(r"Product ID:\s*0x([0-9a-fA-F]{4})", line)
            if m_vid:
                events.append(("v", m_vid.group(1).lower()))
            if m_pid:
                events.append(("p", m_pid.group(1).lower()))
        for idx, (kind, value) in enumerate(events):
            opposite = "p" if kind == "v" else "v"
            for other_kind, other_value in events[idx + 1: idx + 4]:
                if other_kind == opposite:
                    pair = (value, other_value) if kind == "v" else (other_value, value)
                    if pair not in ids:
                        ids.append(pair)
                    break

    elif system == "Windows":
        ps = (
            "Get-PnpDevice -Class USB | Where-Object { $_.DeviceID -match "
            "'VID_([0-9A-F]{4})&PID_([0-9A-F]{4})' } | "
            "ForEach-Object { $matches[1] + ':' + $matches[2] }"
        )
        out = _run(["powershell", "-NoProfile", "-Command", ps])
        ids = [
            (m.group(1).lower(), m.group(2).lower())
            for m in re.finditer(r"([0-9a-fA-F]{4}):([0-9a-fA-F]{4})", out)
        ]

    return ids


def detect() -> Device | None:
    """Return the first watched device currently attached, or None."""
    for vid, pid, port in _vid_pid_from_pyserial():
        if f"{vid}:{pid}" in WATCHED:
            return Device(vid=vid, pid=pid, port=port)

    ports = _serial_ports()
    port = ports[0] if ports else None
    for vid, pid in _ids_from_system():
        if f"{vid}:{pid}" in WATCHED:
            return Device(vid=vid, pid=pid, port=port)
    return None


def wait_for_dfu(timeout: int = 180, poll: float = 2.0) -> Device | None:
    """Poll until the device enters DFU mode, or time out."""
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        dev = detect()
        if dev and dev.in_dfu:
            return dev
        time.sleep(poll)
    return None
