# MV3 compatibility matrix — current build

RustBrowser is a WKWebView-based browser prototype, **not Chromium**. It only executes a narrow subset of extension behavior. Do not install untrusted extensions.

| Feature | Rust core | iOS app |
|---|---|---|
| Manifest V3 parsing | implemented for supported metadata | folder import parses basic fields |
| ZIP extraction | Rust CLI supports ZIP/CRX3 payload extraction (no signature verification) | ZIP/CRX import not available |
| Content-script matching | basic HTTP/HTTPS host and wildcard path matching | injected JavaScript guards match URL at execution time; supported match patterns are limited |
| Content scripts / CSS | injection plan | inject JS/CSS in named isolated WKContentWorld; main frame only |
| Extension enable/disable | registry and persisted CLI state | local toggle; imported extensions default disabled |
| Extension resource safety | archive traversal checks | resource path and symlink checks for referenced JS/CSS/popup files |
| `chrome.storage.local` | JSON key-value storage | limited get/set/remove/clear promise/callback bridge, per extension name |
| `chrome.permissions` | model only | `contains` checks grants made on enable; `request`/`remove` are placeholders returning false |
| `chrome.runtime` | not implemented | content-world `id`, `getURL`, local-world `sendMessage`/`onMessage` only; no background messaging |
| `chrome.tabs` | tab model only | limited `query`, `get`, `sendMessage`; synthetic current tab id 1 |
| `chrome.scripting` | injection-plan helper | no runtime API |
| Popup | manifest path | opens local popup HTML, without extension API bridge |
| Background service worker | manifest metadata | import is rejected if service_worker is declared |
| Host permission approval | model only | permissions and host patterns are displayed; enabling grants all together, not per-site |
| `webRequest` / `declarativeNetRequest` | not implemented | not implemented |
| downloads / notifications / context menus | not implemented | not implemented |
| Extension updates / signature verification | not implemented | not implemented |

Content-script messaging is local to the same isolated content-script context; no service-worker/background endpoint exists. Popup pages still have no Chrome API shim. Private tabs use nonpersistent WebKit stores, are not written to the saved tab list/history, and run no extensions. The renderer is WebKit and the Rust core is not yet bridged into the iOS app. The project must still be compiled and exercised on Xcode/iPhone before release.
