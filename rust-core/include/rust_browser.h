/**
 * RustBrowser C FFI
 *
 * Generated-style header for linking the static library produced by
 * `cargo build -p rust-browser-core --release`.
 *
 * All string returns are heap-allocated UTF-8 C strings.
 * Call rb_string_free() on every non-null string you receive.
 */

#ifndef RUST_BROWSER_H
#define RUST_BROWSER_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/** Free a string previously returned by any rb_* function. */
void rb_string_free(char *s);

/**
 * Normalize an address (URL or search query).
 * Returns a newly allocated string, or NULL on error.
 */
char *rb_normalize_address(const char *input);

/**
 * Open a new tab. Returns the tab UUID string, or NULL on error.
 * private == true creates a private tab.
 */
char *rb_open_tab(const char *address, bool private_mode);

/**
 * List installed extensions as a JSON array string.
 * extensions_dir may be NULL (defaults to "extensions").
 * Returns newly allocated JSON, or NULL on error.
 */
char *rb_list_extensions(const char *extensions_dir);

/**
 * Install a ZIP or CRX3 archive.
 * Returns JSON describing the installed extension, or NULL on error.
 */
char *rb_install_extension(const char *archive_path, const char *extensions_dir);

/**
 * Enable or disable an extension by name.
 * Returns 1 on success, 0 on failure.
 */
int32_t rb_set_extension_enabled(const char *name, bool enabled, const char *extensions_dir);

#ifdef __cplusplus
}
#endif

#endif /* RUST_BROWSER_H */
