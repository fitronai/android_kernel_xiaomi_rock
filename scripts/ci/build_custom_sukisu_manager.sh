#!/usr/bin/env bash
set -euo pipefail

WORK="${WORK:-${RUNNER_TEMP:-/tmp}/sukisu-manager}"
OUT="${OUT:-$PWD/out}"
SUKISU_REPO="${SUKISU_REPO:-https://git.nya.shirkneko.top:20003/shirkneko/SukiSU.git}"
MANAGER_CI_API="${MANAGER_CI_API:-https://codeberg.org/api/v1/repos/zako_nya/SukiSU/releases/tags/manager-ci}"
CUSTOM_MANAGER_PACKAGE_NAME="${CUSTOM_MANAGER_PACKAGE_NAME:-}"
CUSTOM_MANAGER_NAME="${CUSTOM_MANAGER_NAME:-SukiSU Nova}"

if [ -z "$CUSTOM_MANAGER_PACKAGE_NAME" ]; then
  CUSTOM_MANAGER_PACKAGE_NAME="$(python3 - <<'PY'
import secrets, string
alpha = string.ascii_lowercase
print("com." + "".join(secrets.choice(alpha) for _ in range(6)) + "." + "".join(secrets.choice(alpha) for _ in range(8)))
PY
)"
fi
[[ "$CUSTOM_MANAGER_PACKAGE_NAME" =~ ^([a-z][a-z0-9]*\.){2,}[a-z][a-z0-9]*$ ]] \
  || { echo "::error::Invalid package name: $CUSTOM_MANAGER_PACKAGE_NAME"; exit 1; }

SOURCE="$WORK/SukiSU"
rm -rf "$SOURCE"
git clone --single-branch --branch manager-ci "$SUKISU_REPO" "$SOURCE"
mkdir -p "$WORK/ksud" "$OUT"
curl -fsSL "$MANAGER_CI_API" -o "$WORK/manager-ci-release.json"

python3 - "$WORK/manager-ci-release.json" "$WORK/ksud" <<'PY'
import json, pathlib, sys, urllib.request, zipfile
release = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
out = pathlib.Path(sys.argv[2])
for abi, suffix in {
    "arm64-v8a": "-arm64-v8a-release.apk",
    "armeabi-v7a": "-armeabi-v7a-release.apk",
    "x86_64": "-x86_64-release.apk",
    "riscv64": "-riscv64-release.apk",
}.items():
    asset = next((a for a in release.get("assets", []) if a.get("name", "").endswith(suffix)), None)
    if asset is None:
        raise SystemExit(f"manager-ci release has no {abi} APK")
    apk_path = out / f"{abi}.apk"
    urllib.request.urlretrieve(asset["browser_download_url"], apk_path)
    with zipfile.ZipFile(apk_path) as apk:
        candidates = [
            item for item in apk.infolist()
            if item.filename.startswith(f"lib/{abi}/")
            and item.filename.endswith(".so")
            and item.file_size >= 1_000_000
        ]
        if not candidates:
            raise SystemExit(f"{asset['name']} has no ksud binary for {abi}")
        source = max(candidates, key=lambda item: item.file_size)
        destination = out / abi / "libksud.so"
        destination.parent.mkdir(parents=True, exist_ok=True)
        with apk.open(source) as src, destination.open("wb") as dst:
            dst.write(src.read())
        print(f"Extracted manager-ci ksud for {abi}: {source.filename}")
PY

MANAGER="$SOURCE/manager"
for abi in arm64-v8a armeabi-v7a x86_64 riscv64; do
  mkdir -p "$MANAGER/app/src/main/jniLibs/$abi"
  cp "$WORK/ksud/$abi/libksud.so" "$MANAGER/app/src/main/jniLibs/$abi/"
done

