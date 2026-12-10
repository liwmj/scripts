"""Idempotent patches for nrfutil 5.2.0 to make legacy USB-Serial DFU work on Python 3.

Why this exists
---------------
nrfutil 5.2.0 is the last version with the ``dfu usb-serial`` command that talks
to the nRF5 SDK Open DFU Bootloader (the bootloader on nRF52840 Dongles). But it
was written for Python 2 and has several issues on Python 3. In addition, its
``try_to_recover()`` logic bady interacts with stale DFU state left in flash by
a previous failed programming attempt.

Every patch below is:
  * exact (matched against the verified 5.2.0 source), and
  * idempotent (already-patched files are left untouched).

The patches are verified against the diff produced on 2026-12-09. Debug-only
``print`` statements used during that investigation are intentionally NOT
included here.
"""

from __future__ import annotations

import logging
from pathlib import Path

log = logging.getLogger(__name__)

# A patch is (description, old, new). If ``old`` is found it is replaced by
# ``new``; if ``new`` is already present the patch is considered applied.
Patch = tuple[str, str, str]


DFU_TRANSPORT_PATCHES: list[Patch] = [
    (
        "pyserial needs bytes-like object (Slip.encode returns list of ints)",
        "        packet = Slip.encode(data)\n"
        "        logger.log(TRANSPORT_LOGGING_LEVEL, 'SLIP: --> ' + str(data))",
        "        packet = Slip.encode(data)\n"
        "        packet = bytes(bytearray(packet))\n"
        "        logger.log(TRANSPORT_LOGGING_LEVEL, 'SLIP: --> ' + str(data))",
    ),
    (
        "force clean init-packet upload (ignore stale flash state)",
        "        if try_to_recover():\n"
        "            return\n",
        "        # FORCE CLEAN: always (re)send init packet from scratch\n"
        "        # if try_to_recover():\n"
        "        #     return\n",
    ),
    (
        "force clean firmware upload (start object at offset 0, crc 0)",
        "        response = self.__select_data()\n"
        "        try_to_recover()\n",
        "        response = self.__select_data()\n"
        "        # FORCE CLEAN REFLASH: ignore stale object state left by a previous\n"
        "        # failed DFU. Without this, try_to_recover() mis-detects a resume\n"
        "        # and CRC validation never matches.\n"
        "        response['offset'] = 0\n"
        "        response['crc'] = 0\n",
    ),
    (
        "SetPRN: map(ord, bytes) -> list(bytes) (py3 bytes iteration yields int)",
        "            + map(ord, struct.pack('<H', self.prn)))",
        "            + list(struct.pack('<H', self.prn)))",
    ),
    (
        "CreateObject: map(ord, bytes) -> list(bytes)",
        "                                            + map(ord, struct.pack('<L', size)))",
        "                                            + list(struct.pack('<L', size)))",
    ),
    (
        "stream chunk step: float division -> floor division (range needs int)",
        "        for i in range(0, len(data), (self.mtu-1)/2 - 1):",
        "        for i in range(0, len(data), (self.mtu-1)//2 - 1):",
    ),
    (
        "stream chunk slice: float division -> floor division",
        "            to_transmit = data[i:i + (self.mtu-1)/2 - 1 ]",
        "            to_transmit = data[i:i + (self.mtu-1)//2 - 1 ]",
    ),
    (
        "WriteObject payload: map(ord, bytes) -> list(bytes)",
        "            self.dfu_adapter.send_message(map(ord, to_transmit))",
        "            self.dfu_adapter.send_message(list(to_transmit))",
    ),
]

INIT_PACKET_PATCHES: list[Patch] = [
    (
        "protobuf BootValidation.bytes expects bytes, not str",
        "boot_validation.append(pb.BootValidation(type=x.value, bytes=boot_validation_bytes[i]))",
        "boot_validation.append(pb.BootValidation(type=x.value, "
        "bytes=(boot_validation_bytes[i] if isinstance(boot_validation_bytes[i], bytes) "
        "else boot_validation_bytes[i].encode())))",
    ),
]

