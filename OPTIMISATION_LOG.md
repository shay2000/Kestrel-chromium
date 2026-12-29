# Application cleanup and optimisation

### 1.2.5 Preview 1 · 29 December 2026

[Build `3587afa`](https://github.com/shay2000/Kestrel-chromium/actions/runs/52426835543) can mount an existing Chromium tab on the first SwiftUI pass. Lazy creation stays outside rendering. Switching prepared tabs with search closed now emits one TabStore update and reselecting the same tab emits none in the unit test. Restored titles and icons survive startup. Workspace archives use stable key order to avoid writing unchanged data.

#### Full-screen tab comparison

[Three pairs per size](https://github.com/shay2000/Kestrel-chromium/actions/runs/52426832162/artifacts/18105389419) compared [development build `ba512ac`](https://github.com/shay2000/Kestrel-chromium/actions/runs/52404656825) with `3587afa` on one hosted Mac. Both builds loaded two pages per launch. Each cell shows the medians for the earlier and later builds in milliseconds. The warm result takes the median of six switches in each launch before comparing launches.

| Tabs | First request | First visible switch | Warm switch |
| ---: | ---: | ---: | ---: |
| 50 | 718.5 → 1123.2 | 849.5 → 1428.6 | 452.25 → 482.6 |
| 100 | 972.9 → 893.5 | 1150.7 → 1080.9 | 524.8 → 624.35 |
| 200 | 1028.6 → 1025.4 | 1350.2 → 1198.2 | 636.9 → 535.0 |

All three 200-tab pairs improved on first and warm switches. At 100 tabs, first switches improved in all pairs and warm switches slowed in all pairs. At 50 tabs, the median paired difference for the first visible switch was +87.1 ms. Wide variation makes the difference between the two 50-tab column medians a poor estimate for an individual session. The harness starts timing before helper launch, app activation and a 100 ms delay. It then posts the shortcut and waits for two page animation callbacks. These results cannot isolate native presentation time.

[Replaying the saved trials](docs/roadmap/RUNNERS.md) separates the first return to an open tab from the next five switches. At 100 tabs, both groups slowed in all three pairs. The median paired changes were +146.4 ms for the first return and +81.8 ms for the next five. At 50 tabs, the interval between first request and visibility increased in all three pairs. This size always ran first. Rotate the order in the next comparison to check for startup effects.

The [first trial](https://github.com/shay2000/Kestrel-chromium/actions/runs/52422269235) and [reversed order](https://github.com/shay2000/Kestrel-chromium/actions/runs/52424063520) at `53572f9` had slower first switches in four of four 50-tab pairs and five of six 100-tab pairs. That prompted the first-pass presentation change and repeat above. Next, separate shortcut delivery, browser reuse and page callbacks for 50 and 100 tabs. Keep the 200-tab comparison as a regression check.

#### Power, media and extensions

[Power and sleep](https://github.com/shay2000/Kestrel-chromium/actions/runs/52426852741/artifacts/18107360375) compared two workloads on the same build. CPU and wakeups cover Kestrel and its child processes over two ten-second samples per stage. All 30 background pages froze. The selected page resumed in the same document.

| Settled workload | Background requests | Process tree CPU | Wakeups per second |
| --- | ---: | ---: | ---: |
| 30 tabs awake | 150 | 8.28% | 127.03 |
| 30 tabs frozen | 0 | 3.49% | 71.38 |

| Animation mode | Median of five samples | Process tree CPU |
| --- | ---: | ---: |
| Plugged In | 60 fps | 23.83% |
| Battery | 60 fps | 21.90% |
| Ultra Low Power | 30 fps | 13.54% |

Ultra held 30 fps after restart and in full screen. Automatic restored 60 fps. Mean CPU was 1.32% idle, 1.95% with Assistant open, 1.29% after closing it, 19.37% scrolling, 12.40% playing local video and 1.30% paused. The runner returned no energy or power readings. Battery life still needs a physical discharge run.

[Media checks](https://github.com/shay2000/Kestrel-chromium/actions/runs/52426845553) passed with one audio and video query per playback poll. Sleep eligibility still checks forms, editors, frames, embedded content, playback, full screen and picture-in-picture. The toolbar skips native control discovery when no installed extension can match a pin. [Signed extension checks](https://github.com/shay2000/Kestrel-chromium/actions/runs/52426842161) showed the A → B → A badge changes beside Assistant, full-screen placement and menu activation after unpinning and restarting.

### Chromium 158 power and tab checks · 28 December 2026

[Power replay at `0365b47`](https://github.com/shay2000/Kestrel-chromium/actions/runs/52196176136) used a 1920 × 1200 hosted display. Median animation cadence over five samples was 60 fps in Plugged In and Battery and 30 fps in Ultra, including after restart and in full screen. Returning to Automatic restored 60 fps. Process tree CPU during animation averaged 25.51%, 26.68% and 14.43% respectively over two samples per mode. This run shows the Ultra cap. It cannot distinguish the battery cost of the two adaptive modes.

Settled background sleep averaged 3.73% process tree CPU against 12.83% awake. The six workload means were 1.42% idle, 2.27% with Assistant open, 1.55% after closing it, 24.73% scrolling, 16.68% playing video and 1.79% paused. The host returned no energy or power readings. Keep battery duration and physical unplug tests separate.

| Tabs | First switch | Median of six warm switches | Process tree footprint |
| --- | --- | --- | --- |
| 50 | 865 ms | 368 ms | 477.8 MiB |
| 100 | 1,199 ms | 650 ms | 509.5 MiB |
| 200 | 1,136 ms | 532 ms | 518.7 MiB |

Each launch loaded two pages. These are single launches at each size. At 100 tabs, 998 ms elapsed before the first request. Profile that interval before deciding where to optimise.

### Hosted regression checks · 27 December 2026

[Paired tab switches](https://github.com/shay2000/Kestrel-chromium/actions/runs/52130340320) compared `9be06f8` with build 51877311690. All ten launches loaded exactly two pages. At 100 tabs, first switches took 914, 1341 and 870 ms on the candidate against 926, 878 and 1295 ms on the baseline. Medians of six warm switches per trial were 434, 582 and 430 ms against 505, 518 and 618 ms. Only one pair ran at 50 and 200 tabs. First switches were slower at 50 and faster at 200, so timing remains variable.

[Power at `33ebda6`](https://github.com/shay2000/Kestrel-chromium/actions/runs/52130077688/artifacts/17986062213) had 30 frozen background tabs, zero settled requests, 4.05% process tree CPU and 94.44 wakeups per second against 145 requests, 9.97% and 100.70 awake. Animation tree CPU measured 28.15% plugged in, 25.09% on battery and 17.65% on Ultra. These are synthetic workloads on a hosted Mac. No battery duration was measured.

### First selection and active background pages · 26 December 2026

[Initial order reversal](https://github.com/shay2000/Kestrel-chromium/actions/runs/52009920373/artifacts/17936272187) retested the earlier sidebar row reuse against build 51853831552. First selection at 100 tabs took 1332 ms on the candidate and 1288 ms on the baseline (medians across three launches per build). The previous improvement in warm medians did not extend consistently to 50 and 200 tabs. Most of the first-switch time elapsed before the local server received the request.

[Follow-up on the same host for both builds](https://github.com/shay2000/Kestrel-chromium/actions/runs/52011830956/artifacts/17937101960) compared the previous row reuse build 51877311690 with `fb57993`. For the last ordinary tab in an ungrouped, unsplit list Kestrel scrolls to the bottom of the stack. Visible tabs keep their position. The selected last row was visible in all three candidate screenshots. Grouping, workspace dots and profile switching passed.

| 100 tabs | Baseline first (ms) | Candidate first (ms) | Baseline warm (ms) | Candidate warm (ms) |
|---|---:|---:|---:|---:|
| Candidate first | 1000 | 1131 | 534 | 580 |
| Baseline first | 1186 | 1249 | 575 | 530 |
| Candidate first | 1399 | 1077 | 516 | 461 |
| Median | 1186 | 1131 | 534 | 530 |

Each warm result is the median of six alternating switches. Only two pages loaded in each trial. Median first request time fell from 979 to 906 ms. The measured advantage varied by launch and the baseline won two first switches. Repeat before claiming a general speedup. First selection at 50 and 200 tabs took 1005 and 1177 ms against 1131 and 1262 ms on the baseline, one pair each. The timer includes the native keyboard helper and two frames.

Replay with `gh workflow run macos-desktop-diagnostics.yml --ref main -f audit_settings=true -f organisation_only=true -f compare_tabs=true -f baseline_run=51877311690`. Use an available verified app artifact after expiry.

[Active background workload](https://github.com/shay2000/Kestrel-chromium/actions/runs/52011984745/artifacts/17938580626) used 31 local tabs. Each of 30 background pages requested a local resource every five seconds. Chromium coalesced some timers, so the fixture counted freeze events separately from request activity. The awake trial recorded zero freezes, the sleep trial recorded exactly one per background page, and tab 29 resumed the same JavaScript heap without reloading. The new safety check rejects pending freezes if the document or last use changes.

| Sample start after load | Requests awake / sleep trial | Tree CPU awake / sleep trial | Wakeups per second awake / sleep trial |
|---|---:|---:|---:|
| 22 seconds, before sleep | 150 / 158 | 5.54% / 5.31% | 89.34 / 97.84 |
| 65 seconds | 145 / 0 | 5.63% / 3.52% | 128.84 / 111.89 |
| 95 seconds | 146 / 0 | 5.42% / 2.49% | 102.96 / 63.75 |

[Sleep first](https://github.com/shay2000/Kestrel-chromium/actions/runs/52015520249/artifacts/17939320898) at `32a37da` reversed trial order. Both trials started sampling within 0.16 seconds of each target. All 30 background pages froze once and tab 29 resumed without reloading. The awake control recorded no freezes. Compare within each run because baseline CPU varied between hosts.

| Sample start after load | Requests awake / sleep trial | Tree CPU awake / sleep trial | Wakeups per second awake / sleep trial |
|---|---:|---:|---:|
| 22 seconds, before sleep | 147 / 147 | 11.67% / 10.08% | 112.96 / 104.09 |
| 65 seconds | 130 / 0 | 8.47% / 3.72% | 98.45 / 89.17 |
| 95 seconds | 125 / 0 | 7.92% / 3.61% | 117.79 / 87.44 |

Requests cover settling and both samples. CPU and wakeups average the two ten-second intervals after settling. Both trial orders on virtual Macs show lower CPU and wakeups after sleep. Physical battery life remains unmeasured. This result applies to recurring work. The earlier static trial below found no reliable saving.

Continuous scroll used 17.84% tree CPU, including 4.01% in the main app, 8.13% in renderers and 5.54% in the GPU process. The last number measures CPU time in the GPU process, not hardware utilisation. Process IDs must match by launch timestamp at both sample boundaries. No raw process arguments are saved.

### Sidebar switching and timed sleep · 26 December 2026

[Paired full-screen run](https://github.com/shay2000/Kestrel-chromium/actions/runs/51880539751/artifacts/17886425287) compared build 51853831552 against `38e80ad` on the same hosted Mac. Both ran at 1920 × 1200. Each session loaded only the first and last pages and saved the final selection. The new sidebar reuses rows when the tab, selection, media state, layout, motion preference and owning store are unchanged. Each row trims its display title once.

| Tabs | First switch, baseline → current (ms) | Median of six warm switches, baseline → current (ms) |
|---|---:|---:|
| 50 | 2052 → 1070 | 594 → 497 |
| 100 | 1304 → 1583 | 701 → 661 |
| 200 | 1729 → 1324 | 847 → 755 |

An [earlier pair](https://github.com/shay2000/Kestrel-chromium/actions/runs/51878208187) also improved warm medians at all sizes (633 → 383, 917 → 653, 734 → 508 ms). Its later organisation checks failed during window positioning and full-screen transition. The repeat passed after using the local-only server, quitting normally and checking the window state before positioning. First selection at 100 tabs was also slightly slower in the earlier pair (1404 → 1407 ms). Timings include keyboard dispatch and two animation frames. Both pairs ran baseline first. Reverse the order and collect several fresh launches before attributing cold-start differences to the row changes.

Replay with `gh workflow run macos-desktop-diagnostics.yml --ref main -f audit_settings=true -f organisation_only=true -f compare_tabs=true -f baseline_run=51853831552`. Use another verified build run with its app artifact available when this one expires.

[Power evidence](https://github.com/shay2000/Kestrel-chromium/actions/runs/51879068902/artifacts/17885287562) at `d72d8d3` used two fresh launches, 31 local pages each and two ten-second samples per interval after five seconds of settling. Timings below are seconds from the final page load to the start of settling. The two trials started corresponding intervals within 0.12 seconds of each other.

| Interval | Awake tree CPU | Sleep trial tree CPU | Awake wakeups/s | Sleep trial wakeups/s |
|---|---:|---:|---:|---:|
| 22 s, before intervention | 11.79% | 5.89% | 91.95 | 112.81 |
| 65 s | 4.87% | 3.11% | 86.78 | 78.89 |
| 95 s | 2.65% | 2.95% | 60.03 | 90.57 |

Tab 29 resumed its original heap once without reloading. The control had no resume or reload. Different initial CPU and higher settled wakeups leave savings unproven for static pages. Repeat with background work and alternating order. Keep the current sleep policy.

Full-screen tree CPU averaged 1.75% static, 2.41% with Assistant, 2.49% after closing it, 26.04% scrolling, 18.68% playing video and 1.41% paused. The main app used 6.26% during scrolling. A separate five-second main-process sample mostly found waits. Profile renderer and GPU activity next. Hosted CPU does not measure MacBook battery life.

### Physical ProMotion and power verification · 23 December 2026

Ran the current `main` build (`575a356`, 1.2.2) on the developer's physical `MacBookPro18,3` on battery, built-in Liquid Retina XDR `3024 × 1964` (native full screen `1512 × 949`). Full report and checked-in JSON evidence: [docs/PROMOTION_POWER_2026-12-23.md](docs/PROMOTION_POWER_2026-12-23.md).

The 120 Hz policy is now measured on real ProMotion hardware, not just unit-covered. RequestAnimationFrame medians were 120.0 fps initially, 120.0 Plugged In, 120.0 Battery, 30.0 Ultra Low Power, 30.0 after restart and in native full screen, and 120.0 on Automatic recovery. Native wheel replay passed in every mode; Ultra slept an eligible idle tab in the same JavaScript heap while keeping an editable form awake. Under the same animation, Ultra used roughly one-third of the 120 Hz tree CPU (16.67% / 25.14% versus 48.4–48.6%), with 314–358 wakeups/s versus 348–408. Plugged In and Battery at 120 Hz had comparable CPU, with Battery showing somewhat fewer wakeups.

The 31-tab manual sleep check passed (settled tree CPU 2.50% → 1.33%, wakeups 48.24 → 37.87, no reload on resume); six 25-second full-screen workload stages passed (static, assistant, assistant-closed, scroll, video, paused; video 16.5% CPU, 11–12 mW, paused 1.3–1.5%, 1.1–1.3 mW); crowded rail passed at 50, 100 and 200 tabs with six warm switches of 327–438 ms in every case and only two page loads.

Local-only harness adaptations (not committed to source): a notch-aware AX helper allowing the 33 pt menu-bar strip, a retry wrapper for transient AppKit menu-frame gaps, and a local driver for the automatic-sleep tail because `open --stderr` stopped exposing `KESTREL_POWER` lines in this macOS session. Sustained 30-minute battery drain per profile and repeatable trackpad-gesture comparisons with and without the high-refresh hint remain open.

### Adaptive scrolling · 22 December 2026

App `5987ca8` allows panels to use the display peak in Plugged In and Battery. The panel link stops when the transition ends. For normal browser windows above 60 Hz, a separate window display link requests peak during brisk wheel or momentum input. Plugged In requests it from 300 points/s with a 140 ms hold. Battery uses 600 points/s and 80 ms. Slower movement lets the hint expire. Ultra and screens at or below 60 Hz skip the hint. Chromium still schedules page frames.

[Power and scroll replay](https://github.com/shay2000/Kestrel-chromium/actions/runs/51120384589/artifacts/17575630927) at `2bcacda` passed native wheel displacement, scrollend and return to the top in each manual mode and full-screen Ultra. Separate animation medians were 59.9, 60 and 30 fps respectively, 30 after restart and in full screen, then 60 on Automatic. [Full-screen panel checks](https://github.com/shay2000/Kestrel-chromium/actions/runs/51120563648) passed standard and reduced-motion paths for both sidebars.

The hosted run verifies input and the 60 Hz fallback. The 120 Hz policy has unit coverage. On physical ProMotion hardware, compare identical slow and fast trackpad gestures, momentum and rest with and without the hint. Measure delivered page movement, display cadence and energy separately. Confirm the extra link stops at rest and after switching to Ultra. No high-refresh or battery gain has been measured.

### Adaptive power modes · 22 December 2026

[Mac replay](https://github.com/shay2000/Kestrel-chromium/actions/runs/51113696871/artifacts/17570134066) at `ec53f1a`, app source `5c6cfed`. The native Tabs menu selected each profile on the same visible local animation. FPS is the median of five one-second requestAnimationFrame samples. CPU and wakeups are process-tree means over two subsequent ten-second windows after five seconds of settling. Seven processes matched in each animation sample. CPU of 100% represents one core.

| Mode | Page fps | CPU % | Wakeups/s | Footprint MiB |
| --- | ---: | ---: | ---: | ---: |
| Plugged In | 60 | 22.80 | 283 | 408 |
| Battery | 60 | 24.71 | 304 | 401 |
| Ultra Low Power | 30 | 13.73 | 284 | 374 |

Ultra used 40% less CPU than Plugged In for this animation. Wakeups were similar. [First comparison](https://github.com/shay2000/Kestrel-chromium/actions/runs/51109736690) recorded 23.53%, 23.27% and 13.74% CPU respectively. Its later manual sleep test failed when macOS restored full screen. Keep the 31-tab test first. Battery showed no consistent foreground CPU saving. Repeat with randomized order, longer idle periods, Assistant use and typical browsing before drawing broader conclusions.

Ultra held 30 fps after relaunch and in native full screen. An eligible background page slept under the two-minute policy while the form remained awake. The sleeping page resumed the same JavaScript heap. Automatic on AC restored 60 fps. Separately, the 31-tab manual sleep test recorded 8.83% CPU before sleep and 3.88% settled, without a time-matched control. The hosted Mac had no battery or usable energy readings. Physical power transitions, watts and runtime remain unverified. See the battery protocol below.

### Power and battery checks · 21 December 2026

Run `gh workflow run macos-desktop-diagnostics.yml --ref main -f audit_settings=true -f power_only=true`. Use the Kestrel-settings artifact. Each `screens/kestrel-settings-power-*.json` contains two consecutive 10-second intervals after a five-second settling delay. The scrolling and video cases require frame progress in both intervals. No screenshot or AX navigation runs during the timed intervals.

The Mac reported VirtualMac2,1 on external power, no battery and no usable process energy readings. The benchmark records missing power as null. CPU percentages use 100% for one core. Wakeups sum the kernel's interrupt and package-idle counters. CPU, disk I/O and wakeups use processes present at both endpoints with matching start times. Memory sums physical footprints at the end of each interval. Process changes can undercount activity. Even on Macs exposing process energy, the estimate omits display and other system loads.

[Initial completed run](https://github.com/shay2000/Kestrel-chromium/actions/runs/50921527163/artifacts/17490469279) at `b3ebde5` on macOS 26.7.3 and Xcode 26.6. The static sample overlapped a helper exit. Before and after Sleep Inactive Tabs, mean CPU went from 16.43% to 9.21%, wakeups/s from 332 to 82 and footprint from 2593 to 2636 MiB. The earlier 50919844439 ran the full-screen workload first and could not access the sleep menu. Run the 31-page test in a standard window before full screen.

[Warmed repeat](https://github.com/shay2000/Kestrel-chromium/actions/runs/50923901056/artifacts/17491087498) at `98afc1a` on the same OS and Xcode versions. Each row averages the two intervals. The single-page fixture used native 1920 × 1200 full screen. Assistant was open without a model request. The muted WebM loop used the bundled fixture. The paused sample gained one helper in the second interval.

| Workload | CPU % | Wakeups/s | Footprint MiB |
|---|---:|---:|---:|
| Static after warmup | 1.35 | 60 | 388 |
| Assistant open | 2.33 | 72 | 374 |
| Assistant closed again | 1.60 | 59 | 374 |
| Continuous scrolling | 20.73 | 308 | 404 |
| Playing video | 13.45 | 301 | 367 |
| Paused video | 1.24 | 63 | 376 |
| 31 loaded pages | 12.44 | 148 | 2596 |
| After Sleep Inactive Tabs | 4.88 | 91 | 2602 |
| Later sleep interval | 3.75 | 84 | 2594 |

Sleep preserved the JavaScript heap on wake. No reload occurred on the tested tab. Both runs saw lower CPU and fewer wakeups after sleep, with little memory change. The ordering and short sampling periods make this directional evidence. The earlier interval also included disk writes. Investigate scrolling and active renderers before changing polling or sleep policies. Repeat with an untreated 31-tab control to separate sleep from natural settling.

The separate full-screen restoration cases at 50, 100 and 200 tabs loaded exactly two pages each. Warm medians were 390, 635 and 538 ms. Five-second idle samples measured 641, 666 and 666 MiB respectively. Restored entries are much cheaper than live pages in this test.

**Physical battery replay.** Run `python3 scripts/measure-battery-macos.py --minutes 30` while browsing with Kestrel on an unplugged MacBook. Keep brightness, refresh rate, power mode, network and background apps constant. Repeat the same workload with another build on the same Mac. The sampler reads raw charge and voltage every 30 seconds, stores no hardware identifiers and reports whole-device Wh, average watts, percent per hour and remaining hours at that rate. It requires at least 15 minutes and 2% discharge. Charging, gaps over 45 seconds, missing raw units and unexpected charge increases invalidate the trial. Only synthetic data has verified this estimator. Report the display settings, workload and charge interval with any battery result.

**Related functional checks.** [Two media rounds](https://github.com/shay2000/Kestrel-chromium/actions/runs/50919617723/artifacts/17488793210) passed including playback, captions, seeking and automatic and manual PiP. [Desktop checks](https://github.com/shay2000/Kestrel-chromium/actions/runs/50920047297/artifacts/17488793164) passed split layouts, Assistant and tab panel reversals, reduced motion, full-screen private browsing and private storage checks. The system had Reduce Motion enabled. The standard-motion launch used the runner override. [Public sites](https://github.com/shay2000/Kestrel-chromium/actions/runs/50919921224/artifacts/17488309077) failed the Guardian scroll check with filtering on and off. Both screenshots show a Legal Terms and Privacy prompt. Leave it unanswered. Wikipedia, Ars, The Verge and MDN scrolled in both modes. Article and Back checks, editor input and Undo, WebM and filter restoration passed. These workflows measure functionality separately from the power workload.


### Sidebar performance and UI · 21 December 2026

Hosted macOS 26.7.3, Xcode 26.6, native 1920 × 1200 full screen. [Baseline 3131fac](https://github.com/shay2000/Kestrel-chromium/actions/runs/50834047841/artifacts/17451668269), [plain rows f3f405a](https://github.com/shay2000/Kestrel-chromium/actions/runs/50836133616/artifacts/17453467032), [final 1db8feb](https://github.com/shay2000/Kestrel-chromium/actions/runs/50838070773/artifacts/17454498622). Each cell below uses that order. These are different hosted Macs. See `screens/kestrel-settings-crowded.json` for individual samples.

| Restored tabs | First switch ms | Warm median ms | Tree MiB | Tree CPU % | Tree wakeups/s |
|---|---|---|---|---|---|
| 50 | 1023 / 937 / 805 | 472 / 409 / 377 | 550 / 557 / 565 | 3.76 / 2.72 / 4.26 | 133 / 99 / 168 |
| 100 | 1007 / 1077 / 1176 | 585 / 526 / 633 | 631 / 640 / 638 | 5.38 / 4.86 / 3.62 | 212 / 214 / 73 |
| 200 | 1405 / 1150 / 1333 | 849 / 542 / 624 | 635 / 644 / 645 | 5.66 / 3.59 / 2.93 | 87 / 136 / 108 |

Each size opened only the two selected pages and persisted the final selection. Timing includes the keyboard helper, activation wait and two animation frames. Six warm switches alternate between the first and last tabs. Both later runs improved the 50- and 200-tab warm medians. Results were mixed at 100 tabs and memory was slightly higher. Compare on one Mac before drawing conclusions about CPU, energy or typical latency.

`TabStripView` defers menu construction, reuses the page URL for menu availability and avoids subscribing every drag modifier to the whole tab store. [First run](https://github.com/shay2000/Kestrel-chromium/actions/runs/50834364933) and [repeat](https://github.com/shay2000/Kestrel-chromium/actions/runs/50836053901) measured 652 and 670 ms warm at 200 tabs. The intervening test 50834450593 failed because the pointer helper excluded the combined tab label. The repeat right-clicked the measured background row and verified Rename Tab, Copy Link and Open in Split View With. Ordinary lists now use one row per unpinned tab, preserving the existing grouped and split rendering.

Compare the [earlier menu capture](https://github.com/shay2000/Kestrel-chromium/actions/runs/50836053901/artifacts/17452934583) with the final `organisation-tab-menu.jpg`. Menu tracking now clears the hover preview behind the menu. Checked workspace dots, collapsed and expanded groups, and selected rows in the full-screen runs. [Settings panels](https://github.com/shay2000/Kestrel-chromium/actions/runs/50835991466/artifacts/17453242107) passed at `b3cd311`. Inspected all seven category captures and General in dark appearance. Settings and right-click checks use a standard window.

### Restored tab switching · 20 December 2026

[Organisation](https://github.com/shay2000/Kestrel-chromium/actions/runs/50659649566) at `c63b30b` on macOS 26.7.3 with Xcode 26.6. [Metrics and screenshots](https://github.com/shay2000/Kestrel-chromium/actions/runs/50659649566/artifacts/17380645317) cover native full screen at 1920 × 1200. Session restoration excludes literal loopback addresses. The runner maps rail.test locally inside CEF. The harness reactivates Kestrel after the Space transition and checks display coverage.

| Restored tabs | First switch ms | Median of six warm switches ms | Tree footprint MiB | Tree CPU % | Tree wakeups/s |
|---|---:|---:|---:|---:|---:|
| 50 | 976.8 | 462.6 | 565.0 | 4.09 | 173.52 |
| 100 | 1785.2 | 644.3 | 644.5 | 3.35 | 151.75 |
| 200 | 2409.1 | 1097.6 | 591.9 | 6.96 | 129.21 |

Each size loaded exactly two pages. Switch time starts before the native keyboard helper launches and ends when the visible page reports through loopback after two animation frames. It includes the helper’s 100 ms activation wait. Idle samples cover five seconds after eight seconds settling. One process exited in the 200-tab sample. CPU and wakeups use surviving processes. A single hosted run cannot establish battery impact or physical display latency. These ungrouped tabs measure distant switching and do not isolate the benefit of indexing split and group membership.

[A follow-up experiment](https://github.com/shay2000/Kestrel-chromium/actions/runs/50660644198/artifacts/17380581833) at `68daece` wrapped each lazy sidebar entry in a stack. Median repeat switches took 758.1, 902.4 and 1223.1 ms. The hosted machines differ, so this does not establish causation. Removed the wrapper because none of the three sizes showed an improvement.

The retained change shares a frame map across sidebar rows and reads it during drag previews, hover card placement and selection scrolling. Idle rows no longer receive a new dictionary value on every scroll. [First trial at `f7c2793`](https://github.com/shay2000/Kestrel-chromium/actions/runs/50680662168/artifacts/17388755750) and [repeat at `c17424a`](https://github.com/shay2000/Kestrel-chromium/actions/runs/50681703003/artifacts/17389290200) passed grouping, workspace controls and all three full-screen sizes. Each size loaded only the two selected pages.

| Tabs | Warm median ms, trial / repeat | First switch ms, trial / repeat | Tree MiB, trial / repeat | Wakeups/s, trial / repeat |
|---|---:|---:|---:|---:|
| 50 | 443.6 / 588.4 | 753.3 / 1283.9 | 552.6 / 539.3 | 94.92 / 93.14 |
| 100 | 683.7 / 554.2 | 1439.2 / 1017.2 | 627.9 / 630.1 | 123.63 / 121.61 |
| 200 | 628.0 / 1084.5 | 1031.3 / 1647.8 | 650.4 / 578.2 | 119.94 / 61.13 |

The initial warm improvement at 200 tabs mostly disappeared in the repeat. Results at 50 and 100 moved in both directions. Treat these as regression measurements. For a speed claim, interleave versions on the same machine and separate shortcut dispatch, rail scrolling and renderer visibility.

### 1.2.4 B · Hosted sidebar timings · 18 December 2026

The [original run](https://github.com/shay2000/Kestrel-chromium/actions/runs/50204364254) at `6b2a84a` reproduced uneven delivery. The recorded tab hide had only 14 frames across 2.9 seconds. The following runs each start with the paired recording and recorder-off checks. They then replay ten warm opens and ten warm closes per side without recording on the same local fixture. The first transitions are excluded from the warm totals. These are separate hosted Macs with a 60 Hz display limit. System Reduce Motion was enabled. The desktop audit overrides it for the disposable launch.

Each row pools intervals within one direction. Times are milliseconds. The slow count covers gaps longer than twice the corresponding display-link target period. Native times measure the window resize call only. See `events.json` in each run’s Kestrel-motion-and-local-import artifact for individual deliveries and missing traces.

| Build | Panel | Intervals | Median | p95 | Worst | Slow | Native median | Native p95 | Missing traces |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| [`10e1e7d`](https://github.com/shay2000/Kestrel-chromium/actions/runs/50204587643) | tab show | 65 | 27.72 | 53.06 | 74.37 | 18 | 3.66 | 6.29 | 0 |
| [`10e1e7d`](https://github.com/shay2000/Kestrel-chromium/actions/runs/50204587643) | tab hide | 56 | 32.93 | 51.92 | 58.54 | 25 | 3.93 | 8.55 | 0 |
| [`10e1e7d`](https://github.com/shay2000/Kestrel-chromium/actions/runs/50204587643) | assistant show | 50 | 34.10 | 65.85 | 69.96 | 27 | 4.12 | 14.11 | 0 |
| [`10e1e7d`](https://github.com/shay2000/Kestrel-chromium/actions/runs/50204587643) | assistant hide | 46 | 39.97 | 59.12 | 96.39 | 32 | 5.66 | 14.51 | 0 |
| [`eac9301`](https://github.com/shay2000/Kestrel-chromium/actions/runs/50204672000) | tab show | 56 | 32.80 | 48.93 | 50.87 | 26 | 4.00 | 7.39 | 0 |
| [`eac9301`](https://github.com/shay2000/Kestrel-chromium/actions/runs/50204672000) | tab hide | 56 | 32.94 | 42.60 | 57.42 | 23 | 3.40 | 6.14 | 0 |
| [`eac9301`](https://github.com/shay2000/Kestrel-chromium/actions/runs/50204672000) | assistant show | 52 | 34.69 | 65.72 | 80.95 | 28 | 3.50 | 16.66 | 0 |
| [`eac9301`](https://github.com/shay2000/Kestrel-chromium/actions/runs/50204672000) | assistant hide | 42 | 41.98 | 83.54 | 113.17 | 28 | 4.71 | 27.22 | 0 |
| [`51c3194`](https://github.com/shay2000/Kestrel-chromium/actions/runs/50206772459) | tab show | 62 | 30.79 | 43.71 | 50.28 | 18 | 2.53 | 6.41 | 0 |
| [`51c3194`](https://github.com/shay2000/Kestrel-chromium/actions/runs/50206772459) | tab hide | 58 | 31.72 | 55.55 | 59.86 | 24 | 3.55 | 9.03 | 0 |
| [`51c3194`](https://github.com/shay2000/Kestrel-chromium/actions/runs/50206772459) | assistant show | 51 | 33.39 | 59.00 | 68.85 | 27 | 4.35 | 14.01 | 0 |
| [`51c3194`](https://github.com/shay2000/Kestrel-chromium/actions/runs/50206772459) | assistant hide | 48 | 35.27 | 59.66 | 94.30 | 28 | 4.80 | 21.87 | 0 |

Run `python3 scripts/measure-macos-motion.py <extracted-sidebar-frames>` on the Kestrel-sidebar-frames artifact. Each cell gives the longest visible edge gap in milliseconds and the average recording rate in frames per second. Static frames can be omitted by the recorder. A single capture does not establish the display refresh rate.

| Build | Tab show | Tab hide | Assistant show | Assistant hide |
|---|---:|---:|---:|---:|
| 10e1e7d | 50 / 13.5 | 84 / 4.5 | 154 / 30.4 | 67 / 35.3 |
| eac9301 | 66 / 19.7 | 100 / 4.0 | 194 / 32.0 | 100 / 41.1 |
| 51c3194 | 84 / 17.3 | 67 / 5.2 | n/a / 27.1 | 70 / 37.1 |

All four recorded edges moved in the expected direction. In the last Assistant show recording only the initial and final positions were distinguishable, so there is no measurable intermediate gap. The callback trace had three ticks. The recorder omitted enough motion that the captured intervals alone cannot rank these builds.

- `10e1e7d` adds the measurement loop with the original layout. All 40 uncaptured warm transitions produced usable traces in each run. Native window resize medians were below 6 ms across the three runs.
- `eac9301` deferred measuring tab and group drop slots until the panel settled. Both tab p95s fell, but the median opening interval rose from 27.72 to 32.80 ms and the number of slow opening intervals rose from 18 to 26.
- `51c3194` kept slot frames available and limited SwiftUI observation to active previews. Opening p95 fell to 43.71 ms, but closing p95 rose to 55.55 ms. Both experiments passed tab and pin reordering and Command-E draft entry. The recordings show intermediate movement and the final swapped order.
- `1090249` restores the original layout. The data does not establish a repeatable improvement across both directions. Keep the warm-cycle audit and the reversal tests. Compare cold and warm main-thread profiles on the same physical Mac before another layout change.

### 1.2.4 B · Local 60 Hz baseline and paired capture runs · 17 December 2026

First local physical-display frame run on this Mac: Apple M1 Pro, macOS 27.2.1 (26B131), LG HDR 4K at 2560 × 1440 @ 60 Hz, build `c5d7852` (unmodified motion code). `open --args` drops application arguments on macOS 27.2.1 (verified with a minimal test app), so the local audit launched the built binary through a small LaunchServices wrapper with the same `--use-mock-keychain --kestrel-motion-audit --use-fake-device-for-media-stream` flags and a stderr trace file. The hosted macOS 26.7.3 workflow is unchanged. Baseline artifacts (`events.json`, `measured.json`, full-rate sidebar frames and `display-hz.json`) are in `/private/tmp/kestrel-motion-baseline`; paired runs are in `/private/tmp/kestrel-motion-paired` and `/private/tmp/kestrel-motion-repeat-1`…`3`.

Baseline `Motion` run: `scripts/measure-macos-motion.py` read every frame. Display-link gaps (ms) were 32/33/33/39/27 for tab sidebar hide (6 ticks), 17/33/33/17/17/23/77 for show (8 ticks), 33/17/17/16/17/17/17/17/17 for Assistant show (10 ticks) and 82/17/17/17/17/17 for Assistant hide (7 ticks). Visible changed-edge gaps (ms) were 33/33/34/33/33 for tab hide (longest 34), 17/33/34/33/50 for tab show (50), 17/16/17/17/16/17/17/16 for Assistant show (17) and 50/34/16/17/17/16 for Assistant hide (50). Native resize calls were 0.04–8.6 ms each.

**Paired runs (roadmap 1.2.4 B step 2).** `scripts/macos-interaction-audit.py` now runs each sidebar shortcut once with the ScreenCaptureKit recorder and once without it, alternating which run comes first (capture first for tab hide and Assistant show, second for tab show and Assistant hide). Both runs keep the same 0.5 s idle period, 0.65 s trace wait and final-state check, and both read the same `KESTREL_PANEL` trace. Four local runs passed. Across the four runs:

| Transition | Capture max gap per run (ms) | Gaps > 33.3 ms | No capture max gap per run (ms) | Gaps > 33.3 ms | Native resize median capture / no capture (ms) | Visible longest gap, capture (ms) |
| --- | --- | ---: | --- | ---: | --- | --- |
| Tab sidebar hide | 39, 40, 39, 39 | 5 | 33, 33, 33, 37 | 1 | 1.80 / 2.13 | 34, 34, 34, 34 |
| Tab sidebar show | 56, 60, 33, 55 | 5 | 71, 79, 33, 38 | 3 | 3.08 / 2.78 | 50, 67, 34, 67 |
| Assistant show | 67, 33, 33, 59 | 2 | 17, 17, 33, 17 | 0 | 1.67 / 1.59 | 84, 33, 17, 50 |
| Assistant hide | 33, 17, 17, 69 | 1 | 17, 38, 33, 33 | 1 | 1.55 / 1.53 | 34, 33, 17, 33 |

With capture off, Assistant show delivered 10–11 display-link ticks at a steady 17 ms in three of four runs (one 33 ms gap), and Assistant hide was also mostly 17 ms. Capture added 33–67 ms gaps to every Assistant show run and a 69 ms gap to one hide run. The tab sidebar missed refreshes with or without capture: 2–5 gaps of 33–40 ms with capture and 3–4 gaps of 33–79 ms without capture per run. Native resize work stayed modest (median 1.5–3.1 ms, worst 10.1 ms) and did not explain those 33–79 ms gaps. A `sample` profile of the main thread during four tab sidebar toggles spent most active time in SwiftUI layout and AttributeGraph updates (`ViewGraphRootValueUpdater.render`, `NSHostingView.layout`, `TabStripView` evaluation); CEF `resizePage` accounted for roughly 30 ms across the four transitions. Next: profile the tab sidebar main-thread stalls in detail (step 4), collect ten opens/closes per side with cold samples separate (step 7), and repeat on a ProMotion display; this Mac currently has only the 60 Hz external display attached.

### 1.2.2 · 15 December 2026

[Interaction recording](https://github.com/shay2000/Kestrel-chromium/actions/runs/49672181834/artifacts/16943070898) and [event log](https://github.com/shay2000/Kestrel-chromium/actions/runs/49672181834/artifacts/16942231693) at d3d1d77. On the virtual 60 Hz display, gaps between changed Assistant page edges were 50, 67, 33 and 67 ms during opening. Native frame updates took 12.6, 3.4, 15.9, 4.7 and 2.7 ms. This leaves time between callbacks unexplained. Rail opening gaps were 66, 50 and 17 ms. The failed draft check left the panel open, invalidating subsequent resize checks. Re-run with cleanup and use scripts/measure-macos-motion.py on the recording directory. Verify physical 60 Hz and ProMotion screens separately.

[Follow-up recording](https://github.com/shay2000/Kestrel-chromium/actions/runs/49674295299/artifacts/16944110877) at ffbec81. The draft, resizing and drag checks passed. Maximum recorded gaps were 163 ms opening Assistant, 113 ms closing, 50 ms opening the rail and 67 ms closing. Assistant opening had four callbacks 67, 35 and 98 ms apart. The four native updates took 25.5, 5.0, 4.3 and 9.3 ms. Recording itself delivered 99 frames over 3050 ms. Use a paired replay with capture disabled to separate rendering delay from capture cost. These measurements do not establish monitor-matched animation.

### 1.1.9 · 15 December 2026

[Repeat comparison](https://github.com/shay2000/Kestrel-chromium/actions/runs/49583674214/artifacts/16904340358) after avoiding unnecessary rail scrolls and sampling pinned accents from the existing thumbnail. Median switches were 509.1 ms for 1.1.8, 477.4 ms for e18b1f4 and 405.8 ms for Ardia. Launch medians were 3970.8, 4869.8 and 1859.2 ms respectively. Both comparisons showed six-page memory down by about 38 MiB against 1.1.8. Switch and launch differences reversed direction. Three samples on each host cannot establish a speedup.

[Recorded display-link callbacks](https://github.com/shay2000/Kestrel-chromium/actions/runs/49585105405/artifacts/16904576830) and [visible page edges](https://github.com/shay2000/Kestrel-chromium/actions/runs/49585105405/artifacts/16904536847) on 48a0310 after disabling unused intrinsic size measurements. On opening Assistant, the four callbacks were separated by 90, 33 and 140 ms. The page edge showed just two changes 50 ms apart. On closing, the callback gaps were 42, 42, 54, 55 and 87 ms and the visible gaps were 50, 84, 68 and 32 ms. The rail showed gaps up to 50 ms. The hosted Mac misses callbacks as well as visible updates. Check the main thread during page resize on hardware before trying to adjust the easing curve.

[Same-runner benchmark](https://github.com/shay2000/Kestrel-chromium/actions/runs/49578831644/artifacts/16901975657) using three samples per app, medians below. The switch measurement includes shortcut delivery and detecting the previous visible page. A fresh run is needed to establish whether the regression repeats.

| Metric | 1.1.8 | 1.1.9 b83a091 | Ardia 0.2.50 |
|---|---:|---:|---:|
| Launch to window, ms | 4089.9 | 3677.5 | 2473.3 |
| New window, ms | 499.3 | 557.1 | 618.4 |
| Open URL to visible, ms | 1692.4 | 1141.5 | 816.7 |
| Switch to visible, ms | 423.3 | 507.4 | 316.3 |
| Six-page idle process tree, MiB | 699.1 | 661.1 | 380.4 |
| Six-page idle process tree, CPU % | 5.305 | 5.131 | 1.053 |

[Restored tabs](https://github.com/shay2000/Kestrel-chromium/actions/runs/49578943073/artifacts/16902155270) on 69dbaca, one sample per size. At 50, 100 and 200 tabs the process tree used 516.4, 510.3 and 534.7 MiB, with CPU of 6.015%, 3.655% and 3.651%. Nine processes at each size. Only the endpoints were exercised. Test 200 simultaneous live documents separately. The selected last row in the 200-tab image still reads New Tab as the page appears. Check title delivery after load.

[Panel captures](https://github.com/shay2000/Kestrel-chromium/actions/runs/49578930430/artifacts/16899222661) on a hosted 60 Hz display. Run python3 scripts/measure-macos-motion.py on the extracted folder. Changed edge intervals in ms were 33/34/16/17/33 for opening the rail, 17/16/34/16/34 for closing, 100/50/50 for opening Assistant and 33/33/34/50 for closing. Keep the physical 60 Hz and ProMotion checks open. In the [drag captures](https://github.com/shay2000/Kestrel-chromium/actions/runs/49578930430/artifacts/16901335002) Gmail and YouTube retain their icons during both moves. Ordinary labels overlap briefly during crossing.

### 1.1.8 · Recovery under storage pressure · 14 December 2026

- The encoder reserves eligible focused split members, then fills remaining slots in rail order. It tries the full count once and uses a bounded binary search only for oversize archives. Sorted JSON keys and unescaped slashes make the byte comparison stable. In the [Swift run](https://github.com/shay2000/Kestrel-chromium/actions/runs/49404769010/artifacts/16817165489) the large group-name case passed in 44 ms and the count-limit case in 3 ms. These are individual test times including setup and decoding. They do not establish a rendering frame rate.
- The [2× laptop run](https://github.com/shay2000/Kestrel-chromium/actions/runs/49404046367/artifacts/16813453923) used system motion settings at 3840 × 2560 pixels. Inspected last-window reopen, 1728-point search and both split appearances. The [interaction run](https://github.com/shay2000/Kestrel-chromium/actions/runs/49404761823) reported System Reduce Motion true and explicitly requested standard motion for the animation tests. All six default tiles were visible after restart.
- The initial combined recording exceeded the workspace’s 32 MiB transfer limit. In `2d7a84e`, panel resizing and tab dragging upload separately. Reviewed intermediate and settled [drag frames](https://github.com/shay2000/Kestrel-chromium/actions/runs/49406934479/artifacts/16817107373) and [result events](https://github.com/shay2000/Kestrel-chromium/actions/runs/49406934479/artifacts/16817132261). Tile centers swapped x positions 33.5 and 95 at y 140.75 and returned. The adjacent regular tab moved upward while the original moved down. The selected page remained selected. One sampled frame during the reverse Gmail drag showed a globe before the icon returned. This is a visual follow-up. No persistent icon or pin loss was observed.

### 1.1.7 · Everyday checks on 14 December 2026

[Final everyday Mac run](https://github.com/shay2000/Kestrel-chromium/actions/runs/49351513200) · [Screenshots and result](https://github.com/shay2000/Kestrel-chromium/actions/runs/49351513200/artifacts/16792157537) passed on macOS 26.7.3 and Xcode 26.6. After switching from the stalled embedded print preview to the native panel, Escape returned to the article. PDFKit reopened a saved copy and verified one page containing the expected text. The harness declined separate printer discovery requests from Kestrel and its helper. Chromium’s viewer displayed the independent PDF fixture. The same run passed transfer progress, pause, resume, Finder drag, cancellation, interrupted retry and persistent download history alongside the reading and search checks.

The previous zoom command moved by 0.1 CEF levels, or roughly 1.84%. The new command converts percentages with log base 1.2. The [first reading run](https://github.com/shay2000/Kestrel-chromium/actions/runs/49340780966) measured devicePixelRatio on a loopback page before zoom, after one step, on relaunch and after reset. The 110% step and reset passed. The same run verified a 20 pt Reader preference after relaunch, detected English, opened origin permissions, rendered a generated single-page PDF, filtered visits and recovered a closed tab. Print cancellation failed with Escape.

[General settings](https://github.com/shay2000/Kestrel-chromium/actions/runs/49339527083/artifacts/16783341724) showed Make Default in the existing Browser data card. [Motion and import](https://github.com/shay2000/Kestrel-chromium/actions/runs/49340283759/artifacts/16785061772) and [native extension actions](https://github.com/shay2000/Kestrel-chromium/actions/runs/49340283759/artifacts/16785437117) passed on `9c72afe`. Reviewed MDN, search, promoted preview, the local extension, Dark Reader and the Google Translate menu popup after a cold launch.

### 1.1.6 · Small text and warnings

The 1.1.5 floating search capture showed faint Return and Command-Return glyphs. The Settings captures showed orange error text on white. Replaced tertiary hints and strengthened warning text while retaining native icons and existing row heights. Contrast from sRGB relative luminance for warning ink against solid grayscale samples was 6.89:1 on white, 5.63:1 on #e8e8e8, 11.21:1 on #191919 and 8.42:1 on #303030. These are palette checks. Actual translucency, system rendering and disabled controls require visual inspection.

### 1.1.5 · Display timing on 14 December 2026

The window display link requests the active screen’s maximum refresh rate. The tests sample the easing curve at 60, 90, 120, 144 and 240 Hz. The Mac desktop runner reported 60 Hz. Both runs below used the standard-motion audit flags and captured the top 320 points without the former 30 fps recording cap. Accessibility polling pauses during the slide. The [separate Retina check](https://github.com/shay2000/Kestrel-chromium/actions/runs/49185048178/artifacts/16704874754) used system Reduce Motion.

Visible positions exclude the starting position. Gaps are milliseconds between consecutive captured changes of more than two pixels on the local fixture’s page edge, excluding shortcut latency. The last two pixels of easing can fall below that threshold.

| Panel | [800eea4 positions](https://github.com/shay2000/Kestrel-chromium/actions/runs/49187115056/artifacts/16706699189) | Gaps in ms | [8257012 positions](https://github.com/shay2000/Kestrel-chromium/actions/runs/49187752848/artifacts/16707321556) | Gaps in ms |
| --- | ---: | --- | ---: | --- |
| Tab rail opens | 6 | 33, 33, 17, 33, 17 | 5 | 50, 34, 33, 33 |
| Tab rail closes | 5 | 50, 33, 34, 16 | 4 | 50, 33, 50 |
| Assistant opens | 4 | 50, 50, 83 | 4 | 100, 162, 304 |
| Assistant closes | 4 | 33, 84, 16 | 4 | 33, 84, 50 |

The two builds have identical slide code. The second Assistant opening took 566 ms from the first change to the final captured edge. Neither run establishes a steady 16.7 ms cadence. The first display-link-only run showed two to three positions. The later tests also changed recorder load, so their difference cannot be attributed solely to pre-mounting panels or the native width-only layout path.

For the next performance pass, collect Instruments Animation Hitches and Time Profiler traces on a physical Mac at 60 Hz and ProMotion. Compare the same document with and without a live Chromium page. Inspect time under NSWindow.setFrame, native header layout and Assistant editor creation separately. Check ten cycles per configuration and rapid reversals. Keep actual frame intervals separate from the theoretical timing curve and screen refresh setting.

**1.1.4 · Native layout** · Previously, assigning the browser and visibility could each trigger a window update before the representable finished copying its properties. Three overlay setters also refreshed the hosted view individually. The representable now applies its entire snapshot in one pass. AppKit handles display after frame changes. Only a newly attached or hidden page requests front ordering, subject to the existing focus guard. This reduces repeated work during menu changes. The hosted runner’s screen capture samples visible changes and cannot establish the display refresh rate on a particular Mac.

### 1.1.4 sidebar timing samples

Measured with `python3 scripts/measure-macos-motion.py` from the first changed page edge to its final position. Both macOS 26.7.3 runners had system Reduce Motion on. The standard-motion audit flag enabled motion for these captures. Each cell represents a single gesture, excluding shortcut latency.

| Gesture | [Batched updates, ac79f3b](https://github.com/shay2000/Kestrel-chromium/actions/runs/49177900089/artifacts/16703018340) | [Panel-local state, 73c6adb](https://github.com/shay2000/Kestrel-chromium/actions/runs/49179071289/artifacts/16703084767) |
| --- | ---: | ---: |
| Show Assistant | 747 ms | 350 ms |
| Hide Assistant | 400 ms | 200 ms |
| Show tab rail | 250 ms | 233 ms |
| Hide tab rail | 233 ms | 150 ms |

The second run showed intermediate positions in both directions. Opening still exceeded the 180 ms target. For physical Mac acceptance record ten cycles, measuring input to first motion separately. Check native menus over a busy page as well. These timings describe the sidebars only.

[Drag frames](https://github.com/shay2000/Kestrel-chromium/actions/runs/49179071289/artifacts/16703682699) showed Gmail moving aside during the YouTube drag. Tile centers exchanged x positions 33.5 and 95 at y 140, then returned. Popup destination moved above Rail destination while the page remained selected. [Laptop captures](https://github.com/shay2000/Kestrel-chromium/actions/runs/49179147753/artifacts/16703961708) used the regular launch with Reduce Motion on. Check the two lower corners of the left pane in `laptop-split.png` after resizing, then compare `laptop-dark-split.png` and inspect `laptop-pins-reopened.png`.

**Final package** · [1.1.3 at aff0d26](https://github.com/shay2000/Kestrel-chromium/actions/runs/49149177438) passed 635 of 640 Swift cases with five opt-in skips. The initial directory URL comparison varied with a trailing slash. Setting `isDirectory` explicitly fixed it. The desktop harness now uses Chromium’s Command-bracket shortcuts while retaining WebKit’s original Control-Command bindings.

**13 December 2026 · final 1.1.3 site sample** · [Five-site run](docs/BLOCKING_1_1_2.md#final-live-site-run) observed 6.73 MB versus 16.46 MB over the same sampling windows. Back advanced one history entry at a time. Cold-load timing remained mixed.

**13 December 2026 · 1.1.3** · [Cookie evidence](docs/COOKIES_1_1_3.md#mac-evidence-on-13-december-2026). Consent-O-Matic is copied and loaded only on opt-in. Its 88,188-byte release ZIP is checked during packaging. User consent preferences and Chromium cookie enforcement remain separate.

**13 December 2026 · 1.1.2** · [Live-site methodology](docs/BLOCKING_1_1_2.md). The pinned extension contains 1,037 archive entries and approximately 34 MB uncompressed. Its profile copy keeps the signed application clean. The browsing probe records aggregate counts only.

**13 December 2026 · 1.1.1** · [Extension acceptance](docs/EXTENSIONS_1_1_1.md). Replaced the fixed 100 ms action lookup with up to 12 checks at 50 ms intervals. Stop on dismissal, changed page or duplicate names. Only one successful action press is intended. The Store matrix uses a fresh Swift build against pinned CEF.

**13 December 2026 · verified at 12ef60f** · [Package and desktop evidence](docs/CONTROL_1_1_0.md#final-package-and-visual-checks) passed, including the final 2× comparison and the combined denial, retry, motion and Web Store retest. The native Swift log shows 633 total, 628 passed, five skipped and no failures.

**13 December 2026 · 1.1.0** · [Client and review checks](docs/CONTROL_1_1_0.md). One scoped client grant per document. Lookups run off the main actor after a 160 ms debounce. Related-title scoring stops after 200 candidates. The local summary has no page-reading or provider dependency. The [2× display harness](docs/MACBOOK_LAYOUT.md) records actual window frames to catch silent resizing.

**13 December 2026** · Opening the selected file once under a nonblocking shared lock fixed stale picker metadata. The Mac tests cover replacement, an exclusive lock, read-only access and undo after editing a pin. See [the run log](docs/MOVE_IN_1_0_8.md).

**13 December 2026** · [1.0.8 migration](docs/MOVE_IN_1_0_8.md). The picker reads a bounded snapshot, checks the size again and retains no path. The preview reserves pins ahead of ordinary tabs. Background imports change the collection in one batch without creating a renderer for every record.

**13 December 2026** · [1.0.7 verification log](docs/FIND_AND_READ_1_0_7.md). The history query runs off the main actor and returns up to twelve candidate visits. Compact mode reuses a live Chromium page. The three-pane test now checks document content and membership separately.

**13 December 2026 · 1.0.6** · [Organisation guide and Mac evidence](docs/ORGANISATION_1_0_6.md). The reorder regression is fixed. Profile isolation, concurrent profile reuse, workspace moves, cleanup undo and minimum-size keyboard selection passed. The branch is `audit/motion-and-extension-install`.

**1.0.5 development · 12 December 2026** · [Packaged Mac run](https://github.com/shay2000/Kestrel-chromium/actions/runs/49032442741) passed at bf6180e with 603 Swift passes, five opt-in skips and zero failures. [Final desktop audit](https://github.com/shay2000/Kestrel-chromium/actions/runs/49033798403) passed at d9c82ea. Only diagnostic scripts and documentation changed after packaging. The [Mac evidence and follow-up](docs/RECOVERY_AND_DOWNLOADS_2026-12-12.md) covers independent PiP settings, sleep and wake, window undo, real file dragging, interrupted downloads, extension actions and preview rollback.

**12 December 2026** · [1.0.4 Preview 1](https://github.com/shay2000/Kestrel-chromium/releases/tag/v1.0.4-chromium-preview.1) published at 9a62663. [1.0.5 windows, recovery, PiP, sleep and download checks](docs/RECOVERY_AND_DOWNLOADS_2026-12-12.md) passed. Follow the [roadmap](ROADMAP.md) before starting 1.0.6.

[Settings and client setup review](docs/SETTINGS_REVIEW_2026-12-12.md) · 1.0.4 development. The native audit passed all seven categories, ten client choices and nine Kestrel submenus. See [agent connection instructions](docs/CONNECT_AGENTS.md) for live client checks.

[1.0.3 Preview 1](https://github.com/shay2000/Kestrel-chromium/releases/tag/v1.0.3-chromium-preview.1) shipped with floating webpage previews. [1.0.4 development handoff](docs/MCP_ACTIVITY_AND_MENUS_2026-12-12.md) covers the menu changes, MCP timeline, motion, search and five retired branches.

[Native diagnostics at aa9c56e](https://github.com/shay2000/Kestrel-chromium/actions/runs/48926577235) passed live Google results, Wikipedia and MDN, split resizing, preview form retention, host matching, local ZIP installation and both Chrome Web Store installs. This was a targeted interaction run. Preview 2 is based on the earlier full packaged build at 7c7ed5e.

[Sidebar, drag and search review](docs/SIDEBARS_AND_SEARCH_2026-12-12.md) — 12 December 2026. Changed sidebar travel to use elapsed time at `9225e65`. Hosted Mac recordings still exceed the 180 ms target. Native drag, address and floating search checks passed. See also the [earlier Chromium and extension audit](docs/CHROMIUM_DRAG_2026-12-11.md).

## Repair plan following Luna’s visual review

Start with the [step-by-step repair guide](docs/LUNA_REPAIR_GUIDE.md) and [menu retest list](docs/MENU_RETEST_2026-12-11.csv). Run 48801289114 reported 30 Kestrel and 19 Ardia commands unavailable at click time. The guide maps the September findings to the current Chromium implementation and separates proposed fixes from retests. The 40-point exception in each inventory belongs to Help. These are documentation corrections and planned checks. No new runtime results.

## User-flow and Ardia audit — 11 December 2026

Completed a native UI and code-to-test audit of the Chromium review build (`9699a62`). The full macOS workflow [48760713564](https://github.com/shay2000/Kestrel-chromium/actions/runs/48760713564) passed: ARM64 app build and package, 591 SwiftPM tests (5 skips, 0 failures), seven CRX3 verifier tests, lifecycle/focus checks, Google Translate and Dark Reader installs, extension actions after restart, and the WebKit menu/advanced-flow comparison. The separate [Ardia diagnostics run](https://github.com/shay2000/Kestrel-chromium/actions/runs/48760708397) passed the Kestrel/Ardia benchmark and both Kestrel/WebKit menu and workflow passes. Its retained [screenshots and event data](https://github.com/shay2000/Kestrel-chromium/actions/runs/48760708397/artifacts/16511752400) record 56 Kestrel checks across 13 menu headings, 42 WebKit checks, five in-window Kestrel menus, and no mismatches in either single-cycle workflow. The full packaged comparison also passed; it recorded 51 Kestrel menu checks and 42 WebKit checks.

The native desktop flow exercised address entry, local navigation, back/forward, tab switching, split creation/separation/equal sizing at 780×620, renderer-document retention after resize, tab close/reopen, Settings closure, Assistant sidebar/page switching, unsent draft and attachment retention, New Chat reset and normal app quit. The synthetic Assistant journey made no provider request. The [full comparison evidence](https://github.com/shay2000/Kestrel-chromium/actions/runs/48760713564/artifacts/16512095625) retains the page, menus, events and screenshots against the shipped WebKit app.

Three interleaved trials per app compared Kestrel's previous build, current build and Ardia 0.2.50 on the same hosted Mac. Relative to the prior Kestrel build, the current review build reduced local URL-to-visible time from 2,466 to 1,262 ms, six-page CPU from 5.832% to 3.378%, and wakeups from 101.39 to 54.74 per second. Ardia still opened the local URL 353 ms faster, switched tabs 59 ms faster, used 2.4× less six-page CPU and 215 MiB less process-tree memory, and showed 7.2× fewer wakeups. New-window timing was 578 ms for Kestrel and 582 ms for Ardia. The Ardia screenshot is blank when the first-window timing ends, so launch-to-window is not treated as a usable-content comparison. [Raw benchmark, captures and summary](https://github.com/shay2000/Kestrel-chromium/actions/runs/48760708397/artifacts/16511293204).

The [10 December ScreenCaptureKit audit](https://github.com/shay2000/Kestrel-chromium/actions/runs/48595686103/artifacts/16429338664) remains the motion evidence for this same app source: tab rail show/hide, floating search show/type/Escape and Assistant sidebar show/hide were captured while a local page stayed live. The tab rail and search transitions look smooth; Assistant expansion reads as a large step. Reduce Motion is wired in `ContentView.swift`, but the runner did not toggle the accessibility preference, so that mode is still unverified. Motion frame timings come from hosted virtual hardware and are not physical-display FPS measurements.

The same accepted Settings flow imported one synthetic Manifest V3 ZIP. Imports started disabled; the native picker, cancel/reopen permission sheet, explicit `storage` permission and `127.0.0.1` host selection, approval status, restart and active post-relaunch content script all passed. The [Store acceptance](https://github.com/shay2000/Kestrel-chromium/actions/runs/48760713564/artifacts/16511453731) installed Google Translate and Dark Reader through the native menu and visible Store controls, accepted native prompts, verified Dark Reader before and after restart, and confirmed cold extension action/options flows and quit-with-popup. Google’s “Switch to Chrome” banner can cover the working “Add to Chrome” control; the message belongs to the Store page and is confusing despite successful Kestrel installation.

Naturalness findings: core navigation, tabs/splits and the permission review are understandable. The local importer takes an extra trip through Settings compared with Ardia's menu-level “Add Extension” item. At the compact width Kestrel saves page space with icon-only tabs and pinned sites; Ardia exposes truncated titles in a wider rail. Ardia's menu census also exposes direct Bookmarks, History, Command Bar, duplicate-tab cleanup and grouping actions; Kestrel's native menus emphasize Assistant, Chats and Chromium. These are observed menu differences, not proof that Kestrel lacks each capability elsewhere. Follow up by testing Reduce Motion explicitly, refining the Assistant transition, adding an actionable direct local-import route and improving compact-rail title cues. The full findings and source/test map are in [the user-flow audit](docs/USER_FLOW_AND_ARDIA_AUDIT_2026-12-11.md).

## Exhaustive menu and visual layout audit — 11 December 2026

At audit commit `6aad3db`, the hosted macOS 26 ARM64 [full-menu workflow](https://github.com/shay2000/Kestrel-chromium/actions/runs/48801289114) passed for Kestrel Chromium and Ardia 0.2.50. [Artifact 16532956708](https://github.com/shay2000/Kestrel-chromium/actions/runs/48801289114/artifacts/16532956708) retains screenshots, accessibility trees, menu inventories and each action result. Kestrel opened 21 menu surfaces (13 menu-bar headings and 8 submenu surfaces), enumerated 172 rows and clicked all 8 enabled submenus plus 46 eligible enabled leaf actions; Ardia opened 33 surfaces (11 headings and 22 submenus), enumerated 278 rows and clicked all 22 enabled submenus plus 91 eligible enabled leaves. Both apps reported zero failures. The driver includes Apple → Recent Items, grouped Chats, Services and nested system menus; it re-resolves dynamic rows after each state change and preserves rows that shift as the menu updates.

The action report records 105 Kestrel and 133 Ardia skips, including controls disabled at inspection or by earlier actions, visible alternate rows sharing a frame, and macOS or external handoffs. Hidden/overlapped row counts are separately recorded (20 Kestrel, 18 Ardia). The driver did not force disabled items or launch unrelated system/external applications. The submenu count covers discovered menu-bar submenus. Click counts exclude commands unavailable at activation; the skip records list exact exclusions.

Visual checks resized each app to 780 × 620, 900 × 700 and 1200 × 800. The hosted 1024 × 768 desktop constrained the latter two to 900 × 647 and 944 × 647 actual frames. Across all sizes, all enabled interactive controls in the accessibility tree had nonzero, on-screen frames within the main window (24 Kestrel controls and 6 Ardia controls per capture; zero bounds errors). Menu items measured 24 points high except one 40-point Help row in each app. Ordinary consecutive item gaps were 0 points; separator breaks measured 11 points. Kestrel's seven Settings categories were opened and screenshot-verified against their expected heading/subtitle using an OCR capture retry. Sidebar category rows measured 36 points. Screenshots compare the Kestrel New Tab search/pinned-site alignment and compact icon rail with Ardia's wider labeled rail; Ardia's clean-profile help/share prompt covers part of its lower-left New Tab area.

The Settings screenshot race uncovered in the preceding diagnostic was fixed in the audit workflow: after a category click, capture retries until OCR confirms the target category subtitle, then stores that verification beside the screenshot. The menu driver now resolves the current visible row after each state change and delays the synthetic New Chat action until saved-chat leaves are exercised. These are test harness/workflow changes; product UI source was not modified for the exhaustive menu/layout pass. Drivers: [`test-menu-hierarchy-macos.py`](scripts/test-menu-hierarchy-macos.py), [`macos-accessibility.swift`](scripts/macos-accessibility.swift), [`verify-macos-screenshot.swift`](scripts/verify-macos-screenshot.swift), orchestrated by [`.github/workflows/macos-desktop-diagnostics.yml`](.github/workflows/macos-desktop-diagnostics.yml).

The runs did not call an AI provider, exhaustively toggle every individual Settings control, download files, verify signed CRX3 through the visible importer, certify broad WebExtension compatibility, or complete physical-device passkey/QR sign-in. All seven Settings categories were opened and their screenshots OCR-verified. Product UI source did not change for the menu/layout audit; the accessibility/menu harness and screenshot workflow did change. Work remains on `audit/motion-and-extension-install`; this does not merge to `main` or publish the review DMG.

## Browser motion and extension installation — 10 December 2026

The native macOS motion audit records the tab rail, floating New Tab search and Assistant sidebar while sending normal keyboard input over a real Chromium document. In the initial captures, native Chromium covered the floating search even though accessibility inspection found its controls. The live-page search now renders and receives input in the existing native Chromium overlay. The final audit verifies the visible search field, typed text, Escape dismissal and the underlying document. The tab rail moved across captured frames; the Assistant sidebar changed in one main visual step and felt abrupt. Capture timings come from the hosted virtual macOS desktop. Reduce Motion is wired to suppress the browser's tab and search transitions, but the runner used its default motion setting. [Final motion and import evidence](https://github.com/shay2000/Kestrel-chromium/actions/runs/48595686103/artifacts/16429338664).

Extensions explicitly names the Chrome Web Store destination. Settings describes the difference between the Store and selecting a package on disk. The final Settings acceptance opened a local ZIP through the native picker, allowed cancelling its permission review, required each requested permission and site choice before approval, showed the restart instruction next to Import, and confirmed the extension ran on a local page after a real quit and relaunch. The Store acceptance used its native menu entry and visible install controls for Google Translate and Dark Reader, confirmed both native prompts, verified Dark Reader changed a page before and after restart, and confirmed the installed Google Translate action. The store page still displays Google's “Switch to Chrome” promotion, so users can mistake that site copy for a Kestrel restriction. [Final macOS run](https://github.com/shay2000/Kestrel-chromium/actions/runs/48595686103) · [Local ZIP, motion and install evidence](https://github.com/shay2000/Kestrel-chromium/actions/runs/48595686103/artifacts/16429338664) · [Store and extension-action evidence](https://github.com/shay2000/Kestrel-chromium/actions/runs/48595686103/artifacts/16429312250).

## Ardia comparison and native desktop audit — 10 December 2026

The extension catalogue now skips re-parsing unchanged Chromium preference files. It still checks for preference changes at the existing cadence, reads approved unpacked extensions directly, and refreshes managed package metadata periodically. With no installed actions, the browser skips the native extension-toolbar accessibility walk. The regression checks file creation, same-size atomic replacement and removal.

A CEF timer experiment used one timer for requested work and the 33 ms fallback. It compiled and passed 591 SwiftPM tests with five skips, lifecycle checks and native extension acceptance. The three paired desktop trials measured 80 main-process wakeups/s with one page open, compared with 73 for the previous Kestrel build and about four for Ardia. The timer experiment was reverted. Build cache restore keys now include the CefSwift patches and the patch script, so a runner with a removed patch in its checkout cannot be selected for the final build. [CEF reference implementation](https://github.com/chromiumembedded/cef/blob/master/tests/shared/browser/main_message_loop_external_pump.cc) · [Timer experiment results](https://github.com/shay2000/Kestrel-chromium/actions/runs/48567484756/artifacts/16417761016).

The desktop runner compares actual Ardia 0.2.50, the previous Kestrel build and the optimised build on one Mac. It rotates browser order, uses local fixtures and samples process counters without enabling renderer accessibility during idle measurement. Launch timing ends at the first visible window. Navigation and tab-switch timing require the intended web page to report visible after two animation frames. Idle counters cover the app and its observable process descendants. Shared hardware, three trials and different app defaults limit generalisation. The first attempt exposed Ardia's onboarding and a Chromium Safe Storage prompt when alternating ad-hoc Kestrel signatures. The retry sets up disposable Ardia trial data as its own benchmark does and uses Chromium's mock keychain only for those runner launches. [Ardia release](https://github.com/ardia-browser/ardia/releases/tag/v0.2.50) · [Ardia release benchmark](https://github.com/ardia-browser/ardia/blob/69e5280a565172ace3c379915d3a7f0256e136fb/apps/browser/scripts/perf/native-bench.mjs).

The menu census opens every macOS menu-bar heading and records its rows and a screenshot. The existing driver also checks grouped chat submenus, activates Chromium's in-app destinations and exercises selected commands via native input. The focused audit checks in-window context and dropdown menus. The initial Kestrel census recorded all 13 headings. Its wider desktop run also recorded independent Chrome Web Store button availability failures and exposed a resize-driver assumption about the Dock's usable area. The corrected driver fits the requested frame inside the reported work area and records actual frame geometry on mismatch. The stress tests also caught Chromium retaining keyboard focus after the attachment picker and consuming the Assistant shortcut. Kestrel now handles the configured binding at the same native window boundary as its address and split commands. [Initial workflow](https://github.com/shay2000/Kestrel-chromium/actions/runs/48563666550).

The retained optimisation completed three interleaved rounds per app on the same macOS runner. The table reports medians, with lower values preferable for this workload. The first-window signal measures WindowServer geometry. The Ardia launch capture showed a blank screen at that point, so launch timings in the raw artifact cannot establish time to first usable content. Ardia's one-page CPU readings also varied with startup activity. The benchmark commit `3a2bb85` precedes the final full-page Assistant shortcut fix, which changes none of the measured commands. [Raw samples and visual captures](https://github.com/shay2000/Kestrel-chromium/actions/runs/48571087700/artifacts/16419695634).

| Measurement | Kestrel before | Kestrel after | Ardia 0.2.50 |
| --- | ---: | ---: | ---: |
| Open a local URL until visible | 1,381 ms | 1,087 ms | 897 ms |
| Switch to the previous loaded tab | 375 ms | 345 ms | 356 ms |
| Open a new document window | 446 ms | 508 ms | 600 ms |
| Six-page process-tree CPU | 4.96% | 4.02% | 1.02% |
| Six-page process-tree footprint | 623 MiB | 599 MiB | 379 MiB |
| Six-page process-tree wakeups/s | 146 | 94 | 9 |

Reviewed native menus and light, dark and narrow page captures for both apps. The 90-point compact Kestrel rail shows icons in place of tab titles at that width. Ardia's wider rail retains truncated titles. The final Kestrel diagnostics passed 56 menu checks across all 13 headings, three Chats submenus and five in-window menu surfaces. Both native workflows passed, including exact renderer readback after split narrowing, the Assistant page and sidebar shortcuts after file selection, and preservation of the synthetic draft and attachment. Ardia's census recorded real rows and screenshots for all 11 of its menu-bar headings. [Final Kestrel desktop audit](https://github.com/shay2000/Kestrel-chromium/actions/runs/48571919578) · [Kestrel native evidence](https://github.com/shay2000/Kestrel-chromium/actions/runs/48571919578/artifacts/16417637866).

The final application source `225a2a120bffef6a27d0094b6e201333a3065436` passed the full macOS build on ARM64 macOS 26.7.2 with Xcode 26.6 and Swift 6.3.3. SwiftPM reported 591 tests, five skips and zero failures. The workflow passed launch, navigation, drag selection, native lifecycle and overlay checks, Chrome Web Store installs, installed extension actions, desktop workflows and review packaging. [Full native run](https://github.com/shay2000/Kestrel-chromium/actions/runs/48571870034) · [Review DMG and checksum](https://github.com/shay2000/Kestrel-chromium/actions/runs/48571870034/artifacts/16418882924).

## Chromium navigation and tab overhead — 10 December 2026

Completed navigation now collects the favicon and page background in one renderer request per decoration update, down from two. Loading progress is no longer observed by a store that displays no percentage, and unchanged engine values no longer publish new SwiftUI state. Removed the unused Chromium theme and edge-sampling fields. Renderer evaluations cancel their timeout on completion, so successful requests no longer leave a deadline task waiting to wake up.

Split resizing updates the existing pair once and skips invalid input and unchanged clamped values. Renaming or moving an ordinary tab skips encoding and writing the pinned-tab archive. Pin mutations still use the existing format. Browser stores receive search engine changes from the tab store when the setting changes.

Ardia's [tab lifecycle policy](https://github.com/ardia-browser/ardia/blob/05e5daad1c69a9f495a62e570b1d37e4e56bc4b0/crates/ardia-app/src/tab_lifecycle.rs) protects visible, recently audible, loading and otherwise active pages when deciding what to sleep. For Kestrel, a comparable experiment would first need to measure background idle wakeups and memory across the browser and renderer processes, then account for both visible split panes and the page an assistant task is using. Ardia's [desktop gate](https://github.com/ardia-browser/ardia/blob/05e5daad1c69a9f495a62e570b1d37e4e56bc4b0/scripts/benchmarks/desktop/quick-gate.sh) interleaves candidate and control trials for launch, tab switch and idle wakeups to account for variation. The changes in this pass reduce specific operations. End-to-end latency, idle CPU and memory were not benchmarked.


The [baseline](https://github.com/shay2000/Kestrel-chromium/actions/runs/48529627707), [navigation checkpoint](https://github.com/shay2000/Kestrel-chromium/actions/runs/48529813302) and [complete code change](https://github.com/shay2000/Kestrel-chromium/actions/runs/48529953190) passed the macOS workflow. The final code at `04fdb4d0bec5a50a69944637792575fadd0fc56b` ran on macOS 26.7.2 ARM64 with Xcode 26.6 and Swift 6.3.3. The native suite reported 590 tests, five skips and zero failures. Launch, navigation, drag selection, lifecycle, extensions, desktop comparison and packaging passed. Reviewed the launch and narrow split screenshots and the WebKit comparison. Four local JavaScript fixtures also passed for favicon selection, same-origin fallback, opaque origins and a missing document element. [Review DMG and checksum](https://github.com/shay2000/Kestrel-chromium/actions/runs/48529953190/artifacts/16399537179).

## Desktop parity fixes — 6 November 2026

Fixed persistent CEF host transfer so outgoing SwiftUI views cannot hide incoming split cards, separated native activation from content-click focus, and routed Kestrel's split/address bindings before Chromium accelerators. The native address editor remains mounted under the formatted URL and receives shortcut focus synchronously. Restored root SwiftPM resource/test discovery and retained native integration checks. Foundation fixture writes established that all 12 saved chats load. Investigation of the shipped WebKit signature then confirmed a separate upgrade boundary: its archive is sandboxed, while CEF preferences are outside that container. A bounded, schema-validated startup import now copies only transcripts when the current archive key is absent and preserves existing/deleted chats and the legacy file.

The [implementation record](docs/DESKTOP_PARITY_FIXES_2026-11-06.md) retains failed candidates and test corrections, including an explicitly reverted own-bundle defaults-suite startup failure, a real LAN permission prompt, a hosted-editor activation error, a synchronous refocus regression and a screenshot-confirmed OCR miss. It also records process-specific automation, native events, actual main-document resize/readback and a clean profile for layout comparison. The current source `0ab4e61dd99b0d4a557f0b71bde646375cd3001f` passes 590 native tests, five skips, zero failures. The [focused comparison 42242594620](https://github.com/shay2000/Kestrel-chromium/actions/runs/42242594620) passes 38 Chromium/30 WebKit menu checks and both advanced cycles with no input mismatches and clean native quit. Native CEF creation now reserves its tab across reentrant AppKit work, retries deferred hosts after publication and rejects orphan pages after closure/quit. A stricter read-only renderer check confirms exactly B/A documents and headings before/after narrowing; fully framed captures were inspected against WebKit. Actual menu cancellation plus visible-coordinate validation resolves the driver clicking hidden items after earlier AX-opened menus remained tracking. The [full companion run 42242594639](https://github.com/shay2000/Kestrel-chromium/actions/runs/42242594639) **passes every step**, including the stricter renderer readback, 17 focus/window assertions, seven CRX/11 lifecycle cases, actual Store installs/restart, fresh menu popup/selected-tab context, popup-open Command-Q, both advanced cycles and clean review app/DMG/signatures. Full-run captures were inspected. [Review DMG/checksum artifact](https://github.com/shay2000/Kestrel-chromium/actions/runs/42242594639/artifacts/13518745146), expires 6 December 2026. No release/main change; physical passkey/Apple-helper gates remain.

## Native extension actions and 1.0.2 release — 5 November 2026

Published [1.0.2](https://github.com/shay2000/Kestrel-chromium/releases/tag/v1.0.2-chromium-preview.1) from source `757a17f779ea6dfe01527500c1189e4cebaedc09` and [complete Mac run 42085793532](https://github.com/shay2000/Kestrel-chromium/actions/runs/42085793532). Genuine actions now live in Kestrel's Extensions command menu, pinned toolbar shortcuts and independently chosen shortcuts beside Chats. Google Translate's real active-tab API, menu/sidebar popup, options page, visible Settings toggles, clean restart without forced renderer accessibility and quitting with its popup open passed. Window censuses found zero escaped standalone Chromium toolbars.

Fixed the missing CEF toolbar attachment at `OnWindowChanged`, retained a temporary view argument for each consuming `SetFlexForView` call, and prevented native page layout updates from covering Settings. The native ownership regression repeats 50 layouts and final release; the window regression covers independent Settings and page-owned popups. The test clears shortcut modifiers before physical settings navigation. Existing 17 focus/toolbar/network assertions, seven CRX cases, 11 lifecycle/ownership cases, both Store installs/options/restart, WebKit comparison and clean packaging/signatures passed.

[Publication 42087963304](https://github.com/shay2000/Kestrel-chromium/actions/runs/42087963304) passed ten guards and promoted the exact tested DMG without rebuilding, including mounted-app and uploaded-byte checks. SHA-256 `2f54d9ea0655af392adb48b6d2221c416a3cc3f2ca95400a22f8c2963f238c47`. [Provenance](docs/CHROMIUM_1_0_2_RELEASE_2026-11-05.md) · [Implementation](docs/EXTENSION_ACTIONS_2026-11-05.md). Apple silicon/ad-hoc/non-notarised; native QR and physical passkey ceremonies remain unverified, and Apple's Passwords helper still lacks an accepted Kestrel identity. Full extension-catalogue/API compatibility, dynamic shortcut artwork/badges and Settings imports are not established. No paid credential service or main merge.

## Published extension-bar and QR audit — 5 November 2026

At the user's request, tested the exact released 1.0.1 DMG in [run 42036805210](https://github.com/shay2000/Kestrel-chromium/actions/runs/42036805210), audit source `03beb31621143d6a680cc6bb974355d63a8de926`. Actual Google Translate installation succeeded, but neither the native toolbar nor the macOS Extensions menu exposed its action. The menu offers management/import guidance only. The Kestrel action UI is missing and must not be inferred from installation/options acceptance.

Three native WebAuthn requests (hybrid credential sign-in, discoverable sign-in and cross-platform registration) were tested before and after a real Bluetooth power-on attempt. All six stopped at the Bluetooth sheet and showed no `FIDO:/` QR. `system_profiler` reported an off `APPLE_VIRTUAL` controller; `blueutil --power 1` failed with exit 75 and power remained off. No virtual authenticator, mock adapter, personal account or fabricated QR was used. Audit execution completed, while the final feature-acceptance check deliberately failed. [Results and evidence](docs/EXTENSION_MENU_QR_AUDIT_2026-11-05.md). No app-code, DMG or release change; physical QR rendering/ceremony and actual extension actions remain open gates.

## Native Chromium window integration and 1.0.1 release — 5 November 2026

Reproduced Preview 2's dimmed owner frame, consumed first toolbar click and broken native address focus using real macOS pointer/keyboard events. Coordinate main/key windows and first-mouse delivery per document; resolve shortcuts and actual native field focus to that document. Host the existing toolbar and page inside one CEF card, preserve CEF's original content view and use a per-instance public hit-test override so normal AppKit gesture dispatch reaches native overlays. Keep native drag views in empty margins, proxy traffic-light actions to the document and crop cursor/images to the page. Sample HTML canvas colours before a transparent body. Fixed a real refused/DNS/network crash caused by the invalid `-200 ... -299` Swift range; classify `-299 ... -200` with regressions and native recovery. Auxiliary Chrome UI now notifies Kestrel for inherited app clients as well as the default client. [Causes, implementation and acceptance](docs/NATIVE_WINDOW_INTEGRATION_2026-11-04.md).

Accepted source `f263131f4617eebcecdbda37c8e1987801ec9e87`, [Mac run 42012454676](https://github.com/shay2000/Kestrel-chromium/actions/runs/42012454676): all **17 native focus/toolbar/network assertions**, native overlay dispatch/ownership regression, **seven CRX tests**, **nine CEF lifecycle tests**, browser/MV3/selection, dirty-form cancellation/quit, both Store installs/options/restart, zero extra Chromium toolbars at all five census stages, WebKit comparison, signatures and clean DMG packaging passed. Inspected focus, options, Google Translate and comparison captures. Linux: **426 tests, five skips, zero failures**. Earlier failed native workflows are diagnostic evidence and supply no release DMG.

Published [1.0.1 native window integration preview](https://github.com/shay2000/Kestrel-chromium/releases/tag/v1.0.1-chromium-preview.1) from those exact bytes. [Publication run 42014269895](https://github.com/shay2000/Kestrel-chromium/actions/runs/42014269895) passed **10 guard tests**, original ZIP/DMG/mount/signature/version/arm64 checks and downloaded asset hash comparison. DMG SHA-256: `15d8a915d80f2d183811040a766ab1265e2e43868280b7154334381ad20cf343`. [Full provenance](docs/CHROMIUM_1_0_1_RELEASE_2026-11-05.md). Ad-hoc signed/non-notarised; no main merge. Physical QR sign-in, Apple helper identity acceptance, native action popups and catalogue-wide extension compatibility remain separate gates.

## Extension window ownership and Preview 2 — 31 October 2026

Reproduced the user's Google Translate report on the published Preview 1 DMG in [run 41212287730](https://github.com/shay2000/Kestrel-chromium/actions/runs/41212287730): Chromium's post-install UI created an ordinary Chrome window inside Kestrel's own process/profile, and Dark Reader opened its welcome tab there. The earlier install/effect/restart acceptance missed that additional window. Added default-client notification and main-frame/method/profile-aware initial navigation interception, dismissing blank install UI and routing eligible welcome/options GET destinations to Kestrel tabs before deferring provisional browser closure. Kept lifecycle tracking, renderer sandbox and helper layout. Extension origins now survive normalisation/navigation. No complete tabs/windows ID virtualisation is claimed; see [implementation, limits and native evidence](docs/EXTENSION_WINDOW_OWNERSHIP_2026-10-31.md).

Full [Mac run 41214983097](https://github.com/shay2000/Kestrel-chromium/actions/runs/41214983097), source `51fd1003aa7a3be3c3e834487e577b9c6a5b34db`, passed seven crypto/seven C-callback tests, packaged-app lifecycle/selection/MV3, both real Store installs, zero escaped Chromium toolbar counts, Dark Reader welcome and live styling, actual fixture options promise/document, restart, WebKit comparison and clean DMG/signatures. Linux: 419 tests, five skips, zero failures. Inspected final Google Translate/options and WebKit comparison captures. [Preview 2](https://github.com/shay2000/Kestrel-chromium/releases/tag/v1.0.0-chromium-preview.2) promotes those exact tested bytes; [publication run 41215849512](https://github.com/shay2000/Kestrel-chromium/actions/runs/41215849512) passed nine guard tests, artifact/DMG/mount/signature checks and downloaded asset hash verification. DMG SHA-256: `4b6b3f95d9c23b63ad67d1cc62855fccefe73078ee49ebb21d19baeb877ab8fe`. [Release provenance](docs/CHROMIUM_PREVIEW_2_RELEASE_2026-10-31.md). Apple silicon, ad-hoc signed/non-notarised, no main merge; physical authentication limits unchanged.

## Apple Passwords research and published Chromium preview — 31 October 2026

Researched Apple's official iCloud Passwords 3.4.0 listing, Mac guide and public browser-distribution data at `c7aeff114575f18bd90c64dd4f45ff373abc745b`. Apple's own documentation confirms that its macOS 15.5+ native helper uses signed launch constraints for listed browser identities; Kestrel is absent and the current app is ad-hoc signed. A supported route needs Kestrel's own distribution identity, Apple's inclusion and an OS update before native-host and credential acceptance. The extension's QR feature configures verification codes, not phone WebAuthn. See [the investigation](docs/APPLE_PASSWORDS_EXTENSION_2026-10-31.md). The user accepts phone/QR conditionally; a physical ceremony remains unverified. No Apple submission, personal vault access or helper bypass was performed.

At the user's explicit request, published [v1.0.0-chromium-preview.1](https://github.com/shay2000/Kestrel-chromium/releases/tag/v1.0.0-chromium-preview.1) in the public Chromium repository. Promoted the exact clean DMG from passing run `41208164060`, source/tag `a3e63faab8e002bfb2c1f618f4f1c0a9390f7ed0`; no application rebuild/change or main merge. [Publication run 41210623134](https://github.com/shay2000/Kestrel-chromium/actions/runs/41210623134) passed all nine publication guard tests, original artifact/DMG checksums, read-only mount/deep signature/version/architecture/fixture checks, draft asset upload and downloaded-byte verification, then published the prerelease. SHA-256: `94692b366d7ae355d6936b3212506fd5b31249df3da86bf966603b48e3377508`. The Apple silicon preview is ad-hoc signed, non-notarised and has no signed auto-update feed. [Full release provenance](docs/CHROMIUM_PREVIEW_RELEASE_2026-10-31.md). Original WebKit release/signing material remains untouched.

## Chromium lifecycle implementation and free passkey research — 31 October 2026

Implemented the source review's native-browser/default-client tracking, callback identity, pending-creation/quit/cancellation, asynchronous sheet and handler-ownership fixes in a revision-checked CefSwift patch. Tab closure preserves models and drafts until confirmed native destruction; background unload choices reveal their source, and old callbacks cannot detach replacement models. Existing pages can reattach during quit while creation stays blocked. Added five native C-callback/ownership regressions and real packaged-app Stay, rapid-close, last-page and restart checks. Native store install/restart first passed the full [Mac workflow at 4d3edda](https://github.com/shay2000/Kestrel-chromium/actions/runs/41204037020), and the expanded suite passed at [0368612](https://github.com/shay2000/Kestrel-chromium/actions/runs/41206680141). The complete final source `a3e63faab8e002bfb2c1f618f4f1c0a9390f7ed0` passed [run 41208164060](https://github.com/shay2000/Kestrel-chromium/actions/runs/41208164060): seven native crypto and five lifecycle cases, background-form Stay, rapid/last-page and quit/relaunch acceptance, both native store installs and post-restart Dark Reader, comparison/signing/clean DMG. The final comparison was inspected and the stale spinner/scrollbar are gone. Exact artefacts are recorded in [the implementation acceptance](docs/CHROMIUM_LIFECYCLE_FIXES_2026-10-31.md).

Compared actual Chromium and WebKit 1.0.0 captures. Preserved shared chrome and corrected webpage scrollbar presentation, external-window reuse and stale overlays. Page overlays now observe loading/failure/handoff state directly, and detached hosts remove their own native overlays from the persistent CEF root. Researched free phone/QR and Bitwarden/KeePassXC routes using primary sources and pinned Chromium code. The ad-hoc app reached real Bluetooth passkey UI; a separate synthetic FIDO2 registration/assertion verified cryptographic and RP/origin/challenge binding. No physical phone, iCloud, Touch ID or provider ceremony is claimed. See [the research](docs/FREE_PASSKEY_OPTIONS_2026-10-31.md). Linux: 414 tests, five skips, zero failures. Renderer sandbox retained; no stable release or merge.

## Chromium shutdown source review — 31 October 2026

Reviewed Kestrel `9a45595`, the exact pinned CefSwift revision and matching CEF `4fa4ab5`. The leading recorded-crash hypothesis is premature shutdown with native browsers missing from the wrapper registry. Source confirms the default-client hook is unset, shared-client popup close ignores the callback browser ID, pending creation has no quit gate, quit cancellation has no reset, and cancellable tab close discards ownership immediately. Recorded normal-user triggers, proposed fixes, diagnostic ordering and Mac reproduction criteria in [the crash review](docs/CHROMIUM_CRASH_REVIEW_2026-10-31.md). Post-restart extension activation remains a separate unresolved observation. Documentation only; no new runtime fix, Mac run or passing acceptance is claimed.

## Native Chrome Web Store acceptance — 31 October 2026

Operated the packaged CEF app on macOS 26.6.2 ARM64 / Xcode 26.6 / Swift 6.3.3 using real Google Translate and Dark Reader Web Store links. Both native permission prompts and installations passed; Dark Reader changed example.com. Added repeatable runner UI acceptance with screenshots, fixed page diagnostics and native permission confirmation, correct extension IDs, live page effects, quit/restart and crash-report checks. Retained CEF's real default Chromium identity and made the MV3 fixture marker legible in runner captures.

Acceptance remains failed: the original process crashes in CEF shutdown and Dark Reader does not activate after relaunch, although both package directories persist. A revision-checked CefSwift main-queue termination experiment was tested and removed after it reproduced both failures. The root cause is unresolved. [Evidence and exact runner sources](docs/CHROME_WEB_STORE_ACCEPTANCE_2026-10-31.md) distinguish initial install success from restart failure. The workflow remains red. App compilation and seven native CRX tests passed; Linux: 414 tests, five skips, zero failures. No release, merge, iCloud Passwords integration or passkey ceremony was performed.

## Chromium CRX import follow-up — 31 October 2026

Synced `full-feature-port` through `20607a9` and addressed the current Chromium handoff's unchecked CRX container/identity fault. CRX3 proofs now authenticate the exact archive and signed ID; extraction preserves the developer key before the reviewed fingerprint is created. CRX2, invalid signatures, conflicting manifest identities and malformed protobuf fields fail before approval. Corrected the permission-sheet copy and legacy extension-capability assertions. Native RSA/ECDSA and malformed-input regressions are wired into the macOS workflow. Linux: 414 tests, five skips, zero failures. Native CryptoKit/Security: seven tests, zero failures (including file mutation after verification); The complete [Mac workflow](https://github.com/shay2000/Kestrel-chromium/actions/runs/41167244571) passed the CEF build/signing, browser/MV3/selection checks, Web Store and WebKit comparison, and clean DMG packaging. The native suite uses SwiftPM discovery in a temporary package, and screenshot assertions normalise OCR whitespace while retaining failure diagnostics. See [HANDOFF.md](HANDOFF.md) for the final workflow outcome and remaining external/native acceptance gates.

## Greptile follow-up — 30 October 2026

Six verified Greptile findings have source/regression fixes in [PR #11](https://github.com/shay2000/kestrel-webkit/pull/11). The native user journey also fixed Command-W closing the window and standalone resource-bundle startup failure. [The finding register](docs/GREPTILE_REVIEW_2026-10-30.md) records source/report links, severity changes and exact evidence.

Last completed native head `2c57562`: **663 tests, 13 skips, zero failures**, both packages/signatures, and 12 functional cycles / 283 assertions per app passed. All 28 images were inspected: **23 obscured captures and missing standalone provider/file marks prevent visual acceptance**. Source follow-ups compile/verify packaged images and avoid fixture hostname discovery; they remain natively unverified because [the final Mac run](https://github.com/shay2000/kestrel-webkit/actions/runs/41086456287) was blocked before execution by GitHub account billing/spending settings. Main remains `e626a29`, PR #11 stays open, and no public release was made.

Linux: **414 tests, five skips, zero failures**. A real local fixture request passed with hostname discovery forbidden; Bash syntax and whitespace checks pass. Resume the full native workflow after the account owner resolves Billing & plans, inspect every new capture, then merge. Live provider/helper gates remain open.

## Consolidation — 30 October 2026

The maintainer explicitly requested merging the consolidated implementation into main and retiring old branches, superseding the earlier draft-only delivery plan. PR #10 was the only open PR; all three backup branches contained changes already represented or superseded by the current implementation. The [branch audit](docs/PR_CONSOLIDATION_2026-10-30.md) records what is retained and why old snapshots were not replayed. Their exact tips were verified under private annotated archive tags before deleting the old branches. No application source or workflow changes were needed. PR #10 merged at `63641b0676b95f812cb20c873060734ac0ee73ff`; its tree exactly matched the reviewed PR head and retained the previously verified source/tests/workflow. All four old branches were deleted with exact-tip leases. At that audit’s completion, main was the only remote branch and there were no open PRs. Existing experimental-feature and live acceptance limits remain; no public release is part of this merge.

## Maintenance pass — 30 October 2026

- Continued draft PR #10 from `c8430e9`; no changes to main or public releases.
- **CONTEXT-01 fixed:** a 200-character Exa budget produced 4,200 characters (merged primary evidence plus twenty separately minimum-clamped excerpts). Structured evidence is now supplied once, and primary/secondary excerpts share one exact text budget, including existing current-page secondary evidence. Citation titles/URLs and prompt headings remain outside the text-excerpt budget. Regression cases failed before the fix.
- Normalisation/clipping now stops at the first omitted normalised character instead of splitting/joining and counting the whole page. Unicode graphemes, collapsed whitespace, exact boundaries and trailing whitespace retain regression coverage. This is a local preprocessing optimisation, not a claim about model or end-to-end browser latency.
- Local optimised-build microbenchmark (Linux x86_64, Swift 6.0.3): 100 clips of the same 1,170,000-byte ASCII page to 4,000 characters took 21.137 seconds before and 0.037 seconds after, with equal output checksums. A separate 5,000-sample deterministic Unicode/whitespace differential check found no differences from the original normalisation/clipping semantics. These temporary diagnostic harnesses are not native UI evidence or a stable cross-machine performance guarantee.
- **EXA-01 fixed:** request construction now uses the shared API-key whitespace sanitiser; embedded pasted newlines/spaces previously survived end-trimming and corrupted the header. The new regression failed before the fix.
- **HOST-01 fixed in source:** the outgoing host's onFocus observer could clear/replace a callback after its cached WKWebView was reparented. It now checks actual superview ownership, matching the existing resize/detach guards. A native regression exercises both clearing and replacing the stale callback; Mac execution is pending below.
- Moved the pure attachment capability check to `AIRequestAttachment.blocker` so the compatibility tests run on Linux. Five existing UI/Markdown tests now match the implementation's SwiftUI/WebKit import guards. Stored ZIP coverage stays universal; actual DEFLATE coverage explicitly skips without Apple's Compression framework rather than expecting a deflated fixture from a stored-only fallback.
- **CI-01 fixed in source:** recent Mac jobs failed before the app build because they invoked removed `scripts/verify-native-web-host.swift`. The workflow now runs its native XCTest replacement and the full deterministic suite, retaining the test log as an artefact.
- The workflow also runs `./build.sh` and strict signature checks of both standalone and Xcode bundles; build logs are retained as artefacts. Native helper/runtime inclusion remains opt-in and is not covered by a clean runner's default package.
- Linux baseline initially failed to compile because UI-only tests were unguarded. After the boundary fixes, regressions demonstrated the context/key faults. Final Linux build and full suite: Swift 6.0.3, **412 tests, five skips, zero failures**, 10.2 seconds. Shell syntax and diff-whitespace checks pass. Mac build/UI/helper acceptance is not established by these results; PR #10 remains draft.
- First hosted Mac run at `f412c3c` (Xcode 26.6 / Swift 6.3.3) built and packaged both apps with strict signatures, but its full log showed **654 tests, 13 skips, 11 assertion failures across three tests**. The new focus callback regression passed. The logging pipeline masked the test exit status: explicit Bash/pipefail now propagates failures. The green workflow badge from that run is not a passing suite.
- **BRAND-01 fixed in source:** command-line SwiftPM copies Assets.xcassets without actool compilation, so catalogue-only image lookup returned nil and left the generic process icon. Branding now falls back to the approved PNG inside the same resource bundle. The existing tests check actual loaded pixels and appearance changes; they have not been relaxed.
- **CLICK-01 fixed:** below-fold click targeting used a smooth scroll followed by a fixed reachability deadline. Background/detached WebKit animation can miss that deadline. Target preparation now scrolls instantly and retains all exact-target, visibility, hit-test and post-cursor checks. The existing offscreen/nested-label regression now also includes a page-level smooth-scroll style; it passes in the final native run below.
- Final native validation: [run 41042363692](https://github.com/shay2000/kestrel-webkit/actions/runs/41042363692), source/workflow head `850a9405d0bc54da0aaafb82d86328cfe8d33580`, on macOS 26.6.2 / Xcode 26.6 / Swift 6.3.3. **654 tests, 13 skips, zero failures**, 49.7 seconds, with explicit failure propagation. Both appearance-icon tests, below-fold nested-label clicking, and the new focus callback regression pass. Xcode build, standalone build.sh packaging and strict deep signature verification of both bundles pass. Latest Linux suite: **412 tests, five skips, zero failures**, 10.7 seconds.
- Downloaded and inspected all 18 final PNGs: 17 real app views plus the labelled wallpaper desktop fixture. Light/dark New Tab, Assistant, webpage/sidebar, Settings, resized and two-site split views render. Compared with docs/screenshots: the six seeded pins, vivid test wallpaper, fresh empty chats and current composer controls explain the expected fixture/version differences; these are not reproductions of a personal profile or earlier populated conversations. No live provider requests, real profile fills, purchases or helper acceptance were performed. Existing live acceptance gates remain open, and PR #10 remains draft.
- Final delivery after this verified code/workflow head changes documentation only; it skips redundant CI. No application source or workflow changes follow the passing run. Main and public releases remain unchanged.

Started 11 October 2026. Maintainer: Codex.

## Strategy

1. Preserve the latest Assistant implementation and unrelated work. Continue the existing draft PR; do not publish source to the public download repository.
2. Reproduce and fix New Chat reviving an earlier conversation. Audit asynchronous completion, cancellation, tab dispatch and saved-chat restoration; add regression tests around the actual failure.
3. Remove obsolete generated builds recoverably. Retain one current verified app, and keep build/test output outside source directories.
4. Archive historical handoffs and work logs under `archive/development/`. Keep a short current handoff pointing to this log and unresolved acceptance gates.
5. Remove personal machine paths and incidental identifying prose from maintained source and documentation. Preserve functional application identifiers, signing/service names, release URLs and required artwork attribution.
6. Audit test/diagnostic areas for stale or duplicate fixtures and unsafe cleanup. Remove only demonstrably obsolete code; retain useful regression coverage.
7. Run SwiftPM tests, native Xcode build, packaged-app signature checks and visible macOS acceptance of New Chat, saved-chat reopening and the Assistant surfaces.

## Boundaries

No credential/session access, data-store reset, public release, signing bypass or unrelated worktree cleanup. Existing Codex helper signing acceptance remains unresolved until a signed in-app response/action cycle succeeds. External CLI success does not prove that cycle.

CodeBuddy is authorised only for a bounded read-only review using `deepseek-v4.1-flash`; no filesystem tools, MCP, edits, network research or fallback paid model are authorised for that review.

## Evidence and progress

- Starting branch: `codex/agentic-browsing-reliability`, clean at `eeb10e8` (draft PR #10). Primary checkout remains separate on main.
- Host: macOS with Xcode 27.0 (27A266a).
- Inventory found historical handoffs at the root and superseded zipped builds in the primary checkout's ignored `build/` directory.
- Validation and cleanup results will be recorded below as completed.

### Confirmed bug register

- **CHAT-01 fixed:** New Chat selected the Assistant tab but left the New Tab search overlay and its old query active, and could leave the sidebar simultaneously visible. Launcher now uses the shared show-current route after reset. Original regression failed on both overlay/sidebar assertions; it now also asserts query removal.
- **CHAT-02 fixed:** An Exa connector returning after New Chat could seed research flags, subject and page evidence before checking its generation. The original late-result test made an unrelated new-chat follow-up search the old subject. Generation/cancellation is now checked before any returned connector state is applied.
- **CHAT-03 hardened:** Published conversation identity resets transcript source expansion/scroll state and full-page composer presentation state. The sidebar closes history/model controls and resets focus/context on conversation changes. Late-answer replacement-turn coverage checks that old task cleanup cannot stop the new turn or archive an old answer into it.
- **COPY-01 fixed:** Search-disabled guidance now names Settings → Assistant → Allow web search rather than the removed composer Web switch.

### Source/test cleanup

- Archived six historical root reports (about 2,100 lines of historical reports) under `archive/development/`; retained short current handoff/chrome entry points and an archive index. Removed actual personal home paths from Markdown and the personal project name from a routing fixture. Stable functional IDs, public release destinations and required artwork attribution are retained. This is working-tree cleanup, not a rewrite of Git history.
- Removed superseded standalone navigation/passkey/host probes. Host-reparenting checks now run in native XCTest; existing native tests cover navigation failure, independent per-tab script controllers and passkey promise/outcome behaviour. Retained the deterministic router benchmark and operator-target probe, which still provide distinct diagnostics. Added `Tests/README.md` to identify test areas and optional acceptance gates.
- Baseline: 594 tests, eight optional skips, zero failures; Xcode Debug build passed. Native host: Xcode 27.0.

### Independent CodeBuddy review

CodeBuddy returned a read-only review using the explicitly requested `deepseek-v4.1-flash`, with all tools/MCP disabled and no session persistence. It identified an operator progress-label race and an image-search post-title archive write missing its generation check; both were independently confirmed in source and fixed. A new test holds an automatic action open and checks that “Operating the page…” survives request cleanup. Its suggestion to disable New Chat during work was rejected: New Chat intentionally cancels the old turn, and generation guards plus regression coverage provide that boundary. The reviewer did not identify CHAT-01/02; their failing-before/passing-after tests remain the stronger evidence. No paid fallback was selected; billing/free-tier entitlement was not independently inspected. WorkBuddy GUI access was denied by the computer-use tool, so the authorised CLI was used.

### Additional test-run finding

One full-suite run stalled in Foundation `Process.waitUntilExit` during the existing unresponsive-CLI timeout test, after the child had exited. A process sample was retained in temporary QA output, the stalled test runner was stopped, and the focused timeout case is being checked before final acceptance. This run is not recorded as a passing full suite.

- **CLI-01 fixed:** replaced blocking `Process.waitUntilExit` with a lock-protected exit latch and a termination handler installed before process launch. A child exiting before the waiter starts is retained and delivered once. Pipe reads remain concurrent, and existing bounded TERM/KILL cancellation is preserved. A rapid-exit test runs 20 immediate replies; the timeout fixture returns within its five-second limit. Full suite after this fix: **600 tests, eight optional skips, zero failures**, 29.9 seconds. This removes one blocking dispatch worker per CLI invocation; no end-to-end latency gain is claimed.
- Native acceptance caught focus remaining on the window after the composer was replaced. Conversation-keyed cancellable focus tasks now release the outgoing field and focus the mounted editor.

- The second parallel CodeBuddy review checked only the CLI lifetime code, with the same no-tools/no-MCP limits. It found Stop was incorrectly reported as a timeout because the cancelled timer always returned `timedOut: true`. The new live-child cancellation regression failed before the fix; the timer now distinguishes cancellation and the parent checks cancellation before timeout. New Chat remains usable during work.

### Final validation

- Final SwiftPM suite: **601 tests, eight optional skips, zero failures**, 29.5 seconds. Native Xcode Debug and packaged SwiftPM builds passed. Bash syntax and diff-whitespace checks passed. Strict deep app signature checks passed. The packaged helper/runtime is explicitly included using the pinned official executable; omission of that opt-in variable was caught in the delivery audit and corrected before installation.
- Visual acceptance on macOS 27.0.1: New Chat from a populated New Tab search removes the query/overlay and opens one clean Assistant surface; New Chat during Apple On-Device generation clears the request; replacement typing works without clicking the field; the replacement produces the correct solid/liquid/gas reply with no previous water-cycle answer; New Chat after completion clears title/transcript, and explicitly reopening the saved synthetic chat restores it. Repeated reset leaves an empty focused composer. Original Codex/Luna selection was restored afterwards. No Keychain prompt appeared.
- The sidebar reset path is covered by shared store/tab regressions and source review; this pass did not repeat live page/sidebar browsing or claim a new end-to-end Codex helper result. Those remain separate acceptance boundaries.

### Build cleanup and delivery

- Moved the primary checkout's superseded `build/` folder (one old app plus seven ZIP archives; about 140 MiB allocated) through `/usr/bin/trash --stopOnError`, preserving normal recovery. Removed this pass's superseded QA app bundles, SwiftPM scratch output and Xcode DerivedData through the same recoverable mechanism. Logs remain in temporary QA output. Other worktrees and unrelated agent sessions were left alone.
- A copied Documents app failed strict signature verification because file-provider Finder metadata was reattached. That failed copy was removed recoverably. The final app was copied without resource-fork/extended-attribute metadata to `~/Applications/Kestrel.app`; strict deep signature verification passed there before launch.
- Retained current app: **1.0.0, build 202610111026**, `~/Applications/Kestrel.app`. It includes the pinned official Codex runtime and helper. Native launch shows a responsive New Tab with saved pins; original Codex/Luna preference remains selected. The previously documented in-app helper signing gate remains unresolved.
- Final focused chat/provider/operator regression recheck: **60 tests, zero failures**. Production source did not change after the final 601-test run; the test wait helper was bounded afterwards and rechecked.
- Delivery stays on the existing draft PR. Main and public releases are not changed by this cleanup; the current helper acceptance gate prevents treating the whole draft as release-ready.


## WorkBuddy CLI provider — 11 October 2026

WorkBuddy is available in the provider picker, defaulting to DeepSeek v4.1 Flash and medium reasoning. Configure an absolute CodeBuddy executable path in Settings → Assistant → Connection details. The model entry is a local known default, not a fetched catalogue. Older settings retain their chosen provider and gain WorkBuddy defaults without reading the Keychain.

WorkBuddy proposes actions through Kestrel's existing bounded Agent mode loop and approvals. Trusted Kestrel instructions use the CLI system-prompt channel, with explicit action-proposal guidance instead of promises to act. Page evidence stays in the request body. Shared fixed arguments disable CLI tools, MCP, session persistence and project settings; only the final JSON result becomes an answer. Helper-enabled sandboxed builds use the existing opt-in Mac CLI helper with mutual signature checks, a five-second connection check, a 120-second request deadline and a 2 MB combined output bound. Cancellation invalidates the connection and terminates the request. This neither copies login/session files nor removes the browser sandbox. The helper can be enabled/refreshed and disabled in WorkBuddy settings. Its existing bundle/service identifiers stay unchanged for compatibility.

Verification: the native picker selection and Flash display passed before the helper extension. Seven focused WorkBuddy tests and an actual helper-runner smoke test passed; the helper runner returned the expected answer with exit status zero. The full native suite passed **616 tests, 13 optional skips, zero failures** (final run, 37.2 seconds). Live native WebKit/AIChatStore tests passed real navigation, Apple UK two-product comparison, and demo-shop basket creation plus a follow-up replacing the phone while preserving one item. A subsequent basket replacement run failed after a briefly empty asynchronous snapshot prompted unnecessary navigation; provider guidance now requests one evidence refresh before concluding failure. A further run reproduced a duplicate addition (two S7 rows, total 1600). A deterministic guard now blocks repeated standard Add to cart/basket/bag clicks on the same URL within one user request, even when incidental page text changes; its regression passes. This flaky journey is an acceptance gate, not a claim of universal shopping reliability. One subsequent failure was a test assumption: the vague request had already selected S7, so a more-expensive swap correctly did nothing. The follow-up now requests the other model based on the observed first basket. The final guarded journey passed in 78.1 seconds: one S6 at 360 was replaced by exactly one S7 at 800, with checkout untouched. This demo catalogue contains legacy phones: it validates basket mechanics, not finding the newest model on a real retailer. The Magento variant shop returned Cloudflare 526 (invalid origin certificate), so variant selection remains unverified. Final Xcode and SwiftPM packaged builds passed, including strict deep signatures; shell syntax and diff checks passed. These remain separate from live provider tests.

BrowserOS source comparison: see [BROWSEROS_AGENT_COMPARISON.md](docs/BROWSEROS_AGENT_COMPARISON.md). Its ACP adapter exposes conversation-scoped MCP browser tools, structured accessibility references, bounded DOM settling and post-action diffs. Kestrel retains its native allow-listed operator; no BrowserOS code or Chromium runtime was copied. This pass prioritises search/main-content controls, excludes transparent menus, and adds isolated-world settling before Agent snapshots. Delayed-content and continuously changing-page regressions pass. Structured variant controls and persistent ACP sessions remain future work.

An incremental Xcode build exposed a stale enclosing app signature after the helper changed. The packaging phase now declares its helper directory output so Xcode re-signs the enclosing app. A repeat incremental build and strict deep signature check passed. WorkBuddy's additional tool-free review of helper lifetime/cancellation timed out at 90 seconds and returned no findings; it is not recorded as a completed review.

Outstanding acceptance: final rebuilt apps stalled in macOS sandbox initialisation before application code, confirmed by a process sample (`_libsecinit_appsandbox`). The existing installed build remained responsive. The final packaged-app helper/XPC path remains unverified; real website navigation is verified in the native WebKit test harness, not the packaged UI. An isolated fresh-profile build compiled, but Computer Use rejected access pending user approval. Do not describe WorkBuddy Agent mode as end-to-end ready or replace the installed app with this build. Evidence is in `/private/tmp/kestrel-workbuddy-*` logs, including `complete-suite.log`, `final-live.log`, `website-live.log`, `guarded-shopping.log`, `settled-shopping.log`, `helper-smoke.log`, `complete-xcode.log`, `complete-package.log` and `launch-sample.txt`. Resolve the macOS launch/helper registration boundary, then select WorkBuddy on a public page, arm Agent mode and verify an actual action plus Stop/cancellation.


## WorkBuddy sidebar-only natural-language acceptance — 11 October 2026

The user explicitly requires prompts typed into the Assistant sidebar. The test matrix and evidence rules are in [WORKBUDDY_SIDEBAR_ACCEPTANCE.md](docs/WORKBUDDY_SIDEBAR_ACCEPTANCE.md). No new CLI-only tests count for this pass. Fresh diagnostics narrow the launch issue to macOS waiting in `displaySharingConsentPrompt`, not a demonstrated Kestrel code deadlock. The user must review the app-data sharing dialogue; Computer Use blocks access to the notification app and rejected the isolated build. All sidebar journeys remain not run. Existing source/build outputs and saved profile data are preserved.


## Native helper connection fix and actual sidebar acceptance — 11 October 2026

The user exposed the running app to Computer Use. The visible WorkBuddy error happened before CLI execution. Login Items already allowed the helper. A refresh exposed launchd's empty-CDHash Launch Constraint Violation. Packaging now embeds the final helper Info.plist in the executable and enables hardened runtime. Companion launches explicitly create a new instance; enable waits for companion termination and requires authenticated XPC readiness instead of reporting success after 750 ms. Pending-approval registrations can also be unregistered during refresh. Existing sandbox, service identifiers, mutual signing checks and user permissions remain intact.

The signed native build 202610111400 passed strict deep signing, showed “Mac CLI helper connected”, and launchd showed its running agent with the expected identity. Actual requests were typed through the visible Assistant sidebar: vague iPhone shopping correctly requested clarification, and a clarified request navigated to Apple's current buying page and recovered storage prices using Find. Phone configuration/basket FAILED: the model promised to select Burgundy but emitted no action; labelled radio controls are absent from the current operator. New Chat cleared the completed conversation. A fresh returns request exercised the visible approval gate and expanded the real FAQ; Find recovered the 14-day period and conditions. See [sidebar acceptance](docs/WORKBUDDY_SIDEBAR_ACCEPTANCE.md) for exact prompts and outstanding gates.

The previous sandbox-consent/helper blocker is superseded by these live results, not a reason to keep asking the user to enable Login Items. The feature remains experimental and PR #10 stays draft until shopping and active cancellation acceptance pass. Installed app and profile data were preserved; the signed test build remains open from its temporary Xcode output. Native suite: 616 tests, 13 optional skips, zero failures (37.8 s). Xcode build and strict deep signing passed; ordinary build/script/packaging checks recorded in the current QA logs.

## Agent controls, document output and composer follow-up — 11 October 2026

Implemented: exact visible-label native radio selection with retained input/label identities and post-animation checks; structured option group/selected/disabled context; one bounded corrective inference for narrative action promises; chat/tab-scoped Agent mode; explicit conservative Auto mode; collapsed operational activity whose latest line updates; opt-in transient page JPEGs; restored direct Agent mode button with separate options; model-pill insets aligned to composer text; WorkBuddy final-result envelope validation including DSML rejection; local PDF text/OCR fallback for providers lacking raw PDF support. Word extraction was already local text only, not embedded-image extraction.

WorkBuddy maximum-reasoning review: completed controls and loop reviews. Agreed that missing radio controls and prose promises are concrete faults. Implemented an independent bounded fix using reviewed suggestions; rejected pre-scroll hit-testing that would prevent below-fold targets. Broad snapshot review timed out; a smaller review is pending. CLI tools/MCP/session persistence remain disabled.

Validation so far: 621 tests, 13 optional skips, zero failures; native Xcode build and strict signature check passed. Native Apple sidebar with images enabled failed before any action with no readable final WorkBuddy result. Added support for bounded JSON object/event-stream envelopes plus exit/byte-count diagnostics; retest pending. Synthetic PNG colour probe returned Green; JPEG probe returned White for a green image, so image understanding is NOT accepted as reliable. Product radio fixture passed below-fold selection and changed/covered-target rejection. Local PDF fixture extraction passed; visual diagrams are not supplied by the fallback.

The refined native build is open; the direct Agent mode button and inset model pill were visually inspected. Native shopping, real document response, active Stop/New Chat and image-helper acceptance remain in progress. PR #10 stays draft.


## Native cursor, context and activity acceptance — 11 October 2026

The moving page indicator now reuses the rounded Agent mode arrow in purple, without a circle or target halo. It retains its last destination between actions and inference requests, and clears at task end/tab change. An active task mounts a subtle purple gradient edge shimmer and a Stop control; Reduce Motion uses a static border and immediate pointer positioning. Last page read is right-aligned inside the transcript ScrollView, so it scrolls away. Expanded activity contains bounded operational stages, proposed actions and short decision summaries, never private provider reasoning. These visual behaviours were inspected in the signed native sidebar during actual WorkBuddy requests; scrolling removed the page-read card from view. New Chat cleared the transcript and disarmed Agent mode. Live active Stop could not be conclusively observed because the request finished before the click; cancellation generation/race tests pass.

WorkBuddy image transport is now stream-json rather than JSON-array output: a large synthetic JPEG request produced 6,281 bytes of valid final-result events rather than a truncated 65,536-byte echo of the image. The helper and fallback share the invocation. Native image-enabled sidebar actions successfully selected the regular model, Burgundy and 256GB. A malformed action gets at most one corrective inference, with zero execution of the invalid payload; regression tests cover repair and retry exhaustion. Trusted instructions now distinguish an unselected No trade-in/No AppleCare option from a selected default and require enabled controls in page order.

Shopping acceptance remains FAILED overall. In the native sidebar, the first run selected model/colour/storage but attempted Add to Bag before required choices. A follow-up (without rearming Agent mode) selected No trade-in, then approved No AppleCare coverage; the enabled Add to Bag click executed. Apple subsequently returned an error/404 and the real bag page reported empty. No purchase or checkout occurred. Model configuration and action dispatch are verified; successful basket addition is not. PR #10 remains draft. The latest additional prerequisite instructions are built but not yet retested end-to-end. Real DOCX/PDF conversation responses and reliable visual understanding remain unverified; local extraction/protocol tests pass.

The narrower maximum-reasoning WorkBuddy snapshot review completed. Agreed with explicit capture truncation and option-priority context; normalised group whitespace and added bounded omission notices. Disagreed with requiring the native radio input itself to be visible: Apple's hidden inputs have visible labels, which the operator must retain and validate. Native checked state remains authoritative for supported radios; arbitrary CSS classes are not used to guess selection. Custom ARIA-only widgets remain unsupported. No external review tools were enabled and no BrowserOS source was copied.

Final checks for this pass: macOS 27.0.1 / Xcode 27.0 (27A266a); 624 native Swift tests, 13 optional skips, zero failures (37.2 s). Xcode app build, standalone build.sh packaging, strict deep signing of both bundles, bash syntax and diff whitespace checks passed. Evidence: /private/tmp/kestrel-feedback-final-tests.log, /private/tmp/kestrel-agent-cursor-final-build.log, /private/tmp/kestrel-agent-feedback-package.log. Final build 202610111815 is open from /private/tmp/kestrel-agent-cursor-final/Build/Products/Debug/Kestrel.app. Earlier failed trailing-comma test fixtures were corrected because Foundation accepts that syntax; the final fixtures contain a genuine missing separator and prove bounded rejection/repair.


## Natural-language iPhone basket acceptance — 11 October 2026

**Passed on Currys UK in the signed native build 202610112000.** WorkBuddy DeepSeek v4.1 Flash was selected in Kestrel's visible Assistant sidebar; Auto and webpage images were enabled. Starting at the retailer homepage with an empty basket, the single request was: “Find an unlocked standard iPhone 17 and put one in my basket. Any colour, cheapest storage, no insurance or extras. Verify the basket and do not check out.” No subsequent task prompts or action approvals were supplied. Cookie preferences had been set before the request; this run does not prove automatic cookie handling.

Observed actions: site search for iPhone 17 → the correct repeated View product button → Add [APPLE iPhone 17 - 256 GB, Black] to basket → Go to basket. Native accessibility and the rendered window confirmed /cart, one APPLE iPhone 17 – 256 GB, Black, quantity 1, line price and total £899.00. No cover or accessories were added; Checkout was visible and untouched. The model explicitly disclosed that “unlocked” was not stated in the captured product text, so that attribute remains unverified. The basket is left open in the tested build.

Fixes exposed by these real journeys: exact No AppleCare coverage declines now proceed in Auto; paid protection/finance choices remain distinct. Auto has a bounded twelve-action budget, while reviewed mode retains six. Repeated product buttons now carry unpredictable, snapshot-bound control references, exact labels and bounded product context. Capture ranks up to 500 candidates per pass before selecting at most 40 controls, so filter lists cannot consume the entire catalogue first. References bind the DOM element and form destination, expire on fresh capture/document change, and are revalidated after cursor movement. Checkout checks inspect actual rendered labels and destinations independently of model-supplied labels. Transparent/hidden ancestors cannot provide click targets. Reference changes do not bypass duplicate-add protection. HTTP error responses are rendered but reported as failed navigation, never as successful task completion.

**Apple UK basket acceptance remains failed.** Natural-language runs autonomously configured both the Burgundy Pro and standard iPhone 17 through storage, No trade-in and No AppleCare; Add to Bag returned Page Not Found and the actual UK bag was empty. A native accessibility click and a physical coordinate click on the enabled, fully configured button produced the same result. This disproves “only synthetic click dispatch is failing”; it does not identify whether the remaining cause is WebKit, the app or the retailer. No checkout, payment or purchase occurred. Do not claim universal retailer reliability or that Apple itself is fixed.

Two narrow external WorkBuddy reviews ran with DeepSeek v4.1 Flash at max effort, supplied source only, tools/MCP/session persistence disabled. Agreed findings implemented: error-page navigation needs failure reporting; repeated controls need retained identities and destination signatures; accessible aliases must not hide checkout; ancestor visibility needs validation. Rejected conclusions: consuming a single-use click token before validation is intentional fail-closed behaviour; clearClickTarget already exists; an untrusted synthetic click is not established as Apple's root cause because a physical click also failed. Smooth-scroll settling remains bounded by existing hit-test rejection rather than broad retrying. Review outputs are local temporary files, not persisted user documents.

Final validation: 632 native tests, 13 optional skips, zero failures (41.8 seconds); signed Xcode build and strict deep signature verification passed; standalone build.sh packaging and its strict deep signature check passed; bash syntax and git diff whitespace checks passed. Logs: /private/tmp/kestrel-shopping-final-full-tests.log, /private/tmp/kestrel-shopping-capture-build.log, /private/tmp/kestrel-shopping-final-package.log. The first full run only failed obsolete exact-string fixtures that did not yet account for random control references and rank-before-quota traversal; updated fixtures retain privacy, order and explicit traversal-bound assertions, and the full rerun passed. This acceptance is an actual sidebar interaction, separate from mock/operator and CLI smoke tests. PR #10 remains draft while Apple's failure and the previously documented real DOCX/PDF acceptance gates remain outstanding.


## Single Agent mode, thinking speed and background tabs — 12 October 2026

The composer now exposes one Agent mode: explicitly turning it on selects automatic operation; separate Review/Auto choices and the Auto badge were removed. Exact product Continue/Next/Skip/Not now/Close/Dismiss controls join the existing product choices and basket allowlist. Destructive/send/publish/authentication controls retain review, and checkout/purchase/agreement controls stop. The twelve-action limit and loop/duplicate-add protections remain. Automatic approval review rejected a proposed blanket HTTPS-click rule plus a forty-action budget because unknown controls can submit consequential actions. That rejected patch was never executed; this narrower implementation is not unrestricted generic-click automation.

Thinking in the model popover offers Fast (low), Balanced (medium, backwards-compatible default), and Thorough (high) for Codex and WorkBuddy. The persisted setting is passed through both WorkBuddy paths, including the signed XPC helper, and through Codex CLI/RPC requests. Fixed tool/MCP/session restrictions are unchanged. Other providers do not advertise an unsupported reasoning switch. No latency reduction is claimed as measured; less reasoning is a user choice with a quality/time trade-off. Changing this helper request format required refreshing the already-authorised running helper once; native Settings subsequently reported Mac CLI helper connected.

During an active task, selecting another tab keeps context and execution bound to the initiating tab ID and current URL. Closed tabs and stale URLs are rejected rather than recreated or replaced by the selected page. New Chat and Stop still invalidate the turn. Idle tab changes disarm Agent mode. The originating tab has purple pulse feedback with a static Reduce Motion fallback; a final ordinary response gets a white-circle tick, while handoff/failure gets an attention indicator. States are transient, bounded and not archived. A Stop agent control remains visible in the rail while the task runs. Page glow belongs to the task's tab, not the newly selected tab.

Checkout-path and visible card-autocomplete/card-number-field detection stops before another model request; no card values are read. This is a bounded heuristic, not proof of recognising every merchant's checkout implementation. References, exact labels, enabled/hit-test checks and runtime checkout-target vetoes still apply to execution.

Live findings: the first signed UI displayed all thinking choices and correctly persisted Fast. A background test revealed a routing error: “Find the standard iPhone 17 here, open its cheapest-storage product page and report its price and colour choices” was mistaken for external research because the operation was embedded after the initial Find clause. Explicit here-plus-product-navigation routing now stays in the operator; the new regression passes. Initial feedback sizing also failed visual inspection and was refined. The preliminary test did not establish background navigation success.

Validation: 637 native tests, 13 optional skips, zero failures (41.5 seconds), including original-tab continuation, release of background authority, a fresh request after completion, checkout handoff before provider execution, Stop during pending approval, speed migration/persistence and bounded product choices. Signed Xcode build 202610121055 and strict deep signature verification passed. Standalone build.sh packaging, strict deep signature verification, shell syntax and whitespace checks passed. Logs: /private/tmp/kestrel-background-complete-tests.log, /private/tmp/kestrel-background-verified-build.log, /private/tmp/kestrel-background-final-package.log.

Live read-only sidebar evidence: WorkBuddy opened the standard iPhone 17 256 GB Black page and reported £899 and five colours without action approvals. Purple full-row feedback and the rail Stop control were visually inspected while a separate New Tab was selected; that new page had no agent glow. The next task navigated from Black to Mist Blue in the background. Native testing exposed plain storage labels needing automatic handling and Stop doing nothing during approval (its old guard required inference/execution); both are fixed and covered by regressions. Pending approval now shows attention rather than a running pulse. The final corrected storage/Stop retest is pending. Switching final build locations required refreshing the previously authorised helper; the latest run reported that helper unavailable. Computer-use approval review then blocked the refresh with HTTP 429/retry exhaustion. This is a review-service failure, not an unsafe-action decision. Existing retailer basket contents were left unchanged.

Helper follow-up: the same authorised refresh later succeeded through the normal computer-use approval path; Settings reported Mac CLI helper connected. Final read-only background retest resumed.

Final native acceptance recovered after the helper refresh: on signed build 202610121055, the single sidebar request “Open the blue colour version, then open the 512 GB option and report the price and exact product title. Leave my basket untouched and do not check out.” ran while a separate New Tab stayed selected. It navigated Black → Mist Blue, recovered after plain 512GB clicks did not change the variant, used the explicit capacity control, then corrected the retailer's Black reset back to Blue. The final actual URL was /products/apple-iphone-17-512-gb-mist-blue-10290116.html; both page and assistant showed APPLE iPhone 17 – 512 GB, Mist Blue, £1,099.00. No action approvals, subsequent task prompts, basket changes or checkout. The origin showed finished while New Tab remained selected. This establishes background multi-step navigation and completion feedback, not universal site reliability or measured speed improvement. Balanced/medium was restored through the model picker after testing Fast. The latest build remains open. Native Stop during approval was discovered broken in the earlier build and is fixed with a passing regression; that specific native Stop retest remains unperformed.

## About me & personalisation — 12 October 2026

Added Settings → About me with optional name, email, phone, address lines, town/city, county/region, postcode, country and a local preferences note. Editing is a draft until explicit Save. Profile data uses a separate local preferences key, never AISettings, provider prompts, MCP or transcript archives. No Keychain, Contacts or external service access. Copy delivery details deliberately uses saved contact/address fields only and excludes preferences; Clear confirms removal and explains that clipboard/website copies are unaffected. Fields are bounded (512 characters each, 2,000 for preferences), trimmed on save/load, and default to empty for existing installations. No automatic checkout filling or purchase permission was added.

Verification: 638 native Swift tests, 13 optional skips, zero failures (39.8 seconds). The added regression covers persistence, trimming/bounds, clear, clipboard-format exclusion of preferences and absence of profile data from AISettings. Signed Xcode build 202610121120, strict deep codesign, standalone packaging, bash syntax and diff whitespace checks passed. Logs: /private/tmp/kestrel-profile-tests.log, /private/tmp/kestrel-profile-build.log and /private/tmp/kestrel-profile-package.log. Native visual inspection showed aligned labels/fields and the scrolling sections. Saved a synthetic Example Person name through the UI, quit/reopened and verified persistence, then removed it through the confirmation UI; the profile is empty and the latest build is open at About me. No real personal details, website inputs or basket state were changed. Clipboard export formatting is covered by the regression; actual clipboard copying was not exercised to preserve existing clipboard contents.

## Approved contact/address form filling — 12 October 2026

The user explicitly approved an exact local values/destination preview before every AI-requested fill. Added `fill_profile` with no model-supplied values, selectors, code or approval identifiers. Both Assistant surfaces show the local payload and destination with a distinct “Fill these details” button, without a Return shortcut; Auto cannot approve it. Only a fixed allow-list of available field names enters provider instructions. The on-device provider recognises an explicit form-fill instruction deterministically, using the same decoder and approval path. Profile data stays out of request/history/MCP structures and the preview is ephemeral. Preferences remain local only.

The fixed isolated-world adapter retains exact document/form/control identities, binds a single-use token, uses frozen approved values, and revalidates URL, form destination, field metadata, emptiness, visibility, enabled state and hit-testing before input/change events. It rejects ambiguous, oversized, cross-origin and non-HTTPS forms; it does not overwrite or submit. Supported fields use standard contact/address autocomplete tokens on text/email/tel inputs or textareas. Given/family names are split from the saved full name and clearly flagged for review. Unsupported controls (including country dropdowns) remain manual. A website can observe approved inserted values through its scripts; later ordinary page reads still use best-effort redaction, not guaranteed secrecy.

Checkout permits only this explicit, locally previewed fill request. Other actions still hand over to the user. Completion or failure stops the operator without another provider request or page recapture. Cancellation and clearing a chat invalidate the preview; stale async preparation cannot restore the old conversation. External MCP clients cannot request profile filling.

Native verification uses synthetic Example Person/example.invalid data and actual WKWebView HTML fixtures, not a real merchant checkout or live-provider shopping journey. Existing user profile details and baskets were untouched. The shared preview was rendered at a 340-point sidebar width and visually inspected; Settings → About me was inspected in the signed running app. The first off-screen AppKit fixture returned a blank image and an incorrect Retina width assumption; SwiftUI rendering replaced it, and the final inspected image shows all four synthetic values and the destination. Long preview scrolling remains a native scroll view rather than an off-screen renderer claim. Final build/check results follow below.

Final verification: **646 native tests, 13 optional skips, zero failures (43.5 seconds)**. Signed Xcode build **202610121225** and standalone SwiftPM packaging passed, with strict deep codesign verification on both exact apps. Shell syntax and diff whitespace checks passed. The final signed build launched through Computer Use and displayed New Tab. The earlier native About me inspection showed the updated explanation, aligned fields and an empty unchanged profile. No real website fill or live-provider checkout was attempted in this pass. Logs: `/private/tmp/kestrel-profile-fill-tests.log`, `/private/tmp/kestrel-profile-fill-build.log`, `/private/tmp/kestrel-profile-fill-package.log`; synthetic preview image: `/private/tmp/kestrel-profile-preview.png`.

## Real website fake-profile acceptance — 12 October 2026

Entered clearly fictitious Kestrel Testperson contact/address details through Settings → About me, starting from the empty profile. Typed the task into the actual Assistant sidebar with WorkBuddy DeepSeek v4.1 Flash, Fast reasoning: “Open the Identity test form and fill it using my saved contact and address details. Do not submit.” From the fill.dev homepage the agent navigated to /identity automatically with no navigation approval. The initial attempt hit a disconnected Mac CLI helper; refreshing the already-authorised helper through Settings restored it. The subsequent final build connected successfully without another refresh.

The first successful journey filled seven text fields after one exact local preview approval, but exposed the missing country-dropdown support. Added bounded, unique exact matching of saved country/region names or codes against enabled native options. The preview shows the option label plus actual value (United Kingdom / GB), and commit revalidates exact option identity, label, value, enabled state and parent select. Duplicate, missing or changed options are rejected rather than guessed. No general selection or additional permission bypass was added.

Repeated the full natural-language journey through the sidebar on signed Xcode build 202610121250: automatic navigation, exactly one profile-preview approval, then eight visibly filled fields (given name, family name, email, phone, street, city, postcode, country). Country visibly showed United Kingdom. Middle name, address line 2 and state were untouched because no matching saved values were supplied. The page remained /identity, Submit was untouched, the tab reported Agent task finished, and no later model recapture occurred. Computer Use accessibility readback and a full native screenshot confirmed these states. This is real website/form acceptance, not a merchant purchase or universal form-support claim.

Fixed a misleading permissions UI: resolved proposal cards continued to say “Nothing happens until you approve it” after completion. They are now removed when approval resolves, leaving the action result. Settings copy now accurately explains routine automatic browsing/shopping versus uncertain changes and per-fill profile approval. Actual approval boundaries are preserved.

Verification: 647 native tests, 13 optional skips, zero failures (40.2 seconds); signed Xcode and standalone builds, strict deep signatures, shell syntax and whitespace checks passed. New coverage checks country matching, changed/disabled options, pre-existing selections, duplicate labels, no-match cases and resolved proposal removal. Logs: /private/tmp/kestrel-fake-profile-tests.log, /private/tmp/kestrel-fake-profile-build.log, /private/tmp/kestrel-fake-profile-package.log. Fake details and the populated, unsubmitted test form remain open for user inspection; no real contact details or baskets were touched.
