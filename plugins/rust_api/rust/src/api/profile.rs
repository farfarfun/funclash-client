use flutter_rust_bridge::frb;
use md5::{Digest, Md5};

#[frb]
pub fn convert_subscription(path: String) -> Option<Vec<u8>> {
    crate::profile::convert_subscription(std::fs::read(path).ok()?)
}

#[frb]
pub fn convert_share_links(links: Vec<String>, reserved: Vec<String>) -> Option<(String, Vec<u8>)> {
    crate::profile::convert_share_links(&links, reserved)
}

#[frb]
pub fn profile_digest(yaml: Vec<u8>) -> String {
    format!("{:x}", Md5::digest(yaml))
}

#[frb]
pub fn assemble_profile(
    before: Vec<u8>,
    rules: Vec<u8>,
    rule_count: u32,
    after: Vec<u8>,
    added: Vec<(String, bool)>,
    match_target: Option<String>,
) -> Option<(PreparedProfile, String)> {
    let yaml = crate::profile::assemble(
        before,
        &rules,
        rule_count,
        &after,
        added,
        match_target.as_deref(),
    )?;
    let digest = format!("{:x}", Md5::digest(&yaml));
    Some((PreparedProfile { yaml }, digest))
}

#[frb(opaque)]
pub struct PreparedProfile {
    yaml: Vec<u8>,
}

impl PreparedProfile {
    pub fn preview(&self) -> Result<String, String> {
        String::from_utf8(self.yaml.clone()).map_err(|e| e.to_string())
    }

    pub fn write_to(&self, path: String) -> Result<(), String> {
        use std::io::Write;
        let mut file = std::fs::File::create(path).map_err(|e| e.to_string())?;
        file.write_all(&self.yaml)
            .and_then(|_| file.sync_all())
            .map_err(|e| e.to_string())
    }
}

#[frb]
pub fn allocate_proxy_names(names: Vec<String>, reserved: Vec<String>) -> Vec<String> {
    crate::profile::allocate_names(names, reserved)
}

#[frb]
pub fn plan_proxy_import(request: String) -> Option<String> {
    crate::profile::plan_import(&request)
}

#[frb]
pub fn delay_order(delays: Vec<i32>, groups: Vec<u8>, sizes: Vec<u32>) -> Option<Vec<u32>> {
    crate::profile::delay_order(&delays, &groups, &sizes)
}
