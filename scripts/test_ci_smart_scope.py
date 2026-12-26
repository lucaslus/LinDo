#!/usr/bin/env python3
"""Unit tests for smart CI change-scope classification and Android native .so fingerprinting."""

from __future__ import annotations

import shutil
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from ci_change_scope import build_desktop_matrix, classify_changed_files
from ci_rust_native_fingerprint import (
    compute_android_ech_fingerprint,
    normalize_lindo_core_cargo_lock,
    normalize_lindo_core_cargo_toml,
)


class CiChangeScopeTest(unittest.TestCase):
    def test_docs_and_website_only_skips_all_client_jobs(self) -> None:
        flags = classify_changed_files(["README.md", "docs/notes.md", "website/src/App.tsx"])
        self.assertFalse(flags["force_all"])
        self.assertFalse(flags["run_desktop_linux"])
        self.assertFalse(flags["run_desktop_win_mac"])
        self.assertEqual(build_desktop_matrix(flags), ["ubuntu-24.04"])
        self.assertFalse(flags["android"])
        self.assertFalse(flags["harmony"])

    def test_pure_desktop_ts_runs_ts_only_without_rust_or_android(self) -> None:
        flags = classify_changed_files(["desktop-tauri/src/screens/ProfileScreen.tsx"])
        self.assertTrue(flags["desktop_ts"])
        self.assertTrue(flags["run_desktop_linux"])
        self.assertTrue(flags["run_desktop_win_mac"])
        self.assertFalse(flags["desktop_rust"])
        self.assertFalse(flags["android"])
        self.assertFalse(flags["harmony"])

    def test_pure_android_compose_runs_android_only(self) -> None:
        flags = classify_changed_files(["composeApp/src/commonMain/kotlin/do_/linux/lindo/ui/LinDoApp.kt"])
        self.assertTrue(flags["android"])
        self.assertFalse(flags["run_desktop_linux"])
        self.assertFalse(flags["run_desktop_win_mac"])
        self.assertFalse(flags["harmony"])

    def test_pure_harmony_runs_linux_harmony_only_skipping_win_mac_and_android(self) -> None:
        flags = classify_changed_files(["harmony-app/entry/src/main/ets/pages/MessagesTabView.ets"])
        self.assertTrue(flags["harmony"])
        self.assertTrue(flags["run_desktop_linux"])
        self.assertFalse(flags["run_desktop_win_mac"])
        self.assertEqual(build_desktop_matrix(flags), ["ubuntu-24.04"])
        self.assertFalse(flags["desktop_ts"])
        self.assertFalse(flags["desktop_rust"])
        self.assertFalse(flags["android"])

    def test_pure_lindo_ui_runs_lindo_ui_and_desktop_ts_only(self) -> None:
        flags = classify_changed_files(["lindo-ui/tokens/palette.tokens.json"])
        self.assertTrue(flags["lindo_ui"])
        self.assertTrue(flags["desktop_ts"])
        self.assertFalse(flags["desktop_rust"])
        self.assertFalse(flags["android"])
        self.assertFalse(flags["harmony"])

    def test_lockstep_version_manifest_edit_triggers_android_manifest_gate(self) -> None:
        flags = classify_changed_files(["desktop-tauri/src/lib/diagnostics.ts"])
        self.assertTrue(flags["desktop_ts"])
        self.assertTrue(flags["android"])

    def test_core_or_workflow_change_forces_full_matrix(self) -> None:
        for path in [
            "crates/lindo-core/src/legacy.rs",
            "native-ech/src/lib.rs",
            ".github/workflows/release.yml",
            "shared/icons/lindo-icons.json",
            "scripts/unknown_root_tool.py",
        ]:
            with self.subTest(path=path):
                flags = classify_changed_files([path])
                self.assertTrue(flags["force_all"])
                self.assertTrue(flags["run_desktop_linux"])
                self.assertTrue(flags["run_desktop_win_mac"])
                self.assertTrue(flags["android"])
                self.assertTrue(flags["harmony"])

    def test_force_all_flag_overrides_empty_diff(self) -> None:
        flags = classify_changed_files([], force_all=True)
        self.assertTrue(all(flags.values()))


