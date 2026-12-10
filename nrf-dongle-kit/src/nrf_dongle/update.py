"""Controlled firmware updates: user-triggered download, verify and pack.

The bundled firmware remains the deterministic default. `update --install`
downloads an upstream asset listed in the reviewed manifest, checks its SHA256,
extracts the nRF52840 Dongle hex when needed, packs it into a page-aligned DFU
zip, and records a local override used by `flash`.
"""

from __future__ import annotations

import json
import logging
import re
import shutil
import tempfile
import urllib.request
import zipfile
from pathlib import Path

from .config import Config, Firmware
from .env import build_env
from .flash import sha256_file, verify_asset
from .pack import make_dfu_zip

log = logging.getLogger(__name__)

REMOTE_SOURCES_URL = (
    "https://raw.githubusercontent.com/liwmj/nrf-dongle-kit/main/firmware-sources.json"
)
LOCAL_SOURCES_PATH = Path(__file__).resolve().parent / "firmware-sources.json"
STATE_PATH = Path.home() / ".nrf-dongle-update.json"

SOURCE_ALIASES = {"zigbee-from-hex": "zigbee"}


class UpdateError(RuntimeError):
    pass


def _version_key(value: str) -> tuple[int, ...]:
    return tuple(int(x) for x in re.findall(r"\d+", value or ""))


def load_sources(source: str | None = None, *, offline: bool = False) -> dict:
    """Load the reviewed firmware source manifest."""
    if source and source.startswith(("http://", "https://")):
        return _fetch_json(source)
    if source:
        path = Path(source).expanduser().resolve()
        if not path.exists():
            raise UpdateError(f"firmware source manifest not found: {path}")
        return json.loads(path.read_text(encoding="utf-8"))
    if not offline:
        try:
            return _fetch_json(REMOTE_SOURCES_URL)
        except Exception as exc:
            log.warning("Remote manifest unavailable (%s); using bundled manifest", exc)
    if not LOCAL_SOURCES_PATH.exists():
        raise UpdateError("no firmware source manifest available")
    return json.loads(LOCAL_SOURCES_PATH.read_text(encoding="utf-8"))


def _fetch_json(url: str) -> dict:
    with urllib.request.urlopen(url, timeout=20) as response:
        return json.loads(response.read().decode("utf-8"))


def _source_for_key(key: str, sources: dict) -> dict | None:
    key = SOURCE_ALIASES.get(key, key)
    return sources.get("sources", {}).get(key)


def load_state() -> dict:
    if not STATE_PATH.exists():
        return {}
    try:
        data = json.loads(STATE_PATH.read_text(encoding="utf-8"))
    except Exception:
        log.warning("Ignoring unreadable update state: %s", STATE_PATH)
        return {}
    return data if isinstance(data, dict) else {}


def save_state(state: dict) -> None:
    STATE_PATH.write_text(json.dumps(state, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def apply_overrides(cfg: Config) -> list[str]:
    """Point configured firmwares at locally installed updates, if present."""
    state = load_state()
    changed: list[str] = []
    for key, fw in cfg.firmwares.items():
        item = state.get(key)
        if not item:
            continue
        path = Path(item.get("zip", "")).expanduser()
        if not path.exists():
            log.warning("Update for %s missing; using bundled firmware", key)
            continue
        fw.dfu_zip = str(path)
        fw.hex_file = None
        fw.sha256 = str(item.get("sha256", "")).lower()
        fw.version = str(item.get("version", fw.version))
        changed.append(f"{key} -> {fw.version}")
    if changed:
        log.info("Using local firmware updates: %s", ", ".join(changed))
    return changed


def check_updates(cfg: Config, sources: dict) -> list[tuple[str, str, str, str]]:
    """Return rows of (key, current, available, status)."""
    state = load_state()
    rows: list[tuple[str, str, str, str]] = []
    for key, fw in cfg.firmwares.items():
        source = _source_for_key(key, sources)
        if not source:
            continue
        current = state.get(key, {}).get("version") or fw.version or "bundled"
        available = str(source.get("version", ""))
        ckey, akey = _version_key(current), _version_key(available)
        if not ckey or not akey:
            status = "unknown"
        elif akey > ckey:
            status = "UPGRADE"
        elif akey < ckey:
            status = "LOCAL_NEWER"
        else:
            status = "current"
        rows.append((key, current, available, status))
    return rows


def _download(url: str, dst: Path) -> None:
    dst.parent.mkdir(parents=True, exist_ok=True)
    log.info("Downloading %s", url)
    with urllib.request.urlopen(url, timeout=120) as response, dst.open("wb") as out:
        shutil.copyfileobj(response, out)


def _extract_hex(archive_path: Path, source: dict, dst: Path) -> None:
    kind = source.get("archive", "zip")
    if kind == "hex":
        shutil.copyfile(archive_path, dst)
        return
    if kind != "zip":
        raise UpdateError(f"unsupported archive type: {kind}")

    with zipfile.ZipFile(archive_path) as zf:
        member = source.get("member")
        if not member:
            suffix = source.get("member_suffix", "")
            matches = [n for n in zf.namelist() if suffix and n.endswith(suffix)]
            if len(matches) != 1:
                raise UpdateError(
                    f"expected exactly one hex matching {suffix!r}, found {len(matches)}"
                )
            member = matches[0]
        data = zf.read(member)
    dst.write_bytes(data)


def install_update(
    name: str,
    *,
    cfg: Config,
    sources: dict,
    nrfutil: Path | None = None,
) -> dict:
    """Download, verify, pack and install one firmware update."""
    key = name.lower()
    source = _source_for_key(key, sources)
    if not source:
        raise UpdateError(f"unknown firmware for update: {name}")

    version = str(source["version"])
    url = str(source["url"])
    expected_upstream = str(source.get("sha256", "")).lower()
    cache = Path(cfg.cache).expanduser()
    download_dir = cache / "downloads"
    output_dir = cache / "firmwares"

    ext = ".hex" if source.get("archive") == "hex" else ".zip"
    raw_path = download_dir / f"{key}-{version}-{expected_upstream[:10]}{ext}"
    if not raw_path.exists():
        _download(url, raw_path)
    verify_asset(raw_path, expected_upstream, label="upstream")

    with tempfile.TemporaryDirectory() as td:
        hex_path = Path(td) / "firmware.hex"
        _extract_hex(raw_path, source, hex_path)
        if nrfutil is None:
            nrfutil = build_env(Path(cfg.venv).expanduser())
        out_zip = output_dir / f"{key}-{version}.dfu.zip"
        info = make_dfu_zip(
            hex_path,
            out_zip,
            nrfutil=nrfutil,
            hw_version=int(source.get("hw_version", 52)),
            sd_req=str(source.get("sd_req", "0x00")),
        )
        log.info(
            "Packed %s: %d bytes, %d pages", out_zip, info["bin_size"], info["pages"]
        )

    state = load_state()
    state[key] = {
        "version": version,
        "zip": str(out_zip),
        "sha256": sha256_file(out_zip),
        "usb_id": str(source.get("usb_id", "")),
        "source_url": url,
    }
    save_state(state)
    fw: Firmware | None = cfg.firmwares.get(key)
    if fw:
        apply_overrides(cfg)
    return state[key]
