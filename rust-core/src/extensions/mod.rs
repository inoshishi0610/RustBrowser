pub mod install;
pub mod manager;
pub mod manifest;
pub mod permissions;
pub use manifest::{Extension, ExtensionManifest, ExtensionRegistry};
#[cfg(test)] mod tests;
