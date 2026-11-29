use crate::extensions::{Extension, ExtensionRegistry};
use crate::tabs::{Tab, TabStore};
use url::Url;

#[derive(Default)]
pub struct BrowserCore {
    tabs: TabStore,
    extensions: ExtensionRegistry,
}

impl BrowserCore {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn open_tab(&mut self, address: &str, private: bool) -> Result<Tab, String> {
        let url = normalize_address(address)?;
        Ok(self.tabs.create(url, private))
    }

    pub fn tabs(&self) -> &[Tab] {
        self.tabs.all()
    }

    pub fn close_tab(&mut self, id: &str) -> bool {
        self.tabs.close(id)
    }

    pub fn update_tab(
        &mut self,
        id: &str,
        address: &str,
        title: Option<&str>,
    ) -> Result<(), String> {
        let url = normalize_address(address)?;
        self.tabs.update(id, url, title)
    }

    pub fn install_extension_manifest(
        &mut self,
        manifest_json: &str,
        root: &str,
    ) -> Result<Extension, String> {
        let ext = Extension::from_manifest(manifest_json, root)?;
        self.extensions.add(ext.clone());
        Ok(ext)
    }

    pub fn set_extension_enabled(&mut self, name: &str, enabled: bool) -> bool {
        self.extensions.set_enabled(name, enabled)
    }

    pub fn extensions(&self) -> &[Extension] {
        self.extensions.all()
    }

    /// Legacy helper – respects both matches and exclude_matches.
    pub fn content_scripts_for(
        &self,
        address: &str,
    ) -> Result<Vec<(String, Vec<String>)>, String> {
        let bundles = self.injection_bundles_for(address)?;
        Ok(bundles
            .into_iter()
            .map(|b| (b.extension_name, b.javascript))
            .collect())
    }

    pub fn injection_bundles_for(
        &self,
        address: &str,
    ) -> Result<Vec<InjectionBundle>, String> {
        let url = normalize_address(address)?;
        let mut bundles = Vec::new();

        for ext in self.extensions.all().iter().filter(|e| e.enabled) {
            for cs in &ext.content_scripts {
                let matched = cs
                    .matches
                    .iter()
                    .any(|p| host_pattern_matches(p, &url));
                let excluded = cs
                    .exclude_matches
                    .iter()
                    .any(|p| host_pattern_matches(p, &url));

                if matched && !excluded {
                    bundles.push(InjectionBundle {
                        extension_name: ext.name.clone(),
                        javascript: cs
                            .js
                            .iter()
                            .map(|f| format!("{}/{}", ext.root, f))
                            .collect(),
                        css: cs
                            .css
                            .iter()
                            .map(|f| format!("{}/{}", ext.root, f))
                            .collect(),
                        run_at: cs
                            .run_at
                            .clone()
                            .unwrap_or_else(|| "document_idle".into()),
                    });
                }
            }
        }
        Ok(bundles)
    }
}

#[derive(Clone, Debug)]
pub struct InjectionBundle {
    pub extension_name: String,
    pub javascript: Vec<String>,
    pub css: Vec<String>,
    pub run_at: String,
}

pub fn normalize_address(input: &str) -> Result<Url, String> {
    let s = input.trim();
    if s.is_empty() {
        return Err("Address is empty".into());
    }

    // Treat space-containing input without scheme as a search query.
    if s.contains(' ') && !s.contains("://") {
        let q = encode_query(s);
        return Url::parse(&format!("https://www.google.com/search?q={q}"))
            .map_err(|e| e.to_string());
    }

    let candidate = if s.contains("://") {
        s.to_string()
    } else {
        format!("https://{s}")
    };

    let url = Url::parse(&candidate).map_err(|e| e.to_string())?;
    if !matches!(url.scheme(), "http" | "https") {
        return Err("Only HTTP and HTTPS navigation is supported".into());
    }
    Ok(url)
}

