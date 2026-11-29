//! Minimal C-compatible FFI surface for the Rust core.
//!
//! Intended for future integration with the iOS shell via a static library.
//! All exported functions return owned C strings that the caller must free
//! with `rb_string_free`.

use crate::browser::{normalize_address, BrowserCore};
use crate::extensions::manager::ExtensionManager;
use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::ptr;
use std::sync::Mutex;

// Simple global core for FFI demos / future bridge. Not used by the pure-Swift path.
static CORE: Mutex<Option<BrowserCore>> = Mutex::new(None);

fn with_core<F, R>(f: F) -> R
where
    F: FnOnce(&mut BrowserCore) -> R,
{
    let mut guard = CORE.lock().unwrap_or_else(|e| e.into_inner());
    if guard.is_none() {
        *guard = Some(BrowserCore::new());
    }
    f(guard.as_mut().unwrap())
}

/// Allocate a C string. Returns null on OOM.
fn to_c_string(s: impl AsRef<str>) -> *mut c_char {
    match CString::new(s.as_ref()) {
        Ok(c) => c.into_raw(),
        Err(_) => ptr::null_mut(),
    }
}

/// Free a string previously returned by this FFI.
///
/// # Safety
///
/// `s` must be null or a pointer previously returned by this FFI, and must not be freed twice.
#[no_mangle]
pub unsafe extern "C" fn rb_string_free(s: *mut c_char) {
    if !s.is_null() {
        drop(CString::from_raw(s));
    }
}

/// Normalize an address (search query or URL). Returns a newly allocated string
/// or null on error. Caller must free with `rb_string_free`.
///
/// # Safety
///
/// `input` must be a valid, NUL-terminated C string (or null).
#[no_mangle]
pub unsafe extern "C" fn rb_normalize_address(input: *const c_char) -> *mut c_char {
    if input.is_null() {
        return ptr::null_mut();
    }
    let cstr = CStr::from_ptr(input);
    let Ok(s) = cstr.to_str() else {
        return ptr::null_mut();
    };
    match normalize_address(s) {
        Ok(url) => to_c_string(url.as_str()),
        Err(_) => ptr::null_mut(),
    }
}

/// Open a new tab. Returns tab id (UUID string) or null on error.
///
/// # Safety
///
/// `address` must be a valid, NUL-terminated C string (or null).
#[no_mangle]
pub unsafe extern "C" fn rb_open_tab(address: *const c_char, private: bool) -> *mut c_char {
    if address.is_null() {
        return ptr::null_mut();
    }
    let Ok(s) = CStr::from_ptr(address).to_str() else {
        return ptr::null_mut();
    };
    with_core(|core| match core.open_tab(s, private) {
        Ok(tab) => to_c_string(&tab.id),
        Err(_) => ptr::null_mut(),
    })
}

/// List installed extensions as a simple JSON array string.
/// Caller must free the result.
///
/// # Safety
///
/// `extensions_dir` must be a valid, NUL-terminated C string (or null).
#[no_mangle]
pub unsafe extern "C" fn rb_list_extensions(extensions_dir: *const c_char) -> *mut c_char {
    let dir = if extensions_dir.is_null() {
        "extensions".to_string()
    } else {
        match CStr::from_ptr(extensions_dir).to_str() {
            Ok(s) => s.to_string(),
            Err(_) => return ptr::null_mut(),
        }
    };

    let mgr = match ExtensionManager::new(dir) {
        Ok(m) => m,
        Err(_) => return ptr::null_mut(),
    };

    match mgr.installed() {
        Ok(list) => {
            let items: Vec<serde_json::Value> = list
                .into_iter()
                .map(|e| {
                    serde_json::json!({
                        "name": e.name,
                        "version": e.version,
                        "description": e.description,
                        "enabled": e.enabled,
                        "manifest_version": e.manifest_version,
                    })
                })
                .collect();
            to_c_string(serde_json::to_string(&items).unwrap_or_else(|_| "[]".into()))
        }
        Err(_) => ptr::null_mut(),
    }
}

/// Install an extension archive (ZIP or CRX3). Returns JSON of the installed
/// extension or null on error.
///
/// # Safety
///
/// `archive_path` and `extensions_dir` must be valid, NUL-terminated C strings (or null).
#[no_mangle]
pub unsafe extern "C" fn rb_install_extension(
    archive_path: *const c_char,
    extensions_dir: *const c_char,
) -> *mut c_char {
    if archive_path.is_null() {
        return ptr::null_mut();
    }
    let archive = match CStr::from_ptr(archive_path).to_str() {
        Ok(s) => s,
        Err(_) => return ptr::null_mut(),
    };
    let dir = if extensions_dir.is_null() {
        "extensions".to_string()
    } else {
        match CStr::from_ptr(extensions_dir).to_str() {
            Ok(s) => s.to_string(),
            Err(_) => return ptr::null_mut(),
        }
    };

    let mgr = match ExtensionManager::new(dir) {
        Ok(m) => m,
        Err(_) => return ptr::null_mut(),
    };

    match mgr.install(std::path::Path::new(archive)) {
        Ok(ext) => {
            let v = serde_json::json!({
                "name": ext.name,
                "version": ext.version,
                "description": ext.description,
                "enabled": ext.enabled,
                "root": ext.root,
            });
            to_c_string(v.to_string())
        }
        Err(_) => ptr::null_mut(),
    }
}

/// Enable or disable an extension by name.
/// Returns 1 on success, 0 on failure.
///
/// # Safety
///
/// `name` and `extensions_dir` must be valid, NUL-terminated C strings (or null).
#[no_mangle]
pub unsafe extern "C" fn rb_set_extension_enabled(
    name: *const c_char,
    enabled: bool,
    extensions_dir: *const c_char,
) -> i32 {
    if name.is_null() {
        return 0;
    }
    let name = match CStr::from_ptr(name).to_str() {
        Ok(s) => s,
        Err(_) => return 0,
    };
    let dir = if extensions_dir.is_null() {
        "extensions".to_string()
    } else {
        match CStr::from_ptr(extensions_dir).to_str() {
            Ok(s) => s.to_string(),
            Err(_) => return 0,
        }
    };

    let mgr = match ExtensionManager::new(dir) {
        Ok(m) => m,
        Err(_) => return 0,
    };

    match mgr.set_enabled(name, enabled) {
        Ok(()) => 1,
        Err(_) => 0,
    }
}
