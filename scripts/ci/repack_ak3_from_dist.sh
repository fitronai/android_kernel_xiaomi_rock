#!/usr/bin/env bash
# Repack UndergroundKernel 3-stage AnyKernel3 ZIP (boot + vendor_boot + vendor_dlkm)
# from a freshly built Kleaf dist bundle (2-DIST_*.tar.gz).
#
# Usage:
#   scripts/ci/repack_ak3_from_dist.sh \
#     --base-zip /path/to/UndergroundKernel-6.12.97-KSUNext-AK3.zip \
#     --dist-tar /path/to/2-DIST_*.tar.gz \
#     --out-zip  /path/to/output.zip \
#     [--kernel-string "UndergroundKernel+ 6.12 (rock) SukiSU+KPM+SUSFS"]
set -euo pipefail
export PATH="$PATH:/sbin:/usr/sbin"

BASE_ZIP=""
DIST_TAR=""
OUT_ZIP=""
KERNEL_STRING=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --base-zip)      BASE_ZIP="$2"; shift 2 ;;
    --dist-tar)      DIST_TAR="$2"; shift 2 ;;
    --out-zip)       OUT_ZIP="$2"; shift 2 ;;
    --kernel-string) KERNEL_STRING="$2"; shift 2 ;;
    *) echo "Unknown arg: $1" >&2; exit 2 ;;
  esac
done

[ -f "$BASE_ZIP" ] || { echo "ERROR: --base-zip not found: $BASE_ZIP" >&2; exit 1; }
[ -f "$DIST_TAR" ] || { echo "ERROR: --dist-tar not found: $DIST_TAR" >&2; exit 1; }
[ -n "$OUT_ZIP" ]  || { echo "ERROR: --out-zip required" >&2; exit 1; }

for tool in unzip zip tar depmod fsck.erofs mkfs.erofs gzip strings python3; do
  command -v "$tool" >/dev/null 2>&1 || { echo "ERROR: required tool missing: $tool" >&2; exit 1; }
done

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

AK3="$TMP/ak3"
DIST="$TMP/dist"
MODPOOL="$TMP/modpool"
VDLKM="$TMP/vdlkm"
mkdir -p "$AK3" "$DIST" "$MODPOOL" "$VDLKM"

echo "[+] Unpacking base AK3 zip: $BASE_ZIP"
unzip -q "$BASE_ZIP" -d "$AK3"

echo "[+] Unpacking Kleaf dist bundle: $DIST_TAR"
tar -xzf "$DIST_TAR" -C "$DIST"

[ -f "$DIST/Image.gz" ] || { echo "ERROR: Image.gz missing in dist tar" >&2; exit 1; }

# Extract kernel release string from Image.gz (e.g. 6.12.97-Underground-r3) without SIGPIPE
KVER="$(python3 - "$DIST/Image.gz" <<'PY'
import gzip, re, sys
data = gzip.open(sys.argv[1], "rb").read()
m = re.search(rb"Linux version ([0-9]+\.[^\s\x00]+)", data)
print(m.group(1).decode("ascii") if m else "")
PY
)"
[ -n "$KVER" ] || { echo "ERROR: could not detect Linux version string from Image.gz" >&2; exit 1; }
echo "[+] New kernel release: $KVER"

# Index all freshly compiled .ko modules (both in-tree from modules_staging_dir.tar.gz and out-of-tree in dist/)
if [ -f "$DIST/modules_staging_dir.tar.gz" ]; then
  mkdir -p "$DIST/in_tree"
  tar -xzf "$DIST/modules_staging_dir.tar.gz" -C "$DIST/in_tree"
  while IFS= read -r -d '' ko; do
    cp -f "$ko" "$MODPOOL/$(basename "$ko")"
  done < <(find "$DIST/in_tree" -type f -name '*.ko' -print0)
fi

while IFS= read -r -d '' ko; do
  cp -f "$ko" "$MODPOOL/$(basename "$ko")"
done < <(find "$DIST" -maxdepth 2 -type f -name '*.ko' -print0)

POOL_COUNT="$(find "$MODPOOL" -maxdepth 1 -type f -name '*.ko' | wc -l)"
echo "[+] Indexed $POOL_COUNT freshly compiled .ko modules"

