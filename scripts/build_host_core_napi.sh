#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
export PATH="$HOME/.cargo/bin:$PATH"

NODE_BIN="${1:-node}"
if [ ! -x "$NODE_BIN" ]; then
  NODE_BIN="$(command -v "$NODE_BIN" 2>/dev/null || true)"
fi
if [ -z "$NODE_BIN" ] || [ ! -x "$NODE_BIN" ]; then
  echo "ERROR: node binary not found: ${1:-node}" >&2
  exit 1
fi

HOST_OS="$(uname -s)"
NODE_ARCH="$("$NODE_BIN" -p "process.arch")"

CXX_ARCH_FLAG=""
LIB_EXT=""
case "$HOST_OS:$NODE_ARCH" in
  Darwin:x64)
    RUST_TARGET="x86_64-apple-darwin"
    CXX_ARCH_FLAG="-arch x86_64"
    LIB_EXT="dylib"
    ;;
  Darwin:arm64)
    RUST_TARGET="aarch64-apple-darwin"
    CXX_ARCH_FLAG="-arch arm64"
    LIB_EXT="dylib"
    ;;
  Linux:x64)
    RUST_TARGET="x86_64-unknown-linux-gnu"
    LIB_EXT="so"
    ;;
  Linux:arm64)
    RUST_TARGET="aarch64-unknown-linux-gnu"
    LIB_EXT="so"
    ;;
  *)
    echo "ERROR: unsupported host/node arch combination: $HOST_OS/$NODE_ARCH" >&2
    exit 1
    ;;
esac

if ! rustup target list --installed | grep -qx "$RUST_TARGET"; then
  rustup target add "$RUST_TARGET"
fi

NODE_PREFIX="$(cd "$(dirname "$NODE_BIN")/.." && pwd)"
NODE_INC_DIR=""
for candidate in \
  "$NODE_PREFIX/include/node" \
  "/Applications/DevEco-Studio.app/Contents/tools/node/include/node" \
  "/usr/include/node" \
  "/usr/local/include/node" \
  "/opt/homebrew/include/node" \
  "$HOME"/.cache/node-gyp/*/include/node
do
  if [ -f "$candidate/node_api.h" ]; then
    NODE_INC_DIR="$candidate"
    break
  fi
done

if [ -z "$NODE_INC_DIR" ]; then
  echo "ERROR: could not locate node_api.h for $NODE_BIN" >&2
  exit 1
fi

cargo build \
  --manifest-path "$ROOT_DIR/crates/lindo-core/Cargo.toml" \
  --locked \
  --lib \
  --target "$RUST_TARGET"

RUST_LIB_DIR="$ROOT_DIR/crates/lindo-core/target/$RUST_TARGET/debug"
RUST_CORE_LIB="$RUST_LIB_DIR/liblindo_core.$LIB_EXT"
if [ ! -f "$RUST_CORE_LIB" ]; then
  echo "ERROR: missing built library $RUST_CORE_LIB" >&2
  exit 1
fi

OUT_DIR="$ROOT_DIR/crates/lindo-core/target/host-napi"
mkdir -p "$OUT_DIR"
OUT_NODE="$OUT_DIR/lindo_core_host.node"

if [ "$HOST_OS" = "Darwin" ]; then
  clang++ -std=c++17 -O2 -shared -fPIC \
    $CXX_ARCH_FLAG \
    -I"$NODE_INC_DIR" \
    -I"$ROOT_DIR/crates/lindo-core/include" \
    "$ROOT_DIR/scripts/host_lindo_core_napi.cpp" \
    "$RUST_CORE_LIB" \
    -Wl,-rpath,"@loader_path/../$RUST_TARGET/debug" \
    -undefined dynamic_lookup \
    -o "$OUT_NODE"
else
  clang++ -std=c++17 -O2 -shared -fPIC \
    -I"$NODE_INC_DIR" \
    -I"$ROOT_DIR/crates/lindo-core/include" \
    "$ROOT_DIR/scripts/host_lindo_core_napi.cpp" \
    "$RUST_CORE_LIB" \
    -Wl,-rpath,"\$ORIGIN/../$RUST_TARGET/debug" \
    -o "$OUT_NODE"
fi

echo "Built host N-API addon: $OUT_NODE ($RUST_TARGET)"
