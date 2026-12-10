"""Tests for the bundled, out-of-the-box firmware catalogue."""

from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "src"))

from nrf_dongle.config import DEFAULT_CONFIG_PATH, load_config  # noqa: E402
from nrf_dongle.flash import sha256_file, verify_asset  # noqa: E402


class BundledConfigTests(unittest.TestCase):
    def test_default_config_is_bundled_and_resolves_assets(self):
        cfg = load_config(DEFAULT_CONFIG_PATH)
        for key in ("ble", "zigbee", "micropython"):
            self.assertIn(key, cfg.firmwares)
        for fw in cfg.firmwares.values():
            asset = fw.dfu_zip or fw.hex_file
            self.assertTrue(asset, f"{fw.name} has no asset")
            self.assertTrue(Path(asset).is_absolute(), f"{fw.name} path not resolved")
            self.assertTrue(Path(asset).exists(), f"{fw.name} asset missing: {asset}")

    def test_bundled_checksums_match(self):
        cfg = load_config(DEFAULT_CONFIG_PATH)
        for fw in cfg.firmwares.values():
            asset = Path(fw.dfu_zip or fw.hex_file)
            verify_asset(asset, fw.sha256, label=fw.name)

    def test_no_placeholder_or_toolkit_paths_in_bundled_config(self):
        text = DEFAULT_CONFIG_PATH.read_text(encoding="utf-8")
        self.assertNotIn("/absolute/path", text)
        self.assertNotIn("nrf-dongle-toolkit", text)

    def test_relative_paths_resolve_against_config_file(self):
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            (base / "assets").mkdir()
            asset = base / "assets" / "fake.zip"
            asset.write_bytes(b"fake")
            cfg_path = base / "cfg.json"
            cfg_path.write_text(json.dumps({
                "firmwares": {
                    "demo": {
                        "name": "Demo",
                        "usb_id": "1915:1234",
                        "dfu_zip": "assets/fake.zip",
                    }
                }
            }), encoding="utf-8")

            cfg = load_config(cfg_path)
            self.assertEqual(Path(cfg.get("demo").dfu_zip).resolve(), asset.resolve())
            self.assertEqual(
                sha256_file(Path(cfg.get("demo").dfu_zip)),
                sha256_file(asset),
            )


if __name__ == "__main__":
    unittest.main()
