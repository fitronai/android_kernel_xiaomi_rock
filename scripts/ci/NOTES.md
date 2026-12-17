# Quick Reference / Shortcut Notes (`android_kernel_xiaomi_rock` 6.12)

Ringkasan cepat path, URL, perintah build, dan gotcha khusus kernel 6.12 Kleaf agar tidak perlu scan ulang repo/upstream.

## 1. Repo & Device
- **Device:** Xiaomi POCO M5 (`stone`) / Redmi 11 Prime 4G (`rock`) — MediaTek Helio G99 (`MT6789`)
- **Kernel:** Linux `6.12.97` (`BRANCH=android16-6.12`, branch lokal `6.12`, boot header v4)
- **Remotes:**
  - `origin`: `https://github.com/fitronai/android_kernel_xiaomi_rock`
  - `upstream`: `https://github.com/Asmodeus7999/android_kernel_xiaomi_rock.git`

## 2. Key Paths di Workspace
- `Makefile` — versi kernel (`6.12.97`)
- `BUILD.bazel` (baris ~3400+) — target Kleaf: `//common:rock`, `//common:rock_modules_install`, `//common:rock_dist_files`, `//common:rock_dist` (`check_defconfig = "disabled"`)
- `build.config.rock.kleaf` — env Kleaf (`KLEAF_BUILD=1`, MTK connectivity & Mali Valhall GPU)
- `build.config.rock` — config non-Kleaf (referensi `EXT_MODULES` & env)
- `arch/arm64/configs/gki_defconfig` — base GKI (sudah aktif: `CONFIG_KALLSYMS_ALL=y`, `CONFIG_KPROBES=y`, `CONFIG_CFI_CLANG=y`, `CONFIG_MODVERSIONS=y`)
- `arch/arm64/configs/rock_612.fragment` — fragment device yang di-merge otomatis oleh Kleaf (`pre_defconfig_fragments`)
- `scripts/Makefile.btf` (baris 24) — `resolve-btfids-flags-$(CONFIG_WERROR) += --fatal_warnings`
- `.gitignore` — baris 13 mengabaikan `.*`; baris 186–188 sudah membuka `!.github/` dan `!.github/**`
- CI files:
  - `.github/workflows/build-kernel.yml`
  - `scripts/ci/build_rock_sukisu.sh`
  - `scripts/ci/anykernel.sh`
  - `scripts/ci/repack_ak3_from_dist.sh` (repack 3-stage AK3: `boot` + `vendor_boot` + `vendor_dlkm` EROFS)

## 3. Upstream URLs & Branches
- **AOSP Kleaf manifest:** `https://android.googlesource.com/kernel/manifest` (`-b common-android16-6.12`)
- **Local manifest `rock`:** `https://github.com/Asmodeus7999/kernel_local_manifests` (`-b 6.12`, `rock.xml`)
- **MTK out-of-tree modules:** `https://github.com/Asmodeus7999/MTK_kernel_modules` (`-b 6.12` → `vendor/mediatek/kernel_modules`)
- **AnyKernel3 (`rock`):** `https://github.com/Asmodeus7999/AnyKernel3` (`-b rock`)
- **SukiSU-Nova (ShirkNeko):** `https://git.zako.shirkneko.top:20004/shirkneko/SukiSU.git`
  - Branches: `main`, `builtin`, `clean_code`, `builtin-old`
  - Setup script: `https://git.zako.shirkneko.top:20004/shirkneko/SukiSU/raw/branch/main/kernel/setup.sh`
  - Releases API (Manager APK): `https://git.zako.shirkneko.top:20004/api/v1/repos/shirkneko/SukiSU/releases`
- **SukiSU KPM tools (`kpm-ci`):** `https://git.zako.shirkneko.top:20004/shirkneko/SukiSU_KernelPatch_patch/releases/download/kpm-ci/`
  - Assets penting: `kptools-linux`, `kpimg`, `patch_linux`, `kpm-android16-6.12.ko`
