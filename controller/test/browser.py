"""Exercise the original Flutter screens against an unmodified, separately installed host."""
import json
import os
import subprocess
import sys
import time
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Thread

from playwright.sync_api import sync_playwright
from websockets.sync.client import connect


class Subscription(BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("subscription-userinfo", "upload=0; download=2147483648; total=10737418240")
        self.end_headers()
        self.wfile.write(b"proxies:\n")
        for city in ["Tokyo", "Osaka", "Singapore", "Hong Kong", "Seoul", "London"]:
            for n in range(1, 5):
                self.wfile.write(f"  - {{name: '{city} {n:02}', type: socks5, server: 127.0.0.1, port: 9020}}\n".encode())


def seed(token, port):
    with connect("ws://127.0.0.1:8818/bridge", origin="http://127.0.0.1:8818") as ws:
        ws.send(json.dumps({"hello": {"protocol": 2, "token": token}}))
        assert "welcome" in json.loads(ws.recv(timeout=5))
        for method, args in [
            ("panel.importSubscription", {"label": "Home", "url": f"http://127.0.0.1:{port}/home"}),
            ("panel.importSubscription", {"label": "Office", "url": f"http://127.0.0.1:{port}/office"}),
            ("panel.setRunning", True),
        ]:
            ws.send(json.dumps({"c": "core", "p": {"id": method, "method": method, "arguments": args}}))
            while True:
                result = json.loads(ws.recv(timeout=10))["p"]
                if result.get("id") == method:
                    assert result.get("result"), method
                    break


def preview(browser, token, width, height):
    page = browser.new_page(viewport={"width": width, "height": height}, locale="en-US",
                            color_scheme="light" if width > 600 else "dark")
    errors, requests, responses = [], [], []
    page.on("pageerror", lambda e: (errors.append(e.name), print(e.name, e.message.replace(token, "***")[:300])))
    page.on("console", lambda m: print(m.type, m.text.replace(token, "***")[:400]))
    page.on("websocket", lambda socket: socket.on("framesent", lambda msg: requests.append(json.loads(msg).get("p", {}))))
    page.on("websocket", lambda socket: socket.on("framereceived", lambda msg: responses.append(json.loads(msg).get("p", {}))))
    page.goto("http://127.0.0.1:8818/#token=" + token)
    for _ in range(50):
        page.wait_for_timeout(300)
        if any(m.get("method") == "getProxies" for m in requests) or errors:
            break
    page.wait_for_timeout(1500)
    output = Path("build/screens")
    output.mkdir(exist_ok=True)
    page.screenshot(path=output / f"{width}-dashboard.png")
    actions = [("proxies", 106, 124), ("profiles", 106, 168), ("connections", 106, 212),
               ("tools", 106, 255), ("backups", 400, 330), ("back", 258, 28),
               ("remote", 400, 269), ("back", 258, 28), ("theme", 400, 213)] if width > 600 else [("profiles", 191, 799)]
    for name, x, y in actions:
        page.mouse.click(x, y)
        page.wait_for_timeout(800)
        if name == "proxies":
            page.mouse.click(520, 163)
            page.wait_for_timeout(900)
        if name == "profiles" and width == 1280:
            page.mouse.click(700, 111)
            page.wait_for_timeout(900)
        if name != "back":
            page.screenshot(path=output / f"{width}-{name}.png")
    if width == 1280:
        page.mouse.click(500, 536)
        page.wait_for_timeout(1000)
        prefs = page.evaluate("() => Object.entries(localStorage).filter(([k])=>k.includes('appearance'))")
        assert prefs and "dark" in prefs[0][1] and token not in prefs[0][1]
        prior = len(requests)
        page.reload()
        for _ in range(40):
            page.wait_for_timeout(300)
            if any(m.get("method") == "getProxies" for m in requests[prior:]):
                break
        assert any(m.get("method") == "getProxies" for m in requests[prior:])
        page.wait_for_timeout(800)
        page.screenshot(path=output / "1280-reload.png")
    print(width, [m.get("method") or "watch" for m in requests][:24])
    assert not errors, errors
    assert not any("error" in payload for payload in responses)
    if width == 1280:
        assert any(m.get("method") == "panel.activity" for m in requests)
        states = [r["service"] for r in responses if "service" in r]
        assert any(s["profiles"][0]["picks"].get("Proxy") == "Tokyo 02" for s in states)
        assert any(s["active"] == s["profiles"][1]["id"] for s in states)
    assert any(m.get("watchTraffic") for m in requests)
    assert any(m.get("method") == "getProxies" for m in requests)
    page.close()


with TemporaryDirectory() as data, HTTPServer(("127.0.0.1", 0), Subscription) as source:
    Thread(target=source.serve_forever, daemon=True).start()
    env = dict(os.environ, FUNCLASH_DATA=data, FUNCLASH_WEB=str(Path("build/web").resolve()),
               FUNCLASH_LISTEN="127.0.0.1:8818")
    process = subprocess.Popen([sys.argv[1], "serve"], env=env, stdout=subprocess.DEVNULL)
    try:
        path = Path(data, "owner.token")
        for _ in range(100):
            assert process.poll() is None
            if path.exists():
                break
            time.sleep(0.05)
        time.sleep(0.3)
        token = path.read_text().strip()
        seed(token, source.server_port)
        with sync_playwright() as playwright:
            browser = playwright.chromium.launch(channel="chrome", args=["--enable-unsafe-swiftshader"])
            preview(browser, token, 1280, 800)
            preview(browser, token, 390, 844)
            browser.close()
    finally:
        process.terminate()
        process.wait(timeout=5)
        source.shutdown()
