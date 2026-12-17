#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$ROOT_DIR/harmony-app"
SDK_HOME="${DEVECO_SDK_HOME:-/Applications/DevEco-Studio.app/Contents/sdk}"
HVIGORW="${HVIGORW_BIN:-/Applications/DevEco-Studio.app/Contents/tools/hvigor/bin/hvigorw}"
HDC_BIN="${HDC_BIN:-/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains/hdc}"
EMULATOR_BIN="${EMULATOR_BIN:-/Applications/DevEco-Studio.app/Contents/tools/emulator/Emulator}"

MODE="${1:---local}"
ARG2="${2:-}"

if [ ! -d "$SDK_HOME" ]; then
  echo "ERROR: DevEco SDK not found at $SDK_HOME" >&2
  exit 1
fi
if [ ! -x "$HVIGORW" ]; then
  echo "ERROR: hvigorw not found at $HVIGORW" >&2
  exit 1
fi

ensure_x86_64_ech() {
  if [ ! -f "$APP_DIR/entry/libs/x86_64/liblindo_ech.so" ]; then
    echo "=== Missing x86_64 liblindo_ech.so; building for emulator ==="
    bash "$ROOT_DIR/scripts/build_harmony_ech.sh" --arch x86_64
  fi
}

verify_hypium_result() {
  python3 - "$1" "$2" <<'PYVERIFY'
from pathlib import Path
import re, sys
source, output = map(Path, sys.argv[1:])
expected = sum(len(re.findall(r'^\s*it\s*\(', p.read_text(), re.M)) for p in source.rglob('*.test.ets'))
if not output.is_file() or expected < 1:
    raise SystemExit('ERROR missing test results or suite')
text = output.read_text(errors='replace')
rows = re.findall(r'Tests run:\s*(\d+),\s*Failure:\s*(\d+),\s*Error:\s*(\d+),\s*Pass:\s*(\d+),\s*Ignore:\s*(\d+)', text)
if len(rows) != 1 or tuple(map(int, rows[0])) != (expected, 0, 0, expected, 0):
    raise SystemExit(f'ERROR expected {expected} passes without skips, received {rows}')
print(f'Hypium {expected}/{expected} passed')
PYVERIFY
}

run_local_tests() {
  echo "=== Running Local ArkTS Unit Tests (entry/src/test) ==="
  local tmp_log
  tmp_log="$(mktemp /tmp/lindo-harmony-local-test.XXXXXX)"
  local result="$APP_DIR/entry/.test/default/intermediates/test/coverage_data/test_result.txt"
  rm -f "$result"
  trap 'rm -f "$tmp_log"; trap - RETURN' RETURN
  (
    cd "$APP_DIR"
    DEVECO_SDK_HOME="$SDK_HOME" "$HVIGORW" test \
      --mode module \
      -p module=entry@default \
      -p product=default \
      -p isLocalTest=true \
      --no-daemon
  ) 2>&1 | tee "$tmp_log"
  if grep -qE "AssertException|> hvigor ERROR: Error in |Test failed|BUILD FAILED" "$tmp_log"; then
    echo "ERROR: One or more Local ArkTS Unit Tests failed!" >&2
    exit 1
  fi
  verify_hypium_result "$APP_DIR/entry/src/test" "$result"
  local node_bin="$SDK_HOME/../tools/node/bin/node"
  if [ ! -x "$node_bin" ]; then
    node_bin=node
  fi
  "$node_bin" "$ROOT_DIR/scripts/test-harmony-regressions.cjs"
  "$node_bin" "$ROOT_DIR/scripts/test-harmony-avatar.cjs"
  echo "OK: All Local ArkTS Unit Tests passed."
}

build_ohostest_haps() {
  ensure_x86_64_ech
  echo "=== Building Debug Main HAP (arm64-v8a + x86_64) ==="
  (
    cd "$APP_DIR"
    DEVECO_SDK_HOME="$SDK_HOME" "$HVIGORW" assembleHap \
      --mode module \
      -p module=entry@default \
      -p product=default \
      -p buildMode=debug \
      --no-daemon
  )
  echo "=== Building ohosTest Instrumentation HAP (entry_test) ==="
  (
    cd "$APP_DIR"
    DEVECO_SDK_HOME="$SDK_HOME" "$HVIGORW" assembleHap \
      --mode module \
      -p module=entry@ohosTest \
      -p product=default \
      -p buildMode=debug \
      --no-daemon
  )
  ls -lh \
    "$APP_DIR/entry/build/default/outputs/default/entry-default-signed.hap" \
    "$APP_DIR/entry/build/default/outputs/ohosTest/entry-ohosTest-signed.hap" 2>/dev/null || \
  ls -lh \
    "$APP_DIR/entry/build/default/outputs/default/"*.hap \
    "$APP_DIR/entry/build/default/outputs/ohosTest/"*.hap
}

resolve_hdc_target() {
  local explicit="${1:-}"
  if [ -n "$explicit" ]; then
    echo "$explicit"
    return 0
  fi
  local first_target=""
  first_target="$("$HDC_BIN" list targets 2>/dev/null | tr -d '\r' | grep -v '^\[Empty\]$' | grep -v '^$' | head -n 1 || true)"
  echo "$first_target"
}

