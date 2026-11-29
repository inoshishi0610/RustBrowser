import Foundation

/// Thin Swift wrapper around the Rust C FFI.
/// Requires the static library produced by `scripts/build-rust-ios.sh`
/// and the header `rust_browser.h`.
enum RustBridge {
  /// Normalize a URL or search query via the Rust core.
  static func normalizeAddress(_ input: String) -> String? {
    input.withCString { cstr -> String? in
      guard let raw = rb_normalize_address(cstr) else { return nil }
      defer { rb_string_free(raw) }
      return String(cString: raw)
    }
  }

  /// Open a tab in the Rust core model. Returns tab UUID string.
  static func openTab(address: String, privateMode: Bool) -> String? {
    address.withCString { cstr -> String? in
      guard let raw = rb_open_tab(cstr, privateMode) else { return nil }
      defer { rb_string_free(raw) }
      return String(cString: raw)
    }
  }

  /// List installed extensions as JSON text.
  static func listExtensions(directory: String = "extensions") -> String? {
    directory.withCString { cstr -> String? in
      guard let raw = rb_list_extensions(cstr) else { return nil }
      defer { rb_string_free(raw) }
      return String(cString: raw)
    }
  }

  /// Install a ZIP/CRX3 extension. Returns JSON description or nil.
  static func installExtension(archivePath: String, directory: String = "extensions") -> String? {
    archivePath.withCString { archive in
      directory.withCString { dir in
        guard let raw = rb_install_extension(archive, dir) else { return nil }
        defer { rb_string_free(raw) }
        return String(cString: raw)
      }
    }
  }

  /// Enable or disable an extension by name.
  @discardableResult
  static func setExtensionEnabled(name: String, enabled: Bool, directory: String = "extensions") -> Bool {
    name.withCString { n in
      directory.withCString { d in
        rb_set_extension_enabled(n, enabled, d) == 1
      }
    }
  }
}
