"""Automatic setup / repair of the patched nrfutil 5.2 environment.

nrfutil 5.2.0 is the last release carrying the ``dfu usb-serial`` command that
speaks the nRF5 SDK legacy secure DFU protocol used by the nRF52840 Dongle's
Open DFU Bootloader. It only works on Python 3 with a pinned dependency set and
our patches (see patches.py). This module builds that environment from scratch
or repairs an existing one, idempotently.
"""

from __future__ import annotations

import logging
import os
import shutil
import subprocess
import sys
from pathlib import Path

from .patches import is_patched, patch_nrfutil

log = logging.getLogger(__name__)

# Verified working set (2026-12-09, nRF52840 Dongle, Open DFU Bootloader).
NRFUTIL_VERSION = "5.2.0"
Pinned = {
    "nrfutil": NRFUTIL_VERSION,
    "protobuf": "3.20.3",
    "pyserial": "3.5",
    "click": "7.1.2",
    "pc-ble-driver-py": "0.11.4",
    "enum34": "1.1.10",
}
MIN_PYTHON = (3, 7)
MAX_PYTHON = (3, 10)  # nrfutil 5.2 + old protobuf; 3.8/3.9 preferred


class EnvError(RuntimeError):
    pass


def _run(cmd: list[str], **kw) -> subprocess.CompletedProcess:
    log.info("$ %s", " ".join(cmd))
    return subprocess.run(cmd, check=True, text=True, capture_output=True, **kw)


def _capture(cmd: list[str]) -> str:
    try:
        return subprocess.run(
            cmd, capture_output=True, text=True, timeout=20, check=False
        ).stdout.strip()
    except Exception:
        return ""


def _python_version(py: str) -> tuple[int, int] | None:
    out = _capture([py, "-c", "import sys;print('%d.%d' % sys.version_info[:2])"])
    try:
        major, minor = (int(x) for x in out.splitlines()[0].split("."))
    except Exception:
        return None
    return major, minor


def _acceptable(py: str) -> bool:
    version = _python_version(py)
    return bool(version and MIN_PYTHON <= version <= MAX_PYTHON)


def _resolve_candidate(name: str) -> str | None:
    found = shutil.which(name)
    if found:
        return found
    path = Path(name)
    if path.is_absolute() and path.exists():
        return str(path)
    return None


def find_python38() -> str | None:
    """Locate a suitable Python 3.7-3.10 interpreter (prefer 3.8/3.9)."""
    candidates = [
        "python3.8", "python3.9", "python3.10",
        "/usr/bin/python3", "/usr/local/bin/python3",
        "python3", sys.executable,
    ]
    seen: set[str] = set()
    for name in candidates:
        path = _resolve_candidate(name)
        if not path or path in seen:
            continue
        seen.add(path)
        if _acceptable(path):
            return path

    uv = shutil.which("uv")
    if uv:
        for version in ("3.10", "3.9", "3.8"):
            out = _capture([uv, "python", "find", version])
            for line in out.splitlines():
                path = line.strip()
                if path and path not in seen and _acceptable(path):
                    return path
        log.warning("No Python 3.7-3.10 found; asking uv to install Python 3.8")
        try:
            _run([uv, "python", "install", "3.8"])
        except subprocess.CalledProcessError as exc:
            log.warning("uv python install 3.8 failed: %s", (exc.stderr or "").strip())
        else:
            out = _capture([uv, "python", "find", "3.8"])
            for line in out.splitlines():
                path = line.strip()
                if path and _acceptable(path):
                    return path
    return None


def venv_python(venv_dir: Path) -> Path:
    """Return the interpreter path for a venv on the current platform."""
    if os.name == "nt":
        return venv_dir / "Scripts" / "python.exe"
    return venv_dir / "bin" / "python"


def venv_nrfutil(venv_dir: Path) -> Path:
    """Return the nrfutil executable path for a venv on the current platform."""
    if os.name == "nt":
        return venv_dir / "Scripts" / "nrfutil.exe"
    return venv_dir / "bin" / "nrfutil"


def site_packages_of(venv_dir: Path) -> Path:
    """Return the site-packages dir of a venv, across platform layouts."""
    py = venv_python(venv_dir)
    out = _run([
        str(py), "-c",
        "import sysconfig;print(sysconfig.get_paths()['purelib'])",
    ]).stdout.strip()
    return Path(out)


def env_ok(venv_dir: Path) -> bool:
    """Check whether an existing venv is usable and patched."""
    py = venv_python(venv_dir)
    if not py.exists():
        return False
    try:
        _run([str(py), "-c", "import nordicsemi; import serial"])
    except Exception:
        return False
    return is_patched(site_packages_of(venv_dir))


def build_env(venv_dir: Path, *, python: str | None = None) -> Path:
    """Create (or repair) the patched nrfutil environment. Returns nrfutil bin path."""
    if env_ok(venv_dir):
        log.info("nrfutil env already ready: %s", venv_dir)
        return venv_nrfutil(venv_dir)

    py = python or find_python38()
    if not py:
        raise EnvError(
            "No Python 3.7-3.10 interpreter found. nrfutil 5.2 + protobuf 3.20 "
            "require an older Python. Install one of:\n"
            "    uv python install 3.8\n"
            "    pyenv install 3.8\n"
            "then re-run with --python /path/to/python."
        )

    if not venv_dir.exists():
        log.info("Creating venv with %s at %s", py, venv_dir)
        _run([py, "-m", "venv", str(venv_dir)])
    vpy = venv_python(venv_dir)

    # Upgrade pip tooling first, then install pinned deps in one shot.
    _run([
        str(vpy), "-m", "pip", "install", "--quiet", "--upgrade",
        "pip", "setuptools", "wheel",
    ])
    reqs = [f"{name}=={ver}" for name, ver in Pinned.items()]
    try:
        _run([str(vpy), "-m", "pip", "install", "--quiet", *reqs])
    except subprocess.CalledProcessError as exc:
        raise EnvError(
            "Failed to install pinned nrfutil dependencies. stderr:\n"
            + (exc.stderr or "")[-2000:]
        ) from exc

    sp = site_packages_of(venv_dir)
    changes = patch_nrfutil(sp)
    log.info("Applied %d patches:", len(changes))
    for line in changes:
        log.info("%s", line)

    nrfutil = venv_nrfutil(venv_dir)
    if not nrfutil.exists():
        raise EnvError(f"nrfutil binary missing after install: {nrfutil}")
    return nrfutil


def nrfutil_bin(venv_dir: Path) -> Path:
    return venv_nrfutil(venv_dir)
