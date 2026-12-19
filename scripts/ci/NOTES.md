# Quick Reference / Shortcut Notes (`android_kernel_xiaomi_rock` 6.12)

Ringkasan cepat path, URL, toolchain, perintah build/repack, dan gotcha khusus kernel 6.12 Kleaf agar tidak perlu scan ulang repo/upstream.

## 1. Repo, Device & Toolchain
- **Device:** Xiaomi POCO M5 (`stone`) / Redmi 11 Prime 4G (`rock`) — MediaTek Helio G99 (`MT6789`), A/B slot (`IS_SLOT_DEVICE=1`), boot header v4
- **Kernel:** Linux `6.12.97` (`BRANCH=android16-6.12`, branch lokal `6.12`)
- **Toolchain (hermetic Kleaf, `build.config.constants`):**
  - Clang: AOSP Prebuilt **Clang 19.0.1 (`r536225`)**, `LLD 19.0.1`
  - Rust: `1.82.0.p2` (`CONFIG_RUST=y`, `CONFIG_ASHMEM_RUST=y`, `CONFIG_ANDROID_BINDER_IPC_RUST=m`)
- **Remotes & Auth:**
  - `origin`: `https://github.com/fitronai/android_kernel_xiaomi_rock` (default branch `6.12`)
  - `upstream`: `https://github.com/Asmodeus7999/android_kernel_xiaomi_rock.git`
  - `GH_TOKEN` (Codespace env) sudah aktif dengan scope `repo` & `workflow` → bisa langsung `gh workflow run` / `gh run view` / `gh run download`.

## 2. Key Paths di Workspace
- `Makefile` — versi kernel (`6.12.97`)
- `build.config.constants` — versi Clang (`r536225`) & Rust (`1.82.0.p2`)
- `BUILD.bazel` (baris ~3400+) — target Kleaf: `//common:rock`, `//common:rock_modules_install`, `//common:rock_dist_files`, `//common:rock_dist` (`check_defconfig = "disabled"`)
- `build.config.rock.kleaf` — env Kleaf (`KLEAF_BUILD=1`, MTK connectivity & Mali Valhall GPU)
- `arch/arm64/configs/gki_defconfig` — base GKI (sudah aktif: `CONFIG_KALLSYMS_ALL=y`, `CONFIG_KPROBES=y`, `CONFIG_CFI_CLANG=y`, `CONFIG_MODVERSIONS=y`)
- `arch/arm64/configs/rock_612.fragment` — fragment device yang di-merge otomatis oleh Kleaf (`pre_defconfig_fragments`)
- `scripts/Makefile.btf` (baris 24) — `resolve-btfids-flags-$(CONFIG_WERROR) += --fatal_warnings`
- `.gitignore` — baris 13 mengabaikan `.*`; baris 186–188 membuka `!.github/` dan `!.github/**`
- CI files:
  - `.github/workflows/build-kernel.yml` — workflow CI/Pre-Release/Release + trimmed sync + Bazel cache (`~/.cache/bazel-disk` & `~/.cache/bazel-repo`, auto-prune ≤ 3.5 GB)
  - `scripts/ci/build_rock_sukisu.sh` — integrasi SukiSU `builtin` + SUSFS + KPM + build Kleaf + packaging
  - `scripts/ci/build_custom_sukisu_manager.sh` — Manager custom dari source dan `ksud` `manager-ci`
  - `scripts/ci/fetch_nomount_module.sh` — unduh ZIP NoMount dari halaman release, verifikasi SHA-256 dan isi ZIP
  - `scripts/ci/anykernel.sh` — template AK3 minimal (untuk artifact `1-KERNEL`)
  - `scripts/ci/repack_ak3_from_dist.sh` — repack **3-stage AK3 lengkap** (`boot` + `vendor_boot` + `vendor_dlkm` EROFS) dari `2-DIST_*.tar.gz`
  - Build utama mengunggah `3-MANAGER-CUSTOM_*.apk` dan `5-REPACKED-AK3_*.zip` sebagai artifacts; keduanya ikut dilampirkan ke GitHub Release.
- File lokal di root workspace (jangan di-commit ke git):
  - `UndergroundKernel-6.12.97-KSUNext-AK3.zip` — template AK3 3-stage asli (backup)
  - `UndergroundKernel-6.12.97-SukiSU+KPM+SUSFS-AK3.zip` — hasil repack 3-stage terverifikasi
  - `3-MANAGER_SukiSU_Nova_v3.0.0_35000-release.apk` — Manager APK

