#!/usr/bin/env bash
# Build rust-browser-core static libraries for iOS device + simulator
# and assemble a thin XCFramework-like layout under ios/Vendor/RustCore.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/ios/Vendor/RustCore"
HEADER_SRC="$ROOT/rust-core/include/rust_browser.h"

echo "==> Installing iOS Rust targets (if needed)"
rustup target add aarch64-apple-ios aarch64-apple-ios-sim 2>/dev/null || true
# x86_64 sim still useful on Intel runners
rustup target add x86_64-apple-ios 2>/dev/null || true

echo "==> Building for aarch64-apple-ios (device)"
cargo build -p rust-browser-core --release --target aarch64-apple-ios --manifest-path "$ROOT/Cargo.toml"

echo "==> Building for aarch64-apple-ios-sim"
cargo build -p rust-browser-core --release --target aarch64-apple-ios-sim --manifest-path "$ROOT/Cargo.toml"

# Optional Intel simulator
if rustup target list --installed | grep -q x86_64-apple-ios; then
  echo "==> Building for x86_64-apple-ios"
  cargo build -p rust-browser-core --release --target x86_64-apple-ios --manifest-path "$ROOT/Cargo.toml" || true
fi

echo "==> Assembling Vendor tree at $OUT"
rm -rf "$OUT"
mkdir -p "$OUT/include" \
         "$OUT/lib/ios-arm64" \
         "$OUT/lib/ios-arm64-sim"

cp "$HEADER_SRC" "$OUT/include/rust_browser.h"
cp "$ROOT/target/aarch64-apple-ios/release/librust_browser_core.a" \
   "$OUT/lib/ios-arm64/librust_browser_core.a"
cp "$ROOT/target/aarch64-apple-ios-sim/release/librust_browser_core.a" \
   "$OUT/lib/ios-arm64-sim/librust_browser_core.a"

# Prefer arm64-sim; if x86_64 was built, create a universal sim lib
if [[ -f "$ROOT/target/x86_64-apple-ios/release/librust_browser_core.a" ]]; then
  echo "==> Creating universal simulator library"
  lipo -create \
    "$ROOT/target/aarch64-apple-ios-sim/release/librust_browser_core.a" \
    "$ROOT/target/x86_64-apple-ios/release/librust_browser_core.a" \
    -output "$OUT/lib/ios-arm64-sim/librust_browser_core.a"
fi

# Convenience copy used by the Xcode project (simulator default for CI)
mkdir -p "$OUT/lib"
cp "$OUT/lib/ios-arm64-sim/librust_browser_core.a" "$OUT/lib/librust_browser_core.a"

echo "==> Done. Vendor layout:"
find "$OUT" -type f | sort