fn encode_query(s: &str) -> String {
    s.bytes()
        .map(|b| {
            if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.') {
                (b as char).to_string()
            } else {
                format!("%{b:02X}")
            }
        })
        .collect()
}

pub fn host_pattern_matches(pattern: &str, url: &Url) -> bool {
    if pattern == "<all_urls>" {
        return matches!(url.scheme(), "http" | "https");
    }

    let Some((scheme_pat, rest)) = pattern.split_once("://") else {
        return false;
    };
    if scheme_pat != "*" && scheme_pat != url.scheme() {
        return false;
    }

    let Some((host_pat, path_pat)) = rest.split_once('/') else {
        return false;
    };

    let host = url.host_str().unwrap_or("");
    let host_ok = host_pat == "*"
        || host_pat == host
        || host_pat
            .strip_prefix("*.")
            .is_some_and(|suffix| host == suffix || host.ends_with(&format!(".{suffix}")));

    if !host_ok {
        return false;
    }

    let path = format!("/{path_pat}");
    wildcard_match(&path, url.path()) || path == "/*"
}

fn wildcard_match(pattern: &str, value: &str) -> bool {
    let parts: Vec<&str> = pattern.split('*').collect();
    if parts.len() == 1 {
        return pattern == value;
    }

    let mut pos = 0usize;
    for (i, part) in parts.iter().enumerate() {
        if part.is_empty() {
            continue;
        }
        if let Some(found) = value[pos..].find(part) {
            if i == 0 && !pattern.starts_with('*') && found != 0 {
                return false;
            }
            pos += found + part.len();
        } else {
            return false;
        }
    }
    pattern.ends_with('*') || pos == value.len()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn address_normalization() {
        assert_eq!(
            normalize_address("example.com").unwrap().host_str(),
            Some("example.com")
        );
        assert!(normalize_address("").is_err());
        assert!(normalize_address("ftp://example.com").is_err());
    }

    #[test]
    fn search_query_normalization() {
        let u = normalize_address("rust programming").unwrap();
        assert_eq!(u.host_str(), Some("www.google.com"));
        assert!(u.query().unwrap_or("").contains("rust"));
    }

    #[test]
    fn match_all_http_https_only() {
        let u = Url::parse("https://site.test/page").unwrap();
        assert!(host_pattern_matches("<all_urls>", &u));
        assert!(host_pattern_matches("https://*.test/*", &u));
        assert!(!host_pattern_matches("http://*.test/*", &u));
    }

    #[test]
    fn match_patterns_respect_host_and_path_boundaries() {
        let page = Url::parse("https://sub.example.test/public/page").unwrap();
        assert!(host_pattern_matches("https://*.example.test/*", &page));
        assert!(host_pattern_matches("https://sub.example.test/public/*", &page));
        assert!(!host_pattern_matches("https://example.test/private/*", &page));

        let other = Url::parse("https://notexample.test/public/page").unwrap();
        assert!(!host_pattern_matches("https://*.example.test/*", &other));
    }
}

#[cfg(test)]
mod extension_injection_tests {
    use super::*;

    #[test]
    fn excluded_content_script_not_injected() {
        let mut core = BrowserCore::new();
        let m = r#"{
            "manifest_version": 3,
            "name": "Filter",
            "version": "1",
            "content_scripts": [{
                "matches": ["https://example.com/*"],
                "exclude_matches": ["https://example.com/private/*"],
                "js": ["x.js"]
            }]
        }"#;
        core.install_extension_manifest(m, "/ext").unwrap();

        assert_eq!(
            core.injection_bundles_for("https://example.com/private/1")
                .unwrap()
                .len(),
            0
        );
        assert_eq!(
            core.injection_bundles_for("https://example.com/public")
                .unwrap()
                .len(),
            1
        );

        // content_scripts_for should also respect excludes
        assert_eq!(
            core.content_scripts_for("https://example.com/private/1")
                .unwrap()
                .len(),
            0
        );
    }
}
