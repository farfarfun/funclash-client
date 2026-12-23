use flutter_rust_bridge::frb;

#[frb(opaque)]
pub struct LocalStore {
    inner: funclash_storage::Store,
}

impl LocalStore {
    pub fn open(path: String) -> Result<Self, String> {
        funclash_storage::Store::open(&path).map(|inner| Self { inner })
    }

    pub fn snapshot(&self, path: String) -> Result<(), String> {
        self.inner.snapshot(&path)
    }
}
