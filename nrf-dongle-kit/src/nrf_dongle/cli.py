"""Command line interface for nrf-dongle."""

from __future__ import annotations

import argparse
import logging
import sys
from pathlib import Path

from .config import DEFAULT_CONFIG_PATH, Config, load_config
from .device import detect, wait_for_dfu
from .env import EnvError, build_env, env_ok, find_python38, nrfutil_bin
from .flash import FlashError, ensure_dfu_zip, flash, verify_asset
from .pack import PackError, make_dfu_zip
from .update import UpdateError, apply_overrides, check_updates, install_update, load_sources

C_OK = "\033[32m"; C_WARN = "\033[33m"; C_ERR = "\033[31m"; C_INFO = "\033[36m"; C_RST = "\033[0m"


def _ok(msg: str) -> None:
    print(f"{C_OK}[OK]{C_RST} {msg}")


def _info(msg: str) -> None:
    print(f"{C_INFO}[..]{C_RST} {msg}")


def _warn(msg: str) -> None:
    print(f"{C_WARN}[!!]{C_RST} {msg}")


def _err(msg: str) -> None:
    print(f"{C_ERR}[ERR]{C_RST} {msg}", file=sys.stderr)


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(
        prog="nrf-dongle",
        description="One-command firmware switching for nRF52840 Dongle "
                    "(bundled BLE/Zigbee/MicroPython firmware; no toolkit needed).",
    )
    p.add_argument("-c", "--config", type=Path, default=DEFAULT_CONFIG_PATH,
                   help="firmware catalogue JSON (default: bundled catalogue)")
    p.add_argument("-v", "--verbose", action="store_true")
    sub = p.add_subparsers(dest="command", required=True)

    sub.add_parser("status", help="show currently attached firmware")
    sub.add_parser("list", help="list firmwares in the catalogue")
    sub.add_parser("doctor", help="check Python / venv / firmware / device")
    sub.add_parser("verify", help="verify bundled firmware SHA256 checksums")

    u = sub.add_parser("update", help="check or install reviewed firmware updates")
    u.add_argument("--check", action="store_true", help="list current/available versions (default)")
    u.add_argument("--install", metavar="NAME", help="install update: ble, zigbee, micropython, all")
    u.add_argument("--offline", action="store_true", help="use the bundled manifest only")
    u.add_argument("--source", help="path or URL to an alternate firmware-sources.json")

    s = sub.add_parser("setup", help="build/repair the patched nrfutil environment")
    s.add_argument("--python", help="path to Python 3.7-3.10 interpreter")

    s = sub.add_parser("flash", help="flash a firmware (waits for DFU if needed)")
    s.add_argument("firmware", help="firmware key from catalogue")
    s.add_argument("--port", help="serial port (auto-detected if omitted)")
    s.add_argument("--no-wait", action="store_true",
                   help="fail immediately if device is not already in DFU")

    s = sub.add_parser("pack", help="pack a .hex into a page-aligned DFU zip")
    s.add_argument("hex", type=Path)
    s.add_argument("zip", type=Path)
    s.add_argument("--hw-version", type=int, default=52)
    s.add_argument("--sd-req", default="0x00")

    return p


def _check_firmware_assets(cfg: Config) -> list[tuple[str, bool, str]]:
    rows: list[tuple[str, bool, str]] = []
    for key, fw in cfg.firmwares.items():
        path_raw = fw.dfu_zip or fw.hex_file
        label = "dfu_zip" if fw.dfu_zip else "hex_file"
        if not path_raw:
            rows.append((key, False, "no dfu_zip or hex_file"))
            continue
        path = Path(path_raw).expanduser()
        if not path.exists():
            rows.append((key, False, f"missing: {path}"))
            continue
        try:
            verify_asset(path, fw.sha256, label=label)
        except FlashError as exc:
            rows.append((key, False, str(exc)))
        else:
            note = "checksum OK" if fw.sha256 else "present (no checksum configured)"
            rows.append((key, True, f"{label}: {note}"))
    return rows


def cmd_status(args) -> int:
    dev = detect()
    if dev:
        _ok(f"{dev.description} ({dev.id})" + (f" on {dev.port}" if dev.port else ""))
        if dev.in_dfu:
            _warn("In DFU mode - no application firmware running")
    else:
        _warn("No watched device detected")
    return 0


def cmd_list(args) -> int:
    cfg = load_config(args.config)
    apply_overrides(cfg)
    for key, fw in cfg.firmwares.items():
        src = fw.dfu_zip or fw.hex_file or "(none)"
        print(f"  {key:16s} {fw.usb_id:12s} {fw.name:42s} <- {src}")
    return 0


def cmd_verify(args) -> int:
    cfg = load_config(args.config)
    apply_overrides(cfg)
    ok_all = True
    for key, ok, note in _check_firmware_assets(cfg):
        if ok:
            _ok(f"{key}: {note}")
        else:
            ok_all = False
            _err(f"{key}: {note}")
    return 0 if ok_all else 1


