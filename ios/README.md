# iOS app source

This is a native SwiftUI shell with an Xcode project (`RustBrowser.xcodeproj`) and a shared scheme (`RustBrowser`). Deployment target is iOS 16.

Implemented in this prototype: web navigation/search, per-tab WKWebView instances, back/forward/reload, tab creation/closing/switching, private tabs using nonpersistent WebKit data stores, bookmarks, history, share sheet, clear browsing data, folder-based Manifest V3 extension import, enable/disable/remove, content-script/CSS injection in named WebKit content worlds, and a limited per-extension `chrome.storage.local` bridge.

Limitations: this is not Chromium; there is no complete Chrome extension runtime, no service-worker lifecycle, no full `chrome.runtime`/`chrome.tabs`/`chrome.scripting` APIs, no permission prompt system, no ZIP/CRX importer in the iOS shell, and popup pages do not have a complete extension API bridge. Private tabs intentionally do not run extensions. Use trusted extensions only.

Build from macOS:

```sh
xcodebuild -project RustBrowser.xcodeproj -scheme RustBrowser -sdk iphonesimulator -configuration Debug -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```
