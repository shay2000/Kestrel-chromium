from pathlib import Path
import runpy
import unittest


scripts = Path(__file__).resolve().parents[1]
battery = runpy.run_path(str(scripts / "measure-battery-macos.py"))
delta = runpy.run_path(str(scripts / "benchmark-browsers-macos.py"))["resource_delta"]


def counters(value, start=1):
    return dict(cpu_ns=value, energy_nj=value, start=start, footprint=1048576,
                read_bytes=value, written_bytes=value, wakeups=value)


class EnergyTests(unittest.TestCase):
    def test_helper_cpu_uses_live_matching_processes_only(self):
        metrics = runpy.run_path(str(scripts / "benchmark-browsers-macos.py"))["helper_metrics"]
        first = {str(i): counters(0) for i in range(1, 6)}
        last = {str(i): counters(10000000*i) for i in range(1, 6)}
        last["4"]["start"] = 2
        result = metrics(first, last, 1, "1 a --type=renderer\n2 b --type=renderer\n"
                         "3 c --type=gpu-process\n4 d --type=renderer\n5 e --type=utility")
        self.assertEqual(result["renderer_count"], 2)
        self.assertEqual(result["renderer_cpu_pct"], 3)
        self.assertEqual(result["gpu_process_cpu_pct"], 3)
        self.assertIsNone(metrics(first, last, 1, "")["renderer_cpu_pct"])

    def test_counter_units_and_tree(self):
        result = delta(1, {"1": counters(0), "2": counters(0)},
                       {"1": counters(100000000), "2": counters(50000000)}, 2)
        self.assertEqual(result["tree_cpu_pct"], 7.5)
        self.assertEqual(result["main_cpu_pct"], 5)
        self.assertEqual(result["tree_cpu_power_mw"], 75)
        self.assertEqual(result["tree_footprint_mib"], 2)

    def test_no_power_claim_for_missing_telemetry_or_pid_reuse(self):
        start = {"1": counters(0), "2": counters(0)}
        for last in [start, {"1": counters(3)}, {"1": counters(1), "2": counters(5, 2)}]:
            self.assertIsNone(delta(1, start, last, 1)["tree_cpu_power_mw"])
        with self.assertRaises(RuntimeError):
            delta(1, start, {"1": counters(1, 2)}, 1)
        with self.assertRaises(RuntimeError):
            delta(1, {"1": counters(2)}, {"1": counters(1)}, 1)

    def test_whole_mac_energy_and_remaining_time(self):
        samples = [(30*i, 5000-10*i, 6000, 12000) for i in range(31)]
        result = battery["estimate"](samples)
        self.assertEqual(result["energy_wh"], 3.6)
        self.assertEqual(result["average_watts"], 14.4)
        self.assertEqual(result["remaining_hours_at_this_rate"], 3.9)
        for invalid in (samples[:5], samples[::2], [(30*i, 5000-i, 6000, 12000) for i in range(31)],
                        samples[:10] + [(300, 5000, 6000, 12000)] + samples[11:]):
            with self.assertRaises(ValueError):
                battery["estimate"](invalid)

    def test_require_unplugged_battery_and_raw_units(self):
        row = dict(ExternalConnected=False, IsCharging=False, AppleRawCurrentCapacity=4000,
                   AppleRawMaxCapacity=5000, Voltage=12000)
        self.assertEqual(battery["reading"](row), (4000, 5000, 12000))
        for change in [dict(ExternalConnected=True), dict(IsCharging=True),
                       dict(AppleRawMaxCapacity=100), dict(Voltage=None)]:
            with self.assertRaises(ValueError):
                battery["reading"](dict(row, **change))
