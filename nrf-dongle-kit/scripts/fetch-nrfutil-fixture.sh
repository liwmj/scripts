#!/usr/bin/env bash
# Fetch the upstream nrfutil 5.2.0 source fixture needed by tests/test_patches.py.
# The fixture is intentionally NOT vendored in the public repository.
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
tmp_dir="$(mktemp -d)"
archive="$tmp_dir/nrfutil-5.2.0.tar.gz"

python3 - "$archive" <<'PY'
import json
import sys
import urllib.request

archive = sys.argv[1]
with urllib.request.urlopen("https://pypi.org/pypi/nrfutil/5.2.0/json", timeout=30) as r:
    data = json.load(r)
url = next(item["url"] for item in data["urls"] if item["packagetype"] == "sdist")
with urllib.request.urlopen(url, timeout=60) as r, open(archive, "wb") as f:
    f.write(r.read())
print(url)
PY

tar xzf "$archive" -C "$tmp_dir"
mkdir -p "$repo_root/nrfutil-5.2.0"
cp -R "$tmp_dir/nrfutil-5.2.0/nordicsemi" "$repo_root/nrfutil-5.2.0/"
echo "Fixture ready at $repo_root/nrfutil-5.2.0/nordicsemi"