# Helper: replace .ko files in a flat module dir from MODPOOL and regenerate depmod metadata
update_module_dir() {
  local target_dir="$1"
  local dep_prefix="$2" # e.g. /lib/modules/ or /vendor/lib/modules/
  local label="$3"
  local replaced=0 missing=0

  echo "[+] Updating $label modules in $target_dir"
  for ko in "$target_dir"/*.ko; do
    [ -f "$ko" ] || continue
    local base
    base="$(basename "$ko")"
    if [ -f "$MODPOOL/$base" ]; then
      cp -f "$MODPOOL/$base" "$ko"
      chmod 644 "$ko"
      replaced=$((replaced + 1))
    else
      echo "  [WARN] $label: $base not found in new build pool (keeping base)" >&2
      missing=$((missing + 1))
    fi
  done
  echo "[+] $label: replaced=$replaced, kept_base=$missing"

  # Regenerate modules.dep / modules.alias / modules.softdep using depmod
  local dep_root="$TMP/depmod_${label}"
  rm -rf "$dep_root"
  mkdir -p "$dep_root/lib/modules/$KVER"
  cp -f "$target_dir"/*.ko "$dep_root/lib/modules/$KVER/"
  : > "$dep_root/lib/modules/$KVER/modules.order"
  : > "$dep_root/lib/modules/$KVER/modules.builtin"
  [ -f "$DIST/modules.builtin" ] && cp -f "$DIST/modules.builtin" "$dep_root/lib/modules/$KVER/modules.builtin"
  [ -f "$DIST/modules.builtin.modinfo" ] && cp -f "$DIST/modules.builtin.modinfo" "$dep_root/lib/modules/$KVER/modules.builtin.modinfo"
  for f in "$target_dir"/*.ko; do
    [ -f "$f" ] && basename "$f"
  done | sort > "$dep_root/lib/modules/$KVER/modules.order"

  depmod -b "$dep_root" "$KVER"

  # Rewrite relative .ko paths in modules.dep to match Android's expected prefix (/lib/modules/ or /vendor/lib/modules/)
  python3 - "$dep_root/lib/modules/$KVER/modules.dep" "$target_dir/modules.dep" "$dep_prefix" <<'PY'
import sys
src, dst, prefix = sys.argv[1], sys.argv[2], sys.argv[3]
out_lines = []
with open(src, encoding="utf-8") as f:
    for line in f:
        line = line.strip()
        if not line:
            continue
        left, _, right = line.partition(":")
        left_fixed = prefix + left.strip().lstrip("/")
        deps = [prefix + d.strip().lstrip("/") for d in right.split() if d.strip()]
        if deps:
            out_lines.append(f"{left_fixed}: {' '.join(deps)}\n")
        else:
            out_lines.append(f"{left_fixed}:\n")
with open(dst, "w", encoding="utf-8") as f:
    f.writelines(out_lines)
PY

  for meta in modules.alias modules.softdep; do
    [ -f "$dep_root/lib/modules/$KVER/$meta" ] && cp -f "$dep_root/lib/modules/$KVER/$meta" "$target_dir/$meta"
  done
}

# Stage 1: boot Image.gz
echo "[+] Updating Stage 1: Image.gz"
cp -f "$DIST/Image.gz" "$AK3/Image.gz"

# Stage 2: vendor_boot dtb & modules
if [ -f "$DIST/mt6789.dtb" ] && [ -f "$AK3/vendor_boot_dtb" ]; then
  echo "[+] Updating Stage 2: vendor_boot_dtb (mt6789.dtb)"
  cp -f "$DIST/mt6789.dtb" "$AK3/vendor_boot_dtb"
fi

if [ -d "$AK3/vendor_boot_modules" ]; then
  update_module_dir "$AK3/vendor_boot_modules" "/lib/modules/" "vendor_boot"
fi

# Stage 3: vendor_dlkm.img (EROFS)
if [ -f "$AK3/vendor_dlkm.img" ]; then
  echo "[+] Updating Stage 3: vendor_dlkm.img (EROFS)"
  fsck.erofs --extract="$VDLKM" "$AK3/vendor_dlkm.img"
  update_module_dir "$VDLKM/lib/modules" "/vendor/lib/modules/" "vendor_dlkm"

  # Ensure canonical permissions
  find "$VDLKM" -type d -exec chmod 755 {} +
  find "$VDLKM" -type f -exec chmod 644 {} +

  # Match original Android vendor_dlkm SELinux file_contexts
  FC="$TMP/vendor_dlkm_file_contexts"
  cat > "$FC" <<'EOF'
/vendor_dlkm(/.*)?         u:object_r:vendor_file:s0
/vendor_dlkm/etc(/.*)?     u:object_r:vendor_configs_file:s0
EOF

  rm -f "$AK3/vendor_dlkm.img"
  mkfs.erofs \
    -z lz4hc,9 \
    -T 0 \
    --all-root \
    --mount-point=/vendor_dlkm \
    --file-contexts="$FC" \
    "$AK3/vendor_dlkm.img" \
    "$VDLKM"
  echo "[+] Rebuilt vendor_dlkm.img ($(du -h "$AK3/vendor_dlkm.img" | awk '{print $1}'))"
fi

# Update kernel.string banner in anykernel.sh if requested
if [ -n "$KERNEL_STRING" ] && [ -f "$AK3/anykernel.sh" ]; then
  sed -i -E "s|^kernel\.string=.*|kernel.string=${KERNEL_STRING}|" "$AK3/anykernel.sh"
fi

# Repack final ZIP
OUT_ABS="$(realpath -m "$OUT_ZIP")"
mkdir -p "$(dirname "$OUT_ABS")"
rm -f "$OUT_ABS"
(cd "$AK3" && zip -qr9 "$OUT_ABS" .)

# Verify ZIP & sample module vermagic match
python3 - "$OUT_ABS" "$KVER" <<'PY'
import re, sys, zipfile
zpath, kver = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(zpath) as z:
    bad = z.testzip()
    if bad:
        raise SystemExit(f"Corrupt ZIP entry: {bad}")
    names = set(z.namelist())
    required = {"anykernel.sh", "Image.gz", "vendor_boot_dtb", "vendor_dlkm.img", "tools/ak3-core.sh"}
    missing = required - names
    if missing:
        raise SystemExit(f"Missing required AK3 entries: {missing}")
    sample_ko = next((n for n in sorted(names) if n.startswith("vendor_boot_modules/") and n.endswith(".ko")), None)
    if sample_ko:
        blob = z.read(sample_ko)
        m = re.search(rb"vermagic=([^\x00]+)", blob)
        vm = m.group(1).decode("utf-8", "replace") if m else "unknown"
        print(f"[+] Sample module {sample_ko} vermagic: {vm}")
        if kver not in vm:
            raise SystemExit(f"ERROR: vermagic mismatch! kernel={kver}, module={vm}")
print(f"[+] Verified repacked 3-stage AK3 ZIP: {zpath} ({len(names)} entries)")
PY