class AndroidEchFingerprintTest(unittest.TestCase):
    def _make_fixture_repo(self) -> Path:
        tmp = Path(tempfile.mkdtemp(prefix="lindo_fp_test_"))
        self.addCleanup(shutil.rmtree, tmp, True)
        (tmp / "crates/lindo-core/src").mkdir(parents=True)
        (tmp / "crates/lindo-core/assets").mkdir(parents=True)
        (tmp / "native-ech/src").mkdir(parents=True)
        (tmp / "scripts").mkdir(parents=True)

        (tmp / "crates/lindo-core/Cargo.toml").write_text(
            '[package]\nname = "lindo-core"\nversion = "1.1.77-beta.4"\nedition = "2021"\n\n'
            '[dependencies]\nserde = { version = "1.0.210" }\n\n'
            '[profile.release]\nopt-level = "z"\nlto = true\n',
            encoding="utf-8",
        )
        (tmp / "crates/lindo-core/Cargo.lock").write_text(
            '[[package]]\nname = "lindo-core"\nversion = "1.1.77-beta.4"\n\n'
            '[[package]]\nname = "serde"\nversion = "1.0.210"\n',
            encoding="utf-8",
        )
        (tmp / "crates/lindo-core/build.rs").write_text("fn main() {}\n", encoding="utf-8")
        (tmp / "crates/lindo-core/src/lib.rs").write_text("pub fn ok() -> bool { true }\n", encoding="utf-8")
        (tmp / "crates/lindo-core/assets/visible-forum-page.js").write_text("console.log(1);\n", encoding="utf-8")
        (tmp / "native-ech/Cargo.toml").write_text(
            '[package]\nname = "native-ech"\nversion = "0.1.0"\n', encoding="utf-8"
        )
        (tmp / "native-ech/src/lib.rs").write_text("pub fn ech() {}\n", encoding="utf-8")
        (tmp / "scripts/build_android_ech.sh").write_text("#!/usr/bin/env bash\n", encoding="utf-8")
        return tmp

    def test_pure_version_bump_keeps_identical_fingerprint(self) -> None:
        root = self._make_fixture_repo()
        fp1 = compute_android_ech_fingerprint(root, rustc_version="rustc 1.85.0", ndk_version="28.2.13676358")

        (root / "crates/lindo-core/Cargo.toml").write_text(
            (root / "crates/lindo-core/Cargo.toml").read_text(encoding="utf-8").replace("1.1.77-beta.4", "1.1.77"),
            encoding="utf-8",
        )
        (root / "crates/lindo-core/Cargo.lock").write_text(
            (root / "crates/lindo-core/Cargo.lock").read_text(encoding="utf-8").replace("1.1.77-beta.4", "1.1.77"),
            encoding="utf-8",
        )
        fp2 = compute_android_ech_fingerprint(root, rustc_version="rustc 1.85.0", ndk_version="28.2.13676358")
        self.assertEqual(fp1, fp2)

    def test_any_real_input_change_invalidates_fingerprint(self) -> None:
        root = self._make_fixture_repo()
        base = compute_android_ech_fingerprint(root, rustc_version="rustc 1.85.0", ndk_version="28.2.13676358")

        # 1. Dependency version bump in Cargo.lock must invalidate
        lock = (root / "crates/lindo-core/Cargo.lock").read_text(encoding="utf-8")
        (root / "crates/lindo-core/Cargo.lock").write_text(lock.replace("1.0.210", "1.0.211"), encoding="utf-8")
        self.assertNotEqual(base, compute_android_ech_fingerprint(root, rustc_version="rustc 1.85.0", ndk_version="28.2.13676358"))
        (root / "crates/lindo-core/Cargo.lock").write_text(lock, encoding="utf-8")

        # 2. Profile / compiler option change in Cargo.toml must invalidate
        toml = (root / "crates/lindo-core/Cargo.toml").read_text(encoding="utf-8")
        (root / "crates/lindo-core/Cargo.toml").write_text(toml.replace('opt-level = "z"', 'opt-level = 2'), encoding="utf-8")
        self.assertNotEqual(base, compute_android_ech_fingerprint(root, rustc_version="rustc 1.85.0", ndk_version="28.2.13676358"))
        (root / "crates/lindo-core/Cargo.toml").write_text(toml, encoding="utf-8")

        # 3. Embedded JS asset change must invalidate
        asset = (root / "crates/lindo-core/assets/visible-forum-page.js").read_text(encoding="utf-8")
        (root / "crates/lindo-core/assets/visible-forum-page.js").write_text("console.log(2);\n", encoding="utf-8")
        self.assertNotEqual(base, compute_android_ech_fingerprint(root, rustc_version="rustc 1.85.0", ndk_version="28.2.13676358"))
        (root / "crates/lindo-core/assets/visible-forum-page.js").write_text(asset, encoding="utf-8")

        # 4. Rust source change must invalidate
        (root / "crates/lindo-core/src/lib.rs").write_text("pub fn ok() -> bool { false }\n", encoding="utf-8")
        self.assertNotEqual(base, compute_android_ech_fingerprint(root, rustc_version="rustc 1.85.0", ndk_version="28.2.13676358"))

        # 5. rustc / NDK toolchain change must invalidate
        self.assertNotEqual(base, compute_android_ech_fingerprint(root, rustc_version="rustc 1.86.0", ndk_version="28.2.13676358"))
        self.assertNotEqual(base, compute_android_ech_fingerprint(root, rustc_version="rustc 1.85.0", ndk_version="28.3.0"))

    def test_normalizers_only_touch_lindo_core_version(self) -> None:
        toml_norm = normalize_lindo_core_cargo_toml('[package]\nversion = "1.2.3"\n[dependencies]\na = { version = "9.9.9" }\n')
        self.assertIn('version = "<VERSION_IGNORED>"', toml_norm)
        self.assertIn('version = "9.9.9"', toml_norm)

        lock_norm = normalize_lindo_core_cargo_lock(
            '[[package]]\nname = "lindo-core"\nversion = "1.2.3"\n[[package]]\nname = "other"\nversion = "4.5.6"\n'
        )
        self.assertIn('version = "<VERSION_IGNORED>"', lock_norm)
        self.assertIn('version = "4.5.6"', lock_norm)


if __name__ == "__main__":
    unittest.main()
