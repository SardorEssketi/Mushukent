"""Headless Chrome layout, accessibility and native gallery release gate.

python website/tool/check_browser.py --report .data/browser-after/results.json
Add --origin https://mushukistan.uz --capture-only for baseline screenshots.
Requires Chrome and websocket-client 1.9.0; no browser/runtime package is shipped.
"""

from __future__ import annotations

import argparse
import base64
import http.server
import json
import os
from pathlib import Path
import subprocess
import threading
import time
from urllib.request import urlopen
import uuid

import websocket


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--report", required=True, type=Path)
    parser.add_argument("--origin")
    parser.add_argument("--capture-only", action="store_true")
    parser.add_argument("--chrome", default=r"C:\Program Files\Google\Chrome\Application\chrome.exe")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[2]
    output = args.report.resolve().parent
    output.mkdir(parents=True, exist_ok=True)
    profile = output / ("chrome-" + uuid.uuid4().hex[:10])
    server = None
    if args.origin:
        origin = args.origin.rstrip("/")
    else:
        class Handler(http.server.SimpleHTTPRequestHandler):
            def __init__(self, *a, **kw):
                super().__init__(*a, directory=str(root / "website/dist"), **kw)
            def log_message(self, *a):
                pass
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        server.handle_error = lambda *a: None  # only this disposable server
        threading.Thread(target=server.serve_forever, daemon=True).start()
        origin = f"http://127.0.0.1:{server.server_port}"
    chrome = subprocess.Popen([args.chrome, "--headless=new", "--remote-debugging-port=0",
                               "--user-data-dir=" + str(profile), "--no-first-run",
                               "--no-default-browser-check", "--disable-background-networking", "about:blank"],
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                              creationflags=subprocess.CREATE_NO_WINDOW if os.name == "nt" else 0)
    report = {"origin": origin, "capture_only": args.capture_only, "passed": False,
              "checks": [], "runtime_errors": []}
    ws = None
    try:
        for _ in range(100):
            active = profile / "DevToolsActivePort"
            if active.exists():
                break
            time.sleep(.2)
        port = active.read_text().splitlines()[0]
        targets = json.load(urlopen(f"http://127.0.0.1:{port}/json", timeout=10))
        target = next(t for t in targets if t["type"] == "page")
        ws = websocket.create_connection(target["webSocketDebuggerUrl"], timeout=30, suppress_origin=True)
        counter = 0

        def cdp(method, params=None):
            nonlocal counter
            counter += 1
            ws.send(json.dumps({"id": counter, "method": method, "params": params or {}}))
            while True:
                value = json.loads(ws.recv())
                if value.get("method") == "Runtime.exceptionThrown":
                    report["runtime_errors"].append(value["params"]["exceptionDetails"])
                if value.get("id") == counter:
                    assert "error" not in value, value
                    return value.get("result", {})

        def evaluate(expression):
            value = cdp("Runtime.evaluate", {"expression": expression, "returnByValue": True})
            assert "exceptionDetails" not in value, value
            return value["result"].get("value")

        def wait(expression, timeout=20):
            end = time.time() + timeout
            while time.time() < end:
                if evaluate(expression):
                    return
                time.sleep(.15)
            raise AssertionError("Browser condition timed out: " + expression)

        def navigate(path):
            cdp("Page.navigate", {"url": origin + path})
            time.sleep(.25)
            wait("location.pathname === " + json.dumps(path) + ' && document.readyState === "complete"')

        def contrast():
            wait('''(() => {const hex=getComputedStyle(document.documentElement).getPropertyValue('--button').trim();const rgb='rgb('+[1,3,5].map(i=>parseInt(hex.slice(i,i+2),16)).join(', ')+')';return getComputedStyle(document.querySelector('.hero-actions .button-primary')).backgroundColor===rgb})()''')
            values = evaluate(r'''(() => {
              const rgb=s=>s.match(/[\d.]+/g).slice(0,3).map(Number);
              const l=c=>c.map(v=>v/255).map(v=>v<=.04045?v/12.92:((v+.055)/1.055)**2.4).reduce((a,v,i)=>a+v*[.2126,.7152,.0722][i],0);
              // The download card's colour is drawn by its cat-head SVG, so its text is measured on the accent fill.
              const onShape={'.get-card h3':'rgb(255, 106, 61)','.get-row p':'rgb(255, 106, 61)'};
              return ['.eyebrow','.hero-intro','.hero-qr p','.hero-qr b','.button-primary','.button-outline','.pc-name','.pc-body','.pc-place','.badge-lost','.badge-help','.badge-home','.section-sub','.status-what span','.post h3','.post-body>p','.post-seen span','.post-seen b','.status-help .pill-link','.bubble','.bubble-me','.note-text b','.note-text span','.note-text small','.step>p','.step-number','.forum-copy p','.forum-sections li+li','.forum-sections li:first-child','.topic-title','.topic-replies','.forum-topic .bubble','.final-cta h2','.cta-copy p','.button-light','.get-card h3','.get-row p','.button-ink','.footer-top p','.footer-top nav a','.footer-bottom','.language a[aria-current=page]'].map(selector=>{
                const node=document.querySelector(selector);let parent=onShape[selector]?null:node,bg=onShape[selector];
                while(parent){bg=getComputedStyle(parent).backgroundColor;if(bg!=='rgba(0, 0, 0, 0)'&&bg!=='transparent')break;parent=parent.parentElement;}
                const a=l(rgb(getComputedStyle(node).color)),b=l(rgb(bg));
                return {selector,ratio:(Math.max(a,b)+.05)/(Math.min(a,b)+.05)};
              });
            })()''')
            assert all(v["ratio"] >= 4.5 for v in values), values
            return values

        def screenshot(name, selector=None):
            options = {"format": "png", "captureBeyondViewport": bool(selector)}
            if selector:
                evaluate('document.activeElement.blur();document.querySelector(' + json.dumps(selector) + ').scrollIntoView({block:"start",behavior:"instant"})')
                time.sleep(.15)
                options["clip"] = evaluate('(() => {const r=document.querySelector(' + json.dumps(selector) + ').getBoundingClientRect();return {x:r.x+scrollX,y:r.y+scrollY,width:r.width,height:r.height,scale:1}})()')
            result = cdp("Page.captureScreenshot", options)
            (output / (name + ".png")).write_bytes(base64.b64decode(result["data"]))

        cdp("Page.enable")
        cdp("Runtime.enable")
        cdp("Page.addScriptToEvaluateOnNewDocument", {"source": "window.__landingCLS=0;new PerformanceObserver(list=>{for(const e of list.getEntries()) if(!e.hadRecentInput) window.__landingCLS+=e.value}).observe({type:'layout-shift',buffered:true});"})
        viewports = [(1280, 720), (1366, 768), (1440, 900), (1024, 768), (768, 1024), (390, 844), (320, 740)]
        for lang, path in [("ru", "/"), ("en", "/en/"), ("uz", "/uz/")]:
            for width, height in viewports:
                cdp("Emulation.setDeviceMetricsOverride", {"width": width, "height": height,
                                                          "deviceScaleFactor": 1, "mobile": width < 800})
                cdp("Emulation.setTouchEmulationEnabled", {"enabled": width < 800})
                navigate(path)
                evaluate('localStorage.setItem("mushukistan-site-theme","light");document.documentElement.dataset.theme="light"')
                time.sleep(.3)
                metric = evaluate('(() => {const b=document.querySelector(".hero-actions .button-primary").getBoundingClientRect();return {lang:document.documentElement.lang,width:innerWidth,scroll:document.documentElement.scrollWidth,hero_font:parseFloat(getComputedStyle(document.querySelector("h1")).fontSize),cta_bottom:b.bottom,cta_top:b.top,cta_href:document.querySelector(".hero-actions .button-primary").getAttribute("href")}})()')
                assert metric["lang"] == lang and metric["scroll"] <= width + 1, metric
                assert metric["cta_href"] == "https://play.google.com/store/apps/details?id=uz.mushukistan.app"
                if not args.capture_only and width >= 1000:
                    assert 0 <= metric["cta_top"] < metric["cta_bottom"] <= height - 8, metric
                if width in (1440, 390):
                    screenshot(f"{lang}-{width}-hero-light")
                if not args.capture_only:
                    metric["light_contrast"] = contrast()
                    evaluate('document.querySelectorAll("img").forEach(i=>{i.loading="eager"})')
                    wait('Array.from(document.querySelectorAll("picture img")).every(i=>i.complete&&i.naturalWidth>0)')
                    # The capture in the device frame keeps its native ratio; the map fragment and
                    # the demo-post photographs are crops.
                    geometry = evaluate('Array.from(document.querySelectorAll(".phone img")).map(i=>({width:i.clientWidth,height:i.clientHeight}))')
                    assert len(geometry) == 1 and all(abs(i["width"] / i["height"] - 540 / 1106) < .004 for i in geometry), geometry
                    assert evaluate('Array.from(document.querySelectorAll(".vig-map img, .photo img")).every(i=>getComputedStyle(i).objectFit==="cover")')
                    # Touch targets: every link and button is at least 44 px high (the 40 px header
                    # pill extends its target with a pseudo-element).
                    small = evaluate('Array.from(document.querySelectorAll("a,button")).filter(n=>n.offsetParent&&!n.classList.contains("button-small")&&!n.classList.contains("skip-link")).map(n=>({text:n.textContent.trim().slice(0,30),h:n.getBoundingClientRect().height})).filter(n=>n.h<43.5)')
                    assert not small, small
                    # The pinned posts stay inside the page; help and home drift only when motion
                    # is allowed, the lost post never moves.
                    cards = evaluate('Array.from(document.querySelectorAll(".pc")).map(n=>{const r=n.getBoundingClientRect();return {kind:n.className,left:r.left,right:r.right,animation:getComputedStyle(n).animationName,rotate:getComputedStyle(n).rotate}})')
                    assert len(cards) == 3 and all(c["left"] >= 0 and c["right"] <= width for c in cards), cards
                    assert [c["animation"] for c in cards] == ["none", "drift", "drift"] and cards[0]["rotate"] == "none", cards
                    # Stickers: chrome only, never on or next to a lost or help post (at least 24 px
                    # away from its box), and at most three in each section.
                    near = evaluate('''(() => {const gap=(a,b)=>Math.max(a.left-b.right,b.left-a.right,a.top-b.bottom,b.top-a.bottom,0);
                      const serious=Array.from(document.querySelectorAll(".pc-lost,.pc-help,.status-lost,.status-help,.note-lost")).map(n=>n.getBoundingClientRect());
                      return Array.from(document.querySelectorAll(".sticker")).filter(s=>s.getClientRects().length).map(s=>({cls:s.getAttribute("class"),gap:Math.min(...serious.map(r=>gap(s.getBoundingClientRect(),r)))})).filter(s=>s.gap<24)})()''')
                    assert not near, near
                    assert evaluate('Array.from(document.querySelectorAll("section")).every(s=>s.querySelectorAll(".sticker").length<=3)')
                    if width in (1440, 390):
                        for section in ("statuses", "how", "forum", "get"):
                            screenshot(f"{lang}-{width}-{section}-light", "#" + section)
                    cdp("Emulation.setEmulatedMedia", {"features": [{"name": "prefers-reduced-motion", "value": "reduce"}]})
                    assert evaluate('Array.from(document.querySelectorAll("*")).every(n=>getComputedStyle(n).animationName==="none")')
                    assert evaluate('getComputedStyle(document.documentElement).scrollBehavior') == "auto"
                    cdp("Emulation.setEmulatedMedia", {"features": []})
                    metric["layout_shift"] = evaluate("window.__landingCLS")
                    assert metric["layout_shift"] < .03, metric
                evaluate('window.scrollTo({top:0,behavior:"instant"});document.querySelector(".theme-toggle").click()')
                time.sleep(.4)
                assert evaluate('document.documentElement.dataset.theme') == "dark"
                assert evaluate('document.documentElement.scrollWidth <= innerWidth+1')
                if not args.capture_only:
                    metric["dark_contrast"] = contrast()
                if width in (1440, 390):
                    screenshot(f"{lang}-{width}-hero-dark")
                    if not args.capture_only:
                        for section in ("statuses", "how", "forum", "get"):
                            screenshot(f"{lang}-{width}-{section}-dark", "#" + section)
                report["checks"].append({"language": lang, "viewport": [width, height], "themes": ["light", "dark"], **metric})
            print(f"Checked {lang}: hero, themes and {'baseline captures' if args.capture_only else 'sections'}.", flush=True)
        if not args.capture_only:
            cdp("Emulation.setScriptExecutionDisabled", {"value": True})
            for lang, path in [("ru", "/"), ("en", "/en/"), ("uz", "/uz/")]:
                navigate(path)
                assert evaluate('document.body.innerText.length>1500 && document.querySelectorAll("picture img").length===8 && document.querySelectorAll(".status-tile").length===3 && document.querySelectorAll(".qr-code").length===2')
                assert evaluate('document.documentElement.scrollWidth <= innerWidth+1')
                report["checks"].append({"language": lang, "javascript_disabled": True})
        assert not report["runtime_errors"], report["runtime_errors"]
        report["passed"] = True
        print(f"Passed {len(report['checks'])} browser cases; no runtime exceptions.")
    except Exception as error:
        report["error"] = str(error)
        raise
    finally:
        if ws:
            ws.close()
        chrome.terminate()
        chrome.wait(timeout=15)
        if server:
            server.shutdown()
        args.report.write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")


if __name__ == "__main__":
    main()