## 3. Upstream URLs & Branches
- **AOSP Kleaf manifest:** `https://android.googlesource.com/kernel/manifest` (`-b common-android16-6.12`)
- **Local manifest `rock`:** `https://github.com/Asmodeus7999/kernel_local_manifests` (`-b 6.12`, `rock.xml`)
- **MTK out-of-tree modules:** `https://github.com/Asmodeus7999/MTK_kernel_modules` (`-b 6.12` → `vendor/mediatek/kernel_modules`)
- **AnyKernel3 (`rock`):** `https://github.com/Asmodeus7999/AnyKernel3` (`-b rock`)
- **SukiSU-Nova (ShirkNeko):** `https://git.zako.shirkneko.top:20003/shirkneko/SukiSU.git` (default; override with the workflow `shirkneko_base_url` input)
  - Branches: `main`, `builtin`, `clean_code`, `builtin-old`
  - Setup script: `https://git.zako.shirkneko.top:20004/shirkneko/SukiSU/raw/branch/main/kernel/setup.sh`
  - Manager APK: ShirkNeko release tag `manager-ci`, via `https://git.nya.shirkneko.top:20003/api/v1/repos/shirkneko/SukiSU/releases/tags/manager-ci`; fallback Codeberg `zako_nya/SukiSU` arm64-v8a asset
  - Additional custom-package Manager: built from the selected SukiSU branch with a workflow package name or a random `com.<random>.<random>` name
  - The kernel recognizes both `com.sukisu.nova` and the custom package name, so it is not restricted to one Manager APK
- **SukiSU KPM tools (`kpm-ci`):** `https://git.zako.shirkneko.top:20003/shirkneko/SukiSU_KernelPatch_patch/releases/download/kpm-ci/`
  - Assets penting: `kptools-linux`, `kpimg`, `patch_linux`, `kpm-android16-6.12.ko`
- **ShirkNeko reference CI:** `https://git.zako.shirkneko.top:20004/shirkneko/GKI_KernelSU_SUSFS`
- **SUSFS 6.12 (simonpunk):** `https://gitlab.com/simonpunk/susfs4ksu.git` (`-b gki-android16-6.12`)
  - Patch: `kernel_patches/50_add_susfs_in_gki-android16-6.12.patch` (terverifikasi bersih di 6.12.97, `v2.4.0`)
- **Referensi workflow & optimasi CI:** `https://github.com/cogan17/Cogan-Kernel`, `https://github.com/WildKernels/GKI_KernelSU_SUSFS`

## 4. Build, Optimasi CI & Repack 3-Stage AK3
- **Trigger workflow via CLI:**
  ```bash
  gh workflow run build-kernel.yml --repo fitronai/android_kernel_xiaomi_rock --ref 6.12 \
    -f release_type=CI -f brand_name=Underground -f sukisu_branch=builtin \
    -f use_kpm=true -f use_susfs=true -f susfs_branch=gki-android16-6.12 \
    -f lto_mode=thin -f use_bbr=false -f use_zram_lz4kd=true \
    -f use_netfilter_ttl_hl=true -f use_unicode_casefold_fix=true
  ```
- Optional feature inputs (all default to `true`): `use_zram_lz4kd`, `use_netfilter_ttl_hl`, and `use_unicode_casefold_fix`. Set any to `false` to omit the backend/config or compile the original Unicode casefold path.
- **Perintah build Kleaf:**
  ```bash
  tools/bazel run --disk_cache=~/.cache/bazel-disk --repository_cache=~/.cache/bazel-repo \
    --config=local --lto=thin --allow_undeclared_modules //common:rock_dist
  ```
  *(Tambahkan `--config=fast` saat `lto_mode=none` untuk tes cepat.)*
- **Optimasi `repo sync` (terverifikasi terhadap `bazel.MODULE.bazel`):**
  - 22 proyek AOSP tak terpakai (GBL/Fuchsia/crates-io/recovery/ltp/common-modules virtual) sudah dibuang lewat `<remove-project>` di `rock.xml`.
  - Pakai `http.lowSpeedLimit 1000`, `http.lowSpeedTime 60`, dan `--no-clone-bundle --optimized-fetch --prune --jobs-network=8`.
- **KPM post-build (wajib di `Image` uncompressed):**
  ```bash
  kptools-linux -p -s 123 -i Image -k kpimg -o oImage   # fallback: ./patch_linux
  mv -f oImage Image && gzip -n -k -f -9 Image
  ```
- **Struktur & Repack 3-Stage AK3 (`UndergroundKernel`):**
  - Stage 1 (`boot`): `Image.gz`
  - Stage 2 (`vendor_boot`): `vendor_boot_dtb` (`mt6789.dtb`) + 194 `.ko` + `depmod` (`/lib/modules/`)
  - Stage 3 (`vendor_dlkm`): `vendor_dlkm.img` EROFS (`mkfs.erofs -z lz4hc,9 -T 0 --all-root --mount-point=/vendor_dlkm`) dengan 192 `.ko` + `depmod` (`/vendor/lib/modules/`) + SELinux labels `u:object_r:vendor_file:s0` & `u:object_r:vendor_configs_file:s0`.
  - Perintah repack (butuh paket `kmod` + `erofs-utils`):
    ```bash
    scripts/ci/repack_ak3_from_dist.sh \
      --base-zip UndergroundKernel-6.12.97-KSUNext-AK3.zip \
      --dist-tar <path/to/2-DIST_*.tar.gz> \
      --out-zip UndergroundKernel-6.12.97-SukiSU+KPM+SUSFS-AK3.zip \
      --kernel-string "UndergroundKernel+ 6.12.97 (rock) SukiSU+KPM+SUSFS"
    ```

