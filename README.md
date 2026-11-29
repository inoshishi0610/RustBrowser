# RustBrowser

RustBrowser is an iOS browser shell built with **SwiftUI + WebKit**, paired with a **Rust core/CLI** for extension management and shared logic.

It is **not Chromium** and does **not** claim full Chrome-extension compatibility. This package is structured for GitHub CI and local development; a real Xcode build + device/simulator test is still required before any release.

## Push to GitHub (no Mac required)

This repo is designed so **GitHub Actions builds everything** (Rust tests + iOS Simulator app with the real Rust static library).

```sh
# On any machine with git
cd RustBrowser-Full
git init
git add .
git commit -m "RustBrowser: iOS shell + Rust core + FFI"
git branch -M main
git remote add origin https://github.com/<your-user>/<your-repo>.git
git push -u origin main
```

Then open the **Actions** tab on GitHub. The workflow:

1. Runs `cargo test` / `clippy` on Ubuntu
2. On `macos-15`: builds `librust_browser_core.a` for iOS Simulator
3. Links it into the Xcode project and runs `xcodebuild`

If the iOS job is green, the Simulator build with real Rust FFI succeeded.

## What works today

### iOS browser
- HTTP/HTTPS navigation + Google search fallback
- Independent WebKit view & history per tab
- Tab create / switch / close (at least one tab always remains)
- Back, forward, reload, bookmark toggle
- Bookmarks and browsing history (delete / clear)
- Share current URL
- **Private tabs** – non-persistent WebKit data store, excluded from saved tabs/history, extensions disabled
- Clear history + persistent website data
- Folder import of basic **Manifest V3** extensions (disabled by default, enabled only after explicit confirmation)
- Main-frame content scripts (JS + CSS) in per-extension isolated `WKContentWorld`s with match / exclude guards
- Limited per-extension `chrome.storage.local` (get / set / remove / clear)
- Partial `chrome.runtime` shim (`id`, `getURL`, local-world `sendMessage` / `onMessage`)
- Partial `chrome.tabs` shim (`query`, `get`, `sendMessage`) using a synthetic current tab (id = 1)
- `chrome.permissions.contains` checks grants made at enable time; `request` / `remove` return false
- Basic extension popup HTML (no Chrome APIs inside the popup)

### Rust core / CLI
- Manifest V3 parsing with path safety checks
- ZIP + CRX3 payload extraction (CRX2 rejected, signatures **not** verified)
- Extension install / list / enable / disable / remove
- Content-script matching (including `exclude_matches`)
- Simple JSON storage helpers
- **C FFI surface** (`ffi` module) for future iOS bridging

## Not supported / known limits
- Chromium renderer or full Chrome Extension runtime
- Service-worker / background lifecycle (extensions declaring a service worker are rejected on import)
- Cross-context messaging, full `chrome.runtime` / `chrome.tabs`, `chrome.scripting`, `webRequest`, `declarativeNetRequest`, downloads, notifications, context menus
- Full storage API / events / quotas
- Popup API bridge
- Granular per-site permission prompts
- iOS app does **not** yet call the Rust core via FFI at runtime (the FFI is prepared; the pure-Swift path is used today)
- CRX signature verification

## Build Rust

```sh
# From repository root
cargo fmt --all
cargo test --workspace
cargo build --release -p rust-browser-core
cargo clippy --workspace --all-targets
```

CLI usage:

```sh
rustbrowser-cli install ./extension.zip ./extensions
rustbrowser-cli list ./extensions
rustbrowser-cli disable "Extension Name" ./extensions
rustbrowser-cli enable "Extension Name" ./extensions
rustbrowser-cli remove "Extension Name" ./extensions
```

Default directory is `./extensions` when omitted.

## Build iOS

Open `ios/RustBrowser.xcodeproj` in Xcode on macOS. Select scheme **RustBrowser** and a Simulator (or a signed device).

Simulator CI command:

```sh
xcodebuild \
  -project ios/RustBrowser.xcodeproj \
  -scheme RustBrowser \
  -sdk iphonesimulator \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO \
  build
```

For a physical iPhone, set a valid signing team and bundle identifier in Xcode.

## FFI (future bridge)

The crate exposes a small C API in `rust-core/src/ffi.rs`:

| Function | Purpose |
|----------|---------|
| `rb_normalize_address` | URL / search normalization |
| `rb_open_tab` | Create a tab (returns id) |
| `rb_list_extensions` | JSON list of installed extensions |
| `rb_install_extension` | Install ZIP/CRX3 |
| `rb_set_extension_enabled` | Enable / disable |
| `rb_string_free` | Free returned C strings |

Build the static library (`crate-type` already includes `staticlib`) and generate a header (e.g. with `cbindgen`) when you are ready to wire it into the iOS target.

## Extension & FFI docs

- [`docs/EXTENSION_API_MATRIX.md`](docs/EXTENSION_API_MATRIX.md)
- [`docs/EXTENSION_COMPATIBILITY.md`](docs/EXTENSION_COMPATIBILITY.md)
- [`docs/FFI_INTEGRATION.md`](docs/FFI_INTEGRATION.md) — how to link the Rust static library into Xcode
- Sample extension: [`docs/sample-extension/`](docs/sample-extension/)
- C header: [`rust-core/include/rust_browser.h`](rust-core/include/rust_browser.h)

Only install extensions you trust. Imported extensions start disabled; private tabs never run them.

## Project layout

```
RustBrowser-Full/
├── Cargo.toml                 # workspace
├── rust-core/                 # library + CLI
│   └── src/
│       ├── browser.rs
│       ├── tabs.rs
│       ├── storage/
│       ├── extensions/
│       ├── ffi.rs             # C ABI
│       └── main.rs            # CLI
├── ios/                       # SwiftUI app
│   ├── BrowserShell.swift
│   ├── BrowserWebView.swift
│   ├── RustBrowserApp.swift
│   └── RustBrowser.xcodeproj
└── docs/
```

## License

See [LICENSE](LICENSE).
# RustBrowser
