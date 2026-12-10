"""Build a page-aligned Nordic legacy DFU zip from an application .hex.

The nRF52840 Open DFU Bootloader accepts the final DFU data object only in full
4096-byte pages. A short tail object is silently truncated to 2048 bytes, which
then fails CRC validation. So we pad the firmware with 0xFF up to a 4096 boundary.

Quirk: nrfutil 5.2's ``pkg generate`` emits a .bin whose length equals
``(hex max_addr - hex min_addr + 1) + 3`` bytes (it overcounts the last Intel-HEX
record by 3). Therefore we target a hex span of ``4096k - 3`` so the emitted bin
is exactly ``4096k`` bytes.
"""

from __future__ import annotations

import logging
import subprocess
import tempfile
import zipfile
from pathlib import Path

log = logging.getLogger(__name__)

PAGE = 4096
NRFUTIL_EXTRA = 3  # nrfutil 5.2 emits bin = hex_span + 3


class PackError(RuntimeError):
    pass


def _import_intelhex():
    try:
        from intelhex import IntelHex  # type: ignore
        return IntelHex
    except ImportError as exc:  # pragma: no cover
        raise PackError(
            "intelhex is required for packing. Install with: pip install intelhex"
        ) from exc


def aligned_hex(src: Path, dst: Path) -> tuple[int, int]:
    """Write a page-aligned (padded) copy of ``src`` hex. Return (orig_size, bin_size)."""
    IntelHex = _import_intelhex()
    ih = IntelHex(str(src))
    start = ih.minaddr()
    raw_size = ih.maxaddr() - start + 1
    pages = (raw_size + PAGE - 1) // PAGE
    bin_target = pages * PAGE
    hex_target = bin_target - NRFUTIL_EXTRA

    out = IntelHex()
    out.puts(start, ih.tobinstr())
    fill_start = start + raw_size
    fill_end = start + hex_target
    if fill_end > fill_start:
        for addr in range(fill_start, fill_end):
            out[addr] = 0xFF
    out.write_hex_file(str(dst))
    return raw_size, bin_target


def make_dfu_zip(
    hex_path: Path,
    out_zip: Path,
    *,
    nrfutil: Path,
    hw_version: int = 52,
    sd_req: str = "0x00",
    app_version: int = 1,
) -> dict:
    """Create a page-aligned DFU zip. Returns info dict with bin_size/pages."""
    if not hex_path.exists():
        raise PackError(f"hex file not found: {hex_path}")
    out_zip.parent.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory() as td:
        aligned = Path(td) / "aligned.hex"
        raw_size, bin_target = aligned_hex(hex_path, aligned)
        cmd = [
            str(nrfutil), "pkg", "generate",
            "--hw-version", str(hw_version),
            "--application", str(aligned),
            "--application-version", str(app_version),
            "--sd-req", sd_req,
            str(out_zip),
        ]
        proc = subprocess.run(cmd, capture_output=True, text=True)
        if proc.returncode != 0:
            raise PackError("nrfutil pkg generate failed:\n" + (proc.stderr or proc.stdout)[-2000:])

    with zipfile.ZipFile(out_zip) as z:
        bins = [n for n in z.namelist() if n.endswith(".bin")]
        if not bins:
            raise PackError("generated zip has no .bin file")
        bin_size = len(z.read(bins[0]))
    if bin_size % PAGE:
        raise PackError(
            f"bin size {bin_size} is not a multiple of {PAGE}; "
            f"DFU will fail CRC on the tail object"
        )
    return {
        "raw_hex_size": raw_size,
        "bin_size": bin_size,
        "pages": bin_size // PAGE,
        "out_zip": str(out_zip),
    }
