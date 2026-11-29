pub mod browser;
pub mod extensions;
pub mod ffi;
pub mod storage;
pub mod tabs;

pub use browser::{normalize_address, BrowserCore, InjectionBundle};
