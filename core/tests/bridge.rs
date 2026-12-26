use funclash_core::Core;
use serde_json::{Value, json};
use std::{fs, path::Path};

async fn call(core: &Core, method: &str, arguments: Value) -> Value {
    let request = json!({"id":"42","method":method,"arguments":arguments}).to_string();
    let reply = core.reply(core.decode(request.as_bytes())).await;
    let response: Value = serde_json::from_slice(&reply).unwrap();
    assert_eq!(response["id"], "42");
    assert!(response["error"].is_null(), "{response}");
    response["result"].clone()
}

#[tokio::test]
async fn legacy_ports_and_international_domains_with_bundled_geo_data() {
    let home = tempfile::tempdir().unwrap();
    let (tx, _rx) = tokio::sync::mpsc::channel(4);
    let core = Core::new(tx);
    call(&core, "initClash", json!({"home-dir":home.path()})).await;
    let assets = Path::new(env!("CARGO_MANIFEST_DIR")).join("../assets/data");
    let name = "GEOIP.metadb";
    fs::copy(assets.join(name), home.path().join(name)).unwrap();
    let proxy = json!({
        "name":"example","type":"hysteria2","server":"example.org","password":"example",
        "port":443,"ports":"8000-8010","mport":"8000-8010"
    });
    assert_eq!(
        call(&core, "validateProxies", json!([proxy])).await,
        json!([""])
    );
    let mut config = json!({
        "proxies":[proxy],
        "rules":["DOMAIN-SUFFIX,例子.test,example","GEOIP,CN,DIRECT","MATCH,REJECT"]
    });
    let path = home.path().join("config.yaml");
    fs::write(&path, config.to_string()).unwrap();
    assert_eq!(call(&core, "setupConfig", json!({})).await, "");
    assert!(call(&core, "getProxies", Value::Null).await["proxies"]["example"].is_object());
    assert_eq!(fs::read_to_string(&path).unwrap(), config.to_string());
    config["proxies"][0]["unknown-option"] = true.into();
    fs::write(path, config.to_string()).unwrap();
    let error = call(&core, "setupConfig", json!({})).await;
    assert!(
        error.as_str().unwrap().contains("unknown-option"),
        "{error}"
    );
    assert_eq!(
        call(&core, "getProxies", Value::Null).await,
        json!({"proxies":{},"all":[]})
    );
    assert_eq!(
        call(&core, "getExternalProviders", Value::Null).await,
        json!([])
    );
}

#[tokio::test]
async fn setup_select_and_reject_invalid_staged_config() {
    let home = tempfile::tempdir().unwrap();
    let (tx, _rx) = tokio::sync::mpsc::channel(4);
    let core = Core::new(tx);
    assert_eq!(
        call(&core, "initClash", json!({"home-dir":home.path()})).await,
        true
    );
    let yaml = include_str!("profile.json");
    fs::write(home.path().join("config.yaml.pending"), yaml).unwrap();
    assert_eq!(call(&core, "setupConfig", json!({"staged":true})).await, "");
    let first = call(&core, "getProxies", json!({"compact":true})).await;
    let request = json!({"compact":true, "revision":first["revision"],
        "selectionRevision":first["selectionRevision"]});
    assert_eq!(call(&core, "getProxies", request.clone()).await["unchanged"], true);
    let result = call(
        &core,
        "changeProxy",
        json!({"group-name":"pick","proxy-name":"REJECT"}),
    )
    .await;
    assert_eq!(result["changed"], true);
    assert_eq!(call(&core, "getProxies", request).await["selections"]["pick"], "REJECT");
    assert_eq!(
        call(&core, "watchRoute", json!(true)).await["picks"]["pick"],
        "REJECT"
    );
    fs::write(home.path().join("config.yaml.pending"), "mode: invalid").unwrap();
    assert_ne!(call(&core, "setupConfig", json!({"staged":true})).await, "");
    assert_eq!(
        fs::read_to_string(home.path().join("config.yaml")).unwrap(),
        yaml
    );
    assert_eq!(
        call(&core, "getProxies", Value::Null).await["proxies"]["pick"]["now"],
        "REJECT"
    );
    assert_eq!(call(&core, "shutdown", Value::Null).await, true);
    assert_eq!(call(&core, "getIsInit", Value::Null).await, false);
}

