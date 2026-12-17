#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$ROOT_DIR/harmony-app"
SDK_HOME="${DEVECO_SDK_HOME:-/Applications/DevEco-Studio.app/Contents/sdk}"
HVIGORW="${HVIGORW_BIN:-/Applications/DevEco-Studio.app/Contents/tools/hvigor/bin/hvigorw}"

REBUILD_ECH="false"
PREVIEW_MODE="false"
for arg in "$@"; do
  case "$arg" in
    --rebuild-ech) REBUILD_ECH="true" ;;
    --preview) PREVIEW_MODE="true" ;;
    -h|--help)
      echo "Usage: $(basename "$0") [--rebuild-ech] [--preview]"
      echo "  --rebuild-ech  Rebuild native arm64-v8a liblindo_ech.so before packaging"
      echo "  --preview      Build with AppGallery preview bundleName (do.linux.lindo.preview)"
      exit 0
      ;;
    *)
      echo "ERROR: Unknown option: $arg" >&2
      exit 1
      ;;
  esac
done

if [ "$REBUILD_ECH" = "true" ]; then
  bash "$ROOT_DIR/scripts/build_harmony_ech.sh"
fi

if [ ! -d "$SDK_HOME" ]; then
  echo "ERROR: DevEco SDK not found at $SDK_HOME" >&2
  exit 1
fi
if [ ! -x "$HVIGORW" ]; then
  echo "ERROR: hvigorw not found or not executable at $HVIGORW" >&2
  exit 1
fi
if [ ! -f "$APP_DIR/entry/libs/arm64-v8a/liblindo_ech.so" ]; then
  echo "ERROR: Missing $APP_DIR/entry/libs/arm64-v8a/liblindo_ech.so (run scripts/build_harmony_ech.sh first)" >&2
  exit 1
fi

# Extract and cross-check version metadata across AppScope/app.json5, LinDoCopy.ets, AppUpdateManager.ets, and DiagnosticLogger.ets
read -r VERSION_NAME DISPLAY_VERSION VERSION_CODE BUILD_NUMBER < <(python3 - \
  "$APP_DIR/AppScope/app.json5" \
  "$APP_DIR/oh-package.json5" \
  "$APP_DIR/entry/oh-package.json5" \
  "$APP_DIR/entry/src/main/ets/core/copy/LinDoCopy.ets" \
  "$APP_DIR/entry/src/main/ets/core/update/AppUpdateManager.ets" \
  "$APP_DIR/entry/src/main/ets/core/diagnostics/DiagnosticLogger.ets" <<'PY'
import json, re, sys

with open(sys.argv[1], "r", encoding="utf-8") as f:
    app_cfg = json.load(f)["app"]
with open(sys.argv[2], "r", encoding="utf-8") as f:
    root_pkg = json.load(f)
with open(sys.argv[3], "r", encoding="utf-8") as f:
    entry_pkg = json.load(f)

version_name = str(app_cfg["versionName"]).strip()
version_code = int(app_cfg["versionCode"])
if str(root_pkg.get("version", "")).strip() != version_name:
    raise SystemExit(f"ERROR: oh-package.json5 version={root_pkg.get('version')} != app.json5={version_name}")
if str(entry_pkg.get("version", "")).strip() != version_name:
    raise SystemExit(f"ERROR: entry/oh-package.json5 version={entry_pkg.get('version')} != app.json5={version_name}")

with open(sys.argv[4], "r", encoding="utf-8") as f:
    copy_src = f.read()
with open(sys.argv[5], "r", encoding="utf-8") as f:
    upd_src = f.read()
with open(sys.argv[6], "r", encoding="utf-8") as f:
    diag_src = f.read()

m_ver = re.search(r"VERSION_LABEL\s*:\s*string\s*=\s*'([^']+)'", copy_src)
m_bld = re.search(r"BUILD_NUMBER\s*:\s*number\s*=\s*(\d+)", copy_src)
if not m_ver or not m_bld:
    raise SystemExit("ERROR: Failed to parse VERSION_LABEL / BUILD_NUMBER from LinDoCopy.ets")
display_ver = m_ver.group(1).lstrip("v").strip()
core_ver = display_ver.split("-", 1)[0].split("+", 1)[0]
build_num = int(m_bld.group(1))
if core_ver != version_name:
    raise SystemExit(f"ERROR: Version core mismatch app.json5={version_name} vs LinDoCopy={m_ver.group(1)}")

m_upd_ver = re.search(r"static readonly CURRENT_VERSION\s*:\s*string\s*=\s*'([^']+)'", upd_src)
m_upd_bld = re.search(r"static readonly CURRENT_BUILD_NUMBER\s*:\s*number\s*=\s*(\d+)", upd_src)
m_upd_vcode = re.search(r"static readonly CURRENT_HARMONY_VERSION_CODE\s*:\s*number\s*=\s*(\d+)", upd_src)
m_diag_ver = re.search(r"DEFAULT_APP_VERSION_NAME\s*:\s*string\s*=\s*'([^']+)'", diag_src)
m_diag_bld = re.search(r"DEFAULT_APP_BUILD\s*:\s*number\s*=\s*(\d+)", diag_src)
if not all([m_upd_ver, m_upd_bld, m_upd_vcode, m_diag_ver, m_diag_bld]):
    raise SystemExit("ERROR: Failed to parse version constants from AppUpdateManager.ets / DiagnosticLogger.ets")

if m_upd_ver.group(1) != display_ver or m_diag_ver.group(1) != display_ver:
    raise SystemExit(f"ERROR: Display version mismatch LinDoCopy={display_ver} AppUpdateManager={m_upd_ver.group(1)} DiagnosticLogger={m_diag_ver.group(1)}")
if int(m_upd_bld.group(1)) != build_num or int(m_diag_bld.group(1)) != build_num:
    raise SystemExit(f"ERROR: Build number mismatch LinDoCopy={build_num} AppUpdateManager={m_upd_bld.group(1)} DiagnosticLogger={m_diag_bld.group(1)}")

ver_parts = [int(x) for x in version_name.split(".")[:2]]
expected_vcode = ver_parts[0] * 1000000 + ver_parts[1] * 1000 + build_num
if version_code != expected_vcode or int(m_upd_vcode.group(1)) != expected_vcode:
    raise SystemExit(f"ERROR: versionCode mismatch app.json5={version_code} AppUpdateManager={m_upd_vcode.group(1)} expected={expected_vcode}")
print(version_name, display_ver, version_code, build_num)
PY
)

