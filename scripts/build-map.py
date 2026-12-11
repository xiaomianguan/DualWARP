#!/usr/bin/env python3
"""Build the app's offline map from Natural Earth's public-domain 1:50m GeoJSON.

Pass ne_50m_land.geojson and ne_50m_admin_0_countries.geojson in that order.
Both layers are available at https://github.com/nvkelso/natural-earth-vector.
"""
import json
import math
import sys
from pathlib import Path

WIDTH, HEIGHT = 1200, 550
SOUTH, NORTH = -80, 85
STEP = (NORTH - SOUTH) / HEIGHT
OUTPUT = Path(__file__).resolve().parents[1] / "assets/map"


def scan_polygon(polygon, bitmap):
    rows = {}
    for ring in polygon:
        for (x1, y1, *_), (x2, y2, *_) in zip(ring, ring[1:]):
            if y1 == y2:
                continue
            start = max(0, math.ceil((min(y1, y2) - SOUTH) / STEP - 0.5))
            end = min(HEIGHT, math.ceil((max(y1, y2) - SOUTH) / STEP - 0.5))
            for row in range(start, end):
                lat = SOUTH + (row + 0.5) * STEP
                crossing = x1 + (x2 - x1) * (lat - y1) / (y2 - y1)
                rows.setdefault(row, []).append(crossing)
    for row, points in rows.items():
        points.sort()
        for west, east in zip(points[::2], points[1::2]):
            start = max(0, math.ceil((west + 180) * WIDTH / 360 - 0.5))
            end = min(WIDTH, math.ceil((east + 180) * WIDTH / 360 - 0.5))
            for col in range(start, end):
                index = (HEIGHT - 1 - row) * WIDTH + col
                bitmap[index >> 3] |= 1 << (index & 7)


land, countries = (json.loads(Path(file).read_text()) for file in sys.argv[1:])
bitmap = bytearray(WIDTH * HEIGHT // 8)
for feature in land["features"]:
    geometry = feature["geometry"]
    coords = geometry["coordinates"]
    for polygon in coords if geometry["type"] == "MultiPolygon" else [coords]:
        scan_polygon(polygon, bitmap)
labels = {}
for feature in countries["features"]:
    data = feature["properties"]
    code = data["ISO_A2_EH"]
    if len(code) == 2:
        labels[code] = [round(data["LABEL_Y"], 4), round(data["LABEL_X"], 4)]
OUTPUT.mkdir(parents=True, exist_ok=True)
(OUTPUT / "land.bin").write_bytes(bitmap)
(OUTPUT / "countries.json").write_text(json.dumps(labels, sort_keys=True, separators=(",", ":")) + "\n")
