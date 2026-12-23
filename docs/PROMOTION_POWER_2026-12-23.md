# Physical ProMotion and power verification — 23 December 2026

Local verification of the current `main` build (`575a356`, app version 1.2.2) on the developer's physical MacBook Pro. This complements the hosted 60 Hz replay in [OPTIMISATION_LOG.md](../OPTIMISATION_LOG.md#adaptive-power-modes--22-december-2026) with real 120 Hz hardware, battery state and process energy readings. No repository source was changed; all harness adaptations stayed in `/tmp` and all raw JSON evidence is checked in under [evidence/2026-12-23-physical-mac](evidence/2026-12-23-physical-mac).

## Host and method

- `MacBookPro18,3` on **Battery Power** (89%, discharging), `battery: true, external: false`; Built-in Liquid Retina XDR `3024 × 1964`, logical full display `1512 × 982`, native full screen `1512 × 949` (`coversDisplay: true`), Mac resolution only.
- Fresh debug app built to `/tmp/kestrel-frame-rate-build/Kestrel.app` with codesign verified; disposable `/tmp` HOMEs, `--use-mock-keychain`, synthetic preferences, loopback fixtures. No personal browsing data or credentials.
- Page cadence uses a `requestAnimationFrame` loopback fixture posting `/frames/<fps>` once per second; each result is the **median of the last five of seven samples**. CPU/wakeups/footprint are process-tree means over two consecutive 10-second windows after settling, with CPU 100% = one core. `tree_cpu_power_mw` comes from macOS process energy where available (`null` when the OS did not expose it).
- Menu-driven native paths: `Tabs|Power Mode|Plugged In`, `Battery`, `Ultra Low Power`, `Automatic`, and `Tabs|Sleep Inactive Tabs`.

## Frame cadence across power modes

| Mode | Median fps | Five samples | Evidence |
| --- | ---: | --- | --- |
| Initial (Automatic → Battery) | 120.0 | 120.0 × 5 | `cadence/events.json` |
| Plugged In | 120.0 | 120.1, 119.9, 120.0, 120.0, 120.0 | `cadence/events.json` |
| Battery | 120.0 | 120.1, 120.0, 119.9, 120.1, 119.9 | `cadence/events.json` |
| Ultra Low Power | 30.0 | 30.0 × 5 | `cadence/events.json` |
| Ultra restored after restart | 30.0 | 30.0 × 5 | `cadence/events.json` |
| Ultra native full screen | 30.0 | 30.0 × 5 | `tail/events.json` |
| Automatic recovery | 120.0 | 119.9, 120.0, 120.0, 120.1, 119.9 | `tail/events.json` |

Native wheel displacement, `scrollend` and return to top (`power_wheel_passed`) passed in Plugged In, Battery, Ultra and Ultra full screen. `power_restored` confirmed the Ultra preference survives a restart. `power_auto_sleep_passed`: under Ultra, an eligible idle tab froze and resumed in the **same JavaScript heap** (`idle-resume-1`, no reload) while the editable form page stayed awake; `power_mode_controls_passed` recorded the full sequence.

## Animation power

| Mode / run | Tree CPU % | Wakeups/s | Footprint MiB | CPU power mW | Evidence |
| --- | --- | --- | ---: | --- | --- |
| Plugged In, 120 fps | 48.59 / 48.45 | 407.55 / 377.31 | 591.1 / 554.9 | null / null | `cadence/screens/kestrel-settings-power-animation-pluggedIn.json` |
| Battery, 120 fps | 48.49 / 48.34 | 355.37 / 348.28 | 552.5 / 551.7 | 47.51 / 41.55 | `cadence/screens/kestrel-settings-power-animation-battery.json` |
| Ultra, 30 fps (first run) | 16.67 / 16.67 | 314.68 / 315.28 | 431.1 / 431.2 | 13.87 / 12.30 | `cadence/screens/kestrel-settings-power-animation-ultra.json` |
| Ultra, 30 fps (tail run) | 25.14 / 24.88 | 357.64 / 328.78 | 824.0 / 787.2 | null / null | `tail/screens/kestrel-settings-power-animation-ultra.json` |

Ultra cuts animation CPU by roughly two-thirds versus 120 Hz modes in both runs. The two Ultra runs were on different disposable profiles with different open tab counts, which explains the footprint and absolute CPU difference; compare within a run, not across them. On AC vs Battery at 120 fps the CPU load was effectively the same, while Battery showed somewhat fewer wakeups — consistent with the hosted finding that Battery mode does not consistently save foreground CPU.

