#!/usr/bin/env python3
"""Measure visible fixture edges in the interaction artifact. Requires Pillow."""
import json
from pathlib import Path
import sys
from PIL import Image


def edges(path):
    # The local fixture header is #c7e0ed. Ignore isolated matching pixels
    # in icons by locating the longest run across each sampled scan line.
    longest = (0, 0)
    with Image.open(path) as image:
        rgb = image.convert("RGB")
        for y in range(40, rgb.height // 2, 12):
            start = None
            for x in range(rgb.width + 1):
                r, g, b = rgb.getpixel((x, y)) if x < rgb.width else (0, 0, 0)
                if abs(r - 199) <= 7 and abs(g - 224) <= 7 and abs(b - 237) <= 7:
                    if start is None:
                        start = x
                elif start is not None:
                    if x - start > longest[1] - longest[0]:
                        longest = (start, x)
                    start = None
    return longest if longest[1] - longest[0] >= 200 else None


def measure(folder):
    times = json.loads((folder / "timestamps.json").read_text())
    samples = []
    for index, stamp in enumerate(times):
        pair = edges(folder / f"{index:03d}.jpg")
        if pair:
            samples.append((round(1000 * (stamp - times[0])), *pair))
    side = 2 if folder.name.startswith("assistant") else 1
    track = []
    for sample in samples:
        if not track or abs(track[-1][1] - sample[side]) > 2:
            track.append((sample[0], sample[side]))
    display = folder / "display-hz.json"
    gaps = [b[0] - a[0] for a, b in zip(track[1:], track[2:])]
    return dict(display_max_hz=json.loads(display.read_text()) if display.exists() else None,
                changed_edge_intervals_ms=gaps, longest_gap_ms=max(gaps, default=None),
                frames=len(times), readable=len(samples), edge="right" if side == 2 else "left",
                time_ms_and_position_px=track)


if __name__ == "__main__":
    root = Path(sys.argv[1])
    print(json.dumps({p.name: measure(p) for p in sorted(root.iterdir())
                      if p.name.startswith(("assistant-", "tab-sidebar-", "rail-"))
                      and (p / "timestamps.json").exists()}, indent=2))
