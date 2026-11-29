use super::manifest::{validate_resource_path, Extension};
#[test]
fn accepts_mv3_basic_manifest() {
    let json = r#"{"manifest_version":3,"name":"Demo","version":"1.0","content_scripts":[{"matches":["https://example.com/*"],"js":["script.js"]}]}"#;
    assert!(Extension::from_manifest(json, "/tmp/demo").is_ok());
}
#[test]
fn rejects_manifest_v2() {
    let json = r#"{"manifest_version":2,"name":"Old","version":"1"}"#;
    assert!(Extension::from_manifest(json, "/tmp/old").is_err());
}
#[test]
fn rejects_traversal_resource() {
    assert!(validate_resource_path("../secret.js").is_err());
    assert!(validate_resource_path("/absolute.js").is_err());
    assert!(validate_resource_path("scripts/main.js").is_ok());
}
