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

resolve_node_bin() {
  local node_bin="$SDK_HOME/../tools/node/bin/node"
  if [ ! -x "$node_bin" ]; then
    node_bin="node"
  fi
  printf '%s\n' "$node_bin"
}

resolve_cargo_bin() {
  local cargo_bin="${CARGO_BIN:-}"
  if [ -z "$cargo_bin" ]; then
    cargo_bin="$(command -v cargo 2>/dev/null || echo "$HOME/.cargo/bin/cargo")"
  fi
  if [ ! -x "$cargo_bin" ]; then
    echo "ERROR: cargo binary not found ($cargo_bin)" >&2
    exit 1
  fi
  printf '%s\n' "$cargo_bin"
}

ensure_x86_64_ech() {
  if [ ! -f "$APP_DIR/entry/libs/x86_64/liblindo_ech.so" ]; then
    echo "=== Missing x86_64 liblindo_ech.so; building for emulator ==="
    bash "$ROOT_DIR/scripts/build_harmony_ech.sh" --arch x86_64
  fi
}

ensure_host_core_napi() {
  local addon="$ROOT_DIR/crates/lindo-core/target/host-napi/lindo_core_host.node"
  local needs_build=false
  if [ ! -f "$addon" ]; then
    needs_build=true
  elif [ -n "$(find \
      "$ROOT_DIR/crates/lindo-core/src" \
      "$ROOT_DIR/crates/lindo-core/Cargo.toml" \
      "$ROOT_DIR/crates/lindo-core/Cargo.lock" \
      "$ROOT_DIR/native-ech/src" \
      "$ROOT_DIR/scripts/host_lindo_core_napi.cpp" \
      -type f -newer "$addon" -print -quit 2>/dev/null || true)" ]; then
    needs_build=true
  fi
  if [ "$needs_build" = "true" ]; then
    echo "=== Building/refreshing host lindo_core_host.node via build_host_core_napi.sh ==="
    bash "$ROOT_DIR/scripts/build_host_core_napi.sh"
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
  ensure_host_core_napi
  "$node_bin" "$ROOT_DIR/scripts/test-harmony-typecheck.cjs"
  "$node_bin" "$ROOT_DIR/scripts/test-harmony-hypium-offline.cjs"
  "$node_bin" "$ROOT_DIR/scripts/test-harmony-regressions.cjs"
  "$node_bin" "$ROOT_DIR/scripts/test-harmony-parity-probes.cjs"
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
  local target=""
  while IFS= read -r target; do
    if [[ -z "$target" || "$target" == '[Empty]' ]]; then
      continue
    fi
    if [ "$("$HDC_BIN" -t "$target" shell 'param get bootevent.boot.completed' 2>/dev/null | tr -d '[:space:]')" = "true" ]; then
      printf '%s\n' "$target"
      return 0
    fi
  done < <("$HDC_BIN" list targets 2>/dev/null | tr -d '\r')
  return 0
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
  local emulator_info=""
  if ! emulator_info="$("$EMULATOR_BIN" -list -details 2>/dev/null | python3 -c '
import json, sys
try:
    emulators = json.load(sys.stdin)
except ValueError:
    sys.exit(1)
name = sys.argv[1]
for emu in emulators:
    if emu.get("name") and (not name or emu["name"] == name):
        print(emu["name"], emu.get("isRunning", "false"), emu.get("hw.hdc.port", "notset"), sep="\t")
        break
else:
    sys.exit(1)
' "$hvd_name")"; then
    echo "ERROR: No matching local HarmonyOS emulator. Create one in DevEco Studio Device Manager." >&2
    return 1
  fi

  local running="" port="" launch_log="" target_id=""
  IFS=$'\t' read -r hvd_name running port <<< "$emulator_info"
  if [ "$running" != "true" ]; then
    port="$(python3 - <<'PYTHON'
import socket
for port in range(15555, 16556):
    with socket.socket() as listener:
        try:
            listener.bind(("127.0.0.1", port))
        except OSError:
            continue
        print(port)
        break
else:
    raise SystemExit("No local emulator HDC port is available")
PYTHON
)" || return 1
    launch_log="$(mktemp /tmp/lindo-harmony-emulator.XXXXXX)"
    echo "=== Starting HarmonyOS Emulator '$hvd_name' (log: $launch_log) ===" >&2
    nohup "$EMULATOR_BIN" -start "$hvd_name" -hdcport "$port" </dev/null >"$launch_log" 2>&1 &
  fi
  if [[ ! "$port" =~ ^[0-9]+$ ]]; then
    echo "ERROR: Running emulator '$hvd_name' has no HDC port in Device Manager." >&2
    return 1
  fi

  # Never fall back to the first HDC target. It may be the owner's USB phone.
  target_id="127.0.0.1:$port"
  for _ in $(seq 1 90); do
    local boot_ok=""
    if [ -n "$launch_log" ] && grep -qE 'Unable to start the emulator|Please agree to the agreement first' "$launch_log"; then
      echo "ERROR: DevEco could not start '$hvd_name'. Inspect $launch_log." >&2
      return 1
    fi
    if ! "$HDC_BIN" list targets 2>/dev/null | tr -d '\r' | grep -Fxq "$target_id"; then
      "$HDC_BIN" tconn "$target_id" >/dev/null 2>&1 || true
    fi
    boot_ok="$("$HDC_BIN" -t "$target_id" shell 'param get bootevent.boot.completed' 2>/dev/null | tr -d '\r' || true)"
    if [ "$boot_ok" = "true" ]; then
      printf '%s\n' "$target_id"
      return 0
    fi
    sleep 2
  done
  echo "ERROR: Timed out waiting for '$hvd_name' on $target_id. ${launch_log:+Log: $launch_log}" >&2
  return 1
}

