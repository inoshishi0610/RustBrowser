use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Serialize, Deserialize, Default)]
pub struct PermissionGrant {
    pub extension_name: String,
    pub granted_api: Vec<String>,
    pub granted_hosts: Vec<String>,
}

impl PermissionGrant {
    pub fn allows_api(&self, api: &str) -> bool {
        self.granted_api.iter().any(|x| x == api)
    }

    pub fn allows_host(&self, host: &str) -> bool {
        self.granted_hosts
            .iter()
            .any(|p| p == "<all_urls>" || p == host)
    }

    pub fn grant_api(&mut self, api: &str) {
        if !self.granted_api.iter().any(|x| x == api) {
            self.granted_api.push(api.into());
        }
    }

    pub fn revoke_api(&mut self, api: &str) {
        self.granted_api.retain(|x| x != api);
    }
}