run_on_target() {
  local target_id="$1"
  if [ -z "$target_id" ]; then
    echo "ERROR: No connected HarmonyOS emulator or device detected via 'hdc list targets'." >&2
    echo "Hint: Create/start an emulator in DevEco Studio Device Manager, or run:" >&2
    echo "  $EMULATOR_BIN -list" >&2
    echo "  $0 --emulator <HVD_NAME>" >&2
    exit 1
  fi

  local main_hap="$APP_DIR/entry/build/default/outputs/default/entry-default-signed.hap"
  local test_hap="$APP_DIR/entry/build/default/outputs/ohosTest/entry-ohosTest-signed.hap"
  if [ ! -s "$main_hap" ] || [ ! -s "$test_hap" ]; then
    echo "ERROR: Signed main and ohosTest HAPs are required for installation." >&2
    exit 1
  fi

  echo "=== Target: $target_id ==="
  local before_faults=""
  before_faults="$("$HDC_BIN" -t "$target_id" shell "ls /data/log/faultlog/faultlogger/ 2>/dev/null | grep -E 'do\.linux\.lindo' | sort" | tr -d '\r' || true)"

  echo "=== Installing main HAP + ohosTest HAP ==="
  "$HDC_BIN" -t "$target_id" install -r "$main_hap"
  "$HDC_BIN" -t "$target_id" install -r "$test_hap"

  local device_log
  device_log="$(mktemp /tmp/lindo-harmony-device-test.XXXXXX)"
  trap 'rm -f "$device_log"; trap - RETURN' RETURN
  echo "=== Running Hypium + UiTest suite (OpenHarmonyTestRunner) ==="
  "$HDC_BIN" -t "$target_id" shell \
    "aa test -b do.linux.lindo -m entry_test -s unittest OpenHarmonyTestRunner -s timeout 60000" 2>&1 | tee "$device_log"
  verify_hypium_result "$APP_DIR/entry/src/ohosTest/ets/test" "$device_log"

  echo "=== Checking Faultlogger for new crashes ==="
  local after_faults=""
  after_faults="$("$HDC_BIN" -t "$target_id" shell "ls /data/log/faultlog/faultlogger/ 2>/dev/null | grep -E 'do\.linux\.lindo' | sort" | tr -d '\r' || true)"
  if [ "$after_faults" != "$before_faults" ]; then
    echo "ERROR: New Faultlogger crash detected for do.linux.lindo!" >&2
    diff -u <(printf '%s\n' "$before_faults") <(printf '%s\n' "$after_faults") || true
    exit 1
  fi
  echo "OK: 0 new Faultlogger crashes detected."
}

boot_emulator_if_needed() {
  local hvd_name="$1"
  local existing_target=""
  existing_target="$(resolve_hdc_target "")"
  if [ -n "$existing_target" ]; then
    echo "$existing_target"
    return 0
  fi

  if [ -z "$hvd_name" ]; then
    hvd_name="$("$EMULATOR_BIN" -list 2>/dev/null | tr -d '\r' | grep -v '^\[Empty\]$' | grep -v '^$' | head -n 1 || true)"
  fi
  if [ -z "$hvd_name" ]; then
    echo "ERROR: No local HarmonyOS emulator image found ('$EMULATOR_BIN -list' is empty)." >&2
    echo "Open DevEco Studio -> Tools -> Device Manager -> New Emulator to download a Phone/Foldable image first." >&2
    exit 1
  fi

  echo "=== Starting HarmonyOS Emulator '$hvd_name' ===" >&2
  nohup "$EMULATOR_BIN" -start "$hvd_name" >/tmp/lindo-harmony-emulator.log 2>&1 &
  for _ in $(seq 1 90); do
    sleep 2
    existing_target="$(resolve_hdc_target "")"
    if [ -n "$existing_target" ]; then
      # Wait for boot completion
      local boot_ok=""
      boot_ok="$("$HDC_BIN" -t "$existing_target" shell "param get bootevent.boot.completed" 2>/dev/null | tr -d '\r' || true)"
      if [ "$boot_ok" = "true" ]; then
        echo "$existing_target"
        return 0
      fi
    fi
  done
  echo "ERROR: Timed out waiting for emulator '$hvd_name' to boot (see /tmp/lindo-harmony-emulator.log)." >&2
  exit 1
}

case "$MODE" in
  --local)
    run_local_tests
    ;;
  --build-ohostest)
    build_ohostest_haps
    ;;
  --device)
    build_ohostest_haps
    target="$(resolve_hdc_target "$ARG2")"
    run_on_target "$target"
    ;;
  --emulator)
    target="$(boot_emulator_if_needed "$ARG2")"
    build_ohostest_haps
    run_on_target "$target"
    ;;
  --all)
    run_local_tests
    build_ohostest_haps
    target="$(resolve_hdc_target "$ARG2")"
    if [ -n "$target" ]; then
      run_on_target "$target"
    else
      echo "NOTE: Local unit tests & ohosTest HAP build succeeded; no emulator/device attached so on-device execution was skipped."
    fi
    ;;
  *)
    echo "Usage: $0 [--local | --build-ohostest | --emulator [HVD_NAME] | --device [TARGET_ID] | --all]" >&2
    exit 1
    ;;
esac
