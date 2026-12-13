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
