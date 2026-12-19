#!/usr/bin/env bash
set -euo pipefail

NOMOUNT_REF="${NOMOUNT_REF:-v2.4.0}"
OUT="${OUT:-$PWD/out}"
WORK="${WORK:-${RUNNER_TEMP:-/tmp}/nomount-fetch}"

[[ "$NOMOUNT_REF" =~ ^[A-Za-z0-9._/~^-]+$ ]] \
  || { echo "::error::Invalid NoMount ref: $NOMOUNT_REF"; exit 1; }
command -v curl >/dev/null 2>&1 || { echo "::error::curl is required to download the NoMount module"; exit 1; }
command -v unzip >/dev/null 2>&1 || { echo "::error::unzip is required to verify the NoMount module"; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo "::error::Python 3 is required to parse NoMount release assets"; exit 1; }

mkdir -p "$OUT" "$WORK"
rm -f "$OUT"/4-NOMOUNT-MODULE_*.zip

RELEASE_JSON="$WORK/nomount-release.json"
RELEASE_PAGE="$WORK/nomount-release.html"
if ! curl --fail --show-error --location --retry 3 --retry-delay 2 \
  --connect-timeout 10 --max-time 60 \
  "https://github.com/maxsteeel/nomount/releases/expanded_assets/$NOMOUNT_REF" \
  -o "$RELEASE_PAGE"; then
  echo "::error::Could not fetch NoMount release assets for $NOMOUNT_REF"
  exit 1
fi

read -r NM_NAME NM_URL NM_SHA256 < <(
  python3 - "$RELEASE_PAGE" "$NOMOUNT_REF" <<'PY'
import hashlib
import html.parser
import pathlib
import sys
from urllib.parse import urlparse

page = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
ref = sys.argv[2]
expected_path = f"/maxsteeel/nomount/releases/download/{ref}/"

class Assets(html.parser.HTMLParser):
    def __init__(self):
        super().__init__()
        self.assets = []
        self.digest = None

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "a":
            href = attrs.get("href", "")
            if href.startswith(expected_path) and href.endswith(".zip"):
                self.assets.append(href)
        elif tag == "clipboard-copy":
            value = attrs.get("value", "")
            if value.startswith("sha256:"):
                self.digest = value.removeprefix("sha256:").lower()

parser = Assets()
parser.feed(page)
if not parser.assets:
    raise SystemExit(f"No ZIP assets found for NoMount ref {ref}")

path = parser.assets[0]
parsed = urlparse("https://github.com" + path)
name = pathlib.PurePosixPath(parsed.path).name
if parsed.hostname != "github.com" or not name:
    raise SystemExit("Invalid NoMount asset URL")
digest = parser.digest or "-"
if digest != "-" and (len(digest) != 64 or any(c not in "0123456789abcdef" for c in digest)):
    raise SystemExit("Invalid NoMount asset SHA-256")
print(name, "https://github.com" + path, digest)
PY
)

[[ -n "${NM_NAME:-}" && "$NM_NAME" == "$(basename "$NM_NAME")" ]] \
  || { echo "::error::Invalid NoMount release asset name"; exit 1; }
[[ -n "${NM_URL:-}" ]] || { echo "::error::No downloadable ZIP found in NoMount release"; exit 1; }

NOMOUNT_ZIP="4-NOMOUNT-MODULE_${NM_NAME}"
curl --fail --show-error --location --retry 4 --retry-delay 2 \
  --connect-timeout 10 --max-time 120 "$NM_URL" -o "$OUT/$NOMOUNT_ZIP"
unzip -tq "$OUT/$NOMOUNT_ZIP"
if [ "$NM_SHA256" != "-" ]; then
  echo "$NM_SHA256  $OUT/$NOMOUNT_ZIP" | sha256sum --check --status \
    || { echo "::error::NoMount module SHA-256 mismatch"; exit 1; }
fi
echo "Downloaded and verified NoMount module: $NOMOUNT_ZIP"
