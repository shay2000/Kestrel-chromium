"""Summarise full-screen Organisation trials without pooling switches across launches."""
import json
import math
from pathlib import Path
from statistics import median
import sys


def timings(sample):
    warm = sample["warm_switch_ms"]
    if sample["page_loads"] != 2 or not isinstance(warm, list) or len(warm) != 6:
        raise ValueError("Expected two lazy page loads and six warm switches")
    request = sample["request_ms"]
    visible = sample["request_to_visible_ms"]
    first = sample["first_switch_ms"]
    for ms in [request, visible, first, *warm]:
        if type(ms) not in (float, int) or not math.isfinite(ms) or ms < 0:
            raise ValueError("Expected a finite, nonnegative timing in milliseconds")
    # The harness rounds the total and each phase independently to tenths.
    if abs(request + visible - first) > 0.15:
        raise ValueError("First switch disagrees with its request and visibility phases")
    return {
        "First request": request,
        "Request to visible": visible,
        "First switch": first,
        "First warm switch": warm[0],
        "Next five warm switches": median(warm[1:]),
        "All six warm switches": median(warm),
    }


def trial(root, name):
    path = root / name
    if json.loads((path / "result.json").read_text())["passed"] is not True:
        raise ValueError(f"{name} did not pass")
    samples = json.loads((path / "screens/kestrel-settings-crowded.json").read_text())
    return {size: timings(samples[str(size)]) for size in (50, 100, 200)}


def summary(root):
    pairs = [(trial(root, "baseline" + suffix), trial(root, "candidate" + suffix))
             for suffix in ("", "-2", "-3")]
    rows = [
        "### Full-screen tab switching",
        "",
        "Times in ms include shortcut delivery. Visibility waits for two animation callbacks. "
        "Each column uses the median of three launches or paired differences. "
        "Positive changes mean slower switching. Warm groups use the median within each launch.",
        "",
        "| Tabs | Measurement | Baseline | Candidate | Paired change | Faster pairs |",
        "| ---: | --- | ---: | ---: | ---: | ---: |",
    ]
    for size, metrics in pairs[0][0].items():
        for key in metrics:
            before = [a[size][key] for a, _ in pairs]
            after = [b[size][key] for _, b in pairs]
            changes = [b - a for a, b in zip(before, after)]
            rows.append(f"| {size} | {key} | {median(before):.2f} | {median(after):.2f} | "
                        f"{median(changes):+.2f} | {sum(d < 0 for d in changes)}/{len(pairs)} |")
    return "\n".join(rows)


if __name__ == "__main__":
    print(summary(Path(sys.argv[1])))
