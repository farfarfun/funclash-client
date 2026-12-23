use flutter_rust_bridge::frb;
use funclash_profile::profile;

#[frb]
pub fn convert_subscription(path: String) -> Option<Vec<u8>> {
    profile::convert_subscription(std::fs::read(path).ok()?)
}

#[frb]
pub fn convert_share_links(links: Vec<String>, reserved: Vec<String>) -> Option<(String, Vec<u8>)> {
    profile::convert_share_links(&links, reserved)
}

#[frb]
pub fn parse_profile(bytes: Vec<u8>) -> Option<String> {
    let text = std::str::from_utf8(&bytes).ok()?;
    Some(funclash_profile::read_mapping(text).ok()?.to_string())
}

#[frb]
pub fn prepare_profile(request: String) -> Result<(PreparedProfile, String), String> {
    funclash_profile::prepare_profile(&request)
        .map(|(profile, digest)| (PreparedProfile { inner: profile }, digest))
}

#[frb(opaque)]
pub struct PreparedProfile {
    inner: funclash_profile::PreparedProfile,
}

impl PreparedProfile {
    pub fn preview(&self) -> Result<String, String> {
        self.inner.preview()
    }

    pub fn write_to(&self, path: String) -> Result<(), String> {
        self.inner.write_to(path)
    }
}

#[frb]
pub fn allocate_proxy_names(names: Vec<String>, reserved: Vec<String>) -> Vec<String> {
    profile::allocate_names(names, reserved)
}

#[frb]
pub fn plan_proxy_import(request: String) -> Option<String> {
    profile::plan_import(&request)
}

#[frb]
pub fn delay_order(delays: Vec<i32>, groups: Vec<u8>, sizes: Vec<u32>) -> Option<Vec<u32>> {
    profile::delay_order(&delays, &groups, &sizes)
}

#[frb(opaque)]
#[derive(Default)]
pub struct LogSummary {
    inner: funclash_profile::LogSummary,
}

impl LogSummary {
    #[frb(sync)]
    pub fn create() -> Self {
        Self::default()
    }

    #[frb(sync)]
    pub fn append(&mut self, entries: Vec<(String, String)>) {
        self.inner.append(entries);
    }

    #[frb(sync)]
    pub fn csv(&self) -> String {
        self.inner.csv()
    }
}