run_device_free() {
  local strict_flag="${1:-}"
  local node_bin cargo_bin report_dir cargo_log cargo_passed hypium_counts hypium_passed hypium_total
  local t_start t_end duration_ms
  node_bin="$(resolve_node_bin)"
  cargo_bin="$(resolve_cargo_bin)"
  report_dir="$APP_DIR/build/device-free-report"
  mkdir -p "$report_dir"

  t_start="$(python3 -c 'import time; print(int(time.time()*1000))')"

  echo "=== [Layer 3a] Running native-ech & lindo-core Cargo Unit/BDD Tests ==="
  cargo_log="$(mktemp /tmp/lindo-harmony-cargo-test.XXXXXX)"
  {
    "$cargo_bin" test --manifest-path "$ROOT_DIR/native-ech/Cargo.toml" --locked
    "$cargo_bin" test --manifest-path "$ROOT_DIR/crates/lindo-core/Cargo.toml" --locked --lib --tests
  } 2>&1 | tee "$cargo_log"
  cargo_passed="$(python3 - "$cargo_log" <<'PYCARGO'
import re, sys
from pathlib import Path
text = Path(sys.argv[1]).read_text(errors='replace')
if re.search(r'test result:\s*FAILED', text):
    raise SystemExit(1)
vals = [int(x) for x in re.findall(r'test result:\s*ok\.\s*(\d+)\s+passed;\s*0\s+failed', text)]
print(sum(vals))
PYCARGO
)"
  rm -f "$cargo_log"

  echo "=== [Layer 3b] Running ArkTS Hypium LocalTest & Node Regressions ==="
  run_local_tests
  hypium_counts="$(python3 - "$APP_DIR/entry/.test/default/intermediates/test/coverage_data/test_result.txt" <<'PYHYP'
import re, sys
from pathlib import Path
text = Path(sys.argv[1]).read_text(errors='replace')
rows = re.findall(r'Tests run:\s*(\d+),\s*Failure:\s*(\d+),\s*Error:\s*(\d+),\s*Pass:\s*(\d+),\s*Ignore:\s*(\d+)', text)
if not rows:
    print("0 0")
else:
    r = rows[-1]
    print(f"{r[3]} {r[0]}")
PYHYP
)"
  hypium_passed="${hypium_counts%% *}"
  hypium_total="${hypium_counts##* }"
  t_end="$(python3 -c 'import time; print(int(time.time()*1000))')"
  duration_ms="$((t_end - t_start))"

  python3 - "$report_dir/layer3-local.json" "$cargo_passed" "$hypium_passed" "$hypium_total" "$duration_ms" <<'PYL3'