- **ShirkNeko reference CI:** `https://git.zako.shirkneko.top:20004/shirkneko/GKI_KernelSU_SUSFS`
- **SUSFS 6.12 (simonpunk):** `https://gitlab.com/simonpunk/susfs4ksu.git` (`-b gki-android16-6.12`)
  - Patch: `kernel_patches/50_add_susfs_in_gki-android16-6.12.patch` (sudah diverifikasi `--dry-run` bersih di 6.12.97)
- **Referensi style workflow:** `https://github.com/cogan17/Cogan-Kernel` (`.github/workflows/build-kernel.yml`, `kernel/build.sh`)

## 4. Build & Patch Flow (Kleaf 6.12)
- **Perintah build Kleaf:**
  ```bash
  tools/bazel run --config=local --lto=thin --allow_undeclared_modules //common:rock_dist
  ```
- **Output Kleaf:**
  - `out/rock/dist/`: `Image`, `Image.gz`, `rock.dtb`, `mt6789.dtb`, `vmlinux`, `System.map`, `Module.symvers`, out-of-tree `.ko`
  - `bazel-bin/common/rock/modules_staging_dir.tar.gz`: in-tree `.ko`
  - `bazel-bin/common/**/out_dir/.config`: resolved `.config`
- **KPM post-build (wajib di `Image` uncompressed):**
  ```bash
  kptools-linux -p -s 123 -i Image -k kpimg -o oImage   # fallback: ./patch_linux
  mv -f oImage Image
  gzip -n -k -f -9 Image
  ```

## 5. Gotchas Penting (Jangan Terulang)
1. **Bazel symlink boundary:** `SukiSU/kernel` punya symlink `include/uapi -> ../uapi` dan `setup.sh` membuat symlink `drivers/kernelsu` keluar `common/`. Untuk Kleaf, salin nyata dengan `cp -aL SukiSU/kernel common/drivers/kernelsu` lalu hapus `.git`, `BUILD.bazel`, `WORKSPACE`.
2. **Versi SukiSU di sandbox Bazel:** `kbuild-config/version.mk` memanggil `git`/`curl` yang bisa gagal di sandbox; stamp langsung `KSU_VERSION` & `KSU_VERSION_FULL` sebelum `tools/bazel`.
3. **6.12 `gendwarfksyms` error:** `drivers/kernelsu/kbuild-config/cflags.mk` memakai `-g0` pada `CFLAGS_core/init.o`, bikin `CONFIG_MODVERSIONS=y` gagal (`no debugging information`). Ganti `-g0` → `-g`.
4. **6.12 `resolve_btfids` Error 255:** SukiSU unity build memicu warning duplicate BTF ID; hapus `--fatal_warnings` dari `scripts/Makefile.btf` (dan `scripts/link-vmlinux.sh` bila ada).
5. **Kconfig SukiSU `builtin`:**
   - Dengan SUSFS: `CONFIG_KSU=y`, `CONFIG_KSU_SUSFS=y`, `CONFIG_KSU_SUSFS_INLINE_HOOK=y` (flag lama `CONFIG_KSU_MANUAL_HOOK` sudah dihapus).
   - Tanpa SUSFS: `# CONFIG_KSU_SUSFS is not set`, `CONFIG_KSU_HACK_ARM64_BRANCH_LINK=y`.
   - KPM: `CONFIG_KPM=y` (otomatis `select KALLSYMS` & `KALLSYMS_ALL`).
6. **AnyKernel3 `rock`:** `device.name1=rock`, `device.name2=stone`, `BLOCK=boot`, `IS_SLOT_DEVICE=auto`, pakai `split_boot`/`flash_boot` + `Image.gz`.
7. **Kecepatan Git di repo ini:** Tree punya ~91k file; hindari `git status` penuh tanpa path—pakai `git status -- <path>` atau `git check-ignore`.