TARGET_BUNDLE="do.linux.lindo"
APP_JSON5="$APP_DIR/AppScope/app.json5"
APP_JSON5_BACKUP=""
restore_app_json5() {
  if [ -n "$APP_JSON5_BACKUP" ] && [ -f "$APP_JSON5_BACKUP" ]; then
    cp -f "$APP_JSON5_BACKUP" "$APP_JSON5"
    rm -f "$APP_JSON5_BACKUP"
  fi
}
trap restore_app_json5 EXIT

if [ "$PREVIEW_MODE" = "true" ]; then
  TARGET_BUNDLE="do.linux.lindo.preview"
  APP_JSON5_BACKUP="$(mktemp /tmp/lindo-app-json5.XXXXXX)"
  cp -f "$APP_JSON5" "$APP_JSON5_BACKUP"
  python3 - "$APP_JSON5" "$TARGET_BUNDLE" <<'PYBUNDLE'
import pathlib, re, sys
p = pathlib.Path(sys.argv[1])
txt = p.read_text(encoding="utf-8")
updated, n = re.subn(r'("bundleName"\s*:\s*)"[^"]+"', r'\1"' + sys.argv[2] + '"', txt, count=1)
if n != 1:
    raise SystemExit("ERROR: Failed to rewrite bundleName in AppScope/app.json5")
p.write_text(updated, encoding="utf-8")
PYBUNDLE
fi

echo "=== Building unsigned release HAP (${TARGET_BUNDLE}): LinDo v${DISPLAY_VERSION} (bundleVersion=${VERSION_NAME}, versionCode=${VERSION_CODE}, build=${BUILD_NUMBER}) ==="
(
  cd "$APP_DIR"
  DEVECO_SDK_HOME="$SDK_HOME" "$HVIGORW" assembleHap \
    --mode module \
    -p product=default \
    -p buildMode=release \
    -c properties.enableSignTask=false \
    --no-daemon
)

UNSIGNED_HAP="$APP_DIR/entry/build/default/outputs/default/entry-default-unsigned.hap"
if [ ! -f "$UNSIGNED_HAP" ]; then
  echo "ERROR: Expected unsigned HAP not found at $UNSIGNED_HAP" >&2
  exit 1
fi

echo "=== Auditing release HAP contents & release flags ==="
python3 - "$UNSIGNED_HAP" "$TARGET_BUNDLE" "$VERSION_NAME" "$VERSION_CODE" "$APP_DIR/entry/src/main/resources/base/profile/main_pages.json" <<'PY'
import json, struct, sys, zipfile

hap_path, expected_bundle, expected_ver, expected_code_str, main_pages_path = sys.argv[1:6]
expected_code = int(expected_code_str)

with open(main_pages_path, "r", encoding="utf-8") as f:
    pages = json.load(f).get("src", [])
