# Built-in ad blocking in 1.1.2

Kestrel bundles Raymond Hill's **uBlock Origin Lite** for Manifest V3. Classic uBlock Origin needs Manifest V2. The bundled extension has access to all sites and runs independently of Kestrel's assistant. New and upgraded profiles default to enabled. To opt out, uncheck **Extensions → Built-in Ad Blocking (Restart Required)** or **Settings → Extensions → Block ads with uBlock Origin Lite**. Quit and reopen Kestrel. Turning off imports or hiding a menu does not change this preference.

If a Chrome Web Store copy is already installed in the profile, Kestrel leaves it under Chromium's control. Use **Extensions → Manage Extensions…** for that copy. Avoid installing a second copy while the built-in extension is running. Local ZIP imports are separate. Each profile retains its own choice.

## Source and maintenance

- The unchanged [Chromium release](https://github.com/uBlockOrigin/uBOL-home/releases/tag/2026.1210.1510) is pinned in `scripts/bundle-ubol.sh`. [Source, license and build files](https://github.com/uBlockOrigin/uBOL-home/tree/67c9b7515aad90bf22bd6c005c98841d13f6cfdd) are available upstream. The app contains the GPL v3 license, notices and a source link in Contents/Resources. Keep the corresponding source available alongside any redistribution.
- The build verifies the archive SHA-256 before extraction. For an offline build set `KESTREL_UBOL_ARCHIVE` to the same Chromium ZIP. A changed digest stops packaging. There is no startup installer. Update the pinned version, checksum, source links and fixture paths together after reviewing manifest access and rules.
- `BundledBlocker.swift` copies the extension into a stable profile path outside the signed app at launch. Chromium can build its local rules index there. Kestrel passes that path alongside approved local imports. User settings and extension storage live outside the replaced copy.
- Run `gh workflow run macos-desktop-diagnostics.yml --ref audit/motion-and-extension-install -f adblock_sites=true` on a disposable Mac. The Store matrix uses a separate run with the bundled copy off to avoid attributing its behavior to a Store install.

## Reading the results

A local HTTP server serves identical inert scripts. EasyList in the pinned build contains block rules 214 and 279 for `/pogoadkit.js` and `/anymanagerrecover.js`. Check the ordinary control, both matching paths and the other paths before and after toggling. The public-site run visits the same five URLs, measures one seven-second window per visit with Chromium's network cache disabled, then scrolls and captures navigation evidence. Counts are per page target. A client-blocked request is distinct from another network failure. Response sizes, consent screens, advertising auctions, cookies, geography and warm connections can vary. Do not interpret two sequential visits as a controlled speed benchmark.

## First public-site sample on 13 December 2026

[Run at 2485301](https://github.com/shay2000/Kestrel-chromium/actions/runs/49145021207) · [Screenshots and aggregate events](https://github.com/shay2000/Kestrel-chromium/actions/runs/49145021207/artifacts/16689635971). Blocking started enabled. The Extensions menu disabled it and Settings re-enabled it. Each change was followed by a normal relaunch. The two EasyList paths failed to load only in the enabled runs, with all ten controls still working. All five home or documentation pages returned HTTP 200 in both modes.

| Page | Requests on / off | Client blocks on / off | Encoded MB on / off | DOM ready ms on / off |
| --- | ---: | ---: | ---: | ---: |
| Wikipedia Web browser | 42 / 34 | 1 / 0 | 0.53 / 0.31 | 340 / 321 |
| Ars Technica | 46 / 255 | 8 / 0 | 1.44 / 5.00 | 2,011 / 1,145 |
| Guardian International | 183 / 308 | 45 / 0 | 1.78 / 3.82 | 463 / 952 |
| The Verge | 186 / 406 | 13 / 0 | 2.52 / 6.47 | 737 / 1,968 |
| MDN CSS | 67 / 73 | 4 / 0 | 0.31 / 0.45 | 578 / 416 |

Across these visits, 524 versus 1,076 requests and 6.59 versus 16.05 MB finished transferring in the sample window. Preventing a script from running can avoid additional requests. The 71 explicit client blocks do not account for every difference. DOM readiness was slower on three pages with blocking on. The network totals include two other failures with blocking on and 71 with it off. No enabled page reported a broken completed image. The Verge reported two with blocking off.

The visual review showed the top ad absent on Ars and MDN and the Guardian retaining an empty ad slot above its fundraising panel. The Verge retained a privacy notice. No consent or purchase controls were selected. A hard-coded Wikipedia link selector failed in both modes, making this run red despite the working blocker. The subsequent test selects a visible same-origin article, verifies the clicked path and sends Command-[ to return.

## Navigation follow-up

[Second public run](https://github.com/shay2000/Kestrel-chromium/actions/runs/49145808531) opened real articles on Wikipedia, Ars Technica and MDN in both modes. Command-[ failed to navigate back on all six attempts. Kestrel used Control-Command-[ by default. Commit `c72fc0b` changed the history defaults to Command-[ and Command-] while preserving custom shortcuts. The Guardian fundraising screen did not scroll in either mode. No purchase or donation was attempted.

[Full desktop retest at c496e79](https://github.com/shay2000/Kestrel-chromium/actions/runs/49146341725) passed. This run exercises search, delayed Wikipedia fundraising banners, MDN, local extension access boundaries, split, tab motions, floating previews, recovery, device denial and native Store actions. Moving catalog actions below the fixed commands keeps the Store and import rows stationary when discovery finishes. [Interaction evidence](https://github.com/shay2000/Kestrel-chromium/actions/runs/49146341725/artifacts/16690491067) and [Store evidence](https://github.com/shay2000/Kestrel-chromium/actions/runs/49146341725/artifacts/16690825237).

## Final live-site run

[Run at 1a61ca4](https://github.com/shay2000/Kestrel-chromium/actions/runs/49149873800) · [Screenshots and counters](https://github.com/shay2000/Kestrel-chromium/actions/runs/49149873800/artifacts/16690524348). Passed the two EasyList paths and all ten controls, the menu opt-out, the Extensions setting to restore blocking and all five sites. All ten initial page loads returned HTTP 200. No page had horizontal document overflow.

| Seven-second samples | Blocking on | Blocking off |
| --- | ---: | ---: |
| Requests started | 546 | 1,090 |
| Requests explicitly blocked by client | 72 | 0 |
| Encoded bytes received for completed requests | 6,734,002 | 16,462,433 |
| Other network failures | 2 | 88 |
| Broken completed images | 0 | 2 on The Verge |

The enabled sample transferred 59% fewer bytes. Individual blocked counts were Wikipedia 1, Ars 9, Guardian 45, The Verge 13 and MDN 4. Counts vary between runs. The screenshot still shows reserved space on the Guardian. No general speed or page-completeness guarantee follows from this sample.

Native clicks followed actual article links in both modes. Command-[ returned to the originating page on Wikipedia and MDN in one press. Ars required two presses with blocking and four without. Each press moved the measured history position back one step. [The single-press attempt](https://github.com/shay2000/Kestrel-chromium/actions/runs/49148767202) exposed the issue. The final probe records paths as index, article or other and stops on an unexpected destination or a missed keystroke. Kestrel does not silently skip history entries. A user may need multiple Back presses on some sites.
