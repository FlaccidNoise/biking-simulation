#!/usr/bin/env python3
"""Download specific poly.pizza models as GLB into assets/."""
import json, os, re, sys, urllib.parse, urllib.request

OUT = os.path.join(os.path.dirname(__file__), "..", "assets")
os.makedirs(OUT, exist_ok=True)

# publicID -> (nice slug, licence)
TARGETS = [
    ("axc03j3xKfz", "jeremy-bicycle", "CC-BY 3.0"),
    ("NHjJnFYYCc", "zsky-bike", "CC-BY 3.0"),
    ("bgT_0ItQRxd", "aeron-old-bike", "CC-BY 3.0"),
    ("DN6DCPopeH", "minipoly-bike", "CC-BY 3.0"),
    ("19VoUuA2pcN", "polygoogle-bicycle-19Vo", "CC-BY 3.0"),
    ("eRg_VrQlvXY", "polygoogle-bike-eRg", "CC-BY 3.0"),
    ("b6USSQA731J", "polygoogle-bicycle-b6U", "CC-BY 3.0"),
    ("5pBoRkAPQk6", "polygoogle-bicycle-5pB", "CC-BY 3.0"),
    ("fvrGuzZjGu2", "polygoogle-bicycle-fvr", "CC-BY 3.0"),
    ("c4l-162UYa1", "matt-connors-carl-cruise", "CC-BY 3.0"),
]

HDRS = {"User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)"}

for pid, slug, lic in TARGETS:
    dest = os.path.join(OUT, f"{slug}.glb")
    if os.path.exists(dest) and os.path.getsize(dest) > 1000:
        print(f"exists {slug}.glb"); continue
    try:
        req = urllib.request.Request(f"https://poly.pizza/m/{pid}", headers=HDRS)
        html = urllib.request.urlopen(req, timeout=30).read().decode("utf-8", "ignore")
        m = re.search(r"https://static\.poly\.pizza/[0-9a-f-]+\.glb", html)
        if not m:
            print(f"FAIL {slug}: no glb URL on page"); continue
        req = urllib.request.Request(m.group(0), headers=HDRS)
        data = urllib.request.urlopen(req, timeout=90).read()
        ok = data[:4] == b"glTF"
        with open(dest, "wb") as f:
            f.write(data)
        print(f"{'OK ' if ok else 'BAD'} {len(data):>9,}B  {slug}.glb  [{lic}]")
        if not ok:
            os.remove(dest)
    except Exception as e:
        print(f"FAIL {slug}: {e}")
