use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::HashMap;
use std::path::Path;

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct ExtensionStorage {
    data: HashMap<String, Value>,
}

impl ExtensionStorage {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn get(&self, key: &str) -> Option<&Value> {
        self.data.get(key)
    }

    pub fn set(&mut self, key: impl Into<String>, value: Value) {
        self.data.insert(key.into(), value);
    }

    pub fn remove(&mut self, key: &str) -> Option<Value> {
        self.data.remove(key)
    }

    pub fn clear(&mut self) {
        self.data.clear();
    }

    pub fn snapshot(&self) -> &HashMap<String, Value> {
        &self.data
    }

    pub fn len(&self) -> usize {
        self.data.len()
    }

    pub fn is_empty(&self) -> bool {
        self.data.is_empty()
    }
}

/// Read a JSON key/value store from disk. Missing files are treated as an empty store.
pub fn load_from_file(path: &Path) -> Result<ExtensionStorage, String> {
    if !path.exists() {
        return Ok(ExtensionStorage::default());
    }
    let bytes = std::fs::read(path).map_err(|e| format!("Storage read failed: {e}"))?;
    serde_json::from_slice(&bytes).map_err(|e| format!("Storage parse failed: {e}"))
}

/// Persist the store atomically using a temporary file in the same directory.
pub fn save_to_file(path: &Path, storage: &ExtensionStorage) -> Result<(), String> {
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    let temp = path.with_extension("tmp");
    let data = serde_json::to_vec_pretty(storage).map_err(|e| e.to_string())?;
    std::fs::write(&temp, data).map_err(|e| e.to_string())?;
    std::fs::rename(&temp, path).map_err(|e| e.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;
    use std::fs;
    use std::time::{SystemTime, UNIX_EPOCH};

    #[test]
    fn basic_get_set_remove() {
        let mut store = ExtensionStorage::new();
        assert!(store.is_empty());
        store.set("theme", json!("dark"));
        assert_eq!(store.get("theme"), Some(&json!("dark")));
        assert_eq!(store.len(), 1);
        store.remove("theme");
        assert!(store.get("theme").is_none());
    }

    #[test]
    fn roundtrip_file() {
        let dir = std::env::temp_dir().join(format!(
            "rb-storage-test-{}",
            SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        fs::create_dir_all(&dir).unwrap();
        let path = dir.join("store.json");

        let mut store = ExtensionStorage::new();
        store.set("count", json!(42));
        store.set("name", json!("demo"));
        save_to_file(&path, &store).unwrap();

        let loaded = load_from_file(&path).unwrap();
        assert_eq!(loaded.get("count"), Some(&json!(42)));
        assert_eq!(loaded.get("name"), Some(&json!("demo")));

        let _ = fs::remove_dir_all(&dir);
    }
}