if pages != ["pages/Index"]:
    raise SystemExit(f"ERROR: Unexpected main_pages.json entries: {pages}")

# Verify ZIP structure has zero HarmonyOS signing block gap before Central Directory
with open(hap_path, "rb") as raw_f:
    raw = raw_f.read()
eocd_pos = raw.rfind(b"PK\x05\x06")
if eocd_pos < 0 or eocd_pos + 22 > len(raw):
    raise SystemExit("ERROR: Invalid HAP ZIP EOCD record")
cd_size, cd_offset = struct.unpack("<II", raw[eocd_pos + 12:eocd_pos + 20])

forbidden_exts = (".p12", ".p7b", ".cer", ".csr", ".jks", ".keystore", ".sf", ".rsa", ".ec")
with zipfile.ZipFile(hap_path, "r") as zf:
    max_end = 0
    for info in zf.infolist():
        pos = info.header_offset
        if raw[pos:pos + 4] != b"PK\x03\x04":
            raise SystemExit(f"ERROR: Invalid ZIP local header for {info.filename}")
        flags, _, _, _, _, _, _, fname_len, extra_len = struct.unpack("<HHHHIIIHH", raw[pos + 6:pos + 30])
        end = pos + 30 + fname_len + extra_len + info.compress_size
        if flags & 0x0008:
            end += 16 if raw[end:end + 4] == b"PK\x07\x08" else 12
        if end > max_end:
            max_end = end
    gap_before_cd = cd_offset - max_end
    if gap_before_cd != 0:
        raise SystemExit(f"ERROR: Unexpected ZIP signing block gap before Central Directory ({gap_before_cd} bytes) in unsigned HAP")
    names = zf.namelist()
    for name in names:
        low = name.lower()
        if any(low.endswith(ext) for ext in forbidden_exts) or "sign-config" in low or "/.sign/" in low:
            raise SystemExit(f"ERROR: Forbidden signing artifact leaked into unsigned HAP: {name}")
    if "module.json" not in names:
        raise SystemExit("ERROR: module.json missing from HAP")
    mod = json.loads(zf.read("module.json").decode("utf-8"))
    app = mod.get("app", {})
    if app.get("bundleName") != expected_bundle:
        raise SystemExit(f"ERROR: Unexpected bundleName={app.get('bundleName')} != {expected_bundle}")
    if app.get("versionName") != expected_ver:
        raise SystemExit(f"ERROR: Unexpected module.json versionName={app.get('versionName')} != {expected_ver}")
    if int(app.get("versionCode", -1)) != expected_code:
        raise SystemExit(f"ERROR: Unexpected module.json versionCode={app.get('versionCode')} != {expected_code}")
    if app.get("debug") is not False:
        raise SystemExit(f"ERROR: Release HAP must have app.debug == false, got {app.get('debug')!r}")
    required_libs = [
        "libs/arm64-v8a/liblindo_ech.so",
        "libs/arm64-v8a/liblindo_ech_napi.so",
    ]
    for lib in required_libs:
        if lib not in names:
            raise SystemExit(f"ERROR: Missing native library inside HAP: {lib}")
    leaked_x86 = [n for n in names if n.startswith("libs/x86_64/")]
    if leaked_x86:
        raise SystemExit(f"ERROR: Emulator-only x86_64 native libs leaked into arm64 release HAP: {leaked_x86}")
    print(f"Verified module.json: bundleName={app['bundleName']} versionName={app['versionName']} versionCode={app['versionCode']} debug={app['debug']}")
    print(f"Verified unsigned ZIP layout (gap_before_cd={gap_before_cd}, cd_size={cd_size}), native libs ({len(required_libs)}), and zero signing/cert leaks across {len(names)} archive entries.")
PY

DIST_DIR="$APP_DIR/dist"
mkdir -p "$DIST_DIR"
if [ "$PREVIEW_MODE" = "true" ]; then
  OUT_NAME="lindo-${DISPLAY_VERSION}-build${BUILD_NUMBER}-harmony-preview-arm64-unsigned.hap"
else
  OUT_NAME="lindo-${DISPLAY_VERSION}-build${BUILD_NUMBER}-harmony-arm64-unsigned.hap"
fi
OUT_HAP="$DIST_DIR/$OUT_NAME"
cp -f "$UNSIGNED_HAP" "$OUT_HAP"

(
  cd "$DIST_DIR"
  shasum -a 256 "$OUT_NAME" > SHA256SUMS.txt
)

echo "=== Release artifacts ready ==="
ls -lh "$OUT_HAP" "$DIST_DIR/SHA256SUMS.txt"
cat "$DIST_DIR/SHA256SUMS.txt"
