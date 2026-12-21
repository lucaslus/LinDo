#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OHOS_NDK="${OHOS_NDK_HOME:-/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/native}"

if [ ! -d "$OHOS_NDK/llvm/bin" ]; then
  echo "ERROR: OpenHarmony NDK not found at $OHOS_NDK" >&2
  exit 1
fi

ARCH_MODE="arm64-v8a"
if [ "${1:-}" = "--arch" ] && [ -n "${2:-}" ]; then
  ARCH_MODE="$2"
elif [ "${1:-}" = "--all" ]; then
  ARCH_MODE="all"
elif [ -n "${1:-}" ]; then
  ARCH_MODE="$1"
fi

TOOLCHAIN_BIN="$OHOS_NDK/llvm/bin"
CMAKE_BIN="$OHOS_NDK/build-tools/cmake/bin"

export PATH="$CMAKE_BIN:$TOOLCHAIN_BIN:$PATH"
export CMAKE_GENERATOR="Ninja"
export BORING_BSSL_RUST_CPPLIB="c++_shared"
export OHOS_STL="c++_shared"

build_one_arch() {
  local ohos_arch="$1"
  local rust_target=""
  local clang_prefix=""
  local target_upper=""
  local target_under=""
  local clang_triple=""

  case "$ohos_arch" in
    arm64-v8a)
      rust_target="aarch64-unknown-linux-ohos"
      clang_prefix="aarch64-unknown-linux-ohos"
      target_upper="AARCH64_UNKNOWN_LINUX_OHOS"
      target_under="aarch64_unknown_linux_ohos"
      clang_triple="aarch64-linux-ohos"
      ;;
    x86_64)
      rust_target="x86_64-unknown-linux-ohos"
      clang_prefix="x86_64-unknown-linux-ohos"
      target_upper="X86_64_UNKNOWN_LINUX_OHOS"
      target_under="x86_64_unknown_linux_ohos"
      clang_triple="x86_64-linux-ohos"
      ;;
    *)
      echo "ERROR: Unsupported arch '$ohos_arch' (expected arm64-v8a, x86_64, or all)" >&2
      exit 1
      ;;
  esac

  if command -v rustup >/dev/null 2>&1; then
    if ! rustup target list --installed | grep -qx "$rust_target"; then
      echo "Installing Rust target: $rust_target"
      rustup target add "$rust_target"
    fi
  fi

  (
    export "CC_${target_under}=$TOOLCHAIN_BIN/${clang_prefix}-clang"
    export "CXX_${target_under}=$TOOLCHAIN_BIN/${clang_prefix}-clang++"
    export "AR_${target_under}=$TOOLCHAIN_BIN/llvm-ar"
    export "RANLIB_${target_under}=$TOOLCHAIN_BIN/llvm-ranlib"
    export "CARGO_TARGET_${target_upper}_LINKER=$TOOLCHAIN_BIN/${clang_prefix}-clang"
    export "CARGO_TARGET_${target_upper}_AR=$TOOLCHAIN_BIN/llvm-ar"
    export "CARGO_TARGET_${target_upper}_RUSTFLAGS=-C link-arg=-Wl,-soname,liblindo_ech.so"
    export "CMAKE_ASM_COMPILER=$TOOLCHAIN_BIN/${clang_prefix}-clang"
    export "BINDGEN_EXTRA_CLANG_ARGS_${target_under}=--target=${clang_triple} --sysroot=$OHOS_NDK/sysroot -D__MUSL__"
    export "CMAKE_TOOLCHAIN_FILE_${target_under}=$OHOS_NDK/build/cmake/ohos.toolchain.cmake"
    export OHOS_ARCH="$ohos_arch"

    echo "=== Building unified lindo-core for ${rust_target} (${ohos_arch}) using OHOS NDK: $OHOS_NDK ==="
    cargo build --manifest-path "$ROOT_DIR/crates/lindo-core/Cargo.toml" --locked --release --target "$rust_target"
  )

  local out_dir="$ROOT_DIR/harmony-app/entry/libs/${ohos_arch}"
  mkdir -p "$out_dir"
  cp "$ROOT_DIR/crates/lindo-core/target/${rust_target}/release/liblindo_core.so" "$out_dir/liblindo_ech.so"
  "$TOOLCHAIN_BIN/llvm-strip" --strip-unneeded "$out_dir/liblindo_ech.so" || true

  echo "=== Exported C-ABI symbols (${ohos_arch}) ==="
  "$TOOLCHAIN_BIN/llvm-nm" -D "$out_dir/liblindo_ech.so" | grep "lindo_ech_"
  "$TOOLCHAIN_BIN/llvm-nm" -D "$out_dir/liblindo_ech.so" | grep "lindo_core_"
  ls -lh "$out_dir/liblindo_ech.so"
}

case "$ARCH_MODE" in
  all)
    build_one_arch "arm64-v8a"
    build_one_arch "x86_64"
    ;;
  arm64-v8a|x86_64)
    build_one_arch "$ARCH_MODE"
    ;;
  *)
    echo "Usage: $0 [--arch arm64-v8a|x86_64|all]" >&2
    exit 1
    ;;
esac
