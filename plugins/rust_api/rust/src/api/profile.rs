use flutter_rust_bridge::{frb, DartFnFuture};
use funclash_profile::profile;

#[frb(sync)]
pub fn desktop_panel_allows(method: String) -> bool {
    funclash_profile::panel::desktop_allows(&method)
}

#[frb(sync)]
pub fn accepts_panel_target(
    method: String,
    id: String,
    active: Option<String>,
    profiles: Vec<String>,
) -> bool {
    funclash_profile::panel::accepts_target(&method, &id, active.as_deref(), &profiles)
}

#[frb]
pub fn convert_subscription(path: String) -> Option<Vec<u8>> {
    profile::convert_subscription(std::fs::read(path).ok()?)
}

#[frb]
pub fn convert_share_links(links: Vec<String>, reserved: Vec<String>) -> Option<(String, Vec<u8>)> {
    profile::convert_share_links(&links, reserved)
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
pub fn plan_proxy_import(bytes: Vec<u8>, request: String) -> Option<String> {
    profile::plan_import(&bytes, &request)
}

#[frb]
pub fn process_profile_request(request: String) -> Result<String, String> {
    funclash_profile::process_request(&request).ok_or_else(|| "invalid API request".to_owned())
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

#[frb(sync)]
pub fn route_decision(request: String) -> Result<String, String> {
    funclash_profile::route::decide(&request).ok_or_else(|| "invalid route state".to_owned())
}

#[frb(sync)]
pub fn profile_decision(request: String) -> Result<String, String> {
    process_profile_request(request)
}

#[frb(opaque)]
#[derive(Default)]
pub struct SubscriptionUpdates {
    inner: funclash_profile::updates::Updates,
}

impl SubscriptionUpdates {
    #[frb(sync)]
    pub fn create() -> Self {
        Self::default()
    }

    #[frb(sync)]
    pub fn step(&self, request: String) -> Result<String, String> {
        self.inner.step(&request)
    }

    pub fn capture(&self, ticket: u32, path: String) -> Result<(), String> {
        self.inner.capture(ticket, &path)
    }

    pub fn stage_previous(&self, request: String, path: String) -> Result<(), String> {
        self.inner.stage_previous(&request, &path)
    }
}

#[frb(opaque)]
#[derive(Default)]
pub struct ProxyPicks {
    inner: funclash_profile::picks::Picks,
}

impl ProxyPicks {
    #[frb(sync)]
    pub fn create() -> Self {
        Self::default()
    }

    #[frb(sync)]
    pub fn choose(&self, group: String, current: String) -> u32 {
        self.inner.choose(group, current)
    }

    pub async fn run(
        &self,
        token: u32,
        profile: String,
        active: Option<String>,
        group: String,
        next: String,
        port: impl Fn(String, String) -> DartFnFuture<bool> + Send + Sync + 'static,
    ) -> String {
        self.inner
            .run(
                token,
                &profile,
                active.as_deref(),
                &group,
                &next,
                |op, member| port(op.to_owned(), member.to_owned()),
            )
            .await
            .to_owned()
    }
}

#[frb(opaque)]
#[derive(Default)]
pub struct RunIntents {
    inner: funclash_profile::lifecycle::Intents,
}

impl RunIntents {
    #[frb(sync)]
    pub fn create() -> Self {
        Self::default()
    }

    #[frb(sync)]
    pub fn step(&mut self, request: String) -> Result<String, String> {
        self.inner.step(&request)
    }
}
