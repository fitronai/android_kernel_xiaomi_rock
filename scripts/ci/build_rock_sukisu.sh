#!/usr/bin/env bash
# Automated Kleaf builder for Xiaomi POCO M5 / Redmi 11 Prime 4G (rock / MT6789)
# Linux 6.12 (android16-6.12) with SukiSU-Nova (builtin) + KPM + SUSFS.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
KLEAF_WS="${KLEAF_WS:?KLEAF_WS must point to the synced Kleaf workspace}"
COMMON_DIR="$KLEAF_WS/common"
OUT="${OUT:-$PWD/out}"
WORK="${WORK:-$PWD/work}"
mkdir -p "$OUT" "$WORK"

BRAND="${BRAND:-Underground}"
RUN_NUMBER="${RUN_NUMBER:-0}"
REVISION="${REVISION:-r${RUN_NUMBER}}"
RELEASE_DATE="${RELEASE_DATE:-$(TZ=WIB-7 date +%y.%m.%d)}"
RELEASE="v${RELEASE_DATE}-${REVISION}"

# Override with SHIRKNEKO_BASE_URL when the service host or port changes.
SHIRKNEKO_BASE_URL="${SHIRKNEKO_BASE_URL:-https://git.nya.shirkneko.top:20003}"
SUKISU_REPO="${SUKISU_REPO:-$SHIRKNEKO_BASE_URL/shirkneko/SukiSU.git}"
SUKISU_BRANCH="${SUKISU_BRANCH:-builtin}"
MANAGER_RELEASE_API="${MANAGER_RELEASE_API:-$SHIRKNEKO_BASE_URL/api/v1/repos/shirkneko/SukiSU/releases/tags/manager-ci}"
MANAGER_RELEASE_FALLBACK_API="${MANAGER_RELEASE_FALLBACK_API:-https://codeberg.org/api/v1/repos/zako_nya/SukiSU/releases/tags/manager-ci}"
CUSTOM_MANAGER_PACKAGE_NAME="${CUSTOM_MANAGER_PACKAGE_NAME:-}"
CUSTOM_MANAGER_NAME="${CUSTOM_MANAGER_NAME:-SukiSU Nova}"

if [ -z "$CUSTOM_MANAGER_PACKAGE_NAME" ]; then
  CUSTOM_MANAGER_PACKAGE_NAME="$(python3 - <<'PY'
import secrets
import string
alpha = string.ascii_lowercase
print("com." + "".join(secrets.choice(alpha) for _ in range(5)) + "." + "".join(secrets.choice(alpha) for _ in range(7)))
PY
)"
fi
if ! printf '%s' "$CUSTOM_MANAGER_PACKAGE_NAME" | grep -Eq '^([a-z][a-z0-9]*\.){2,}[a-z][a-z0-9]*$'; then
  echo "::error::CUSTOM_MANAGER_PACKAGE_NAME must be an Android package name, e.g. com.adf.sdffe"
  exit 1
fi

USE_KPM="${USE_KPM:-true}"
KPM_RELEASE_BASE="${KPM_RELEASE_BASE:-$SHIRKNEKO_BASE_URL/shirkneko/SukiSU_KernelPatch_patch/releases/download/kpm-ci}"
KPM_SDK_VERSION="${KPM_SDK_VERSION:-123}"

USE_SUSFS="${USE_SUSFS:-true}"
SUSFS_REPO="${SUSFS_REPO:-https://gitlab.com/simonpunk/susfs4ksu.git}"
SUSFS_BRANCH="${SUSFS_BRANCH:-gki-android16-6.12}"

LTO_MODE="${LTO_MODE:-thin}"
USE_BBR="${USE_BBR:-false}"
USE_ZRAM_LZ4KD="${USE_ZRAM_LZ4KD:-true}"
USE_NETFILTER_TTL_HL="${USE_NETFILTER_TTL_HL:-true}"
USE_UNICODE_CASEFOLD_FIX="${USE_UNICODE_CASEFOLD_FIX:-true}"
USE_HOSTS_REDIRECT="${USE_HOSTS_REDIRECT:-true}"
USE_NOMOUNT="${USE_NOMOUNT:-true}"
NOMOUNT_REPO="${NOMOUNT_REPO:-https://github.com/maxsteeel/nomount.git}"
NOMOUNT_REF="${NOMOUNT_REF:-v2.3.1}"

ANYKERNEL_REPO="${ANYKERNEL_REPO:-https://github.com/Asmodeus7999/AnyKernel3.git}"
ANYKERNEL_BRANCH="${ANYKERNEL_BRANCH:-rock}"

log()   { echo "[+] $*"; }
group() { echo "::group::$*"; printf '%s\n' "$*" > "$OUT/stage.txt"; }
endg()  { echo "::endgroup::"; }
fail()  { echo "::error::$*"; printf '%s\n' "$*" > "$OUT/error.txt"; exit 1; }

retry() {
  local n=1
  until "$@"; do
    [ "$n" -ge 4 ] && return 1
    log "Command failed, retrying $n/3 in $((n * 5))s: $*"
    sleep $((n * 5))
    n=$((n + 1))
  done
}