import json, sys, time
out_path, cargo_p, hyp_p, hyp_t, dur = sys.argv[1:]
payload = {
    "layer": "layer3_local",
    "generatedAt": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
    "cargoPassed": int(cargo_p),
    "hypiumPassed": int(hyp_p),
    "hypiumTotal": int(hyp_t),
    "nodeSuitesStatus": "PASS",
    "durationMs": int(dur),
}
with open(out_path, "w", encoding="utf-8") as fh:
    json.dump(payload, fh, indent=2)
PYL3

  echo "=== [Layer 4] Running ArkTS State-Machine & Parity Probes ==="
  if [ "$strict_flag" = "--strict-parity" ]; then
    "$node_bin" "$ROOT_DIR/scripts/test-harmony-parity-probes.cjs" --strict-parity
  else
    "$node_bin" "$ROOT_DIR/scripts/test-harmony-parity-probes.cjs"
  fi

  echo "=== [Layer 2] Running Headless Chrome CDP Offline ArkWeb Suite ==="
  "$node_bin" "$ROOT_DIR/scripts/test-harmony-arkweb-chromium.mjs"

  echo "=== [Layer 1] Running Real ArkUI Previewer Multi-Form-Factor & UX Audit ==="
  "$node_bin" "$ROOT_DIR/scripts/test-harmony-previewer-ui.mjs"

  echo "=== [Layer 5] Running CodeLinter / Native ELF / Rawfile / ACL Static Gates (AppTest, no HAP build) ==="
  "$node_bin" "$ROOT_DIR/scripts/test-harmony-static-gates.mjs"

  echo "=== Generating Aggregated Device-Free Verification Report ==="
  "$node_bin" "$ROOT_DIR/scripts/generate-device-free-report.mjs"
  echo "OK: Full 5-layer device-free pipeline completed -> $report_dir/report.md"
}

run_self_test() {
  local node_bin killed=0 total=5
  node_bin="$(resolve_node_bin)"
  echo "=== Running Device-Free Mutation Self-Test (5 fault injections must fail non-zero) ==="

  local -a names=(
    "layer1_hittest"
    "layer1_overlap"
    "layer2_csp"
    "layer4_state"
    "layer5_elf"
  )
  local -a cmds=(
    "LINDO_FAULT_INJECT=layer1_hittest '$node_bin' '$ROOT_DIR/scripts/test-harmony-previewer-ui.mjs' --skip-preview-build --fast-fault"
    "LINDO_FAULT_INJECT=layer1_overlap '$node_bin' '$ROOT_DIR/scripts/test-harmony-previewer-ui.mjs' --skip-preview-build --fast-fault"
    "LINDO_FAULT_INJECT=layer2_csp '$node_bin' '$ROOT_DIR/scripts/test-harmony-arkweb-chromium.mjs'"
    "LINDO_FAULT_INJECT=layer4_state '$node_bin' '$ROOT_DIR/scripts/test-harmony-parity-probes.cjs'"
    "LINDO_FAULT_INJECT=layer5_elf '$node_bin' '$ROOT_DIR/scripts/test-harmony-static-gates.mjs'"
  )

  for i in "${!names[@]}"; do
    local name="${names[$i]}"
    local cmd="${cmds[$i]}"
    echo "--- Injecting fault: $name ---"
    if bash -c "$cmd" >/dev/null 2>&1; then
      echo "ERROR: Mutation [$name] was NOT caught (exited 0)!" >&2
      exit 1
    else
      echo "PASS: Mutation [$name] caught (non-zero exit)"
      killed=$((killed + 1))
    fi
  done

  if [ "$killed" -ne "$total" ]; then
    echo "ERROR: Expected $total/$total fault kills, got $killed/$total" >&2
    exit 1
  fi
  echo "SELF-TEST PASSED: $killed/$total"
}

case "$MODE" in
  --local)
    run_local_tests
    ;;
  --device-free)
    run_device_free "$ARG2"
    ;;
  --self-test)
    run_self_test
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
    target="$(resolve_hdc_target "$ARG2")"
    if [ -n "$target" ]; then
      run_local_tests
      build_ohostest_haps
      run_on_target "$target"
    else
      echo "NOTE: No HarmonyOS device/emulator detected; falling back to full 5-layer --device-free verification."
      run_device_free
    fi
    ;;
  *)
    echo "Usage: $0 [--local | --device-free [--strict-parity] | --self-test | --build-ohostest | --emulator [HVD_NAME] | --device [TARGET_ID] | --all]" >&2
    exit 1
    ;;
esac