# patches applied after the global xrange -> range rename; Python 3 range()
# rejects float bounds coming out of nrfhex address calculations.
INTELHEX_PATCHES: list[Patch] = [
    (
        "tobinarray range bounds must be int",
        "        for i in range(start, end+1):",
        "        for i in range(int(start), int(end)+1):",
    ),
    (
        "second tobinarray range bounds must be int",
        "        for addr in range(start, end+1):",
        "        for addr in range(int(start), int(end)+1):",
    ),
    (
        "_tobinstr_really returns bytes, not latin-1 str",
        "        return asstr(self._tobinarray_really(start, end, pad, size).tostring())",
        "        return self._tobinarray_really(start, end, pad, size).tobytes()",
    ),
]

# Global Python-2 -> Python-3 renames applied to every .py under nordicsemi/.
PY2_TO_PY3: list[tuple[str, str]] = [
    (".iteritems()", ".items()"),
    (".itervalues()", ".values()"),
    (".iterkeys()", ".keys()"),
    ("xrange(", "range("),
    ("unicode(", "str("),
]

# Marker used to decide whether an environment has been patched.
MARKER = "FORCE CLEAN REFLASH"


def _read(path: Path) -> str:
    # Normalize line endings: upstream tarball uses CRLF in places.
    return path.read_bytes().replace(b"\r\n", b"\n").replace(b"\r", b"\n").decode("utf-8")


def apply_patches(path: Path, patches: list[Patch], *, label: str) -> list[str]:
    """Apply a list of patches to a file, returning human-readable changes."""
    text = _read(path)
    original = text
    changes: list[str] = []
    for desc, old, new in patches:
        if old in text:
            text = text.replace(old, new)
            changes.append(f"  + {desc}")
        elif new in text:
            log.debug("%s: already applied: %s", label, desc)
        else:
            log.warning("%s: pattern not found (skipped): %s", label, desc)
    if text != original:
        path.write_text(text, encoding="utf-8")
    return changes


def apply_py2_to_py3(site_packages: Path) -> list[str]:
    """Apply global py2->py3 renames to all nordicsemi/*.py files."""
    root = site_packages / "nordicsemi"
    changes: list[str] = []
    if not root.is_dir():
        return changes
    for path in root.rglob("*.py"):
        text = _read(path)
        original = text
        for old, new in PY2_TO_PY3:
            text = text.replace(old, new)
        if text != original:
            path.write_text(text, encoding="utf-8")
            changes.append(f"  + py2->py3 renames: {path.relative_to(site_packages)}")
    return changes


def patch_nrfutil(site_packages: Path) -> list[str]:
    """Patch an installed nrfutil 5.2.0. Idempotent. Returns change log."""
    transport = site_packages / "nordicsemi" / "dfu" / "dfu_transport_serial.py"
    init_pb = site_packages / "nordicsemi" / "dfu" / "init_packet_pb.py"
    missing = [str(p) for p in (transport, init_pb) if not p.exists()]
    if missing:
        raise FileNotFoundError("nrfutil 5.2 files not found: " + ", ".join(missing))

    changes: list[str] = []
    changes += apply_patches(transport, DFU_TRANSPORT_PATCHES, label="dfu_transport_serial.py")
    changes += apply_patches(init_pb, INIT_PACKET_PATCHES, label="init_packet_pb.py")
    changes += apply_py2_to_py3(site_packages)

    intelhex = site_packages / "nordicsemi" / "dfu" / "intelhex" / "__init__.py"
    if intelhex.exists():
        changes += apply_patches(intelhex, INTELHEX_PATCHES, label="intelhex/__init__.py")

    return changes


def is_patched(site_packages: Path) -> bool:
    """Return True if the nrfutil installation carries our clean-reflash marker."""
    transport = site_packages / "nordicsemi" / "dfu" / "dfu_transport_serial.py"
    if not transport.exists():
        return False
    try:
        return MARKER in _read(transport)
    except OSError:
        return False