[[ "$BRAND" =~ ^[A-Za-z0-9_-]{1,20}$ ]] || fail "Invalid BRAND: $BRAND"
[[ "$REVISION" =~ ^r[0-9]+$ ]] || fail "Invalid REVISION: $REVISION"
[[ "$LTO_MODE" == "thin" || "$LTO_MODE" == "none" ]] || fail "Invalid LTO_MODE: $LTO_MODE"
[[ "$SHIRKNEKO_BASE_URL" =~ ^https?://[A-Za-z0-9.-]+(:[0-9]{1,5})?$ ]] \
  || fail "Invalid SHIRKNEKO_BASE_URL: expected an HTTP(S) origin, e.g. https://git.nya.shirkneko.top:20003"
[ -d "$COMMON_DIR" ] || fail "Kernel common directory not found: $COMMON_DIR"
[ -x "$KLEAF_WS/tools/bazel" ] || fail "Kleaf tools/bazel not found in $KLEAF_WS"

LINUX_VERSION="$(make -s -C "$COMMON_DIR" kernelversion)"
log "Target kernel version: $LINUX_VERSION (rock / android16-6.12)"

VARIANT="SukiSU"
[ "$USE_KPM" = "true" ] && VARIANT="${VARIANT}+KPM"
[ "$USE_SUSFS" = "true" ] && VARIANT="${VARIANT}+SUSFS"
[ "$USE_NOMOUNT" = "true" ] && VARIANT="${VARIANT}+NoMount"

FEATURES=("reduce_cache_pressure=50")
[ "$USE_UNICODE_CASEFOLD_FIX" = "true" ] && FEATURES+=("Unicode casefold fix")
[ "$USE_ZRAM_LZ4KD" = "true" ] && FEATURES+=("ZRAM LZ4KD")
[ "$USE_NETFILTER_TTL_HL" = "true" ] && FEATURES+=("Netfilter TTL/HL")
[ "$USE_HOSTS_REDIRECT" = "true" ] && FEATURES+=("KSU Hosts Redirect")
FEATURES_TEXT="$(IFS=', '; printf '%s' "${FEATURES[*]}")"

# ---------------------------------------------------------------------------
# 1. Integrate SukiSU (builtin) into common/drivers/kernelsu (Kleaf-safe copy)
# ---------------------------------------------------------------------------
group "Integrate SukiSU ($SUKISU_BRANCH from $SHIRKNEKO_BASE_URL)"
KSU_CLONE="$WORK/SukiSU"
rm -rf "$KSU_CLONE"
retry git clone "$SUKISU_REPO" "$KSU_CLONE"
git -C "$KSU_CLONE" checkout "$SUKISU_BRANCH"

KSU_COMMIT="$(git -C "$KSU_CLONE" rev-parse --short=12 HEAD)"
KSU_SHORT8="$(git -C "$KSU_CLONE" rev-parse --short=8 HEAD)"
KSU_COUNT="$(git -C "$KSU_CLONE" rev-list --count origin/main 2>/dev/null || git -C "$KSU_CLONE" rev-list --count HEAD)"
KSU_VERSION="$((30000 + KSU_COUNT + 996))"
KSU_TAG="$(git -C "$KSU_CLONE" describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null | sed 's/^v//' || echo '3.0.0')"
KSU_VERSION_FULL="v${KSU_TAG}-${KSU_SHORT8}@${SUKISU_BRANCH}"
log "SukiSU checked out: $SUKISU_BRANCH ($KSU_COMMIT), version=$KSU_VERSION [$KSU_VERSION_FULL]"

# Bazel's //common:kernel_aarch64_sources glob requires files to live inside //common
# without symlinks escaping the package boundary (including kernel/include/uapi -> ../uapi).
KSU_DST="$COMMON_DIR/drivers/kernelsu"
rm -rf "$KSU_DST"
cp -aL "$KSU_CLONE/kernel" "$KSU_DST"
rm -rf "$KSU_DST/.git" "$KSU_DST/BUILD.bazel" "$KSU_DST/WORKSPACE"

python3 - "$KSU_DST/manager/throne_tracker.c" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
text = p.read_text(encoding="utf-8")
needle = "static void crown_manager(const char *apk, struct list_head *uid_data)\n"
helper = """#ifndef KSU_PACKAGE_NAME_ALT
#define KSU_PACKAGE_NAME_ALT KSU_PACKAGE_NAME
#endif

static bool ksu_is_manager_package(const char *package)
{
    return strcmp(package, KSU_PACKAGE_NAME) == 0
        || strcmp(package, KSU_PACKAGE_NAME_ALT) == 0;
}

"""
if "static bool ksu_is_manager_package" not in text:
    text = text.replace(needle, helper + needle, 1)
text = text.replace(
    "if (strncmp(np->package, KSU_PACKAGE_NAME, KSU_MAX_PACKAGE_NAME) == 0)",
    "if (ksu_is_manager_package(np->package))",
)
text = text.replace(
    "return strncmp(pkg, KSU_PACKAGE_NAME, sizeof(KSU_PACKAGE_NAME)) == 0;",
    "return ksu_is_manager_package(pkg);",
)
text = text.replace(
    "if (strcmp(np->package, KSU_PACKAGE_NAME) == 0)",
    "if (ksu_is_manager_package(np->package))",
)
text = text.replace(
    'pr_info("Searching manager " KSU_PACKAGE_NAME "...\\n");',
    'pr_info("Searching manager packages " KSU_PACKAGE_NAME " and " KSU_PACKAGE_NAME_ALT "...\\n");',
)
p.write_text(text, encoding="utf-8")
PY

# Use the custom package name for the in-kernel manager identity.
if [ -f "$KSU_DST/Kbuild" ]; then
  python3 - "$KSU_DST/Kbuild" "$CUSTOM_MANAGER_PACKAGE_NAME" <<'PY'
import re, sys
from pathlib import Path
p = Path(sys.argv[1])
package = sys.argv[2]
text = p.read_text(encoding="utf-8")
text, count = re.subn(
    r'^KSU_PACKAGE_NAME\s*\?=.*$',
    "KSU_PACKAGE_NAME ?= com.sukisu.nova",
    text,
    count=0,
    flags=re.MULTILINE,
)
if count == 0:
    text = text.rstrip() + "\n\nKSU_PACKAGE_NAME ?= com.sukisu.nova\n"
marker = "KSU_PACKAGE_NAME_ALT ?="
alt_line = f"KSU_PACKAGE_NAME_ALT ?= {package}"
if marker in text:
    text = re.sub(r'^KSU_PACKAGE_NAME_ALT\s*\?=.*$', alt_line, text, flags=re.MULTILINE)
else:
    text = text.replace(
        "endif\n\nKSU_EXPECTED_SIZE",
        f"endif\n\n{alt_line}\n\nKSU_EXPECTED_SIZE",
        1,
    )
if "ccflags-y += -DKSU_PACKAGE_NAME_ALT=" not in text:
    text = text.replace(
        'ccflags-y += -DKSU_PACKAGE_NAME=\\"$(KSU_PACKAGE_NAME)\\"\n',
        'ccflags-y += -DKSU_PACKAGE_NAME=\\"$(KSU_PACKAGE_NAME)\\"\n'
        'ccflags-y += -DKSU_PACKAGE_NAME_ALT=\\"$(KSU_PACKAGE_NAME_ALT)\\"\n',
        1,
    )
p.write_text(text, encoding="utf-8")
PY
fi

# Stamp resolved KSU_VERSION and KSU_VERSION_FULL so Bazel's hermetic sandbox
# does not fall back to 30000 / unknown when git/curl are unavailable inside build.
if [ -f "$KSU_DST/kbuild-config/version.mk" ]; then
  python3 - "$KSU_DST/kbuild-config/version.mk" "$KSU_VERSION" "$KSU_VERSION_FULL" <<'PY'
import re, sys
from pathlib import Path

p = Path(sys.argv[1])
ver, full = sys.argv[2], sys.argv[3]
text = p.read_text(encoding="utf-8")
text = re.sub(r'^KSU_VERSION\s*:=.*$', f'KSU_VERSION     := {ver}', text, flags=re.MULTILINE)
text = re.sub(r'^KSU_VERSION_FULL\s*:=.*$', f'KSU_VERSION_FULL := {full}', text, flags=re.MULTILINE)
p.write_text(text, encoding="utf-8")
PY
fi

# Hook into drivers/Makefile and drivers/Kconfig
grep -q "kernelsu" "$COMMON_DIR/drivers/Makefile" \
  || printf '\nobj-$(CONFIG_KSU) += kernelsu/\n' >> "$COMMON_DIR/drivers/Makefile"
grep -q 'source "drivers/kernelsu/Kconfig"' "$COMMON_DIR/drivers/Kconfig" \
  || sed -i '/^endmenu/i source "drivers/kernelsu/Kconfig"' "$COMMON_DIR/drivers/Kconfig"

# 6.12 Kleaf compatibility fixes for SukiSU unity build + gendwarfksyms + BTF
python3 - "$KSU_DST" "$COMMON_DIR" <<'PY'
import sys
from pathlib import Path

ksu_dst = Path(sys.argv[1])
common = Path(sys.argv[2])

# 1) gendwarfksyms (CONFIG_MODVERSIONS=y on 6.12) requires DWARF debug info; -g0 breaks it.
for rel in ("kbuild-config/cflags.mk", "Makefile", "Kbuild"):
    f = ksu_dst / rel
    if f.exists():
        txt = f.read_text(encoding="utf-8")
        if " -g0" in txt or "+= -g0" in txt:
            txt = txt.replace("-g0", "-g")
            f.write_text(txt, encoding="utf-8")
            print(f"[+] Patched -g0 -> -g in {rel} for 6.12 gendwarfksyms")

# 2) Downgrade resolve_btfids --fatal_warnings (SukiSU unity build can emit duplicate BTF type warnings)
for rel in ("scripts/Makefile.btf", "scripts/link-vmlinux.sh"):
    f = common / rel
    if f.exists():
        txt = f.read_text(encoding="utf-8")
        if "--fatal_warnings" in txt:
            txt = txt.replace("--fatal_warnings", "")
            f.write_text(txt, encoding="utf-8")
            print(f"[+] Removed --fatal_warnings from {rel}")
PY
endg

# ---------------------------------------------------------------------------
# 2. Integrate SUSFS (simonpunk/susfs4ksu gki-android16-6.12)
# ---------------------------------------------------------------------------
SUSFS_VERSION="-"
SUSFS_COMMIT="-"
if [ "$USE_SUSFS" = "true" ]; then
  group "Integrate SUSFS ($SUSFS_BRANCH)"
  SUSFS_CLONE="$WORK/susfs4ksu"
  rm -rf "$SUSFS_CLONE"
  retry git clone --depth=1 -b "$SUSFS_BRANCH" "$SUSFS_REPO" "$SUSFS_CLONE"
  SUSFS_COMMIT="$(git -C "$SUSFS_CLONE" rev-parse --short=12 HEAD)"

  cp -a "$SUSFS_CLONE/kernel_patches/fs/." "$COMMON_DIR/fs/"
  cp -a "$SUSFS_CLONE/kernel_patches/include/linux/." "$COMMON_DIR/include/linux/"

  SUSFS_PATCH="$SUSFS_CLONE/kernel_patches/50_add_susfs_in_${SUSFS_BRANCH}.patch"
  if [ ! -f "$SUSFS_PATCH" ]; then
    SUSFS_PATCH="$(find "$SUSFS_CLONE/kernel_patches" -maxdepth 1 -name '50_add_susfs_in_*.patch' | head -n 1)"
  fi
  [ -f "$SUSFS_PATCH" ] || fail "SUSFS kernel patch not found in $SUSFS_CLONE/kernel_patches"
  log "Applying SUSFS patch: $(basename "$SUSFS_PATCH") (commit $SUSFS_COMMIT)"

  patch -d "$COMMON_DIR" -p1 -F3 --batch --dry-run -i "$SUSFS_PATCH" \
    || fail "SUSFS patch dry-run failed against $LINUX_VERSION"
  patch -d "$COMMON_DIR" -p1 -F3 --batch --no-backup-if-mismatch -i "$SUSFS_PATCH"

  # Guard optional SUSFS compile edge cases (VMA_PAD_START, fanotify_fdinfo arity, priority helpers)
  python3 - "$COMMON_DIR" <<'PY'
import re, sys
from pathlib import Path

common = Path(sys.argv[1])

# VMA_PAD_START fallback in fs/proc/task_mmu.c
task_mmu = common / "fs/proc/task_mmu.c"
if task_mmu.exists():
    txt = task_mmu.read_text(encoding="utf-8")
    if "VMA_PAD_START" in txt and "#define VMA_PAD_START" not in txt:
        anchor = "#include <linux/pkeys.h>"
        if anchor in txt:
            txt = txt.replace(
                anchor,
                anchor + "\n\n#ifndef VMA_PAD_START\n#define VMA_PAD_START(vma) ((vma)->vm_end)\n#endif\n",
                1,
            )
            task_mmu.write_text(txt, encoding="utf-8")
            print("[+] Added VMA_PAD_START fallback macro to fs/proc/task_mmu.c")

# fanotify_fdinfo arity alignment if show_fdinfo was widened to 3 args
fdinfo = common / "fs/notify/fdinfo.c"
if fdinfo.exists():
    txt = fdinfo.read_text(encoding="utf-8")
    wide = re.search(
        r"static void show_fdinfo\(struct seq_file \*m, struct file \*f,\s*\n"
        r"\s*void \(\*show\)\(struct seq_file \*m,\s*\n"
        r"\s*struct fsnotify_mark \*mark,\s*\n"
        r"\s*struct file \*file\)\)",
        txt,
    )
    if wide and re.search(r"static void fanotify_fdinfo\(struct seq_file \*m, struct fsnotify_mark \*mark\)", txt):
        txt = re.sub(
            r"static void fanotify_fdinfo\(struct seq_file \*m, struct fsnotify_mark \*mark\)",
            "static void fanotify_fdinfo(struct seq_file *m, struct fsnotify_mark *mark,\n\t\t\t     struct file *file)",
            txt,
            count=1,
        )
        fdinfo.write_text(txt, encoding="utf-8")
        print("[+] Widened fanotify_fdinfo() arity in fs/notify/fdinfo.c")
PY

  SUSFS_VERSION="$(sed -n 's/^#define[[:space:]]\+SUSFS_VERSION[[:space:]]\+"\(.*\)"/\1/p' "$COMMON_DIR/include/linux/susfs.h" | head -n 1)"
  SUSFS_VERSION="${SUSFS_VERSION:-unknown}"
  log "SUSFS integrated: $SUSFS_VERSION ($SUSFS_COMMIT)"
  rm -rf "$SUSFS_CLONE"
  endg
fi

# ---------------------------------------------------------------------------
# 2b. Integrate NoMount VFS (maxsteeel/nomount, Kleaf-safe real copy)
# ---------------------------------------------------------------------------
NOMOUNT_COMMIT="-"
if [ "$USE_NOMOUNT" = "true" ]; then
  group "Integrate NoMount ($NOMOUNT_REF)"
  NM_CLONE="$WORK/NoMount"
  rm -rf "$NM_CLONE"
  retry git clone "$NOMOUNT_REPO" "$NM_CLONE"
  git -C "$NM_CLONE" checkout "$NOMOUNT_REF"
  NOMOUNT_COMMIT="$(git -C "$NM_CLONE" rev-parse --short=12 HEAD)"
  NM_COUNT="$(git -C "$NM_CLONE" rev-list --count HEAD 2>/dev/null || echo '0')"

  NM_DST="$COMMON_DIR/fs/nomount"
  rm -rf "$NM_DST"
  cp -aL "$NM_CLONE/kernel/src" "$NM_DST"
  rm -rf "$NM_DST/.git" "$NM_DST/BUILD.bazel" "$NM_DST/WORKSPACE"

  # Stamp NOMOUNT_COMMIT_COUNT and disable -Werror on nomount.o for 6.12 Clang compatibility
  {
    echo ""
    echo "ccflags-y += -DNOMOUNT_COMMIT_COUNT=\\\"${NM_COUNT}\\\" -Wno-error"
    echo "CFLAGS_REMOVE_nomount.o += -Werror"
  } >> "$NM_DST/Makefile"

  grep -q "nomount" "$COMMON_DIR/fs/Makefile" \
    || printf '\nobj-$(CONFIG_NOMOUNT) += nomount/\n' >> "$COMMON_DIR/fs/Makefile"

  if ! grep -q 'source "fs/nomount/Kconfig"' "$COMMON_DIR/fs/Kconfig"; then
    python3 - "$COMMON_DIR/fs/Kconfig" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
lines = p.read_text(encoding="utf-8").splitlines(keepends=True)
idx = max(i for i, l in enumerate(lines) if l.strip() == "endmenu")
lines.insert(idx, 'source "fs/nomount/Kconfig"\n')
p.write_text("".join(lines), encoding="utf-8")
PY
  fi
  log "NoMount integrated: $NOMOUNT_REF ($NOMOUNT_COMMIT, count=$NM_COUNT)"
  rm -rf "$NM_CLONE"
  endg
fi

# ---------------------------------------------------------------------------
# 3. Configure rock_612.fragment (merged on top of gki_defconfig by Kleaf)
# ---------------------------------------------------------------------------
group "Configure arch/arm64/configs/rock_612.fragment"
FRAG="$COMMON_DIR/arch/arm64/configs/rock_612.fragment"
[ -f "$FRAG" ] || fail "rock_612.fragment not found: $FRAG"

# Set kernel branding localversion cleanly
sed -i -E "s|^CONFIG_LOCALVERSION=.*|CONFIG_LOCALVERSION=\"-${BRAND}-${REVISION}\"|" "$FRAG"

{
  echo ""
  echo "# === SukiSU-Nova (CI generated) ==="
  echo "CONFIG_KSU=y"
  if [ "$USE_HOSTS_REDIRECT" = "true" ] && grep -q "config KSU_HOSTSREDIRECT" "$KSU_DST/Kconfig"; then
    echo "CONFIG_KSU_HOSTSREDIRECT=y"
  fi
  echo "CONFIG_TMPFS_XATTR=y"
  echo "CONFIG_TMPFS_POSIX_ACL=y"
  if [ "$USE_KPM" = "true" ]; then
    echo "CONFIG_KPM=y"
    echo "CONFIG_KALLSYMS=y"
    echo "CONFIG_KALLSYMS_ALL=y"
  else
    echo "# CONFIG_KPM is not set"
  fi
  if [ "$USE_SUSFS" = "true" ]; then
    echo "CONFIG_KSU_SUSFS=y"
    if grep -q "config KSU_SUSFS_INLINE_HOOK" "$KSU_DST/Kconfig"; then
      echo "CONFIG_KSU_SUSFS_INLINE_HOOK=y"
    fi
    echo "CONFIG_KSU_SUSFS_SUS_PATH=y"
    echo "CONFIG_KSU_SUSFS_SUS_MOUNT=y"
    echo "CONFIG_KSU_SUSFS_SUS_KSTAT=y"
    echo "CONFIG_KSU_SUSFS_SPOOF_UNAME=y"
    echo "CONFIG_KSU_SUSFS_ENABLE_LOG=y"
    echo "CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS=y"
    echo "CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG=y"
    echo "CONFIG_KSU_SUSFS_OPEN_REDIRECT=y"
    echo "CONFIG_KSU_SUSFS_SUS_MAP=y"
    if grep -q "config KSU_SUSFS_PRIORITY_UID_FILTER" "$KSU_DST/Kconfig"; then
      echo "CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER=y"
    fi
  else
    echo "# CONFIG_KSU_SUSFS is not set"
    if grep -q "config KSU_HACK_ARM64_BRANCH_LINK" "$KSU_DST/Kconfig"; then
      echo "CONFIG_KSU_HACK_ARM64_BRANCH_LINK=y"
    fi
  fi
  if [ "$USE_NOMOUNT" = "true" ]; then
    echo "CONFIG_NOMOUNT=y"
  fi
  if [ "$USE_BBR" = "true" ]; then
    echo "CONFIG_TCP_CONG_ADVANCED=y"
    echo "CONFIG_TCP_CONG_BBR=y"
    echo "CONFIG_NET_SCH_FQ=y"
    echo "CONFIG_DEFAULT_BBR=y"
  fi
} >> "$FRAG"

tail -n 35 "$FRAG"
endg

# ---------------------------------------------------------------------------
# 4. Build //common:rock_dist via Kleaf (Bazel)
# ---------------------------------------------------------------------------
group "Build //common:rock_dist (Kleaf LTO=$LTO_MODE)"
BAZEL_CACHE="${BAZEL_DISK_CACHE:-$HOME/.cache/bazel-disk}"
BAZEL_REPO="${BAZEL_REPO_CACHE:-$HOME/.cache/bazel-repo}"
mkdir -p "$BAZEL_CACHE" "$BAZEL_REPO"
BAZEL_EXTRA_FLAGS=()
[ "$LTO_MODE" = "none" ] && BAZEL_EXTRA_FLAGS+=(--config=fast)
(
  cd "$KLEAF_WS"
  tools/bazel run \
    --disk_cache="$BAZEL_CACHE" \
    --repository_cache="$BAZEL_REPO" \
    --config=local \
    --lto="$LTO_MODE" \
    "${BAZEL_EXTRA_FLAGS[@]}" \
    --allow_undeclared_modules \
    //common:rock_dist
)
endg

# ---------------------------------------------------------------------------
# 5. Verify resolved .config
# ---------------------------------------------------------------------------
group "Verify resolved .config"
DOTCONFIG="$(find "$KLEAF_WS/bazel-bin/common" -name '.config' 2>/dev/null | head -n 1 || true)"
if [ -n "$DOTCONFIG" ] && [ -f "$DOTCONFIG" ]; then
  log "Checking resolved config: $DOTCONFIG"
  REQUIRED=(CONFIG_KSU=y)
  DISABLED=()
  if [ "$USE_ZRAM_LZ4KD" = "true" ]; then
    REQUIRED+=(CONFIG_ZRAM_BACKEND_LZ4KD=y)
  else
    DISABLED+=(CONFIG_ZRAM_BACKEND_LZ4KD)
  fi
  if [ "$USE_NETFILTER_TTL_HL" = "true" ]; then
    REQUIRED+=(CONFIG_IP_NF_TARGET_TTL=y CONFIG_IP6_NF_TARGET_HL=y CONFIG_IP6_NF_MATCH_HL=y)
  else
    DISABLED+=(CONFIG_IP_NF_TARGET_TTL CONFIG_IP6_NF_TARGET_HL CONFIG_IP6_NF_MATCH_HL)
  fi
  if [ "$USE_UNICODE_CASEFOLD_FIX" = "true" ]; then
    REQUIRED+=(CONFIG_UNICODE_EMPTY_DECOMPOSITION_FIX=y)
  else
    DISABLED+=(CONFIG_UNICODE_EMPTY_DECOMPOSITION_FIX)
  fi
  [ "$USE_HOSTS_REDIRECT" = "true" ] && grep -q "config KSU_HOSTSREDIRECT" "$KSU_DST/Kconfig" && REQUIRED+=(CONFIG_KSU_HOSTSREDIRECT=y)
  [ "$USE_NOMOUNT" = "true" ] && REQUIRED+=(CONFIG_NOMOUNT=y)
  [ "$USE_KPM" = "true" ] && REQUIRED+=(CONFIG_KPM=y CONFIG_KALLSYMS=y CONFIG_KALLSYMS_ALL=y)
  if [ "$USE_SUSFS" = "true" ]; then
    REQUIRED+=(CONFIG_KSU_SUSFS=y CONFIG_KSU_SUSFS_SUS_MAP=y)
    grep -q "config KSU_SUSFS_INLINE_HOOK" "$KSU_DST/Kconfig" && REQUIRED+=(CONFIG_KSU_SUSFS_INLINE_HOOK=y)
  fi
  for flag in "${REQUIRED[@]}"; do
    grep -qx "$flag" "$DOTCONFIG" || fail "Missing required flag in resolved .config: $flag"
    log "  OK: $flag"
  done
  for symbol in "${DISABLED[@]}"; do
    grep -qx "# $symbol is not set" "$DOTCONFIG" || fail "Disabled feature is unexpectedly enabled in resolved .config: $symbol"
    log "  OFF: $symbol"
  done
  cp "$DOTCONFIG" "$OUT/rock_resolved.config"
else
  echo "::warning::Could not locate resolved .config under bazel-bin/common"
fi
endg

# ---------------------------------------------------------------------------
# 6. Post-Build KPM Patching (Image -> oImage -> Image + re-compressed Image.gz)
# ---------------------------------------------------------------------------
DIST_DIR="$KLEAF_WS/out/rock/dist"
[ -f "$DIST_DIR/Image" ] || fail "Compiled Image not found in $DIST_DIR"

# Probe SUSFS presence in compiled Image binary (WildKernels trick)
if [ "$USE_SUSFS" = "true" ]; then
  SUSFS_STRINGS="$(strings "$DIST_DIR/Image" | grep -c 'susfs:' || true)"
  log "SUSFS binary probe in Image: $SUSFS_STRINGS log strings found"
  [ "${SUSFS_STRINGS:-0}" -gt 0 ] || fail "SUSFS enabled in config, but no susfs strings found in Image!"
fi

KPM_STATUS="disabled"
if [ "$USE_KPM" = "true" ]; then
  group "Post-build KPM patch (SukiSU_KernelPatch_patch kpm-ci)"
  KPM_TOOLS="$WORK/kpm-tools"
  mkdir -p "$KPM_TOOLS"

  PATCHED=false
  # Method 1: kptools-linux + kpimg (ShirkNeko's official CI flow)
  if retry curl -fsSL "$KPM_RELEASE_BASE/kptools-linux" -o "$KPM_TOOLS/kptools-linux" \
     && retry curl -fsSL "$KPM_RELEASE_BASE/kpimg" -o "$KPM_TOOLS/kpimg"; then
    chmod +x "$KPM_TOOLS/kptools-linux"
    log "Running kptools-linux -p -s $KPM_SDK_VERSION -i Image -k kpimg -o oImage"
    if (cd "$DIST_DIR" && "$KPM_TOOLS/kptools-linux" -p -s "$KPM_SDK_VERSION" -i Image -k "$KPM_TOOLS/kpimg" -o oImage); then
      if [ -s "$DIST_DIR/oImage" ]; then
        PATCHED=true
        KPM_STATUS="patched (kptools-linux kpm-ci)"
      fi
    fi
  fi

  # Method 2 fallback: all-in-one patch_linux wrapper
  if [ "$PATCHED" != "true" ]; then
    log "kptools-linux did not succeed; falling back to patch_linux..."
    retry curl -fsSL "$KPM_RELEASE_BASE/patch_linux" -o "$KPM_TOOLS/patch_linux"
    chmod +x "$KPM_TOOLS/patch_linux"
    (cd "$DIST_DIR" && "$KPM_TOOLS/patch_linux") || fail "KPM patching failed with both kptools-linux and patch_linux"
    [ -s "$DIST_DIR/oImage" ] || fail "patch_linux did not produce oImage"
    PATCHED=true
    KPM_STATUS="patched (patch_linux kpm-ci)"
  fi

  mv -f "$DIST_DIR/oImage" "$DIST_DIR/Image"
  log "Re-compressing patched Image -> Image.gz"
  gzip -n -k -f -9 "$DIST_DIR/Image"
  ls -lh "$DIST_DIR/Image" "$DIST_DIR/Image.gz"
  endg
fi

# ---------------------------------------------------------------------------
# 7. Package AnyKernel3 ZIP + Kleaf Dist Bundle + SukiSU Manager APK
# ---------------------------------------------------------------------------
group "Package AnyKernel3 ZIP and dist bundle"
AK3_DIR="$WORK/AnyKernel3"
rm -rf "$AK3_DIR"
retry git clone --depth=1 -b "$ANYKERNEL_BRANCH" "$ANYKERNEL_REPO" "$AK3_DIR"
rm -rf "$AK3_DIR/.git" "$AK3_DIR/.github" "$AK3_DIR/README.md" "$AK3_DIR/LICENSE" \
       "$AK3_DIR/modules" "$AK3_DIR/patch" "$AK3_DIR/ramdisk"

FEATURES_LINE="Linux ${LINUX_VERSION} | ${VARIANT} | LTO=${LTO_MODE} | ${FEATURES_TEXT}"
KERNEL_STRING="${BRAND}-rock ${RELEASE} (${LINUX_VERSION}) ${VARIANT}"
python3 - "$HERE/anykernel.sh" "$AK3_DIR/anykernel.sh" "$KERNEL_STRING" "$FEATURES_LINE" <<'PY'
import sys
from pathlib import Path
src, dst, kstr, fline = sys.argv[1:5]
txt = Path(src).read_text(encoding="utf-8")
txt = txt.replace("__KERNEL_STRING__", kstr).replace("__FEATURES_LINE__", fline)
Path(dst).write_text(txt, encoding="utf-8")
PY

cp "$DIST_DIR/Image.gz" "$AK3_DIR/Image.gz"

ZIP_NAME="1-KERNEL_${BRAND}-rock-${LINUX_VERSION}_${VARIANT}_${RELEASE}.zip"
(cd "$AK3_DIR" && zip -qr9 "$OUT/$ZIP_NAME" . -x '*.zip')

python3 - "$OUT/$ZIP_NAME" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as z:
    bad = z.testzip()
    names = set(z.namelist())
    if bad or not {"anykernel.sh", "Image.gz", "tools/ak3-core.sh"} <= names:
        raise SystemExit(f"Invalid AnyKernel3 ZIP: bad={bad}, missing core files")
print(f"[+] Verified AnyKernel3 ZIP: {sys.argv[1]} ({len(names)} files)")
PY
rm -rf "$AK3_DIR"

# Package full dist outputs (Image, Image.gz, dtbs, out-of-tree .ko, in-tree modules archive)
DIST_TAR="2-DIST_${BRAND}-rock-${LINUX_VERSION}_${VARIANT}_${RELEASE}.tar.gz"
IN_TREE_MODS="$KLEAF_WS/bazel-bin/common/rock/modules_staging_dir.tar.gz"
if [ -f "$IN_TREE_MODS" ]; then
  tar -C "$DIST_DIR" -czf "$OUT/$DIST_TAR" . \
    -C "$(dirname "$IN_TREE_MODS")" "$(basename "$IN_TREE_MODS")"
else
  tar -C "$DIST_DIR" -czf "$OUT/$DIST_TAR" .
fi
log "Created dist bundle: $DIST_TAR"
endg

group "Fetch SukiSU Manager APK (manager-ci)"
MANAGER_APK=""
MANAGER_TAG=""
resolve_manager_release() {
  local release_api="$1"
  if curl -fsSL "$release_api" -o "$WORK/sukisu-manager-release.json"; then
    python3 - "$WORK/sukisu-manager-release.json" <<'PY'
import json, sys
rel = json.load(open(sys.argv[1], encoding="utf-8"))
for asset in rel.get("assets", []):
    if asset.get("name", "").endswith("-arm64-v8a-release.apk"):
        print(rel["tag_name"], asset["name"], asset["browser_download_url"])
        sys.exit(0)
print("", "", "")
PY
  fi
}

read -r MANAGER_TAG MANAGER_NAME MANAGER_URL < <(resolve_manager_release "$MANAGER_RELEASE_API")
if [ -z "${MANAGER_URL:-}" ]; then
  read -r MANAGER_TAG MANAGER_NAME MANAGER_URL < <(resolve_manager_release "$MANAGER_RELEASE_FALLBACK_API")
fi

if [ -n "${MANAGER_URL:-}" ]; then
  MANAGER_APK="3-MANAGER_${MANAGER_NAME}"
  retry curl -fsSL "$MANAGER_URL" -o "$OUT/$MANAGER_APK" \
    && log "Downloaded manager APK: $MANAGER_APK ($MANAGER_TAG)" \
    || { echo "::warning::Failed to download SukiSU Manager APK"; MANAGER_APK=""; }
else
  echo "::warning::No SukiSU Manager APK found in available releases"
fi

CUSTOM_MANAGER_APK=""
CUSTOM_MANAGER_SOURCE="$WORK/SukiSU-manager"
rm -rf "$CUSTOM_MANAGER_SOURCE"
retry git clone --branch manager-ci "$SUKISU_REPO" "$CUSTOM_MANAGER_SOURCE"

if [ -d "$CUSTOM_MANAGER_SOURCE/manager" ] && command -v java >/dev/null 2>&1; then
  group "Build custom-package SukiSU Manager ($CUSTOM_MANAGER_PACKAGE_NAME)"
  MANAGER_CI_API="${MANAGER_CI_API:-https://codeberg.org/api/v1/repos/zako_nya/SukiSU/releases/tags/manager-ci}"
  if curl -fsSL "$MANAGER_CI_API" -o "$WORK/sukisu-manager-ci-release.json"; then
    mkdir -p "$WORK/manager-ksud"
    python3 - "$WORK/sukisu-manager-ci-release.json" "$WORK/manager-ksud" <<'PY'
import json, pathlib, sys, urllib.request
rel = json.load(open(sys.argv[1], encoding="utf-8"))
out = pathlib.Path(sys.argv[2])
wanted = {
    "ksud-aarch64-linux-android": "arm64-v8a",
    "ksud-armv7-linux-android": "armeabi-v7a",
    "ksud-armv7-linux-androideabi": "armeabi-v7a",
    "ksud-riscv64-linux-android": "riscv64",
    "ksud-x86_64-linux-android": "x86_64",
}
assets = {a["name"]: a["browser_download_url"] for a in rel.get("assets", [])}
for name, abi in wanted.items():
    url = assets.get(name)
    if url:
        target = out / abi
        target.mkdir(parents=True, exist_ok=True)
        urllib.request.urlretrieve(url, target / "ksud")
PY
  fi

  MANAGER_DIR="$CUSTOM_MANAGER_SOURCE/manager"
  rm -rf "$MANAGER_DIR/app/src/main/jniLibs"
  mkdir -p "$MANAGER_DIR/app/src/main/jniLibs"
  for abi in arm64-v8a armeabi-v7a riscv64 x86_64; do
    if [ -f "$WORK/manager-ksud/$abi/ksud" ]; then
      mkdir -p "$MANAGER_DIR/app/src/main/jniLibs/$abi"
      cp "$WORK/manager-ksud/$abi/ksud" "$MANAGER_DIR/app/src/main/jniLibs/$abi/libksud.so"
    fi
  done

  (
    cd "$MANAGER_DIR"
    rand_alpha() { openssl rand -base64 48 | tr -dc 'a-z' | cut -c1-"$1"; }
    KSUD_LIB="lib$(rand_alpha 10).so"
    CORE_LIB="$(rand_alpha 11)"
    APP_CLASS="$(rand_alpha 11)"
    PRELOAD_CLASS="$(rand_alpha 11)"
    MAIN_CLASS="$(rand_alpha 11)"
    WEBUI_CLASS="$(rand_alpha 11)"
    DOWNLOAD_CLASS="$(rand_alpha 11)"
    MAGICA_CLASS="$(rand_alpha 11)"

    find app/src/main -type f \
      \( -name '*.kt' -o -name '*.java' -o -name '*.xml' \
         -o -name '*.cc' -o -name 'CMakeLists.txt' \) \
      -exec sed -i \
        -e "s/\"libksud\.so\"/\"$KSUD_LIB\"/g" \
        -e "s/project(\"kernelsu\")/project(\"$CORE_LIB\")/" \
        -e "s/add_library(kernelsu/add_library($CORE_LIB/" \
        -e "s/target_include_directories(kernelsu /target_include_directories($CORE_LIB /" \
        -e "s/target_link_libraries(kernelsu /target_link_libraries($CORE_LIB /" \
        -e "s/loadLibrary(\"kernelsu\")/loadLibrary(\"$CORE_LIB\")/g" \
        -e "/^[[:space:]]*[*\/]/!s/KernelSUApplication/${APP_CLASS}Application/g" \
        -e "/^[[:space:]]*[*\/]/!s/AppZygotePreload/${PRELOAD_CLASS}Preload/g" \
        -e "/^[[:space:]]*[*\/]/!s/MainActivity/${MAIN_CLASS}Activity/g" \
        -e "/^[[:space:]]*[*\/]/!s/WebUIActivity/${WEBUI_CLASS}Activity/g" \
        -e "/^[[:space:]]*[*\/]/!s/DownloadService/${DOWNLOAD_CLASS}Service/g" \
        -e "/^[[:space:]]*[*\/]/!s/MagicaService/${MAGICA_CLASS}Service/g" \
        {} +

    find app/src/main -depth -type f -name 'KernelSUApplication.kt' -execdir mv {} "${APP_CLASS}Application.kt" \;
    find app/src/main -depth -type f -name 'AppZygotePreload.java' -execdir mv {} "${PRELOAD_CLASS}Preload.java" \;
    find app/src/main -depth -type f -name 'MainActivity.kt' -execdir mv {} "${MAIN_CLASS}Activity.kt" \;
    find app/src/main -depth -type f -name 'MainActivityUiState.kt' -execdir mv {} "${MAIN_CLASS}ActivityUiState.kt" \;
    find app/src/main -depth -type f -name 'MainActivityViewModel.kt' -execdir mv {} "${MAIN_CLASS}ActivityViewModel.kt" \;
    find app/src/main -depth -type f -name 'WebUIActivity.kt' -execdir mv {} "${WEBUI_CLASS}Activity.kt" \;
    find app/src/main -depth -type f -name 'DownloadService.kt' -execdir mv {} "${DOWNLOAD_CLASS}Service.kt" \;
    find app/src/main -depth -type f -name 'MagicaService.java' -execdir mv {} "${MAGICA_CLASS}Service.java" \;

    for abi in arm64-v8a armeabi-v7a riscv64 x86_64; do
      if [ -f "app/src/main/jniLibs/$abi/libksud.so" ]; then
        mv "app/src/main/jniLibs/$abi/libksud.so" "app/src/main/jniLibs/$abi/$KSUD_LIB"
      fi
    done
    log "Randomized custom Manager identity: $KSUD_LIB, lib$CORE_LIB.so"
  )

  KEYSTORE="$WORK/custom-manager.keystore"
  if [ ! -f "$KEYSTORE" ]; then
    keytool -genkeypair -noprompt \
      -keystore "$KEYSTORE" -storepass android -keypass android \
      -alias custom-manager -dname "CN=SukiSU Custom Manager" \
      -keyalg RSA -keysize 2048 -validity 10000
  fi

  if (cd "$MANAGER_DIR" &&
      ./gradlew --no-daemon -Pai=false assembleRelease \
        "-PKSU_PACKAGE_NAME=$CUSTOM_MANAGER_PACKAGE_NAME" \
        "-PKSU_NAME=$CUSTOM_MANAGER_NAME" \
        -PKEYSTORE_FILE="$KEYSTORE" \
        -PKEYSTORE_PASSWORD=android \
        -PKEY_ALIAS=custom-manager \
        -PKEY_PASSWORD=android); then
    CUSTOM_APK="$(find "$MANAGER_DIR/app/build/outputs/apk" -type f -name '*-release.apk' | sort | head -n1)"
    if [ -n "$CUSTOM_APK" ]; then
      CUSTOM_MANAGER_APK="3-MANAGER-CUSTOM_${CUSTOM_MANAGER_PACKAGE_NAME}_release.apk"
      cp "$CUSTOM_APK" "$OUT/$CUSTOM_MANAGER_APK"
      log "Built custom-package manager APK: $CUSTOM_MANAGER_APK ($CUSTOM_MANAGER_PACKAGE_NAME)"
    else
      echo "::warning::Custom Manager build succeeded but no release APK was found"
    fi
  else
    echo "::warning::Failed to build custom-package SukiSU Manager"
  fi
  endg
else
  echo "::warning::Custom-package Manager build skipped (manager source or Java unavailable)"
fi
endg

NOMOUNT_ZIP=""
if [ "$USE_NOMOUNT" = "true" ]; then
  group "Fetch NoMount companion module ZIP ($NOMOUNT_REF)"
  if curl -fsSL "https://api.github.com/repos/maxsteeel/nomount/releases/tags/${NOMOUNT_REF}" -o "$WORK/nomount-rel.json" \
     || curl -fsSL "https://api.github.com/repos/maxsteeel/nomount/releases/latest" -o "$WORK/nomount-rel.json"; then
    read -r NM_NAME NM_URL < <(
      python3 - "$WORK/nomount-rel.json" <<'PY'
import json, sys
rel = json.load(open(sys.argv[1], encoding="utf-8"))
for a in rel.get("assets", []):
    if a.get("name", "").endswith(".zip"):
        print(a["name"], a["browser_download_url"])
        sys.exit(0)
print("", "")
PY
    )
    if [ -n "${NM_URL:-}" ]; then
      NOMOUNT_ZIP="4-NOMOUNT-MODULE_${NM_NAME}"
      retry curl -fsSL "$NM_URL" -o "$OUT/$NOMOUNT_ZIP" \
        && log "Downloaded NoMount module: $NOMOUNT_ZIP" \
        || { echo "::warning::Failed to download NoMount module ZIP"; NOMOUNT_ZIP=""; }
    fi
  else
    echo "::warning::Could not query NoMount releases API"
  fi
  endg
fi

# ---------------------------------------------------------------------------
# 8. Write build.env metadata (shell-quoted for safe `source out/build.env`)
# ---------------------------------------------------------------------------
ZIP_SHA256="$(sha256sum "$OUT/$ZIP_NAME" | awk '{print $1}')"
DIST_SHA256="$(sha256sum "$OUT/$DIST_TAR" | awk '{print $1}')"
{
  printf 'RELEASE=%q\n' "$RELEASE"
  printf 'RELEASE_NAME=%q\n' "${BRAND}-rock ${RELEASE}"
  printf 'LINUX_VERSION=%q\n' "$LINUX_VERSION"
  printf 'VARIANT=%q\n' "$VARIANT"
  printf 'BRAND=%q\n' "$BRAND"
  printf 'REVISION=%q\n' "$REVISION"
  printf 'LTO_MODE=%q\n' "$LTO_MODE"
  printf 'SUKISU_BRANCH=%q\n' "$SUKISU_BRANCH"
  printf 'SUKISU_COMMIT=%q\n' "$KSU_COMMIT"
  printf 'SUKISU_VERSION=%q\n' "$KSU_VERSION"
  printf 'SUKISU_VERSION_FULL=%q\n' "$KSU_VERSION_FULL"
  printf 'USE_KPM=%q\n' "$USE_KPM"
  printf 'KPM_STATUS=%q\n' "$KPM_STATUS"
  printf 'USE_SUSFS=%q\n' "$USE_SUSFS"
  printf 'SUSFS_BRANCH=%q\n' "$SUSFS_BRANCH"
  printf 'SUSFS_VERSION=%q\n' "$SUSFS_VERSION"
  printf 'SUSFS_COMMIT=%q\n' "$SUSFS_COMMIT"
  printf 'USE_NOMOUNT=%q\n' "$USE_NOMOUNT"
  printf 'NOMOUNT_REF=%q\n' "$NOMOUNT_REF"
  printf 'NOMOUNT_COMMIT=%q\n' "$NOMOUNT_COMMIT"
  printf 'NOMOUNT_ZIP=%q\n' "${NOMOUNT_ZIP:-none}"
  printf 'USE_BBR=%q\n' "$USE_BBR"
  printf 'USE_ZRAM_LZ4KD=%q\n' "$USE_ZRAM_LZ4KD"
  printf 'USE_NETFILTER_TTL_HL=%q\n' "$USE_NETFILTER_TTL_HL"
  printf 'USE_UNICODE_CASEFOLD_FIX=%q\n' "$USE_UNICODE_CASEFOLD_FIX"
  printf 'FEATURES=%q\n' "$FEATURES_TEXT"
  printf 'ZIP=%q\n' "$ZIP_NAME"
  printf 'ZIP_SHA256=%q\n' "$ZIP_SHA256"
  printf 'DIST_TAR=%q\n' "$DIST_TAR"
  printf 'DIST_SHA256=%q\n' "$DIST_SHA256"
  printf 'MANAGER_TAG=%q\n' "${MANAGER_TAG:-none}"
  printf 'MANAGER_APK=%q\n' "${MANAGER_APK:-none}"
  printf 'CUSTOM_MANAGER_APK=%q\n' "${CUSTOM_MANAGER_APK:-none}"
  printf 'CUSTOM_MANAGER_PACKAGE_NAME=%q\n' "$CUSTOM_MANAGER_PACKAGE_NAME"
} > "$OUT/build.env"

cat "$OUT/build.env"
