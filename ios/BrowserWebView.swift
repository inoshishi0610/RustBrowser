import SwiftUI
import WebKit

struct WebExtension: Identifiable, Codable, Hashable {
  var id: String { name }
  var name: String
  var version: String
  var rootPath: String
  var popup: String?
  var enabled: Bool
  var contentScripts: [ContentScript]
  var permissions: [String]
  var hostPermissions: [String]
  var grantedPermissions: [String]
  struct ContentScript: Codable, Hashable {
    var matches: [String]
    var excludeMatches: [String]
    var js: [String]
    var css: [String]
    var runAt: String?
    enum CodingKeys: String, CodingKey {
      case matches
      case excludeMatches = "exclude_matches"
      case js, css
      case runAt = "run_at"
    }
    init(
      matches: [String] = [], excludeMatches: [String] = [], js: [String] = [], css: [String] = [],
      runAt: String? = "document_idle"
    ) {
      self.matches = matches
      self.excludeMatches = excludeMatches
      self.js = js
      self.css = css
      self.runAt = runAt
    }
    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      matches = try c.decodeIfPresent([String].self, forKey: .matches) ?? []
      excludeMatches = try c.decodeIfPresent([String].self, forKey: .excludeMatches) ?? []
      js = try c.decodeIfPresent([String].self, forKey: .js) ?? []
      css = try c.decodeIfPresent([String].self, forKey: .css) ?? []
      runAt = try c.decodeIfPresent(String.self, forKey: .runAt) ?? "document_idle"
    }
  }
  init(name: String, version: String, rootPath: String, popup: String?, enabled: Bool,
       contentScripts: [ContentScript], permissions: [String] = [], hostPermissions: [String] = [],
       grantedPermissions: [String] = []) {
    self.name = name; self.version = version; self.rootPath = rootPath; self.popup = popup
    self.enabled = enabled; self.contentScripts = contentScripts; self.permissions = permissions
    self.hostPermissions = hostPermissions; self.grantedPermissions = grantedPermissions
  }
  enum ExtensionKeys: String, CodingKey { case name, version, rootPath, popup, enabled, contentScripts, permissions, hostPermissions, grantedPermissions }
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: ExtensionKeys.self)
    name = try c.decode(String.self, forKey: .name); version = try c.decode(String.self, forKey: .version)
    rootPath = try c.decode(String.self, forKey: .rootPath); popup = try c.decodeIfPresent(String.self, forKey: .popup)
    enabled = try c.decode(Bool.self, forKey: .enabled); contentScripts = try c.decode([ContentScript].self, forKey: .contentScripts)
    permissions = try c.decodeIfPresent([String].self, forKey: .permissions) ?? []
    hostPermissions = try c.decodeIfPresent([String].self, forKey: .hostPermissions) ?? []
    grantedPermissions = try c.decodeIfPresent([String].self, forKey: .grantedPermissions) ?? []
  }
}

final class BrowserController: ObservableObject {
  weak var webView: WKWebView?
  func goBack() { if webView?.canGoBack == true { webView?.goBack() } }
  func goForward() { if webView?.canGoForward == true { webView?.goForward() } }
  func reload() { webView?.reload() }
  func load(_ address: String) {
    guard let url = URL(string: address) else { return }
    webView?.load(URLRequest(url: url))
  }
}

struct BrowserWebView: UIViewRepresentable {
  let address: String
  let privateMode: Bool
  let controller: BrowserController
  let extensions: [WebExtension]
  let onNavigation: ((String, String) -> Void)?
  var onLoadingChange: ((Bool) -> Void)? = nil

