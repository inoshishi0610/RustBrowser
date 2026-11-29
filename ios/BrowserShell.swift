import SwiftUI
import Compression
import UIKit
import UniformTypeIdentifiers
import WebKit

struct BrowserShell: View {
  @State private var tabs: [BrowserTab] = [
    BrowserTab(url: "https://www.google.com", title: "Google")
  ]
  @State private var activeTabID: UUID?
  @State private var input = "https://www.google.com"
  @State private var showTabs = false
  @State private var showExtensions = false
  @State private var tempUnpackDir: URL? = nil
  @State private var showBookmarks = false
  @State private var showHistory = false
  @State private var showEnableConfirmation = false
  @State private var extensionToEnable: String?
  @State private var shareItem: ShareItem?
  @State private var popupItem: PopupItem?
  @State private var extensionsList: [WebExtension] = []
  @State private var bookmarks: [BrowserBookmark] = []
  @State private var history: [BrowserHistoryItem] = []
  @State private var message: String?
  @State private var isLoading = false
  private let extStorageKey = "RustBrowser.extensions.v2"
  private let bookmarkKey = "RustBrowser.bookmarks.v1"
  private let historyKey = "RustBrowser.history.v1"
  private let tabsKey = "RustBrowser.tabs.v1"

  var body: some View {
    VStack(spacing: 0) {
      // Address bar
      HStack(spacing: 8) {
        if activeTab?.privateMode == true {
          Image(systemName: "eye.slash.fill")
            .foregroundStyle(.purple)
            .font(.subheadline)
            .accessibilityLabel("Private tab")
        }
        TextField("Search or enter address", text: $input)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .keyboardType(.URL)
          .submitLabel(.go)
          .onSubmit(navigate)
          .padding(11)
          .background(Color(uiColor: .secondarySystemBackground))
          .clipShape(RoundedRectangle(cornerRadius: 12))
        if isLoading {
          ProgressView()
            .scaleEffect(0.85)
            .frame(width: 28, height: 28)
        } else {
          Button(action: navigate) {
            Image(systemName: "arrow.go.forward").font(.title2)
          }
          .accessibilityLabel("Go")
        }
      }.padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 6)

      // Web content
      ZStack {
        ForEach(tabs) { tab in
          BrowserWebView(
            address: tab.url,
            privateMode: tab.privateMode,
            controller: tab.controller,
            extensions: tab.privateMode ? [] : extensionsList,
            onNavigation: { url, title in updateTab(tab.id, url, title) },
            onLoadingChange: { loading in
              if tab.id == activeTabID { isLoading = loading }
            }
          )
          .opacity(tab.id == activeTabID ? 1 : 0)
          .allowsHitTesting(tab.id == activeTabID)
          .accessibilityHidden(tab.id != activeTabID)
          .id("webview-\(tab.id)-\(tab.privateMode)-\(extensionSignature)")
        }
      }

      // Toolbar
      HStack(spacing: 0) {
        toolbarButton("chevron.left", "Back") { controllerForActive()?.goBack() }
        toolbarButton("chevron.right", "Forward") { controllerForActive()?.goForward() }
        toolbarButton("arrow.clockwise", "Reload") { controllerForActive()?.reload() }
        toolbarButton(
          bookmarked ? "bookmark.fill" : "bookmark",
          bookmarked ? "Remove bookmark" : "Bookmark"
        ) { toggleBookmark() }
        toolbarButton("plus", "New tab") { createTab() }
        toolbarButton("square.on.square", "Tabs") { showTabs = true }
        toolbarButton("puzzlepiece.extension", "Extensions") { showExtensions = true }
        toolbarButton("ellipsis.circle", "More") { showBookmarks = true }
      }.padding(.vertical, 9).background(.bar)
    }
    .sheet(isPresented: $showTabs) { tabList }
    .sheet(isPresented: $showExtensions) { extensionList }
    .sheet(isPresented: $showBookmarks) { bookmarksList }
    .sheet(isPresented: $showHistory) { historyList }
    .sheet(item: $shareItem) { item in ShareSheet(items: [item.url]) }
    .sheet(item: $popupItem) { item in
      ExtensionPopupView(fileURL: item.url, rootURL: item.rootURL).ignoresSafeArea()
    }
    .confirmationDialog(
      "Enable extension?", isPresented: $showEnableConfirmation, titleVisibility: .visible
    ) {
      Button("Enable") {
        if let name = extensionToEnable,
          let index = extensionsList.firstIndex(where: { $0.name == name })
        {
          extensionsList[index].grantedPermissions = Array(Set(extensionsList[index].permissions + extensionsList[index].hostPermissions)).sorted()
          extensionsList[index].enabled = true
          persist(extensionsList, key: extStorageKey)
        }
        extensionToEnable = nil
      }
      Button("Cancel", role: .cancel) { extensionToEnable = nil }
    } message: {
      Text(enablePermissionSummary)
    }
    .alert(
      "RustBrowser",
      isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })
    ) {
      Button("OK", role: .cancel) { message = nil }
    } message: {
      Text(message ?? "")
    }
    .onAppear { restoreData() }
  }

  private var extensionSignature: String {
    extensionsList.filter(\.enabled).map(\.name).sorted().joined(separator: "|")
  }
  private var activeTab: BrowserTab? { tabs.first(where: { $0.id == activeTabID }) ?? tabs.first }
  private var activeURL: String { activeTab?.url ?? "https://www.google.com" }
  private var bookmarked: Bool { bookmarks.contains(where: { $0.url == activeURL }) }

  private func toolbarButton(_ icon: String, _ label: String, action: @escaping () -> Void)
    -> some View
  {
    Button(action: action) {
      Image(systemName: icon).frame(maxWidth: .infinity).contentShape(Rectangle())
    }
    .accessibilityLabel(label).font(.system(size: 17)).buttonStyle(.plain)
  }
  private func controllerForActive() -> BrowserController? { activeTab?.controller }
  private func navigate() {
    let raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !raw.isEmpty else { return }

    // Prefer Rust core normalization when the FFI library is linked.
    let destination: String
    if let rustURL = RustBridge.normalizeAddress(raw) {
      destination = rustURL
    } else if raw.contains(" ") && !raw.contains("://") {
      var components = URLComponents(string: "https://www.google.com/search")
      components?.queryItems = [URLQueryItem(name: "q", value: raw)]
      destination = components?.url?.absoluteString ?? "https://www.google.com"
    } else {
      let candidate = raw.contains("://") ? raw : "https://" + raw
      guard let parsed = URLComponents(string: candidate),
        let scheme = parsed.scheme?.lowercased(),
        ["http", "https"].contains(scheme),
        parsed.host != nil
      else {
        message = "Please enter a valid HTTP or HTTPS address."
        return
      }
      destination = parsed.url?.absoluteString ?? candidate
    }

    guard let id = activeTabID, let index = tabs.firstIndex(where: { $0.id == id }) else { return }
    tabs[index].url = destination
    tabs[index].title = URL(string: destination)?.host ?? "Page"
    input = destination
    tabs[index].controller.load(destination)
    saveTabs()
  }
  private func createTab(url: String = "https://www.google.com", privateMode: Bool = false) {
    let tab = BrowserTab(
      url: url, title: URL(string: url)?.host ?? "New tab", privateMode: privateMode)
    tabs.append(tab)
    activeTabID = tab.id
    input = tab.url
    saveTabs()
  }
  private func selectTab(_ tab: BrowserTab) {
    activeTabID = tab.id
    input = tab.url
    showTabs = false
  }
  private func closeTab(_ id: UUID) {
    guard tabs.count > 1, let index = tabs.firstIndex(where: { $0.id == id }) else {
      if tabs.count == 1 { message = "At least one tab must remain open." }
      return
    }
    tabs.remove(at: index)
    if activeTabID == id { activeTabID = tabs[min(index, tabs.count - 1)].id }
    input = activeURL
    saveTabs()
  }
  private func updateTab(_ id: UUID, _ url: String, _ title: String) {
    guard let index = tabs.firstIndex(where: { $0.id == id }), !url.isEmpty else { return }
    tabs[index].url = url
    tabs[index].title = title.isEmpty ? (URL(string: url)?.host ?? "Page") : title
    if activeTabID == id { input = url }
    if !tabs[index].privateMode { addHistory(url, tabs[index].title) }
    saveTabs()
  }
  private func toggleBookmark() {
    if let index = bookmarks.firstIndex(where: { $0.url == activeURL }) {
      bookmarks.remove(at: index)
    } else {
      bookmarks.insert(BrowserBookmark(title: activeTab?.title ?? "Page", url: activeURL), at: 0)
    }
    persist(bookmarks, key: bookmarkKey)
  }
  private func addHistory(_ url: String, _ title: String) {
    guard url.hasPrefix("http://") || url.hasPrefix("https://") else { return }
    if history.first?.url == url { return }
    history.removeAll(where: { $0.url == url })
    history.insert(BrowserHistoryItem(title: title, url: url, date: Date()), at: 0)
    if history.count > 1000 { history = Array(history.prefix(1000)) }
    persist(history, key: historyKey)
  }
  private func clearBrowsingData() {
    history.removeAll()
    persist(history, key: historyKey)
    let types = WKWebsiteDataStore.allWebsiteDataTypes()
    WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast) {
      message = "Browsing history and website data cleared."
    }
  }
  private func restoreData() {
    if let saved = decode([BrowserBookmark].self, key: bookmarkKey) { bookmarks = saved }
    if let saved = decode([BrowserHistoryItem].self, key: historyKey) { history = saved }
    if let saved = decode([BrowserTab].self, key: tabsKey),
      !saved.filter({ !$0.privateMode }).isEmpty
    {
      tabs = saved.filter { !$0.privateMode }
    }
    if activeTabID == nil { activeTabID = tabs.first?.id }
    if let active = activeTab { input = active.url }
    if let saved = decode([WebExtension].self, key: extStorageKey) { extensionsList = saved }
  }
  private func saveTabs() { persist(tabs.filter { !$0.privateMode }, key: tabsKey) }
  private func persist<T: Encodable>(_ value: T, key: String) {
    if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: key) }
  }
  private func decode<T: Decodable>(_ type: T.Type, key: String) -> T? {
    guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
    return try? JSONDecoder().decode(type, from: data)
  }

  @ViewBuilder
  private func tabRow(_ tab: BrowserTab) -> some View {
          HStack(spacing: 12) {
            Button {
              selectTab(tab)
            } label: {
              HStack(spacing: 10) {
                Image(systemName: tab.privateMode ? "eye.slash.fill" : "globe")
                  .foregroundStyle(tab.privateMode ? Color.purple : Color.accentColor)
                  .frame(width: 22)
                VStack(alignment: .leading, spacing: 3) {
                  Text(tab.title)
                    .font(.headline)
                    .lineLimit(1)
                  Text(tab.url)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
              }
            }
            .buttonStyle(.plain)
            Spacer(minLength: 8)
            if tab.id == activeTabID {
              Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.accentColor)
                .font(.body)
            }
            Button(role: .destructive) {
              closeTab(tab.id)
            } label: {
              Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
          }
          .padding(.vertical, 2)
  }
  private var tabList: some View {
    NavigationStack {
      List {
        ForEach(tabs) { tab in
          tabRow(tab)
        }
      }
      .navigationTitle("Tabs (\(tabs.count))")
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Done") { showTabs = false }
        }
        ToolbarItemGroup(placement: .bottomBar) {
          Button {
            createTab()
            showTabs = false
          } label: {
            Label("New Tab", systemImage: "plus")
          }
          Spacer()
          Button {
            createTab(privateMode: true)
            showTabs = false
          } label: {
            Label("Private", systemImage: "eye.slash")
          }
        }
      }
    }
  }
  private var bookmarksList: some View {
    NavigationStack {
      List {
        Section {
          Button("New private tab") {
            createTab(privateMode: true)
            showBookmarks = false
          }
          Button("History") {
            showBookmarks = false
            showHistory = true
          }
          Button("Share current page") {
            if let url = URL(string: activeURL) { shareItem = ShareItem(url: url) }
            showBookmarks = false
          }
          Button("Clear browsing history and website data", role: .destructive) {
            clearBrowsingData()
          }
        }
        Section("Bookmarks") {
          if bookmarks.isEmpty { Text("No bookmarks yet.").foregroundStyle(.secondary) }
          ForEach(bookmarks) { item in
            Button {
              createTab(url: item.url)
              showBookmarks = false
            } label: {
              VStack(alignment: .leading) {
                Text(item.title)
                Text(item.url).font(.caption).foregroundStyle(.secondary)
              }
            }.swipeActions {
              Button(role: .destructive) {
                bookmarks.removeAll { $0.id == item.id }
                persist(bookmarks, key: bookmarkKey)
              } label: {
                Label("Delete", systemImage: "trash")
              }
            }
          }
        }
      }.navigationTitle("Menu").toolbar {
        ToolbarItem(placement: .topBarTrailing) { Button("Done") { showBookmarks = false } }
      }
    }
  }
  private var historyList: some View {
    NavigationStack {
      List {
        if history.isEmpty { Text("No browsing history.").foregroundStyle(.secondary) }
        ForEach(history) { item in
          Button {
            createTab(url: item.url)
            showHistory = false
          } label: {
            VStack(alignment: .leading) {
              Text(item.title)
              Text(item.url).font(.caption).foregroundStyle(.secondary)
              Text(item.date.formatted(date: .abbreviated, time: .shortened)).font(.caption2)
                .foregroundStyle(.tertiary)
            }
          }.swipeActions {
            Button(role: .destructive) {
              history.removeAll { $0.id == item.id }
              persist(history, key: historyKey)
            } label: {
              Label("Delete", systemImage: "trash")
            }
          }
        }
      }.navigationTitle("History").toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Clear") {
            history.removeAll()
            persist(history, key: historyKey)
          }
        }
        ToolbarItem(placement: .bottomBar) { Button("Done") { showHistory = false } }
      }
    }
  }
  private var enablePermissionSummary: String {
    guard let name = extensionToEnable, let ext = extensionsList.first(where: { $0.name == name }) else {
      return "Enabled extensions may run scripts on websites. Only enable extensions you trust."
    }
    let requested = ext.permissions + ext.hostPermissions
    let permissionText = requested.isEmpty ? "No manifest permissions declared." : requested.joined(separator: ", ")
    return "This grants: \(permissionText). Extension scripts may run on matching websites. Only enable extensions you trust."
  }
  private var extensionList: some View {
    NavigationStack {
      List {
        Section {
          Button("Import extension folder") { openPicker([.folder], asCopy: false) }
          Button("Import extension file (.zip / .crx)") {
            let crx = UTType(filenameExtension: "crx", conformingTo: .data) ?? .data
            openPicker([.zip, crx, .data], asCopy: true)
          }
          Button("Import from app's Files folder (Import)") { importFromDocumentsFolder() }
          Text(
            "Unpacked Manifest V3 extensions only. Content scripts, CSS, popup pages, and basic storage are supported; compatibility is limited."
          ).font(.footnote).foregroundStyle(.secondary)
        }
        Section("Installed extensions") {
          if extensionsList.isEmpty { Text("No extensions installed.").foregroundStyle(.secondary) }
          ForEach(extensionsList) { ext in
            HStack {
              VStack(alignment: .leading, spacing: 3) {
                Text(ext.name).font(.headline)
                Text("Version \(ext.version)").font(.caption).foregroundStyle(.secondary)
                let requested = ext.permissions + ext.hostPermissions
                if !requested.isEmpty { Text("Permissions: " + requested.joined(separator: ", ")).font(.caption2).foregroundStyle(.secondary).lineLimit(3) }
              }
              Spacer()
              if ext.enabled, let popup = ext.popup, let url = popupFile(for: ext, relative: popup)
              {
                Button("Open") {
                  popupItem = PopupItem(
                    url: url, rootURL: URL(fileURLWithPath: ext.rootPath, isDirectory: true))
                }
              }
              Toggle(
                "Enabled",
                isOn: Binding(
                  get: { extensionsList.first(where: { $0.id == ext.id })?.enabled ?? false },
                  set: { enabled in
                    if let i = extensionsList.firstIndex(where: { $0.id == ext.id }) {
                      if enabled {
                        extensionToEnable = ext.name
                        showEnableConfirmation = true
                      } else {
                        extensionsList[i].enabled = false
                        persist(extensionsList, key: extStorageKey)
                      }
                    }
                  })
              ).labelsHidden()
            }
          }.onDelete { offsets in
            extensionsList.remove(atOffsets: offsets)
            persist(extensionsList, key: extStorageKey)
          }
        }
      }.navigationTitle("Extensions").toolbar {
        ToolbarItem(placement: .topBarTrailing) { Button("Done") { showExtensions = false } }
      }
    }
  }
  /// Mở bộ chọn file bằng UIKit trực tiếp, tránh xung đột với các sheet của SwiftUI.
  private func openPicker(_ types: [UTType], asCopy: Bool) {
    showExtensions = false
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
      DocumentPicker.present(types: types, asCopy: asCopy) { url in
        importExtensionFolder(.success([url]))
      }
    }
  }
  /// Không cần bộ chọn: chép extension vào Files > On My iPhone > RustBrowser > Import.
  private func importFromDocumentsFolder() {
    let fm = FileManager.default
    guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
    let inbox = docs.appendingPathComponent("Import", isDirectory: true)
    try? fm.createDirectory(at: inbox, withIntermediateDirectories: true)
    let items = (try? fm.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil)) ?? []
    let candidates = items.filter { url in
      var isDir: ObjCBool = false
      fm.fileExists(atPath: url.path, isDirectory: &isDir)
      return isDir.boolValue || ["zip", "crx"].contains(url.pathExtension.lowercased())
    }
    guard !candidates.isEmpty else {
      message =
        "The Import folder is empty. In the Files app open On My iPhone > RustBrowser > Import and copy an extension folder, .zip or .crx there."
      return
    }
    for url in candidates { importExtensionFolder(.success([url])) }
  }
  private func importExtensionFolder(_ result: Result<[URL], Error>) {
    guard case .success(let urls) = result, let picked = urls.first else { return }
    let access = picked.startAccessingSecurityScopedResource()
    defer {
      cleanUpTempUnpack()
      if access { picked.stopAccessingSecurityScopedResource() }
    }
    var source = picked
    var isDir: ObjCBool = false
    FileManager.default.fileExists(atPath: picked.path, isDirectory: &isDir)
    if !isDir.boolValue {
      do {
        source = try unpackArchive(picked)
        tempUnpackDir = source
      } catch {
        message = "Cannot read archive: \(error.localizedDescription)"
        return
      }
    }
    let manifestURL = source.appendingPathComponent("manifest.json")
    guard let data = try? Data(contentsOf: manifestURL),
      let manifest = try? JSONDecoder().decode(ExtensionManifestIOS.self, from: data),
      manifest.manifestVersion == 3
    else {
      message = "Invalid extension manifest or unsupported version."
      return
    }
    guard manifest.background?.serviceWorker == nil else {
      message = "This extension uses a background service worker, which is not supported yet."
      return
    }
    guard
      (manifest.contentScripts ?? []).allSatisfy({
        !$0.matches.isEmpty && $0.matches.allSatisfy(validMatchPattern)
          && $0.js.allSatisfy(validResource) && $0.css.allSatisfy(validResource)
      }), manifest.action?.defaultPopup.map(validResource) ?? true
    else {
      message = "The extension references an invalid match pattern or unsafe resource path."
      return
    }
    let referencedFiles =
      (manifest.contentScripts ?? []).flatMap { $0.js + $0.css }
      + (manifest.action?.defaultPopup.map { [$0] } ?? [])
    guard referencedFiles.allSatisfy({ safeSourceFile(root: source, relative: $0) }) else {
      message = "One or more extension resources are missing or escape the selected folder."
      return
    }
    do {
      let root = try FileManager.default.url(
        for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true
      ).appendingPathComponent("Extensions", isDirectory: true)
      try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
      let destination = root.appendingPathComponent(
        safeFolderName(manifest.name), isDirectory: true)
      if FileManager.default.fileExists(atPath: destination.path) {
        try FileManager.default.removeItem(at: destination)
      }
      try FileManager.default.copyItem(at: source, to: destination)
      let newExt = WebExtension(
        name: manifest.name, version: manifest.version, rootPath: destination.path,
        popup: manifest.action?.defaultPopup, enabled: false,
        contentScripts: manifest.contentScripts ?? [], permissions: manifest.permissions ?? [],
        hostPermissions: manifest.hostPermissions ?? [], grantedPermissions: [])
      extensionsList.removeAll { $0.name == newExt.name }
      extensionsList.append(newExt)
      persist(extensionsList, key: extStorageKey)
      message =
        "Extension imported disabled. Its declared permissions are shown in the list and granted when you enable it. Compatibility remains limited."
    } catch { message = "Import failed: \(error.localizedDescription)" }
  }
  private func cleanUpTempUnpack() {
    if let t = tempUnpackDir {
      let base = FileManager.default.temporaryDirectory.path
      var d = t
      while d.deletingLastPathComponent().standardizedFileURL.path != base && d.path.count > base.count { d = d.deletingLastPathComponent() }
      try? FileManager.default.removeItem(at: d)
    }
    tempUnpackDir = nil
  }
  /// Giải nén .zip / .crx (CRX2/CRX3, không kiểm tra chữ ký) vào thư mục tạm.
  private func unpackArchive(_ file: URL) throws -> URL {
    var bytes = [UInt8](try Data(contentsOf: file))
    if bytes.count > 16, Array(bytes[0..<4]) == [0x43, 0x72, 0x32, 0x34] {  // "Cr24"
      func u32(_ o: Int) -> Int {
        Int(bytes[o]) | Int(bytes[o + 1]) << 8 | Int(bytes[o + 2]) << 16 | Int(bytes[o + 3]) << 24
      }
      let version = u32(4)
      let start = version == 3 ? 12 + u32(8) : 16 + u32(8) + u32(12)
      guard version == 2 || version == 3, start < bytes.count else { throw ZipError.bad("CRX header") }
      bytes = Array(bytes[start...])
    }
    let tmp = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let out = tmp.appendingPathComponent("ext", isDirectory: true)
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    try ZipExtractor.extract(bytes, to: out)
    // Nếu zip chỉ có 1 thư mục gốc (không có manifest.json ở gốc) thì đi vào trong.
    if !FileManager.default.fileExists(atPath: out.appendingPathComponent("manifest.json").path),
      let items = try? FileManager.default.contentsOfDirectory(atPath: out.path), items.count == 1
    {
      let inner = out.appendingPathComponent(items[0], isDirectory: true)
      if FileManager.default.fileExists(atPath: inner.appendingPathComponent("manifest.json").path) {
        return inner
      }
    }
    return out
  }
  private func popupFile(for extn: WebExtension, relative: String) -> URL? {
    let root = URL(fileURLWithPath: extn.rootPath, isDirectory: true).resolvingSymlinksInPath()
    let file = root.appendingPathComponent(relative).standardizedFileURL.resolvingSymlinksInPath()
    guard file.path.hasPrefix(root.path + "/"), FileManager.default.fileExists(atPath: file.path)
    else { return nil }
    return file
  }
  private func safeSourceFile(root: URL, relative: String) -> Bool {
    guard validResource(relative) else { return false }
    let resolvedRoot = root.standardizedFileURL.resolvingSymlinksInPath()
    let resolvedFile = root.appendingPathComponent(relative).standardizedFileURL
      .resolvingSymlinksInPath()
    guard resolvedFile.path.hasPrefix(resolvedRoot.path + "/"),
      FileManager.default.fileExists(atPath: resolvedFile.path),
      let attributes = try? FileManager.default.attributesOfItem(atPath: resolvedFile.path)
    else { return false }
    return (attributes[.type] as? FileAttributeType) == .typeRegular
  }
  private func validMatchPattern(_ pattern: String) -> Bool {
    if pattern == "<all_urls>" { return true }
    let parts = pattern.components(separatedBy: "://")
    guard parts.count == 2, ["http", "https", "*"].contains(parts[0]),
      let slash = parts[1].firstIndex(of: "/")
    else { return false }
    let host = String(parts[1][..<slash])
    let path = String(parts[1][slash...])
    let validHost =
      host == "*"
      || (!host.isEmpty && !host.contains(" ") && !host.contains("\\")
        && (host.hasPrefix("*.") ? !host.dropFirst(2).contains("*") : !host.contains("*")))
    return validHost && path.hasPrefix("/") && !path.contains("\\") && !pattern.contains("..")
  }
  private func validResource(_ path: String) -> Bool {
    !path.isEmpty && !path.hasPrefix("/") && !path.contains("\\")
      && !path.split(separator: "/").contains("..") && !path.contains(":")
  }
  private func safeFolderName(_ name: String) -> String {
    let clean = name.map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
      .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    return clean.isEmpty ? "extension" : clean
  }
}