## Sleep and workload profiles

**31-tab manual sleep** (`sleep/events.json`, `sleep/sleep.json`, `sleep_checks` passed): before-sleep tree CPU 14.76% → 2.36%, after-sleep 8.76% → 2.54%, settled-sleep 2.50% → 1.33%; footprint ~6.0 GiB throughout; wakeups fell from 75.12/70.55 to 48.24/37.87. Resuming tab 29 used the same JavaScript heap (`resumed-29-1`, no reload).

**Six full-screen workload stages** (`workloads/events.json`, six `power_stage_passed` events, 25 s each):

| Stage | Tree CPU % | Wakeups/s | Footprint MiB | CPU power mW |
| --- | --- | --- | ---: | --- |
| static | 1.98 / 0.79 | 34.32 / 33.11 | 681.3 / 681.3 | null / 0.64 |
| assistant | 2.38 / 1.32 | 44.11 / 51.35 | 575.9 / 574.4 | 3.53 / 1.82 |
| assistant-closed | 2.05 / 0.81 | 53.85 / 34.31 | 572.5 / 572.5 | 2.25 / 1.04 |
| scroll | 20.17 / 21.08 | 314.88 / 312.76 | 616.5 / 655.5 | 11.10 / null |
| video | 16.51 / 16.01 | 308.35 / 309.31 | 599.2 / 599.4 | 11.14 / 12.23 |
| paused | 1.29 / 1.50 | 35.61 / 35.32 | 566.7 / 564.2 | 1.14 / 1.27 |

**Crowded rail** (`workloads/events.json`, three `crowded_rail_passed` events):

| Tabs | First switch ms | Six warm switches ms | Page loads | Tree CPU % | CPU power mW | Footprint MiB |
| ---: | ---: | --- | ---: | ---: | ---: | ---: |
| 50 | 547.5 | 334.1, 383.2, 327.1, 401.9, 336.9, 388.4 | 2 | 3.13 | 1.58 | 786.0 |
| 100 | 639.2 | 373.8, 392.9, 382.7, 394.3, 401.5, 437.8 | 2 | 3.13 | 1.62 | 802.6 |
| 200 | 635.7 | 363.1, 390.0, 384.6, 396.4, 394.4, 424.4 | 2 | 3.37 | 1.58 | 796.6 |

Warm-switch latency stays in a narrow 327–438 ms band from 50 to 200 tabs, with only two page loads (the first and last visible tab), comparable to the hosted 60 Hz replay.

## Local harness adaptations and limits

- **Notched display**: native full screen is `1512 × 949`, 33 pt shorter than the `1512 × 982` display bounds because the menu-bar strip is reserved. A copied local AX helper allowed up to 40 pt vertical difference so `coversDisplay` correctly reported `true`; the repository helper was not modified.
- **Menu AX frames**: AppKit intermittently omits `AXPosition`/`AXSize` on the first `Tabs|Power Mode` or `Tabs|Sleep Inactive Tabs` hover. A local retry wrapper around `menu_click_path` (mirroring the harness's existing `click_leaf` retry) resolved it.
- **Trace capture**: `open --stderr` stopped creating trace files in this macOS session, so `KESTREL_POWER` stderr lines could not be captured. The remaining ultra-fullscreen / automatic-sleep / Automatic-recovery assertions were run through a local driver that exercised the same native menus, loopback fixtures and AX sleep checks without the stderr trace dependency. An ad-hoc re-signed wrapper app broke CEF's sandbox and was discarded.
- **Still open**: sustained 30-minute battery drain per profile (`scripts/measure-battery-macos.py --minutes 30` unplugged), identical slow/fast trackpad gesture comparison with and without the high-refresh hint, and process energy readings on the AC adaptation checks. These are device-energy and gesture-hint measurements, not covered by the cadence and CPU results above.

Evidence index: [cadence](evidence/2026-12-23-physical-mac/cadence/events.json) · [workloads and crowded rail](evidence/2026-12-23-physical-mac/workloads/events.json) · [31-tab sleep](evidence/2026-12-23-physical-mac/sleep/events.json) · [full-screen and automatic-sleep tail](evidence/2026-12-23-physical-mac/tail/events.json).
