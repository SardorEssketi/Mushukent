"""Render one full tile set from the LOCAL tileserver-gl and check it.

usage: python -I render_full.py <server-url> <style-set> <format> <out-root>
Writes <out-root>/<style-set>/{z}/{x}/{y}.<format> for z10-z17 over the plan's render area
(map bounds + 2-tile margin at z10-13, 1-tile at z14-17), then checks:
  - tile count per zoom equals the expected count;
  - no tile below MIN_BYTES;
writes manifest.json (counts, bytes per zoom, render time). Exit code 1 on any failed check.
"""
import concurrent.futures as cf
import http.client
import threading
import urllib.parse
import json
import math
import sys
import time
from pathlib import Path

S, W, N, E = 41.18, 69.05, 41.43, 69.47
WORKERS = 8
MIN_BYTES = 40  # smallest valid blank WebP tile is a few dozen bytes; anything smaller is broken


def tx(lon, z):
    return int((lon + 180) / 360 * 2**z)


def ty(lat, z):
    r = math.radians(lat)
    return int((1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * 2**z)


def area(z):
    m = 2 if z <= 13 else 1
    return range(tx(W, z) - m, tx(E, z) + m + 1), range(ty(N, z) - m, ty(S, z) + m + 1)


_local = threading.local()


def fetch(url):
    """GET over one keep-alive connection per worker thread (avoids Windows port exhaustion)."""
    u = urllib.parse.urlsplit(url)
    for attempt in range(3):
        try:
            conn = getattr(_local, "conn", None)
            if conn is None:
                conn = _local.conn = http.client.HTTPConnection(u.hostname, u.port, timeout=120)
            conn.request("GET", u.path)
            r = conn.getresponse()
            data = r.read()
            if r.status != 200:
                raise RuntimeError(f"HTTP {r.status} for {u.path}")
            return data
        except Exception:
            _local.conn = None
            if attempt == 2:
                raise
            time.sleep(2)


def main():
    server, style_set, fmt, out_root = sys.argv[1:5]
    out = Path(out_root) / style_set
    tiles = [(z, x, y) for z in range(10, 18) for x in area(z)[0] for y in area(z)[1]]
    expected = {z: len(area(z)[0]) * len(area(z)[1]) for z in range(10, 18)}

    def job(t):
        z, x, y = t
        data = fetch(f"{server}/styles/{style_set}/256/{z}/{x}/{y}.{fmt}")
        p = out / str(z) / str(x) / f"{y}.{fmt}"
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_bytes(data)
        return z, len(data)

    t0 = time.time()
    count = {z: 0 for z in expected}
    size = {z: 0 for z in expected}
    smallest = 10**9
    with cf.ThreadPoolExecutor(WORKERS) as pool:
        for z, n in pool.map(job, tiles):
            count[z] += 1
            size[z] += n
            smallest = min(smallest, n)
    seconds = round(time.time() - t0, 1)

    on_disk = {z: sum(1 for _ in (out / str(z)).rglob(f"*.{fmt}")) for z in expected}
    failures = [f"z{z}: {on_disk[z]} files, expected {expected[z]}" for z in expected if on_disk[z] != expected[z]]
    if smallest < MIN_BYTES:
        failures.append(f"smallest tile {smallest} B < {MIN_BYTES} B")
    manifest = {
        "style_set": style_set,
        "format": fmt,
        "render_seconds": seconds,
        "tiles_per_second": round(len(tiles) / seconds, 1),
        "tiles": sum(count.values()),
        "expected": sum(expected.values()),
        "per_zoom": {z: {"tiles": count[z], "mb": round(size[z] / 1e6, 2), "mean_kb": round(size[z] / count[z] / 1e3, 1)} for z in expected},
        "total_mb": round(sum(size.values()) / 1e6, 1),
        "smallest_bytes": smallest,
        "checks": "PASS" if not failures else failures,
    }
    (Path(out_root) / "manifest.json").write_text(json.dumps(manifest, indent=2))
    print(json.dumps(manifest, indent=2))
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