(
  cd "$MANAGER"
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
    \( -name '*.kt' -o -name '*.java' -o -name '*.xml' -o -name '*.cc' -o -name 'CMakeLists.txt' \) \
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
      -e "/^[[:space:]]*[*\/]/!s/MagicaService/${MAGICA_CLASS}Service/g" {} +
  find app/src/main -depth -type f -name 'KernelSUApplication.kt' -execdir mv {} "${APP_CLASS}Application.kt" \;
  find app/src/main -depth -type f -name 'AppZygotePreload.java' -execdir mv {} "${PRELOAD_CLASS}Preload.java" \;
  find app/src/main -depth -type f -name 'MainActivity.kt' -execdir mv {} "${MAIN_CLASS}Activity.kt" \;
  find app/src/main -depth -type f -name 'MainActivityUiState.kt' -execdir mv {} "${MAIN_CLASS}ActivityUiState.kt" \;
  find app/src/main -depth -type f -name 'MainActivityViewModel.kt' -execdir mv {} "${MAIN_CLASS}ActivityViewModel.kt" \;
  find app/src/main -depth -type f -name 'WebUIActivity.kt' -execdir mv {} "${WEBUI_CLASS}Activity.kt" \;
  find app/src/main -depth -type f -name 'DownloadService.kt' -execdir mv {} "${DOWNLOAD_CLASS}Service.kt" \;
  find app/src/main -depth -type f -name 'MagicaService.java' -execdir mv {} "${MAGICA_CLASS}Service.java" \;
  for abi in arm64-v8a armeabi-v7a x86_64 riscv64; do
    mv "app/src/main/jniLibs/$abi/libksud.so" "app/src/main/jniLibs/$abi/$KSUD_LIB"
  done
  echo "Randomized Manager identity: $KSUD_LIB, lib$CORE_LIB.so"
)

KEYSTORE="$WORK/custom-manager.keystore"
keytool -genkeypair -noprompt -keystore "$KEYSTORE" -storepass android -keypass android \
  -alias custom-manager -dname "CN=SukiSU Custom Manager" -keyalg RSA -keysize 2048 -validity 10000
CERT_FILE="$WORK/custom-manager-cert.der"
keytool -exportcert -keystore "$KEYSTORE" -storepass android -alias custom-manager -file "$CERT_FILE"
CUSTOM_MANAGER_CERT_SIZE="$(wc -c < "$CERT_FILE" | tr -d '[:space:]')"
CUSTOM_MANAGER_CERT_HASH="$(sha256sum "$CERT_FILE" | awk '{print $1}')"
if [ -n "${GITHUB_OUTPUT:-}" ]; then
  {
    printf 'package_name=%s\n' "$CUSTOM_MANAGER_PACKAGE_NAME"
    printf 'cert_size=%s\n' "$CUSTOM_MANAGER_CERT_SIZE"
    printf 'cert_hash=%s\n' "$CUSTOM_MANAGER_CERT_HASH"
  } >> "$GITHUB_OUTPUT"
fi
echo "Manager signing certificate: size=$CUSTOM_MANAGER_CERT_SIZE sha256=$CUSTOM_MANAGER_CERT_HASH"
(
  cd "$MANAGER"
  ./gradlew --no-daemon --stacktrace assembleRelease \
    "-PKSU_PACKAGE_NAME=$CUSTOM_MANAGER_PACKAGE_NAME" "-PKSU_NAME=$CUSTOM_MANAGER_NAME" \
    "-PKEYSTORE_FILE=$KEYSTORE" -PKEYSTORE_PASSWORD=android \
    -PKEY_ALIAS=custom-manager -PKEY_PASSWORD=android
)

APK="$(find "$MANAGER/app/build/outputs/apk" -type f -name '*-release.apk' | sort | head -n1)"
[[ -s "$APK" ]] || { echo "::error::Custom Manager APK was not produced"; exit 1; }
OUTPUT="$OUT/3-MANAGER-CUSTOM_${CUSTOM_MANAGER_PACKAGE_NAME}_release.apk"
cp "$APK" "$OUTPUT"
echo "Built custom Manager APK: $OUTPUT ($CUSTOM_MANAGER_PACKAGE_NAME)"
