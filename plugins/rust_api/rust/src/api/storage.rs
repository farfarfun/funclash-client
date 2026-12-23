use flutter_rust_bridge::frb;

#[frb(opaque)]
pub struct LocalStore {
    inner: funclash_storage::Store,
}

impl LocalStore {
    pub fn open(path: String) -> Result<Self, String> {
        funclash_storage::Store::open(&path).map(|inner| Self { inner })
    }

    pub fn request(&self, request: String) -> Result<String, String> {
        self.inner.request(&request)
    }

    pub fn snapshot(&self, path: String) -> Result<(), String> {
        self.inner.snapshot(&path)
    }
}

pub fn process_backup(request: String) -> String {
    funclash_storage::archive(&request)
}

#[frb(opaque)]
pub struct DavRequest {
    inner: funclash_storage::DavRequest,
}

impl DavRequest {
    #[frb(sync)]
    pub fn start(
        base: String,
        user: String,
        password: String,
        method: String,
        path: String,
    ) -> Option<Self> {
        funclash_storage::DavRequest::new(&base, user, password, method, &path)
            .map(|inner| Self { inner })
    }

    #[frb(sync)]
    pub fn headers(&mut self) -> Option<(String, Option<String>)> {
        self.inner.headers()
    }

    #[frb(sync)]
    pub fn response(
        &mut self,
        status: u16,
        location: Option<String>,
        challenges: Vec<String>,
    ) -> Option<bool> {
        self.inner
            .response(status, location.as_deref(), &challenges)
    }
}