def cmd_update(args) -> int:
    cfg = load_config(args.config)
    try:
        sources = load_sources(args.source, offline=args.offline)
    except UpdateError as exc:
        _err(str(exc))
        return 1

    if args.install:
        names = [x.strip().lower() for x in args.install.split(",") if x.strip()]
        if "all" in names:
            names = list(sources.get("sources", {}).keys())
        try:
            nrfutil = build_env(Path(cfg.venv).expanduser())
        except EnvError as exc:
            _err(str(exc))
            return 1
        for name in names:
            try:
                item = install_update(name, cfg=cfg, sources=sources, nrfutil=nrfutil)
            except (UpdateError, EnvError, PackError, OSError) as exc:
                _err(f"{name}: {exc}")
                return 1
            _ok(f"Installed {name} {item['version']} -> {item['zip']}")
            _info(f"Flash it with: nrf-dongle flash {name}")
        return 0

    rows = check_updates(cfg, sources)
    print(f"  {'NAME':16s} {'CURRENT':12s} {'AVAILABLE':12s} STATUS")
    for key, current, available, status in rows:
        print(f"  {key:16s} {current:12s} {available:12s} {status}")
    if any(row[3] == "UPGRADE" for row in rows):
        _info("Run 'nrf-dongle update --install all' or install one firmware by name.")
    elif args.check:
        _ok("All reviewed firmware versions are current.")
    return 0


def cmd_doctor(args) -> int:
    cfg = load_config(args.config)
    apply_overrides(cfg)
    venv = Path(cfg.venv).expanduser()
    py = find_python38()
    if py:
        _ok(f"Python 3.7-3.10 candidate: {py}")
    else:
        _warn("Python 3.7-3.10 candidate: NOT FOUND")

    ready = env_ok(venv)
    (_ok if ready else _warn)(f"venv path: {venv} ({'ready' if ready else 'not ready'})")

    dev = detect()
    (_ok if dev else _warn)(
        f"device: {dev.description + ' (' + dev.id + ')' if dev else 'none'}"
    )

    rows = _check_firmware_assets(cfg)
    bad = [item for item in rows if not item[1]]
    if bad:
        _warn(f"firmware assets: {len(rows) - len(bad)}/{len(rows)} OK")
        for key, _ok_flag, note in bad:
            _warn(f"  {key}: {note}")
    else:
        _ok(f"firmware assets: {len(rows)}/{len(rows)} OK")

    if not py:
        _warn("Install Python 3.8 first: uv python install 3.8")
    return 0


def cmd_setup(args) -> int:
    cfg = load_config(args.config)
    venv = Path(cfg.venv).expanduser()
    try:
        nrfutil = build_env(venv, python=args.python)
    except EnvError as exc:
        _err(str(exc))
        return 1
    _ok(f"nrfutil environment ready: {nrfutil}")
    return 0


def cmd_pack(args) -> int:
    cfg = load_config(args.config)
    venv = Path(cfg.venv).expanduser()
    try:
        nrfutil = build_env(venv)
    except EnvError as exc:
        _err(str(exc))
        return 1
    try:
        info = make_dfu_zip(
            args.hex, args.zip, nrfutil=nrfutil,
            hw_version=args.hw_version, sd_req=args.sd_req,
        )
    except PackError as exc:
        _err(str(exc))
        return 1
    _ok(f"Packed {info['bin_size']} bytes ({info['pages']} pages) -> {info['out_zip']}")
    return 0


def cmd_flash(args) -> int:
    cfg = load_config(args.config)
    apply_overrides(cfg)
    try:
        fw = cfg.get(args.firmware)
    except KeyError as exc:
        _err(str(exc))
        return 1

    venv = Path(cfg.venv).expanduser()
    try:
        nrfutil = build_env(venv)
    except EnvError as exc:
        _err(str(exc))
        return 1

    dev = detect()
    if dev and fw.matches(dev):
        _ok(f"Already running {fw.name}")
        return 0

    if not dev or not dev.in_dfu:
        if args.no_wait:
            _err("Device not in DFU mode (use --no-wait). Enter DFU by holding "
                 "BOOT while plugging in USB.")
            return 1
        _warn("Enter DFU: unplug Dongle, hold BOOT, plug in USB, release after ~1s.")
        dev = wait_for_dfu(180)
        if not dev:
            _err("Timed out waiting for DFU mode")
            return 1
        _ok(f"DFU detected: {dev.id}")

    port = args.port or (dev.port if dev else None)
    if not port:
        _err("Serial port not detected; pass --port explicitly")
        return 1

    cache = Path(cfg.cache).expanduser()
    try:
        zip_path = ensure_dfu_zip(fw, nrfutil=nrfutil, cache=cache)
        result = flash(fw, nrfutil=nrfutil, port=port, zip_path=zip_path)
    except (FlashError, PackError) as exc:
        _err(str(exc))
        return 1

    _ok(f"Now running: {result.description} ({result.id})")
    if fw.hint:
        _info(fw.hint)
    return 0


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    logging.basicConfig(
        level=logging.DEBUG if args.verbose else logging.INFO,
        format="%(levelname)s: %(message)s",
    )
    return {
        "status": cmd_status,
        "list": cmd_list,
        "doctor": cmd_doctor,
        "verify": cmd_verify,
        "update": cmd_update,
        "setup": cmd_setup,
        "flash": cmd_flash,
        "pack": cmd_pack,
    }[args.command](args)


if __name__ == "__main__":  # pragma: no cover
    raise SystemExit(main())
