"""Tests for the nrfutil patch engine (idempotency + exact matching)."""

from __future__ import annotations

import shutil
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))

from nrf_dongle.patches import (  # noqa: E402
    DFU_TRANSPORT_PATCHES,
    INIT_PACKET_PATCHES,
    apply_patches,
    is_patched,
    patch_nrfutil,
)


ORIGINAL = Path(__file__).resolve().parents[1] / "nrfutil-5.2.0" / "nordicsemi"


@unittest.skipUnless(
    ORIGINAL.exists(),
    "nrfutil-5.2.0 fixture not present; run ./scripts/fetch-nrfutil-fixture.sh",
)
class PatchTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.sp = Path(self.tmp.name) / "site-packages"
        (self.sp / "nordicsemi" / "dfu").mkdir(parents=True)
        shutil.copy(
            ORIGINAL / "dfu" / "dfu_transport_serial.py",
            self.sp / "nordicsemi" / "dfu" / "dfu_transport_serial.py",
        )
        shutil.copy(
            ORIGINAL / "dfu" / "init_packet_pb.py",
            self.sp / "nordicsemi" / "dfu" / "init_packet_pb.py",
        )
        (self.sp / "nordicsemi" / "dfu" / "intelhex").mkdir(parents=True)
        shutil.copy(
            ORIGINAL / "dfu" / "intelhex" / "__init__.py",
            self.sp / "nordicsemi" / "dfu" / "intelhex" / "__init__.py",
        )

    def tearDown(self):
        self.tmp.cleanup()

    def test_first_patch_applies_all(self):
        changes = patch_nrfutil(self.sp)
        self.assertTrue(is_patched(self.sp))
        self.assertGreaterEqual(len(changes), len(DFU_TRANSPORT_PATCHES) + len(INIT_PACKET_PATCHES))

    def test_second_patch_is_noop(self):
        patch_nrfutil(self.sp)
        changes = patch_nrfutil(self.sp)
        self.assertEqual(changes, [], "patching twice must be idempotent")

    def test_critical_snippets_present(self):
        patch_nrfutil(self.sp)
        text = (self.sp / "nordicsemi" / "dfu" / "dfu_transport_serial.py").read_text()
        self.assertIn("bytes(bytearray(packet))", text)
        self.assertIn("response['offset'] = 0", text)
        self.assertNotIn("+ map(ord, struct.pack", text)
        self.assertNotIn("DIAG", text, "debug prints must not ship")

        intelhex = (
            self.sp / "nordicsemi" / "dfu" / "intelhex" / "__init__.py"
        ).read_text()
        self.assertIn("range(int(start), int(end)+1)", intelhex)
        self.assertIn(
            "return self._tobinarray_really(start, end, pad, size).tobytes()",
            intelhex,
        )
        self.assertNotIn("for i in range(start, end+1):", intelhex)

    def test_original_is_not_patched(self):
        self.assertFalse(is_patched(ORIGINAL.parent))


if __name__ == "__main__":
    unittest.main()
