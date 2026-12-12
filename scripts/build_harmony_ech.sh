#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OHOS_NDK="${OHOS_NDK_HOME:-/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/native}"

if [ ! -d "$OHOS_NDK/llvm/bin" ]; then
  echo "ERROR: OpenHarmony NDK not found at $OHOS_NDK" >&2
  exit 1
fi

TOOLCHAIN_BIN="$OHOS_NDK/llvm/bin"
CMAKE_BIN="$OHOS_NDK/build-tools/cmake/bin"

export PATH="$CMAKE_BIN:$TOOLCHAIN_BIN:$PATH"
export CMAKE_GENERATOR="Ninja"
export BORING_BSSL_RUST_CPPLIB="c++_shared"

export CC_aarch64_unknown_linux_ohos="$TOOLCHAIN_BIN/aarch64-unknown-linux-ohos-clang"
export CXX_aarch64_unknown_linux_ohos="$TOOLCHAIN_BIN/aarch64-unknown-linux-ohos-clang++"
export AR_aarch64_unknown_linux_ohos="$TOOLCHAIN_BIN/llvm-ar"
export RANLIB_aarch64_unknown_linux_ohos="$TOOLCHAIN_BIN/llvm-ranlib"
export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_OHOS_LINKER="$TOOLCHAIN_BIN/aarch64-unknown-linux-ohos-clang"
export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_OHOS_AR="$TOOLCHAIN_BIN/llvm-ar"
export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_OHOS_RUSTFLAGS="-C link-arg=-Wl,-soname,liblindo_ech.so"
export CMAKE_ASM_COMPILER="$TOOLCHAIN_BIN/aarch64-unknown-linux-ohos-clang"
export BINDGEN_EXTRA_CLANG_ARGS_aarch64_unknown_linux_ohos="--target=aarch64-linux-ohos --sysroot=$OHOS_NDK/sysroot -D__MUSL__"

# boring-sys2 uses cmake-rs which reads CMAKE_SYSTEM_NAME / CMAKE_TOOLCHAIN_FILE
export CMAKE_TOOLCHAIN_FILE_aarch64_unknown_linux_ohos="$OHOS_NDK/build/cmake/ohos.toolchain.cmake"
export OHOS_ARCH="arm64-v8a"
export OHOS_STL="c++_shared"

if command -v rustup >/dev/null 2>&1; then
  rustup target add aarch64-unknown-linux-ohos >/dev/null 2>&1 || true
fi

echo "Building native-ech for aarch64-unknown-linux-ohos using OHOS NDK: $OHOS_NDK"
cargo build --manifest-path "$ROOT_DIR/native-ech/Cargo.toml" --release --target aarch64-unknown-linux-ohos

OUT_DIR="$ROOT_DIR/harmony-app/entry/libs/arm64-v8a"
mkdir -p "$OUT_DIR"
cp "$ROOT_DIR/native-ech/target/aarch64-unknown-linux-ohos/release/liblindo_ech.so" "$OUT_DIR/liblindo_ech.so"
"$TOOLCHAIN_BIN/llvm-strip" --strip-unneeded "$OUT_DIR/liblindo_ech.so" || true

echo "=== Exported C-ABI symbols ==="
"$TOOLCHAIN_BIN/llvm-nm" -D "$OUT_DIR/liblindo_ech.so" | grep "lindo_ech_"
ls -lh "$OUT_DIR/liblindo_ech.so"
