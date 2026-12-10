"""Configuration-driven firmware catalogue.

Firmwares are data, not code. The bundled default catalogue points at firmware
assets shipped inside the package, using paths relative to the config file.
"""

from __future__ import annotations

import json
from dataclasses import dataclass, field
from pathlib import Path

from .device import Device


@dataclass
class Firmware:
    name: str
    usb_id: str                      # "vid:pid" expected after flashing
    dfu_zip: str | None = None       # ready-to-flash DFU zip
    hex_file: str | None = None      # source hex (packed on demand)
    sha256: str = ""                 # checksum of dfu_zip or hex_file
    version: str = ""                # bundled/current firmware version
    hw_version: int = 52
    sd_req: str = "0x00"
    baud: int = 115200
    hint: str = ""
    tags: list[str] = field(default_factory=list)

    def matches(self, dev: Device) -> bool:
        return dev.id.lower() == self.usb_id.lower()


@dataclass
class Config:
    firmwares: dict[str, Firmware]
    venv: str = "~/.nrf-dongle-venv"
    cache: str = "~/.nrf-dongle-cache"
    base_dir: Path = Path(".")

    def get(self, key: str) -> Firmware:
        try:
            return self.firmwares[key.lower()]
        except KeyError:
            raise KeyError(
                f"Unknown firmware '{key}'. Available: {', '.join(self.firmwares)}"
            ) from None

    def find_by_usb_id(self, usb_id: str) -> Firmware | None:
        for fw in self.firmwares.values():
            if fw.usb_id.lower() == usb_id.lower():
                return fw
        return None


def _resolve_asset(value: object, base_dir: Path) -> str | None:
    if not value:
        return None
    path = Path(str(value)).expanduser()
    if not path.is_absolute():
        path = base_dir / path
    return str(path.resolve())


def load_config(path: Path) -> Config:
    path = Path(path).expanduser().resolve()
    data = json.loads(path.read_text(encoding="utf-8"))
    base_dir = path.parent

    firmwares: dict[str, Firmware] = {}
    for key, item in data.get("firmwares", {}).items():
        firmwares[key.lower()] = Firmware(
            name=item.get("name", key),
            usb_id=item["usb_id"],
            dfu_zip=_resolve_asset(item.get("dfu_zip"), base_dir),
            hex_file=_resolve_asset(item.get("hex_file"), base_dir),
            sha256=str(item.get("sha256", "")).strip().lower(),
            version=str(item.get("version", "")).strip(),
            hw_version=int(item.get("hw_version", 52)),
            sd_req=str(item.get("sd_req", "0x00")),
            baud=int(item.get("baud", 115200)),
            hint=str(item.get("hint", "")),
            tags=list(item.get("tags", [])),
        )

    return Config(
        firmwares=firmwares,
        venv=str(data.get("venv", "~/.nrf-dongle-venv")),
        cache=str(data.get("cache", "~/.nrf-dongle-cache")),
        base_dir=base_dir,
    )


DEFAULT_CONFIG_PATH = Path(__file__).resolve().parent / "firmwares.json"
