use super::*;
use jni::{
    JNIEnv,
    objects::{JByteArray, JObject},
    sys::{jboolean, jbyteArray, jint, jlong},
};
use std::{
    os::fd::{FromRawFd, OwnedFd},
    sync::LazyLock,
};
use tokio::runtime::Runtime;

struct Bridge {
    runtime: Runtime,
    core: Core,
    events: Mutex<mpsc::Receiver<Vec<u8>>>,
}

static BRIDGE: LazyLock<Bridge> = LazyLock::new(|| {
    let (send, events) = mpsc::channel(128);
    Bridge {
        runtime: Runtime::new().expect("Tokio runtime"),
        core: Core::new(send),
        events: Mutex::new(events),
    }
});

pub struct Vpn {
    pub(super) fd: OwnedFd,
    config: Value,
}

pub fn configure(config: &mut Value, vpn: Option<&Vpn>) {
    config["tun"] = vpn.map_or_else(|| json!({"enable":false}), |v| v.config.clone());
}

#[unsafe(no_mangle)]
extern "system" fn Java_com_farfarfun_funclash_core_Core_invoke(
    env: JNIEnv,
    _this: JObject,
    input: JByteArray,
    seq: jlong,
) -> jbyteArray {
    std::panic::catch_unwind(|| {
        let data = env.convert_byte_array(&input).ok()?;
        let call = serde_json::from_slice(&data).unwrap_or_default();
        let reply = BRIDGE
            .runtime
            .block_on(BRIDGE.core.reply((seq as u64, call)));
        Some(env.byte_array_from_slice(&reply).ok()?.into_raw())
    })
    .ok()
    .flatten()
    .unwrap_or(std::ptr::null_mut())
}

#[unsafe(no_mangle)]
extern "system" fn Java_com_farfarfun_funclash_core_Core_nextEvent(
    env: JNIEnv,
    _this: JObject,
) -> jbyteArray {
    std::panic::catch_unwind(|| {
        let event = BRIDGE
            .runtime
            .block_on(async { BRIDGE.events.lock().await.recv().await })?;
        Some(env.byte_array_from_slice(&event).ok()?.into_raw())
    })
    .ok()
    .flatten()
    .unwrap_or(std::ptr::null_mut())
}

#[unsafe(no_mangle)]
extern "system" fn Java_com_farfarfun_funclash_core_Core_startTun(
    _env: JNIEnv,
    _this: JObject,
    fd: jint,
    mtu: jint,
    ipv6: jboolean,
    hijack: jboolean,
) -> jboolean {
    if fd < 0 {
        return 0;
    }
    // ParcelFileDescriptor.detachFd transfers ownership even when setup fails.
    let fd = unsafe { OwnedFd::from_raw_fd(fd) };
    std::panic::catch_unwind(move || {
        BRIDGE.runtime.block_on(async move {
            let mut dns = if hijack != 0 {
                vec!["any:53"]
            } else {
                vec!["198.18.0.2:53"]
            };
            if ipv6 != 0 && hijack == 0 {
                dns.push("[fdfe:dcba:9876::2]:53");
            }
            let config = json!({"enable":true,"mtu":mtu,"dns-hijack":dns,"auto-route":false});
            let core = &BRIDGE.core;
            let mut state = core.state.lock().await;
            if state.engine.is_none() {
                return 0;
            }
            let raw = state.config.clone();
            let picks = state.picks.clone();
            state.running = None;
            state.start_pending = true;
            state.vpn = Some(Vpn { fd, config });
            if core.apply(&mut state, raw, &picks, false).await.is_err() {
                state.vpn = None;
                state.start_pending = false;
                return 0;
            }
            1
        })
    })
    .unwrap_or(0)
}

#[unsafe(no_mangle)]
extern "system" fn Java_com_farfarfun_funclash_core_Core_stopTun(_env: JNIEnv, _this: JObject) {
    let _ = std::panic::catch_unwind(|| {
        BRIDGE.runtime.block_on(async {
            let mut state = BRIDGE.core.state.lock().await;
            if state.vpn.take().is_some() {
                state.running = None;
                state.start_pending = false;
                if let Some(engine) = &state.engine {
                    engine.close_connections();
                }
            }
        })
    });
}
