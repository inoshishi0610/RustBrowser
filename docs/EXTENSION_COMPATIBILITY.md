# Extension compatibility / boundaries

RustBrowser is a native SwiftUI browser shell with a Rust browser-core prototype. Its iOS renderer is `WKWebView`, not Chromium.

## Working in this source tree
- Address navigation and search routing.
- Independent WKWebView instances per tab, back/forward/reload, create/select/close tabs.
- Bookmarks, browsing history, share sheet, clear browsing history and website data.
- Private tabs use a nonpersistent WebKit data store, are not saved/restored, do not enter history, and do not execute extensions.
- Folder import for basic Manifest V3 extensions; extensions import disabled.
- Basic content-script JavaScript and CSS injection into named isolated WebKit content worlds, with URL guards for declared host/path matches and main-frame-only execution.
- Limited `chrome.storage.local` bridge for `get`, `set`, `remove`, `clear` (promise/callback style, JSON values).
- Content-world compatibility shim for a subset of `chrome.runtime`: `id`, `getURL`, `sendMessage`, and `onMessage` listeners. Messaging is only local to that content-script world; there is no background endpoint.
- Limited `chrome.tabs`: `query`, `get`, and `sendMessage`, exposed as a synthetic single tab (id 1), not the real browser tab collection.
- `chrome.permissions.contains` checks permissions granted at enable time. `request` and `remove` are stubbed to return false; permissions are granted together when the user enables the extension.
- Extension permission and host-permission declarations are parsed and shown in the extension list/enable confirmation.
- Local extension enable/disable/remove and basic popup HTML opening.

## Not supported
- Chrome/Chromium renderer or full extension runtime.
- Background/service worker lifecycle and background messaging; import rejects extensions that declare a service worker.
- Full `chrome.runtime`/`chrome.tabs` semantics, cross-extension/background messaging, `chrome.scripting`, `webRequest`, `declarativeNetRequest`, downloads, notifications, context menus, full storage events/quotas/access controls, extension API popup bridge, per-origin permission grants, ZIP/CRX import in the iOS UI, CRX signature verification, extension updates.
- Rust core is not connected to the iOS shell through FFI.

## Security caveats
- Extensions execute third-party code in isolated WebKit worlds. Permission grants are not granular: enabling grants all declared API and host permissions at once. `permissions.request/remove` are placeholders. Imported extensions are disabled by default. Enable only extensions you trust.
- Content scripts are currently main-frame only; declared `all_frames` is not implemented.
- Popup pages open in a separate WKWebView and do not receive Chrome API compatibility.
- The app is a prototype; do not treat private browsing as anonymity or use it for sensitive threat models.

## Build validation
The authoring environment lacks Xcode and Rust toolchains. Swift frontend parsing and plist/project lint are local checks only. GitHub Actions is configured to run the real Rust and iOS Simulator builds after upload/push; CI status is required before treating the source as buildable.
