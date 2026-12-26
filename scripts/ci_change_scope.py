#!/usr/bin/env python3
"""
Deterministic, fail-closed CI change-scope classifier for `.github/workflows/regression.yml`.

Design contract ("compile & test what changed; never skip what could be affected"):
- `workflow_call` (e.g. from `release.yml`), `workflow_dispatch`, missing/invalid git base,
  or edits to shared core / build infrastructure ALWAYS force the full cross-platform matrix.
- Narrow platform-only PRs/pushes skip unaffected OS runners and toolchains:
  - Docs / website only -> skip all client jobs.
  - Pure Desktop TS/React -> run TS + Vitest + CDP layout across 3 OSes, skip Rust/BoringSSL & Android.
  - Pure Android Compose -> run Android job only, skip Desktop/Harmony.
  - Pure HarmonyOS ArkTS -> run Linux HarmonyOS job only, skip Windows/macOS runners & Android.
  - Pure lindo-ui -> run Linux lindo-ui SSOT + Desktop TS, skip Rust/Android/Harmony.
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
from pathlib import Path
from typing import Iterable


FORCE_ALL_PREFIXES = (
    ".github/workflows/",
    ".github/actions/",
    "crates/lindo-core/",
    "native-ech/",
    "shared/",
)

FORCE_ALL_EXACT = {
    "scripts/ci_change_scope.py",
    "scripts/ci_rust_native_fingerprint.py",
    "scripts/test_ci_smart_scope.py",
    "scripts/verify-desktop-ui-layout.mjs",
    "scripts/test-desktop-webview-bridge.mjs",
    "scripts/test-passive-session-expiry.mjs",
    "scripts/test-web-verification-probe.mjs",
    "scripts/test-web-login-session-probe.mjs",
    "scripts/test-android-login-frame-layout.mjs",
    "scripts/render_download_matrix.py",
    "scripts/test_render_download_matrix.py",
}

DOCS_OR_NON_CLIENT_PREFIXES = (
    "docs/",
    "design/",
    "website/",
)

DOCS_OR_NON_CLIENT_EXACT = {
    "README.md",
    "AGENTS.md",
    "CLAUDE.md",
    "LICENSE",
    ".gitignore",
    ".gitattributes",
}

# Lockstep version manifest files verified by the Android job's cross-platform consistency check.
MANIFEST_LOCKSTEP_EXACT = {
    "desktop-tauri/package.json",
    "desktop-tauri/src-tauri/tauri.conf.json",
    "desktop-tauri/src-tauri/Cargo.toml",
    "crates/lindo-core/Cargo.toml",
    "desktop-tauri/src/lib/diagnostics.ts",
    "composeApp/build.gradle.kts",
    "harmony-app/AppScope/app.json5",
    "website/public/harmony-version.json",
}

DESKTOP_TS_EXACT = {
    "desktop-tauri/package.json",
    "desktop-tauri/pnpm-lock.yaml",
    "desktop-tauri/index.html",
    "desktop-tauri/tsconfig.json",
    "desktop-tauri/tsconfig.node.json",
    "desktop-tauri/vite.config.ts",
    "desktop-tauri/vitest.config.ts",
    "desktop-tauri/src-tauri/tauri.conf.json",
}

ANDROID_EXACT = {
    "build.gradle.kts",
    "settings.gradle.kts",
    "gradle.properties",
    "gradlew",
    "gradlew.bat",
    "scripts/verify_android_bytecode.py",
    "scripts/build_android_ech.sh",
}

HARMONY_EXACT = {
    "scripts/sync-harmony-assets.py",
    "scripts/build_host_core_napi.sh",
    "scripts/validate_harmony_version_json.py",
    "website/public/harmony-version.json",
}


def classify_changed_files(
    files: Iterable[str],
    *,
    force_all: bool = False,
) -> dict[str, bool]:
    flags = {
        "force_all": False,
        "desktop_ts": False,
        "desktop_rust": False,
        "desktop_js_probes": False,
        "lindo_ui": False,
        "harmony": False,
        "android": False,
        "run_desktop_linux": False,
        "run_desktop_win_mac": False,
    }

    def enable_all() -> dict[str, bool]:
        for k in flags:
            flags[k] = True
        return flags

    if force_all:
        return enable_all()

    normalized = [f.strip().lstrip("./") for f in files if f and f.strip()]
    if not normalized:
        return flags

    for path in normalized:
        if path in FORCE_ALL_EXACT or path.startswith(FORCE_ALL_PREFIXES):
            return enable_all()

        if path in MANIFEST_LOCKSTEP_EXACT:
            flags["android"] = True

        matched = False

        if path.startswith("desktop-tauri/src-tauri/"):
            flags["desktop_rust"] = True
            flags["desktop_js_probes"] = True
            if path == "desktop-tauri/src-tauri/tauri.conf.json":
                flags["desktop_ts"] = True
            matched = True
        elif path.startswith(("desktop-tauri/src/", "desktop-tauri/public/")) or path in DESKTOP_TS_EXACT:
            flags["desktop_ts"] = True
            flags["desktop_js_probes"] = True
            matched = True
        elif path.startswith("desktop-tauri/"):
            # Unknown file inside desktop-tauri/ -> conservatively test both TS and Rust
            flags["desktop_ts"] = True
            flags["desktop_rust"] = True
            flags["desktop_js_probes"] = True
            matched = True

        if path.startswith("lindo-ui/"):
            flags["lindo_ui"] = True
            flags["desktop_ts"] = True
            matched = True

        if path.startswith(("composeApp/", "gradle/", "buildSrc/")) or path in ANDROID_EXACT:
            flags["android"] = True
            matched = True

        if (
            path.startswith("harmony-app/")
            or path in HARMONY_EXACT
            or path.startswith("scripts/test-harmony-")
        ):
            flags["harmony"] = True
            matched = True

        if path.startswith(("scripts/test-macos-", "scripts/test-linux-")):
            flags["desktop_rust"] = True
            matched = True

        if not matched:
            if path in DOCS_OR_NON_CLIENT_EXACT or path.startswith(DOCS_OR_NON_CLIENT_PREFIXES):
                continue
            # Fail-closed on any unclassified root/script file so CI never silently skips a real change.
            return enable_all()

    flags["run_desktop_linux"] = (
        flags["desktop_ts"]
        or flags["desktop_rust"]
        or flags["desktop_js_probes"]
        or flags["lindo_ui"]
        or flags["harmony"]
    )
    flags["run_desktop_win_mac"] = flags["desktop_ts"] or flags["desktop_rust"]
    return flags


def resolve_changed_files_from_git(base_ref: str, head_ref: str, cwd: Path) -> list[str] | None:
    if not base_ref or set(base_ref) == {"0"}:
        return None
    proc = subprocess.run(
        ["git", "diff", "--name-only", base_ref, head_ref],
        cwd=str(cwd),
        capture_output=True,
        text=True,
    )
    if proc.returncode != 0:
        return None
    return [line.strip() for line in proc.stdout.splitlines() if line.strip()]


def build_desktop_matrix(flags: dict[str, bool]) -> list[str]:
    if flags.get("run_desktop_win_mac"):
        return ["ubuntu-24.04", "windows-latest", "macos-15"]
    # Always return a non-empty vector: GitHub Actions validates `strategy.matrix`
    # even when the job-level `if: needs.detect-changes.outputs.run_desktop_linux == 'true'` skips the job.
    return ["ubuntu-24.04"]


def main() -> int:
    parser = argparse.ArgumentParser(description="Classify changed files into CI test scopes.")
    parser.add_argument("--event", default=os.environ.get("GITHUB_EVENT_NAME", ""))
    parser.add_argument("--base", default="", help="Base git commit SHA for diff")
    parser.add_argument("--head", default="HEAD", help="Head git commit SHA for diff")
    parser.add_argument("--force-all", action="store_true")
    parser.add_argument("--github-output", default=os.environ.get("GITHUB_OUTPUT", ""))
    args = parser.parse_args()

    root = Path(__file__).resolve().parent.parent
    force = args.force_all or args.event in ("workflow_call", "workflow_dispatch")

    changed: list[str] | None = None
    if not force:
        changed = resolve_changed_files_from_git(args.base, args.head, root)
        if changed is None:
            # Fail-closed when git diff cannot be resolved (e.g. shallow clone / force-push / initial commit).
            force = True

    flags = classify_changed_files(changed or [], force_all=force)
    desktop_matrix = build_desktop_matrix(flags)
    matrix_json = json.dumps(desktop_matrix)

    print(f"[ci-scope] event={args.event or 'local'} force_all={force} changed_files={len(changed or [])}")
    for key, val in flags.items():
        print(f"  {key}={'true' if val else 'false'}")
    print(f"  desktop_matrix={matrix_json}")

    if args.github_output:
        with open(args.github_output, "a", encoding="utf-8") as fh:
            for key, val in flags.items():
                fh.write(f"{key}={'true' if val else 'false'}\n")
            fh.write(f"desktop_matrix={matrix_json}\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
