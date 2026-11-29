use serde::{Deserialize, Serialize};
use url::Url;
use uuid::Uuid;

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Tab {
    pub id: String,
    pub url: String,
    pub title: String,
    pub is_private: bool,
}

#[derive(Default)]
pub struct TabStore {
    tabs: Vec<Tab>,
}

impl TabStore {
    pub fn create(&mut self, url: Url, is_private: bool) -> Tab {
        let tab = Tab {
            id: Uuid::new_v4().to_string(),
            url: url.to_string(),
            title: url.host_str().unwrap_or("New Tab").to_string(),
            is_private,
        };
        self.tabs.push(tab.clone());
        tab
    }

    pub fn all(&self) -> &[Tab] {
        &self.tabs
    }

    pub fn close(&mut self, id: &str) -> bool {
        if let Some(i) = self.tabs.iter().position(|t| t.id == id) {
            self.tabs.remove(i);
            true
        } else {
            false
        }
    }

    pub fn update(
        &mut self,
        id: &str,
        url: Url,
        title: Option<&str>,
    ) -> Result<(), String> {
        let t = self
            .tabs
            .iter_mut()
            .find(|t| t.id == id)
            .ok_or_else(|| "Tab not found".to_string())?;
        t.url = url.to_string();
        t.title = title
            .unwrap_or_else(|| url.host_str().unwrap_or("Page"))
            .to_string();
        Ok(())
    }

    pub fn get(&self, id: &str) -> Option<&Tab> {
        self.tabs.iter().find(|t| t.id == id)
    }

    pub fn len(&self) -> usize {
        self.tabs.len()
    }

    pub fn is_empty(&self) -> bool {
        self.tabs.is_empty()
    }
}
