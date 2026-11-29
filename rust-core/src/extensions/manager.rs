use super::{install::install_zip, manifest::Extension};
use serde::{Deserialize, Serialize};
use std::{
    fs,
    path::{Path, PathBuf},
};

#[derive(Serialize, Deserialize)]
pub struct ExtensionState {
    pub enabled: bool,
    #[serde(default)]
    pub granted_permissions: Vec<String>,
    #[serde(default)]
    pub granted_hosts: Vec<String>,
}

impl Default for ExtensionState {
    fn default() -> Self {
        Self {
            enabled: true,
            granted_permissions: vec![],
            granted_hosts: vec![],
        }
    }
}

#[derive(Default)]
pub struct ExtensionManager {
    root: PathBuf,
    states_path: PathBuf,
}

impl ExtensionManager {
    pub fn new(root: impl Into<PathBuf>) -> Result<Self, String> {
        let root = root.into();
        fs::create_dir_all(&root).map_err(|e| e.to_string())?;
        let states = root.join("extension-state.json");
        Ok(Self {
            root,
            states_path: states,
        })
    }

    pub fn install(&self, archive: &Path) -> Result<Extension, String> {
        install_zip(archive, &self.root)
    }

    pub fn installed(&self) -> Result<Vec<Extension>, String> {
        let states = self.load_states()?;
        let mut list = Vec::new();
        for entry in fs::read_dir(&self.root).map_err(|e| e.to_string())? {
            let p = entry.map_err(|e| e.to_string())?.path();
            if p.is_dir() && p.join("manifest.json").exists() {
                let json =
                    fs::read_to_string(p.join("manifest.json")).map_err(|e| e.to_string())?;
                let mut ext = Extension::from_manifest(&json, p.to_string_lossy().as_ref())?;
                ext.enabled = states
                    .get(&ext.name)
                    .map(|state| state.enabled)
                    .unwrap_or(true);
                list.push(ext);
            }
        }
        Ok(list)
    }

    pub fn set_enabled(&self, name: &str, enabled: bool) -> Result<(), String> {
        let dir = self.root.join(slug(name));
        if !dir.join("manifest.json").exists() {
            return Err(format!("Extension is not installed: {name}"));
        }
        let mut s = self.load_states()?;
        s.entry(name.to_string()).or_default().enabled = enabled;
        self.save_states(&s)
    }

    pub fn remove(&self, name: &str) -> Result<bool, String> {
        let dir = self.root.join(slug(name));
        if !dir.exists() {
            return Ok(false);
        }
        fs::remove_dir_all(dir).map_err(|e| e.to_string())?;
        let mut states = self.load_states()?;
        states.remove(name);
        self.save_states(&states)?;
        Ok(true)
    }

    pub fn state(&self, name: &str) -> Result<ExtensionState, String> {
        Ok(self.load_states()?.remove(name).unwrap_or_default())
    }

    pub fn grant(&self, name: &str, permission: &str, host: bool) -> Result<(), String> {
        let mut s = self.load_states()?;
        let state = s.entry(name.to_string()).or_default();
        let target = if host {
            &mut state.granted_hosts
        } else {
            &mut state.granted_permissions
        };
        if !target.iter().any(|p| p == permission) {
            target.push(permission.into());
        }
        self.save_states(&s)
    }

    fn load_states(&self) -> Result<std::collections::HashMap<String, ExtensionState>, String> {
        if !self.states_path.exists() {
            return Ok(Default::default());
        }
        serde_json::from_slice(&fs::read(&self.states_path).map_err(|e| e.to_string())?)
            .map_err(|e| e.to_string())
    }

    fn save_states(
        &self,
        s: &std::collections::HashMap<String, ExtensionState>,
    ) -> Result<(), String> {
        fs::write(
            &self.states_path,
            serde_json::to_vec_pretty(s).map_err(|e| e.to_string())?,
        )
        .map_err(|e| e.to_string())
    }
}

fn slug(name: &str) -> String {
    let s: String = name
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() {
                c.to_ascii_lowercase()
            } else {
                '-'
            }
        })
        .collect();
    let clean = s.trim_matches('-');
    if clean.is_empty() {
        "extension".into()
    } else {
        clean.into()
    }
}
