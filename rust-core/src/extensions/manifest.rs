use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ExtensionManifest {
    pub manifest_version: u32,
    pub name: String,
    pub version: String,
    #[serde(default)]
    pub description: String,
    #[serde(default)]
    pub permissions: Vec<String>,
    #[serde(default)]
    pub optional_permissions: Vec<String>,
    #[serde(default)]
    pub host_permissions: Vec<String>,
    #[serde(default)]
    pub content_scripts: Vec<ContentScript>,
    #[serde(default)]
    pub action: Option<ActionConfig>,
    #[serde(default)]
    pub background: Option<BackgroundConfig>,
    #[serde(default)]
    pub options_page: Option<String>,
    #[serde(default)]
    pub icons: serde_json::Value,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ContentScript {
    #[serde(default)]
    pub matches: Vec<String>,
    #[serde(default)]
    pub exclude_matches: Vec<String>,
    #[serde(default)]
    pub js: Vec<String>,
    #[serde(default)]
    pub css: Vec<String>,
    #[serde(default)]
    pub run_at: Option<String>,
    #[serde(default)]
    pub all_frames: bool,
    #[serde(default)]
    pub match_about_blank: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ActionConfig {
    #[serde(default)]
    pub default_popup: Option<String>,
    #[serde(default)]
    pub default_title: Option<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct BackgroundConfig {
    #[serde(default)]
    pub service_worker: Option<String>,
    #[serde(default)]
    pub scripts: Option<Vec<String>>,
    #[serde(default)]
    pub persistent: Option<bool>,
    #[serde(default, rename = "type")]
    pub type_: Option<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Extension {
    pub name: String,
    pub version: String,
    pub description: String,
    pub manifest_version: u32,
    pub permissions: Vec<String>,
    pub optional_permissions: Vec<String>,
    pub host_permissions: Vec<String>,
    pub content_scripts: Vec<ContentScript>,
    pub popup: Option<String>,
    pub service_worker: Option<String>,
    pub options_page: Option<String>,
    pub root: String,
    pub enabled: bool,
}

impl Extension {
    pub fn from_manifest(json: &str, root: &str) -> Result<Self, String> {
        let m: ExtensionManifest =
            serde_json::from_str(json).map_err(|e| format!("Invalid manifest.json: {e}"))?;
        if m.manifest_version != 3 {
            return Err("Only Manifest V3 is supported by this runtime.".into());
        }
        if m.name.trim().is_empty() || m.version.trim().is_empty() {
            return Err("Manifest must include name and version.".into());
        }
        let paths = m
            .content_scripts
            .iter()
            .flat_map(|cs| cs.js.iter().chain(cs.css.iter()))
            .chain(m.action.iter().filter_map(|a| a.default_popup.as_ref()))
            .chain(
                m.background
                    .iter()
                    .filter_map(|b| b.service_worker.as_ref()),
            )
            .chain(m.options_page.iter());
        for p in paths {
            validate_resource_path(p)?;
        }
        Ok(Self {
            name: m.name,
            version: m.version,
            description: m.description,
            manifest_version: m.manifest_version,
            permissions: m.permissions,
            optional_permissions: m.optional_permissions,
            host_permissions: m.host_permissions,
            content_scripts: m.content_scripts,
            popup: m.action.and_then(|a| a.default_popup),
            service_worker: m.background.and_then(|b| b.service_worker),
            options_page: m.options_page,
            root: root.into(),
            enabled: true,
        })
    }
}

pub fn validate_resource_path(path: &str) -> Result<(), String> {
    let p = Path::new(path);
    if path.trim().is_empty()
        || p.is_absolute()
        || path.contains('\\')
        || p.components().any(|c| {
            matches!(
                c,
                std::path::Component::ParentDir
                    | std::path::Component::RootDir
                    | std::path::Component::Prefix(_)
            )
        })
    {
        return Err(format!("Unsafe extension resource path: {path}"));
    }
    Ok(())
}

pub fn resource_path(root: &Path, relative: &str) -> Result<PathBuf, String> {
    validate_resource_path(relative)?;
    let full = root.join(relative);
    if !full.starts_with(root) {
        return Err("Resource path escaped extension directory".into());
    }
    Ok(full)
}

#[derive(Default)]
pub struct ExtensionRegistry {
    extensions: Vec<Extension>,
}

impl ExtensionRegistry {
    pub fn add(&mut self, e: Extension) {
        self.extensions.retain(|x| x.name != e.name);
        self.extensions.push(e);
    }

    pub fn all(&self) -> &[Extension] {
        &self.extensions
    }

    pub fn set_enabled(&mut self, name: &str, enabled: bool) -> bool {
        if let Some(e) = self.extensions.iter_mut().find(|e| e.name == name) {
            e.enabled = enabled;
            true
        } else {
            false
        }
    }

    pub fn find(&self, name: &str) -> Option<&Extension> {
        self.extensions.iter().find(|e| e.name == name)
    }
}
