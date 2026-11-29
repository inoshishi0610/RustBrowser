# Integrating the Rust core into the iOS app (FFI)

The pure-Swift path works today. This document describes how to link the Rust static library when you want the iOS app to call the Rust core at runtime.

## 1. Build the static library for iOS

On a Mac with the iOS SDK installed:

```sh
# Install the iOS targets (once)
rustup target add aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios

# Build for device
cargo build -p rust-browser-core --release --target aarch64-apple-ios

# Build for simulator (Apple Silicon)
cargo build -p rust-browser-core --release --target aarch64-apple-ios-sim
```

The libraries appear under:

```
target/aarch64-apple-ios/release/librust_browser_core.a
target/aarch64-apple-ios-sim/release/librust_browser_core.a
```

You can combine them into an XCFramework if desired.

## 2. Header

A ready-to-use header lives at:

```
rust-core/include/rust_browser.h
```

Copy it into the Xcode project (or add the `include` directory to Header Search Paths).

## 3. Xcode project settings

1. Add the `.a` file(s) to the target (or create an XCFramework and embed it).
2. **Library Search Paths** – point at the directory containing the `.a`.
3. **Header Search Paths** – point at `rust-core/include`.
4. **Other Linker Flags** – usually `-lrust_browser_core` is enough; also add `-lc++` if the linker complains about C++ symbols from dependencies.
5. Ensure the architectures match (device vs simulator).

## 4. Minimal Swift bridge example

```swift
import Foundation

enum RustBrowser {
  static func normalizeAddress(_ input: String) -> String? {
    input.withCString { cstr in
      guard let result = rb_normalize_address(cstr) else { return nil }
      defer { rb_string_free(result) }
      return String(cString: result)
    }
  }

  static func listExtensions(dir: String = "extensions") -> String? {
    dir.withCString { cstr in
      guard let result = rb_list_extensions(cstr) else { return nil }
      defer { rb_string_free(result) }
      return String(cString: result)
    }
  }
}
```

Declare the C functions in a bridging header or a small `.h` that you import via a module map.

## 5. Notes

- The current iOS UI does **not** call these functions yet; it implements the same logic in pure Swift for simplicity and to avoid a native build dependency during early development.
- When you switch to the FFI path, keep the pure-Swift fallback for Simulator-only CI if you do not want to cross-compile Rust in every pipeline.
- All returned strings must be freed with `rb_string_free`.
- The FFI is intentionally small; extend `rust-core/src/ffi.rs` as needed and regenerate / update the header.

## 6. cbindgen (optional)

If you prefer auto-generated headers:

```toml
# cbindgen.toml
language = "C"
include_guard = "RUST_BROWSER_H"
```

```sh
cbindgen --config cbindgen.toml --crate rust-browser-core --output rust-core/include/rust_browser.h
```