## 5. Gotchas Penting (Terverifikasi dari Run #1–#3)
1. **Bazel symlink boundary:** Salin `SukiSU/kernel` secara nyata dengan `cp -aL` (dereference `include/uapi -> ../uapi`) ke `common/drivers/kernelsu`, hapus `.git`/`BUILD.bazel`/`WORKSPACE`.
2. **Versi SukiSU di sandbox Bazel:** Stamp `KSU_VERSION` & `KSU_VERSION_FULL` di `kbuild-config/version.mk` sebelum `tools/bazel`.
3. **6.12 `gendwarfksyms` error:** Ganti `-g0` → `-g` di `drivers/kernelsu/kbuild-config/cflags.mk`.
4. **6.12 `resolve_btfids` Error 255:** Hapus `--fatal_warnings` di `scripts/Makefile.btf` (dan `scripts/link-vmlinux.sh` bila ada).
5. **JANGAN ubah `feature/selinux_hide.c`:** Di SukiSU `builtin` terbaru, `feature/selinux_hide_arm64.c` sudah mendefinisikan `static bool ksu_selinux_hide_enabled`; menghapus `static` di `selinux_hide.c` bikin compile error.
6. **Kconfig SukiSU `builtin`:**
   - Dengan SUSFS: `CONFIG_KSU=y`, `CONFIG_KSU_SUSFS=y`, `CONFIG_KSU_SUSFS_INLINE_HOOK=y` (flag lama `CONFIG_KSU_MANUAL_HOOK` sudah dihapus).
   - Tanpa SUSFS: `# CONFIG_KSU_SUSFS is not set`, `CONFIG_KSU_HACK_ARM64_BRANCH_LINK=y`.
   - KPM: `CONFIG_KPM=y` (otomatis `select KALLSYMS` & `KALLSYMS_ALL`).
7. **Shell traps di CI:**
   - Jangan pakai `sed` delimiter `|` untuk string yang mengandung `|` (`FEATURES_LINE`) → pakai Python `.replace()`.
   - Tulis `build.env` dengan `printf '%q'` supaya aman di-`source` walau nilai punya spasi/kurung (`patched (kptools-linux kpm-ci)`).
   - Hindari `gzip -dc | strings | grep -m1` di bawah `set -o pipefail` (exit 141 `SIGPIPE`) → pakai Python `gzip.open`.
8. **Kecepatan Git di repo ini:** Tree punya ~91k file; selalu pakai `git status -s -- <path>` bukan `git status` penuh.

## 6. Last Verified Good Build & Features Active
- **Release [`v26.12.17-r4`](https://github.com/fitronai/android_kernel_xiaomi_rock/releases/tag/v26.12.17-r4)** (Run `#49972994866`, sukses 38m55s, Bazel cache aktif):
  - Kernel: Linux `6.12.97-Underground-r4`, SukiSU `builtin` `5803ed42d107` (`35192`), `CONFIG_KSU_HOSTSREDIRECT=y`, SUSFS `v2.4.0` (`d76cbfa9b467`, 96 string), KPM `kptools-linux kpm-ci`, **NoMount `v2.3.1`** (`dcd77d03e991`, 17 string + `4-NOMOUNT-MODULE`), **Unicode bypass fix** (`fs/unicode/utf8-norm.c`), **reduce_cache_pressure=50** (`fs/dcache.c`), **native 6.12 ZRAM `LZ4KD` + `LZ4HC`** (`drivers/block/zram/backend_lz4kd.c`), **Netfilter TTL/HL** (`IP_NF_TARGET_TTL`, `IP6_NF_TARGET_HL`, `IP6_NF_MATCH_HL`). These three commit-added features are selectable per build via the workflow inputs above; all default to enabled.
  - Repack 3-stage AK3 (`194/194` `vendor_boot` + `192/192` `vendor_dlkm`, `zram.ko` terverifikasi `lz4kd=True` & `lz4hc=True`) diunggah langsung ke GitHub Release (`UndergroundKernel-6.12.97-SukiSU+KPM+SUSFS+NoMount-AK3-v26.12.17-r4.zip`), tidak ditaruh di root repo. Build berikutnya juga mengunggah repack tersebut sebagai artifact `5-REPACKED-AK3`.
