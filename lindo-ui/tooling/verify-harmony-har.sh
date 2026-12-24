#!/usr/bin/env bash
# Lindo UI — Standalone HarmonyOS NEXT HAR Strict ArkTS Build Verification
# Compiles packages/harmony-arkui into a real .har package using DevEco Studio's hvigorw
# with typeCheck: true and strictMode enabled inside an isolated /tmp workspace.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
HAR_SRC="$ROOT_DIR/packages/harmony-arkui"

HVIGORW="${HVIGORW:-/Applications/DevEco-Studio.app/Contents/tools/hvigor/bin/hvigorw}"
export DEVECO_SDK_HOME="${DEVECO_SDK_HOME:-/Applications/DevEco-Studio.app/Contents/sdk}"
export PATH="/Applications/DevEco-Studio.app/Contents/tools/node/bin:/Applications/DevEco-Studio.app/Contents/tools/ohpm/bin:$PATH"

if [[ ! -x "$HVIGORW" ]]; then
  echo "[harmony-har] DevEco Studio hvigorw not found at $HVIGORW" >&2
  echo "[harmony-har] Cross-platform hint:" >&2
  echo "  - macOS:   install DevEco Studio under /Applications/DevEco-Studio.app or export HVIGORW & DEVECO_SDK_HOME" >&2
  echo "  - Linux:   install HarmonyOS Command Line Tools and export HVIGORW=/path/to/command-line-tools/bin/hvigorw DEVECO_SDK_HOME=/path/to/sdk" >&2
  echo "  - Windows: run from Git Bash / PowerShell with HVIGORW=<DevEco>/tools/hvigor/bin/hvigorw.bat" >&2
  exit 1
fi

TMP_WS="$(mktemp -d /tmp/lindo-ui-har-verify.XXXXXX)"
trap 'rm -rf "$TMP_WS"' EXIT

mkdir -p "$TMP_WS/hvigor" "$TMP_WS/AppScope/resources/base/element" "$TMP_WS/AppScope/resources/base/media"

cat > "$TMP_WS/hvigor/hvigor-config.json5" <<'EOF'
{
  "modelVersion": "5.0.0",
  "dependencies": {},
  "execution": {
    "daemon": false,
    "incremental": false,
    "parallel": true,
    "typeCheck": true
  }
}
EOF

cat > "$TMP_WS/hvigorfile.ts" <<'EOF'
import { appTasks } from '@ohos/hvigor-ohos-plugin';
export default {
  system: appTasks,
  plugins: []
}
EOF

cat > "$TMP_WS/oh-package.json5" <<'EOF'
{
  "modelVersion": "5.0.0",
  "name": "lindo_ui_har_verify_host",
  "version": "0.1.0",
  "description": "Ephemeral HAR verification host for @lindo/ui-arkui",
  "dependencies": {}
}
EOF

cat > "$TMP_WS/AppScope/app.json5" <<'EOF'
{
  "app": {
    "bundleName": "do.linux.lindoui.verify",
    "vendor": "lindo",
    "versionCode": 1000000,
    "versionName": "0.1.0",
    "icon": "$media:app_icon",
    "label": "$string:app_name"
  }
}
EOF

cat > "$TMP_WS/AppScope/resources/base/element/string.json" <<'EOF'
{
  "string": [
    { "name": "app_name", "value": "LindoUI Verify" }
  ]
}
EOF

python3 -c "import base64, pathlib; pathlib.Path('$TMP_WS/AppScope/resources/base/media/app_icon.png').write_bytes(base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII='))"

cp -R "$HAR_SRC" "$TMP_WS/lindo_ui_arkui"
rm -rf "$TMP_WS/lindo_ui_arkui/tests" "$TMP_WS/lindo_ui_arkui/build" "$TMP_WS/lindo_ui_arkui/.hvigor"

cat > "$TMP_WS/build-profile.json5" <<'EOF'
{
  "app": {
    "signingConfigs": [],
    "products": [
      {
        "name": "default",
        "signingConfig": "default",
        "compatibleSdkVersion": "5.0.0(12)",
        "targetSdkVersion": "26.0.0",
        "runtimeOS": "HarmonyOS",
        "buildOption": {
          "strictMode": {
            "caseSensitiveCheck": true,
            "useNormalizedOHMUrl": true
          }
        }
      }
    ],
    "buildModeSet": [
      { "name": "debug" },
      { "name": "release" }
    ]
  },
  "modules": [
    {
      "name": "lindo_ui_arkui",
      "srcPath": "./lindo_ui_arkui",
      "targets": [
        {
          "name": "default",
          "applyToProducts": ["default"]
        }
      ]
    }
  ]
}
EOF

cd "$TMP_WS"
"$HVIGORW" assembleHar --mode module -p module=lindo_ui_arkui@default -p product=default --no-daemon
HAR_FILE="$TMP_WS/lindo_ui_arkui/build/default/outputs/default/lindo_ui_arkui.har"
if [[ ! -f "$HAR_FILE" ]]; then
  echo "[harmony-har] expected HAR output missing: $HAR_FILE" >&2
  exit 1
fi
echo "[harmony-har] PASS — built $(basename "$HAR_FILE") ($(wc -c < "$HAR_FILE" | tr -d ' ') bytes)"
