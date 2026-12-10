"""Tests for the controlled firmware update manifest."""

from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "src"))

from nrf_dongle import update  # noqa: E402
from nrf_dongle.config import DEFAULT_CONFIG_PATH, load_config  # noqa: E402


class UpdateTests(unittest.TestCase):
    def test_version_key(self):
        self.assertEqual(update._version_key("1.29.0"), (1, 29, 0))
        self.assertEqual(update._version_key("v0.8.0"), (0, 8, 0))

    def test_offline_manifest_matches_bundled_versions(self):
        sources = update.load_sources(offline=True)
        cfg = load_config(DEFAULT_CONFIG_PATH)
        with tempfile.TemporaryDirectory() as td:
            with patch.object(update, "STATE_PATH", Path(td) / "state.json"):
                rows = update.check_updates(cfg, sources)
        self.assertTrue(rows)
        for key, current, available, status in rows:
            self.assertEqual(
                status, "current", f"{key}: current={current}, available={available}"
            )


if __name__ == "__main__":
    unittest.main()