struct BrowserTab: Identifiable, Codable {
  var id: UUID
  var url: String
  var title: String
  var privateMode: Bool
  var controller: BrowserController
  enum CodingKeys: String, CodingKey { case id, url, title, privateMode }
  init(
    id: UUID = UUID(), url: String, title: String, privateMode: Bool = false,
    controller: BrowserController = BrowserController()
  ) {
    self.id = id
    self.url = url
    self.title = title
    self.privateMode = privateMode
    self.controller = controller
  }
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(UUID.self, forKey: .id)
    url = try c.decode(String.self, forKey: .url)
    title = try c.decode(String.self, forKey: .title)
    privateMode = try c.decodeIfPresent(Bool.self, forKey: .privateMode) ?? false
    controller = BrowserController()
  }
  func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(id, forKey: .id)
    try c.encode(url, forKey: .url)
    try c.encode(title, forKey: .title)
    try c.encode(privateMode, forKey: .privateMode)
  }
}
struct BrowserBookmark: Identifiable, Codable, Hashable {
  var id: UUID = UUID()
  var title: String
  var url: String
}
struct BrowserHistoryItem: Identifiable, Codable, Hashable {
  var id: UUID = UUID()
  var title: String
  var url: String
  var date: Date
}
struct ShareItem: Identifiable {
  let id = UUID()
  let url: URL
}
struct PopupItem: Identifiable {
  var id: String { url.absoluteString }
  let url: URL
  let rootURL: URL
  init(url: URL, rootURL: URL) {
    self.url = url
    self.rootURL = rootURL
  }
}
struct ShareSheet: UIViewControllerRepresentable {
  let items: [Any]
  func makeUIViewController(context: Context) -> UIActivityViewController {
    UIActivityViewController(activityItems: items, applicationActivities: nil)
  }
  func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct ExtensionManifestIOS: Decodable {
  let manifestVersion: Int
  let name: String
  let version: String
  let action: Action?
  let contentScripts: [WebExtension.ContentScript]?
  let background: Background?
  let permissions: [String]?
  let hostPermissions: [String]?
  enum CodingKeys: String, CodingKey {
    case manifestVersion = "manifest_version"
    case name, version, action, background
    case contentScripts = "content_scripts"
    case permissions
    case hostPermissions = "host_permissions"
  }
  struct Action: Decodable {
    let defaultPopup: String?
    enum CodingKeys: String, CodingKey { case defaultPopup = "default_popup" }
  }
  struct Background: Decodable {
    let serviceWorker: String?
    enum CodingKeys: String, CodingKey { case serviceWorker = "service_worker" }
  }
}

enum ZipError: LocalizedError {
  case bad(String)
  var errorDescription: String? { if case .bad(let m) = self { return "Invalid ZIP (\(m))" }; return nil }
}

/// ZIP extractor tối giản: chỉ hỗ trợ method 0 (stored) và 8 (deflate).
enum ZipExtractor {
  static func extract(_ b: [UInt8], to dest: URL) throws {
    func u16(_ o: Int) -> Int { Int(b[o]) | Int(b[o + 1]) << 8 }
    func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }
    guard b.count > 22 else { throw ZipError.bad("too small") }
    var eocd = -1
    var i = b.count - 22
    while i >= max(0, b.count - 22 - 65535) {
      if u32(i) == 0x0605_4b50 { eocd = i; break }
      i -= 1
    }
    guard eocd >= 0 else { throw ZipError.bad("no end record") }
    let count = u16(eocd + 10)
    var p = u32(eocd + 16)
    var total = 0
    let root = dest.standardizedFileURL.path
    for _ in 0..<count {
      guard p + 46 <= b.count, u32(p) == 0x0201_4b50 else { throw ZipError.bad("central dir") }
      let method = u16(p + 10), csize = u32(p + 20), usize = u32(p + 24)
      let nlen = u16(p + 28), elen = u16(p + 30), clen = u16(p + 32), lho = u32(p + 42)
      guard p + 46 + nlen <= b.count else { throw ZipError.bad("name") }
      let name = String(decoding: b[(p + 46)..<(p + 46 + nlen)], as: UTF8.self)
      p += 46 + nlen + elen + clen
      if name.hasSuffix("/") { continue }
      let parts = name.split(separator: "/", omittingEmptySubsequences: true)
      guard !name.hasPrefix("/"), !name.contains("\\"), !parts.contains(".."), !parts.isEmpty
      else { throw ZipError.bad("unsafe path") }
      total += usize
      guard total <= 100_000_000 else { throw ZipError.bad("too large") }
      guard lho + 30 <= b.count, u32(lho) == 0x0403_4b50 else { throw ZipError.bad("local header") }
      let ds = lho + 30 + u16(lho + 26) + u16(lho + 28)
      guard ds + csize <= b.count else { throw ZipError.bad("data range") }
      var data = Data()
      if method == 0 {
        data = Data(b[ds..<(ds + csize)])
      } else if method == 8 {
        if usize > 0 {
          let dst = UnsafeMutablePointer<UInt8>.allocate(capacity: usize)
          defer { dst.deallocate() }
          let n = b[ds..<(ds + csize)].withUnsafeBufferPointer {
            compression_decode_buffer(dst, usize, $0.baseAddress!, csize, nil, COMPRESSION_ZLIB)
          }
          guard n == usize else { throw ZipError.bad("inflate \(name)") }
          data = Data(bytes: dst, count: usize)
        }
      } else { throw ZipError.bad("method \(method)") }
      let target = dest.appendingPathComponent(parts.joined(separator: "/")).standardizedFileURL
      guard target.path.hasPrefix(root + "/") else { throw ZipError.bad("unsafe path") }
      try FileManager.default.createDirectory(
        at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
      try data.write(to: target)
    }
  }
}

enum DocumentPicker {
  private static var delegate: PickerDelegate?
  static func clear() { delegate = nil }
  static func present(types: [UTType], asCopy: Bool, onPick: @escaping (URL) -> Void) {
    guard
      let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
        .first(where: { $0.activationState == .foregroundActive }),
      var top = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController
    else { return }
    while let next = top.presentedViewController { top = next }
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: asCopy)
    picker.allowsMultipleSelection = false
    let d = PickerDelegate { url in
      delegate = nil
      onPick(url)
    }
    delegate = d
    picker.delegate = d
    top.present(picker, animated: true)
  }
}

final class PickerDelegate: NSObject, UIDocumentPickerDelegate {
  private let onPick: (URL) -> Void
  init(onPick: @escaping (URL) -> Void) { self.onPick = onPick }
  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    if let url = urls.first { onPick(url) }
  }
  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    DocumentPicker.clear()
  }
}
