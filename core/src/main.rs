use anyhow::{Context, Result, ensure};
use funclash_core::Core;
use tokio::{
    io::{AsyncReadExt, AsyncWriteExt},
    sync::mpsc,
    task::JoinSet,
};

const MAX_FRAME: usize = 64 << 20;

fn main() -> Result<()> {
    let runtime = tokio::runtime::Runtime::new()?;
    let result = runtime.block_on(serve());
    // A blocking task can outlive the IPC owner and keep Runtime::drop waiting indefinitely.
    runtime.shutdown_timeout(std::time::Duration::from_secs(2));
    result
}

async fn serve() -> Result<()> {
    let address = std::env::args_os().nth(1).context("missing IPC address")?;
    #[cfg(unix)]
    let socket = tokio::net::UnixStream::connect(address).await?;
    #[cfg(windows)]
    let socket = tokio::net::windows::named_pipe::ClientOptions::new().open(address)?;
    let (mut rx, mut tx) = tokio::io::split(socket);
    let (send, mut output) = mpsc::channel(64);
    let core = Core::new(send.clone());
    let mut tasks = JoinSet::new();
    let reader = async {
        loop {
            let len = rx.read_u32_le().await? as usize;
            ensure!(len <= MAX_FRAME, "IPC frame exceeds limit");
            let mut data = vec![0; len];
            rx.read_exact(&mut data).await?;
            while tasks.try_join_next().is_some() {}
            if tasks.len() >= 128 {
                tasks.join_next().await;
            }
            let (core, send) = (core.clone(), send.clone());
            let call = core.decode(&data);
            tasks.spawn(async move {
                let result = core.reply(call).await;
                let _ = send.send(result).await;
            });
        }
        #[allow(unreachable_code)]
        Ok::<(), anyhow::Error>(())
    };
    let writer = async {
        while let Some(frame) = output.recv().await {
            if frame.len() > MAX_FRAME {
                continue;
            }
            tx.write_u32_le(frame.len() as u32).await?;
            tx.write_all(&frame).await?;
        }
        Ok(())
    };
    #[cfg(unix)]
    let mut terminate = tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate())?;
    #[cfg(unix)]
    let signal = terminate.recv();
    #[cfg(windows)]
    let signal = tokio::signal::ctrl_c();
    tokio::select! {
        result = reader => if result.as_ref().is_err_and(|e| e.downcast_ref::<std::io::Error>().is_some_and(|e|e.kind()==std::io::ErrorKind::UnexpectedEof)) { Ok(()) } else {result},
        result = writer => result,
        _ = signal => Ok(()),
    }
}
