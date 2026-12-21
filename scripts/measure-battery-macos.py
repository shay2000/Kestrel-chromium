#!/usr/bin/env python3
"""Read-only whole-Mac discharge estimate during an unplugged Kestrel workload."""
import argparse
import json
import plistlib
import subprocess
import time


def reading(battery):
    # CurrentCapacity is often a percentage. Only use raw mAh and mV.
    if battery.get("ExternalConnected") is not False or battery.get("IsCharging") is not False:
        raise ValueError("Require an unplugged Mac on battery throughout")
    raw = [battery.get(k) for k in ("AppleRawCurrentCapacity", "AppleRawMaxCapacity", "Voltage")]
    if any(type(n) is not int for n in raw):
        raise ValueError("Missing raw charge or voltage")
    charge, full, voltage = raw
    if not (0 < charge <= full and 500 <= full <= 30000 and 3000 <= voltage <= 30000):
        raise ValueError("Unsupported battery units or capacity")
    return charge, full, voltage


def estimate(samples):
    start, initial, capacity, _ = samples[0]
    end, remaining, _, _ = samples[-1]
    if end - start < 900 or initial - remaining < capacity * 0.02:
        raise ValueError("Need at least 15 minutes and 2% discharge. Extend the trial.")
    energy_wh = 0
    for (t0, q0, _, v0), (t1, q1, full, v1) in zip(samples, samples[1:]):
        if not 0 < t1 - t0 <= 45 or q1 > q0 or abs(full - capacity) > 0.01 * capacity:
            raise ValueError("Sampling gap, charge increase or recalibration. Restart trial.")
        energy_wh += (q0 - q1) * (v0 + v1) / 2e6
    hours = (end - start) / 3600
    return {"scope": "whole Mac including display and other apps",
            "minutes": round(hours * 60, 1), "energy_wh": round(energy_wh, 2),
            "average_watts": round(energy_wh / hours, 2),
            "charge_pct_per_hour": round(100 * (initial - remaining) / capacity / hours, 1),
            "remaining_hours_at_this_rate": round(hours * remaining / (initial - remaining), 1)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--minutes", type=int, default=30)
    args = parser.parse_args()
    if not 15 <= args.minutes <= 180:
        parser.error("Choose 15 to 180 minutes")
    samples = []
    while True:
        if subprocess.run(["pgrep", "-x", "Kestrel"], stdout=subprocess.DEVNULL).returncode:
            raise ValueError("Kestrel must be running")
        rows = plistlib.loads(subprocess.check_output(["ioreg", "-rac", "AppleSmartBattery"]))
        if len(rows) != 1:
            raise ValueError("No single built-in battery found")
        samples.append((time.time(), *reading(rows[0])))
        if samples[-1][0] - samples[0][0] >= args.minutes * 60:
            print(json.dumps(estimate(samples), indent=2))
            break
        time.sleep(30)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        raise SystemExit(str(error))
