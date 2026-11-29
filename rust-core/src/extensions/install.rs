use super::manifest::{resource_path, Extension};
use std::{
    fs,
    io::{self, Cursor},
    path::Path,
};
use zip::ZipArchive;

pub fn install_zip(zip_path: &Path, install_root: &Path) -> Result<Extension, String> {
    fs::create_dir_all(install_root).map_err(|e| e.to_string())?;
    let raw = fs::read(zip_path).map_err(|e| format!("Cannot open archive: {e}"))?;
    let zip_bytes = if raw.starts_with(b"Cr24") {
        if raw.len() < 12 {
            return Err("Truncated CRX header".into());
        }
        let version = u32::from_le_bytes([raw[4], raw[5], raw[6], raw[7]]);
        if version == 2 {
            return Err(
                "CRX2 signature container is not supported. Use a ZIP export of the extension."
                    .into(),
            );
        }
        if version != 3 {
            return Err(format!("Unsupported CRX container version: {version}"));
        }
        let header_len = u32::from_le_bytes([raw[8], raw[9], raw[10], raw[11]]) as usize;
        let start = 12usize
            .checked_add(header_len)
            .ok_or("Invalid CRX header length")?;
        if start >= raw.len() {
            return Err("CRX has no ZIP payload".into());
        }
        raw[start..].to_vec()
    } else {
        raw
    };
    let mut archive = ZipArchive::new(Cursor::new(zip_bytes))
        .map_err(|e| format!("Invalid ZIP/CRX archive: {e}"))?;
    let staging = install_root.join(format!("install-tmp-{}", uuid::Uuid::new_v4()));
    fs::create_dir_all(&staging).map_err(|e| e.to_string())?;
    let result = (|| -> Result<Extension, String> {
        if archive.len() > 5000 {
            return Err("Archive has too many files (limit 5000)".into());
        }
        let mut extracted_total = 0u64;
        for i in 0..archive.len() {
            let mut entry = archive.by_index(i).map_err(|e| e.to_string())?;
            if entry.size() > 25 * 1024 * 1024 {
                return Err(format!("File too large: {}", entry.name()));
            }
            extracted_total = extracted_total.saturating_add(entry.size());
            if extracted_total > 100 * 1024 * 1024 {
                return Err("Extension exceeds 100 MB extracted-size limit".into());
            }
            let name = entry.name().to_owned();
            let rel = Path::new(&name);
            if rel.is_absolute()
                || rel.components().any(|c| {
                    matches!(
                        c,
                        std::path::Component::ParentDir
                            | std::path::Component::RootDir
                            | std::path::Component::Prefix(_)
                    )
                })
            {
                return Err(format!("Unsafe archive path: {name}"));
            }
            let out = staging.join(rel);
            if entry.is_dir() {
                fs::create_dir_all(&out).map_err(|e| e.to_string())?;
            } else {
                if let Some(parent) = out.parent() {
                    fs::create_dir_all(parent).map_err(|e| e.to_string())?;
                }
                let mut dest = fs::File::create(&out).map_err(|e| e.to_string())?;
                io::copy(&mut entry, &mut dest).map_err(|e| e.to_string())?;
            }
        }
        let manifest_path = staging.join("manifest.json");
        if !manifest_path.exists() {
            return Err("Archive must contain manifest.json at its root.".into());
        }
        let json = fs::read_to_string(&manifest_path).map_err(|e| e.to_string())?;
        let ext = Extension::from_manifest(&json, staging.to_string_lossy().as_ref())?;
        // Verify all script/style/popup/worker references exist before committing.
        for cs in &ext.content_scripts {
            for rel in cs.js.iter().chain(cs.css.iter()) {
                let p = resource_path(&staging, rel)?;
                if !p.is_file() {
                    return Err(format!("Missing content-script resource: {rel}"));
                }
            }
        }
        if let Some(popup) = &ext.popup {
            let p = resource_path(&staging, popup)?;
            if !p.is_file() {
                return Err(format!("Popup file missing: {popup}"));
            }
        }
        if let Some(worker) = &ext.service_worker {
            let p = resource_path(&staging, worker)?;
            if !p.is_file() {
                return Err(format!("Service worker missing: {worker}"));
            }
        }
        let final_dir = install_root.join(slug(&ext.name));
        let backup = install_root.join(format!("install-backup-{}", uuid::Uuid::new_v4()));
        let had_existing = final_dir.exists();
        if had_existing {
            fs::rename(&final_dir, &backup)
                .map_err(|e| format!("Cannot move previous install aside: {e}"))?;
        }
        if let Err(error) = fs::rename(&staging, &final_dir) {
            if had_existing {
                let _ = fs::rename(&backup, &final_dir);
            }
            return Err(format!("Cannot commit extension install: {error}"));
        }
        if had_existing {
            let _ = fs::remove_dir_all(&backup);
        }
        let mut committed = ext;
        committed.root = final_dir.to_string_lossy().into_owned();
        Ok(committed)
    })();
    if result.is_err() {
        let _ = fs::remove_dir_all(&staging);
    }
    result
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
