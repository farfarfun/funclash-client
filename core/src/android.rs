use super::Core;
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
use tokio::sync::{Mutex, mpsc};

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
    env: JNIEnv,
    _this: JObject,
    fd: jint,
    mtu: jint,
    ipv6: jboolean,
    hijack: jboolean,
    addresses: JByteArray,
) -> jboolean {
    if fd < 0 {
        return 0;
    }
    // ParcelFileDescriptor.detachFd transfers ownership even when setup fails.
    let fd = unsafe { OwnedFd::from_raw_fd(fd) };
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(move || {
        let Ok(data) = env.convert_byte_array(&addresses) else {
            return 0;
        };
        BRIDGE.runtime.block_on(
            BRIDGE
                .core
                .start_tun(fd, mtu, ipv6 != 0, hijack != 0, &data),
        ) as jboolean
    }))
    .unwrap_or(0)
}

#[unsafe(no_mangle)]
extern "system" fn Java_com_farfarfun_funclash_core_Core_stopTun(_env: JNIEnv, _this: JObject) {
    let _ = std::panic::catch_unwind(|| {
        BRIDGE.runtime.block_on(BRIDGE.core.stop_tun());
    });
}