  func makeUIView(context: Context) -> WKWebView {
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = privateMode ? .nonPersistent() : .default()
    let contentController = WKUserContentController()
    installContentScripts(into: contentController, for: address)
    configuration.userContentController = contentController
    let webView = WKWebView(frame: .zero, configuration: configuration)
    webView.navigationDelegate = context.coordinator
    webView.allowsBackForwardNavigationGestures = true
    context.coordinator.webView = webView
    context.coordinator.onLoadingChange = onLoadingChange
    controller.webView = webView
    return webView
  }
  func updateUIView(_ webView: WKWebView, context: Context) {
    context.coordinator.onLoadingChange = onLoadingChange
    guard let url = URL(string: address), webView.url?.absoluteString != url.absoluteString else {
      return
    }
    webView.load(URLRequest(url: url))
  }
  private func installContentScripts(into controller: WKUserContentController, for target: String) {
    guard URL(string: target) != nil else { return }
    for extn in extensions where extn.enabled {
      guard !extn.contentScripts.isEmpty else { continue }
      let world = extensionWorld(extn.name)
      let storageBridge = ExtensionStorageBridge(extensionName: extn.name, world: world)
      let runtimeBridge = ExtensionRuntimeBridge(extensionName: extn.name, world: world)
      controller.add(storageBridge, contentWorld: world, name: "extensionStorage")
      controller.add(runtimeBridge, contentWorld: world, name: "extensionRuntime")
      controller.addUserScript(WKUserScript(source: extensionRuntimeShim(extensionName: extn.name, rootPath: extn.rootPath, grantedPermissions: extn.grantedPermissions), injectionTime: .atDocumentStart, forMainFrameOnly: true, in: world))
      controller.addUserScript(
        WKUserScript(
          source: extensionStorageShim(extensionName: extn.name), injectionTime: .atDocumentStart,
          forMainFrameOnly: true, in: world))
      for script in extn.contentScripts {
        guard !script.matches.isEmpty else { continue }
        let injectionTime: WKUserScriptInjectionTime =
          script.runAt == "document_start" ? .atDocumentStart : .atDocumentEnd
        let scriptGuard = matchGuard(matches: script.matches, excludes: script.excludeMatches)
        for jsFile in script.js {
          guard safeExtensionResource(extn.rootPath, jsFile) else { continue }
          let path = URL(fileURLWithPath: extn.rootPath).appendingPathComponent(jsFile)
          if let source = try? String(contentsOf: path, encoding: .utf8) {
            controller.addUserScript(
              WKUserScript(
                source: scriptGuard + source + "\n})();", injectionTime: injectionTime,
                forMainFrameOnly: true, in: world))
          }
        }
        for cssFile in script.css {
          guard safeExtensionResource(extn.rootPath, cssFile) else { continue }
          let path = URL(fileURLWithPath: extn.rootPath).appendingPathComponent(cssFile)
          if let css = try? String(contentsOf: path, encoding: .utf8),
            let encoded = css.data(using: .utf8)?.base64EncodedString()
          {
            let source =
              scriptGuard
              + "const b=atob('\(encoded)'),u=Uint8Array.from(b,c=>c.charCodeAt(0)),css=new TextDecoder().decode(u);const apply=()=>{const s=document.createElement('style');s.textContent=css;(document.head||document.documentElement).appendChild(s)};if(document.head||document.documentElement)apply();else new MutationObserver((m,o)=>{if(document.documentElement){o.disconnect();apply()}}).observe(document,{childList:true});})();"
            controller.addUserScript(
              WKUserScript(
                source: source, injectionTime: injectionTime, forMainFrameOnly: true, in: world))
          }
        }
      }
    }
  }
  private func matchGuard(matches: [String], excludes: [String]) -> String {
    let matchJSON = jsonLiteral(matches)
    let excludeJSON = jsonLiteral(excludes)
    return
      #"(()=>{const M=\#(matchJSON),E=\#(excludeJSON);const ok=p=>{if(p==='<all_urls>')return /^https?:$/.test(location.protocol);const i=p.indexOf('://');if(i<0)return false;const s=p.slice(0,i),r=p.slice(i+3),j=r.indexOf('/'),h=j<0?r:r.slice(0,j),path=j<0?'/*':r.slice(j);if(!(s==='*'?/^https?:$/.test(location.protocol):location.protocol===s+':'))return false;const host=location.hostname.toLowerCase(),H=h.toLowerCase();if(H!=='*'&&H!==host&&!(H.startsWith('*.')&&(host===H.slice(2)||host.endsWith('.'+H.slice(2)))))return false;const esc=x=>x.replace(/[.+?^${}()|[\]\\]/g,'\\$&').replace(/\*/g,'.*');return new RegExp('^'+esc(path)+'$').test(location.pathname)};if(!M.some(ok)||E.some(ok))return;"#
  }
  private func jsonLiteral(_ value: [String]) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: value),
      let text = String(data: data, encoding: .utf8)
    else { return "[]" }
    return text
  }
  private func extensionWorld(_ extensionName: String) -> WKContentWorld {
    let encoded = extensionName.unicodeScalars.map { String(format: "%04X", $0.value) }.joined()
    return WKContentWorld.world(name: "rustbrowser.extension.\(encoded)")
  }
  private func extensionRuntimeShim(extensionName: String, rootPath: String, grantedPermissions: [String]) -> String {
    let nameData = (try? JSONSerialization.data(withJSONObject: extensionName, options: [.fragmentsAllowed])) ?? Data("\"Extension\"".utf8)
    let nameJSON = String(data: nameData, encoding: .utf8) ?? "\"Extension\""
    let permissionData = (try? JSONSerialization.data(withJSONObject: grantedPermissions, options: [.fragmentsAllowed])) ?? Data("[]".utf8)
    let permissionJSON = String(data: permissionData, encoding: .utf8) ?? "[]"
    let rootURL = URL(fileURLWithPath: rootPath, isDirectory: true).absoluteString
    let rootData = (try? JSONSerialization.data(withJSONObject: rootURL, options: [.fragmentsAllowed])) ?? Data("\"file:///\"".utf8)
    let rootJSON = String(data: rootData, encoding: .utf8) ?? "\"file:///\""
    return #"(()=>{const name=__NAME__,granted=__PERMISSIONS__,base=__ROOT__,listeners=[];let seq=0;const pending=new Map();window.__rbRuntimeResponse=(id,result,error)=>{const p=pending.get(id);if(!p)return;pending.delete(id);if(error)p.reject(new Error(error));else p.resolve(result);if(p.cb){try{p.cb(result)}catch(e){console.error(e)}}};const send=(op,payload,cb)=>new Promise((resolve,reject)=>{const id=++seq;pending.set(id,{resolve,reject,cb:typeof cb==='function'?cb:null});window.webkit?.messageHandlers?.extensionRuntime?.postMessage({id,extension:name,op,payload})});const event={addListener(fn){if(typeof fn==='function'&&!listeners.includes(fn))listeners.push(fn)},removeListener(fn){const i=listeners.indexOf(fn);if(i>=0)listeners.splice(i,1)},hasListener(fn){return listeners.includes(fn)}};const runtime={id:name,onMessage:event,sendMessage(message,cb){return send('sendMessage',{message},cb)},getURL(path){return new URL(path,base).href}};const tabs={query(query,cb){return send('tabs.query',{query:query||{}},cb)},get(id,cb){return send('tabs.get',{id},cb)},sendMessage(id,message,cb){return send('tabs.sendMessage',{id,message},cb)}};const permissionAPI={contains(p,cb){const requested=[...(p&&p.permissions||[]),...(p&&p.origins||[])];const ok=requested.every(x=>granted.includes(x));if(cb)cb(ok);return Promise.resolve(ok)},request(p,cb){if(cb)cb(false);return Promise.resolve(false)},remove(p,cb){if(cb)cb(false);return Promise.resolve(false)}};window.chrome=window.chrome||{};window.chrome.permissions=window.chrome.permissions||permissionAPI;window.chrome.runtime=window.chrome.runtime||runtime;window.chrome.runtime.onMessage=event;window.chrome.runtime.sendMessage=runtime.sendMessage;window.chrome.runtime.getURL=runtime.getURL;window.chrome.tabs=window.chrome.tabs||tabs;window.__rbDispatchRuntimeMessage=(message,sender)=>{let responded=false,response;const sendResponse=(value)=>{if(responded)return;responded=true;response=value};for(const fn of [...listeners]){try{const result=fn(message,sender,sendResponse);if(result&&typeof result.then==='function')result.then(sendResponse).catch(console.error);else if(result!==undefined)sendResponse(result)}catch(e){console.error(e)}}return response};})();"#.replacingOccurrences(of: "__NAME__", with: nameJSON).replacingOccurrences(of: "__PERMISSIONS__", with: permissionJSON).replacingOccurrences(of: "__ROOT__", with: rootJSON)
  }
  private func extensionStorageShim(extensionName: String) -> String {
    let nameData =
      (try? JSONSerialization.data(withJSONObject: extensionName, options: [.fragmentsAllowed]))
      ?? Data("\"Extension\"".utf8)
    let nameJSON = String(data: nameData, encoding: .utf8) ?? "\"Extension\""
    return
      #"(()=>{if(window.chrome&&window.chrome.storage&&window.chrome.storage.local)return;const extName=__NAME__;let seq=0;const pending=new Map();window.__rbStorageResponse=(id,result)=>{const entry=pending.get(id);if(!entry)return;pending.delete(id);entry.resolve(entry.op==='get'?result:undefined);if(entry.callback){if(entry.op==='get')entry.callback(result);else entry.callback()}};const call=(op,payload,cb)=>new Promise(resolve=>{const id=++seq;pending.set(id,{resolve,op,callback:typeof cb==='function'?cb:null});window.webkit?.messageHandlers?.extensionStorage?.postMessage({id,extension:extName,op,payload})});const area={get(keys,cb){return call('get',{keys},cb)},set(items,cb){return call('set',{items},cb)},remove(keys,cb){return call('remove',{keys},cb)},clear(cb){return call('clear',{},cb)}};window.chrome=window.chrome||{};window.chrome.storage=window.chrome.storage||{};window.chrome.storage.local=area;})();"#
      .replacingOccurrences(of: "__NAME__", with: nameJSON)
  }
  private func safeExtensionResource(_ rootPath: String, _ relative: String) -> Bool {
    guard !relative.isEmpty, !relative.hasPrefix("/"), !relative.contains("\\") else {
      return false
    }
    let root = URL(fileURLWithPath: rootPath).standardizedFileURL.resolvingSymlinksInPath()
    let file = root.appendingPathComponent(relative).standardizedFileURL.resolvingSymlinksInPath()
    return file.path.hasPrefix(root.path + "/") && FileManager.default.fileExists(atPath: file.path)
  }
  private func hostPattern(_ pattern: String, _ url: URL) -> Bool {
    if pattern == "<all_urls>" { return url.scheme == "https" || url.scheme == "http" }
    let parts = pattern.components(separatedBy: "://")
    guard parts.count == 2 else { return false }
    let scheme = parts[0]
    let rest = parts[1]
    guard let slash = rest.firstIndex(of: "/") else { return false }
    let hostPattern = String(rest[..<slash])
    let pathPattern = String(rest[slash...])
    guard scheme == "*" || scheme == url.scheme else { return false }
    let host = url.host ?? ""
    let hostOK =
      hostPattern == "*" || hostPattern == host
      || (hostPattern.hasPrefix("*.")
        && (host == String(hostPattern.dropFirst(2))
          || host.hasSuffix("." + String(hostPattern.dropFirst(2)))))
    guard hostOK else { return false }
    return wildcard(pathPattern, url.path)
  }
  private func wildcard(_ pattern: String, _ value: String) -> Bool {
    if pattern == "/*" { return true }
    let chunks = pattern.split(separator: "*", omittingEmptySubsequences: false).map(String.init)
    if chunks.count == 1 { return pattern == value }
    var index = value.startIndex
    for (i, chunk) in chunks.enumerated() where !chunk.isEmpty {
      guard let range = value.range(of: chunk, range: index..<value.endIndex) else { return false }
      if i == 0 && !pattern.hasPrefix("*") && range.lowerBound != value.startIndex { return false }
      index = range.upperBound
    }
    return pattern.hasSuffix("*") || index == value.endIndex
  }
  func makeCoordinator() -> Coordinator { Coordinator(onNavigation: onNavigation, onLoadingChange: onLoadingChange) }
  final class Coordinator: NSObject, WKNavigationDelegate {
    let onNavigation: ((String, String) -> Void)?
    var onLoadingChange: ((Bool) -> Void)?
    weak var webView: WKWebView?
    init(onNavigation: ((String, String) -> Void)?, onLoadingChange: ((Bool) -> Void)? = nil) {
      self.onNavigation = onNavigation
      self.onLoadingChange = onLoadingChange
    }
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
      onLoadingChange?(true)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
      onLoadingChange?(false)
      webView.evaluateJavaScript("document.title") { title, _ in
        self.onNavigation?(webView.url?.absoluteString ?? "", title as? String ?? "")
      }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
      onLoadingChange?(false)
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
      onLoadingChange?(false)
    }
  }

  final class ExtensionRuntimeBridge: NSObject, WKScriptMessageHandler {
    private let extensionName: String
    private let world: WKContentWorld
    init(extensionName: String, world: WKContentWorld) { self.extensionName = extensionName; self.world = world }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
      guard let body = message.body as? [String: Any], let id = body["id"] as? Int,
        body["extension"] as? String == extensionName, let op = body["op"] as? String,
        let payload = body["payload"] as? [String: Any], let webView = message.webView else { return }
      var result: Any = NSNull(); var error: String? = nil
      switch op {
      case "sendMessage":
        if let messageData = try? JSONSerialization.data(withJSONObject: payload["message"] ?? NSNull(), options: [.fragmentsAllowed]),
          let messageJSON = String(data: messageData, encoding: .utf8), let currentURL = webView.url {
          let senderObject: [String: Any] = ["url": currentURL.absoluteString, "tab": ["id": 1, "url": currentURL.absoluteString, "title": webView.title ?? currentURL.host ?? "Tab"]]
          let senderData = try? JSONSerialization.data(withJSONObject: senderObject, options: [.fragmentsAllowed])
          let senderJSON = String(data: senderData ?? Data("{}".utf8), encoding: .utf8) ?? "{}"
          let js = "window.__rbDispatchRuntimeMessage(\(messageJSON),\(senderJSON));"
          webView.evaluateJavaScript(js, in: nil, in: world) { result in
            let value: Any? = try? result.get()
            let responseJSON = (try? JSONSerialization.data(withJSONObject: value ?? NSNull(), options: [.fragmentsAllowed])) ?? Data("null".utf8)
            let response = String(data: responseJSON, encoding: .utf8) ?? "null"
            webView.evaluateJavaScript("window.__rbRuntimeResponse(\(id),\(response),null);", in: nil, in: self.world) { _ in }
          }
          return
        } else { error = "Could not serialize message." }
      case "tabs.query":
        let query = payload["query"] as? [String: Any] ?? [:]
        if query["active"] as? Bool == false { result = [] }
        else if let url = webView.url {
          let tab: [String: Any] = ["id": 1, "active": true, "url": url.absoluteString, "title": webView.title ?? url.host ?? "Tab", "windowId": 1]
          result = [tab]
        } else { result = [] }
      case "tabs.get":
        if (payload["id"] as? Int) != 1 { error = "Tab not found." }
        else if let url = webView.url {
          result = ["id": 1, "active": true, "url": url.absoluteString, "title": webView.title ?? url.host ?? "Tab", "windowId": 1]
        } else { error = "Tab not found." }
      case "tabs.sendMessage":
        if (payload["id"] as? Int) != 1 { error = "Tab not found." }
        else if let messageData = try? JSONSerialization.data(withJSONObject: payload["message"] ?? NSNull(), options: [.fragmentsAllowed]),
          let messageJSON = String(data: messageData, encoding: .utf8), let currentURL = webView.url {
          let senderData = try? JSONSerialization.data(withJSONObject: ["tab": ["id": 1, "url": currentURL.absoluteString, "title": webView.title ?? currentURL.host ?? "Tab"]], options: [.fragmentsAllowed])
          let senderJSON = String(data: senderData ?? Data("{}".utf8), encoding: .utf8) ?? "{}"
          let js = "window.__rbDispatchRuntimeMessage(\(messageJSON),\(senderJSON));"
          webView.evaluateJavaScript(js, in: nil, in: world) { result in
            let value: Any? = try? result.get()
            let data = (try? JSONSerialization.data(withJSONObject: value ?? NSNull(), options: [.fragmentsAllowed])) ?? Data("null".utf8)
            let response = String(data: data, encoding: .utf8) ?? "null"
            webView.evaluateJavaScript("window.__rbRuntimeResponse(\(id),\(response),null);", in: nil, in: self.world) { _ in }
          }
          return
        } else { error = "Could not serialize tab message." }
      default: error = "Unsupported extension API: \(op)"
      }
      let resultJSON = (try? JSONSerialization.data(withJSONObject: result, options: [.fragmentsAllowed])) ?? Data("null".utf8)
      let resultString = String(data: resultJSON, encoding: .utf8) ?? "null"
      let errorObject: Any = error.map { $0 as Any } ?? NSNull()
      let errorJSON = (try? JSONSerialization.data(withJSONObject: errorObject, options: [.fragmentsAllowed])) ?? Data("null".utf8)
      let errorString = String(data: errorJSON, encoding: .utf8) ?? "null"
      let script = "window.__rbRuntimeResponse(\(id),\(resultString),\(errorString));"
      webView.evaluateJavaScript(script, in: nil, in: world) { _ in }
    }
  }
  final class ExtensionStorageBridge: NSObject, WKScriptMessageHandler {
    private let defaults = UserDefaults.standard
    private let extensionName: String
    private let world: WKContentWorld
    init(extensionName: String, world: WKContentWorld) {
      self.extensionName = extensionName
      self.world = world
    }
    func userContentController(
      _ userContentController: WKUserContentController, didReceive message: WKScriptMessage
    ) {
      guard let body = message.body as? [String: Any], let id = body["id"] as? Int,
        let name = body["extension"] as? String, name == extensionName,
        let op = body["op"] as? String, let payload = body["payload"] as? [String: Any],
        let webView = message.webView
      else { return }
      let storageKey = "RustBrowser.storage.local.\(extensionName)"
      var store = defaults.dictionary(forKey: storageKey) ?? [:]
      var result: Any = [:]
      switch op {
      case "get":
        let keys = payload["keys"]
        if keys == nil {
          result = store
        } else if let key = keys as? String {
          result = store[key].map { [key: $0] } ?? [:]
        } else if let list = keys as? [String] {
          result = store.filter { list.contains($0.key) }
        } else if let dict = keys as? [String: Any] {
          result = Dictionary(uniqueKeysWithValues: dict.map { ($0.key, store[$0.key] ?? $0.value) })
        }
      case "set":
        if let items = payload["items"] as? [String: Any] {
          store.merge(items) { _, new in new }
          defaults.set(store, forKey: storageKey)
        }
      case "remove":
        if let key = payload["keys"] as? String {
          store.removeValue(forKey: key)
        } else if let keys = payload["keys"] as? [String] {
          for key in keys { store.removeValue(forKey: key) }
        }
        defaults.set(store, forKey: storageKey)
      case "clear":
        defaults.removeObject(forKey: storageKey)
        store = [:]
      default: return
      }
      let json =
        (try? JSONSerialization.data(withJSONObject: result, options: [.fragmentsAllowed]))
        ?? Data("{}".utf8)
      let encoded = String(data: json, encoding: .utf8) ?? "{}"
      let js = "window.__rbStorageResponse(\(id), \(encoded))"
      webView.evaluateJavaScript(js, in: nil, in: world) { _ in }
    }
  }
}
struct ExtensionPopupView: UIViewRepresentable {
  let fileURL: URL
  let rootURL: URL
  func makeUIView(context: Context) -> WKWebView {
    let webView = WKWebView()
    webView.loadFileURL(fileURL, allowingReadAccessTo: rootURL)
    return webView
  }
  func updateUIView(_ webView: WKWebView, context: Context) {
    if webView.url == nil { webView.loadFileURL(fileURL, allowingReadAccessTo: rootURL) }
  }
}