#[tokio::test]
async fn shared_engine_serves_probes_and_keeps_selection_on_failed_reload() {
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::TcpListener;

    let home = tempfile::tempdir().unwrap();
    let (tx, _rx) = tokio::sync::mpsc::channel(16);
    let core = Core::new(tx);
    call(&core, "initClash", json!({"home-dir":home.path()})).await;
    let guard = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let address = guard.local_addr().unwrap();
    let profile = json!({
        "mixed-port":address.port(),
        "proxy-groups":[{"name":"pick","type":"select","proxies":["REJECT","DIRECT"]}],
        "rules":["MATCH,pick"]
    });
    fs::write(home.path().join("config.yaml"), profile.to_string()).unwrap();
    let params = json!({"selected-map":{"pick":"DIRECT"}});
    assert_eq!(call(&core, "setupConfig", params).await, "");
    drop(guard);
    assert_eq!(call(&core, "startListener", Value::Null).await, true);
    for enabled in [true, false] {
        assert_eq!(call(&core, "updateConfig", json!({"allow-lan":enabled})).await, "");
        let state = call(&core, "networkReview", json!({"action":"state","port":address.port()})).await;
        assert_eq!(state["allowLan"], enabled);
    }
    let target = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let port = target.local_addr().unwrap().port();
    let conflict = call(&core, "updateConfig", json!({"mixed-port":port})).await;
    assert_eq!(conflict, format!("Address already in use (TCP 127.0.0.1:{port})"));
    assert!(TcpListener::bind(address).await.is_err());
    assert_eq!(fs::read_to_string(home.path().join("config.yaml")).unwrap(), profile.to_string());
    let server = tokio::spawn(async move {
        let (mut stream, _) = target.accept().await.unwrap();
        let mut buf = [0; 1024];
        stream.read(&mut buf).await.unwrap();
        stream
            .write_all(b"HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok")
            .await
            .unwrap();
    });
    let result = call(
        &core,
        "probe",
        json!({"url":format!("http://127.0.0.1:{port}/"),"timeout":3000,"max-body":64}),
    )
    .await;
    assert_eq!(result["body"], "ok", "{result}");
    assert_eq!(result["chains"], json!(["DIRECT", "pick"]));
    server.await.unwrap();
    assert_eq!(call(&core, "stopListener", Value::Null).await, true);
    assert_eq!(call(&core, "updateConfig", json!({"mixed-port":port})).await, "");
    let saved: Value = serde_json::from_slice(&fs::read(home.path().join("config.yaml")).unwrap()).unwrap();
    assert_eq!(saved["mixed-port"], port);
    assert_eq!(
        call(&core, "getProxies", Value::Null).await["proxies"]["pick"]["now"],
        "DIRECT"
    );
    tokio::time::timeout(std::time::Duration::from_secs(2), async {
        while TcpListener::bind(address).await.is_err() {
            tokio::task::yield_now().await;
        }
    })
    .await
    .unwrap();
}

#[tokio::test]
async fn direct_download_is_excluded_from_proxy_totals_and_reset() {
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::{TcpListener, TcpStream};
    let home = tempfile::tempdir().unwrap();
    let (tx, mut rx) = tokio::sync::mpsc::channel(16);
    let core = Core::new(tx);
    call(&core, "initClash", json!({"home-dir":home.path()})).await;
    let proxy = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let address = proxy.local_addr().unwrap();
    let server = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let target = server.local_addr().unwrap();
    fs::write(
        home.path().join("config.yaml"),
        json!({"mixed-port":address.port(),"rules":["MATCH,DIRECT"]}).to_string(),
    )
    .unwrap();
    drop(proxy);
    call(&core, "startListener", Value::Null).await;
    assert_eq!(call(&core, "setupConfig", json!({})).await, "");
    assert_eq!(
        call(&core, "updateConfig", json!({"mode":"direct"})).await,
        ""
    );
    let peer = tokio::spawn(async move {
        let (mut socket, _) = server.accept().await.unwrap();
        let mut buf = [0; 1024];
        assert!(socket.read(&mut buf).await.unwrap() > 0);
        socket
            .write_all(b"HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok")
            .await
            .unwrap();
    });
    tokio::time::timeout(std::time::Duration::from_secs(5), async {
        let mut stream = TcpStream::connect(address).await.unwrap();
        stream
            .write_all(
                format!(
                    "GET http://{target}/ HTTP/1.1\r\nHost: {target}\r\nConnection: close\r\n\r\n"
                )
                .as_bytes(),
            )
            .await
            .unwrap();
        let mut body = String::new();
        stream.read_to_string(&mut body).await.unwrap();
        assert!(body.ends_with("ok"), "{body}");
        peer.await.unwrap();
        let event: Value = serde_json::from_slice(&rx.recv().await.unwrap()).unwrap();
        assert_eq!(event["arguments"][0]["type"], "request");
    })
    .await
    .unwrap();
    assert!(
        call(&core, "getTotalTraffic", json!(false)).await["down"]
            .as_u64()
            .unwrap()
            > 0
    );
    assert_eq!(
        call(&core, "getTotalTraffic", json!(true)).await,
        json!({"up":0,"down":0})
    );
    for proxy_only in [false, true] {
        let sample = call(&core, "getTrafficSnapshot", json!(proxy_only)).await;
        assert!(sample["rate"]["down"].is_number());
        let history = call(&core, "getTotalTraffic", json!({"history":proxy_only})).await;
        assert_eq!(history[0]["down"], sample["total"]["down"]);
        assert_eq!(
            sample["total"],
            call(&core, "getTotalTraffic", json!(proxy_only)).await
        );
    }
    call(&core, "resetTraffic", Value::Null).await;
    assert_eq!(
        call(&core, "getTrafficSnapshot", json!(false)).await["total"],
        json!({"up":0,"down":0})
    );
    assert_eq!(
        call(&core, "getTotalTraffic", json!(false)).await,
        json!({"up":0,"down":0})
    );
}
