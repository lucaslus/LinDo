#!/usr/bin/env python3
"""
Compute an exact SHA-256 content fingerprint for prebuilt Android `liblindo_ech.so` caching.

Why this exists:
- Every formal/beta release bumps `version = "..."` in `crates/lindo-core/Cargo.toml` (and its
  matching `lindo-core` package entry in `Cargo.lock`).
- On Android, `network_memory::build_id()` reads the runtime `app_version` passed by Kotlin via
  `nativeStartCore(...)` rather than `CARGO_PKG_VERSION`.
- Stripping ONLY the `lindo-core` package's own `version = "..."` line allows CI to reuse the
  exact compiled `liblindo_ech.so` when Rust sources, embedded JS assets, dependencies, build
  profiles, build scripts, rustc version, and Android NDK version are 100% unchanged — while ANY
  change to Rust code, embedded assets, Cargo dependencies/features/profiles, `native-ech`, build
  scripts, rustc, or NDK immediately produces a new hash and triggers a full NDK rebuild.
"""

from __future__ import annotations

import argparse
import hashlib
import os
import re
from pathlib import Path


_PACKAGE_HEADER_RE = re.compile(r"^\s*\[([^\]]+)\]\s*$")
_VERSION_LINE_RE = re.compile(r'^(\s*version\s*=\s*)"[^"]*"(\s*(?:#.*)?)$')


def normalize_lindo_core_cargo_toml(content: str) -> str:
    """Strip only the `[package]` `version = "..."` value; preserve dependencies, profiles, features."""
    out: list[str] = []
    in_package = False
    replaced = False
    for line in content.splitlines(keepends=True):
        m = _PACKAGE_HEADER_RE.match(line)
        if m:
            in_package = m.group(1).strip() == "package"
            out.append(line)
            continue
        if in_package and not replaced:
            vm = _VERSION_LINE_RE.match(line)
            if vm:
                out.append(f'{vm.group(1)}"<VERSION_IGNORED>"\n')
                replaced = True
                continue
        out.append(line)
    return "".join(out)


def normalize_lindo_core_cargo_lock(content: str) -> str:
    """Strip only the `version = "..."` line for `name = "lindo-core"` in Cargo.lock."""
    out: list[str] = []
    in_pkg = False
    is_lindo_core = False
    for line in content.splitlines(keepends=True):
        stripped = line.strip()
        if stripped == "[[package]]":
            in_pkg = True
            is_lindo_core = False
            out.append(line)
            continue
        if in_pkg and stripped == 'name = "lindo-core"':
            is_lindo_core = True
            out.append(line)
            continue
        if in_pkg and is_lindo_core:
            vm = _VERSION_LINE_RE.match(line)
            if vm:
                out.append(f'{vm.group(1)}"<VERSION_IGNORED>"\n')
                is_lindo_core = False
                continue
        out.append(line)
    return "".join(out)


def _iter_sorted_files(directory: Path) -> list[Path]:
    if not directory.is_dir():
        return []
    result: list[Path] = []
    for root, dirs, files in os.walk(directory):
        dirs[:] = sorted(d for d in dirs if d not in ("target", ".git", "__pycache__"))
        for fname in sorted(files):
            if fname == ".DS_Store":
                continue
            result.append(Path(root) / fname)
    return sorted(result)


def compute_android_ech_fingerprint(
    repo_root: Path,
    *,
    abi: str = "arm64-v8a",
    rustc_version: str = "",
    ndk_version: str = "",
) -> str:
    h = hashlib.sha256()
    h.update(b"lindo-android-ech-fingerprint-v1\n")
    h.update(f"abi={abi}\n".encode("utf-8"))
    h.update(f"rustc={rustc_version.strip()}\n".encode("utf-8"))
    h.update(f"ndk={ndk_version.strip()}\n".encode("utf-8"))

    def add_bytes(rel: str, data: bytes) -> None:
        h.update(f"FILE:{rel}:{len(data)}\n".encode("utf-8"))
        h.update(data)
        h.update(b"\n")

    def add_file(path: Path, transform=None) -> None:
        if not path.is_file():
            return
        rel = path.relative_to(repo_root).as_posix()
        raw = path.read_bytes()
        if transform is not None:
            raw = transform(raw.decode("utf-8")).encode("utf-8")
        add_bytes(rel, raw)

    # 1. Normalized Cargo manifests/lockfiles for lindo-core
    add_file(repo_root / "crates/lindo-core/Cargo.toml", normalize_lindo_core_cargo_toml)
    add_file(repo_root / "crates/lindo-core/Cargo.lock", normalize_lindo_core_cargo_lock)
    add_file(repo_root / "crates/lindo-core/build.rs")

    # 2. All Rust sources & compile-time embedded assets (`include_str!`) in crates/lindo-core
    for subdir in ("crates/lindo-core/src", "crates/lindo-core/assets"):
        for fpath in _iter_sorted_files(repo_root / subdir):
            add_file(fpath)

    # 3. All sources & manifests in native-ech (workspace/path dependency of lindo-core)
    add_file(repo_root / "native-ech/Cargo.toml")
    add_file(repo_root / "native-ech/Cargo.lock")
    add_file(repo_root / "native-ech/build.rs")
    for fpath in _iter_sorted_files(repo_root / "native-ech/src"):
        add_file(fpath)

    # 4. Build script controlling linker flags, strip flags, and symbol verification
    add_file(repo_root / "scripts/build_android_ech.sh")

    return h.hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser(description="Compute Android liblindo_ech.so content fingerprint.")
    parser.add_argument("--abi", default="arm64-v8a")
    parser.add_argument("--rustc-version", default="")
    parser.add_argument("--ndk-version", default="")
    parser.add_argument("--github-output", default=os.environ.get("GITHUB_OUTPUT", ""))
    args = parser.parse_args()

    repo_root = Path(__file__).resolve().parent.parent
    digest = compute_android_ech_fingerprint(
        repo_root,
        abi=args.abi,
        rustc_version=args.rustc_version,
        ndk_version=args.ndk_version,
    )
    print(digest)
    if args.github_output:
        with open(args.github_output, "a", encoding="utf-8") as fh:
            fh.write(f"hash={digest}\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
