# R5 update configuration inventory · 18 December 2026

**Task:** R5 / 1.3.1 — inventory update configuration before any signing, publishing or live-account work.  
**Candidate inspected:** `6074aa0` (Kestrel 1.2.2, arm64), [build](https://github.com/shay2000/Kestrel-chromium/actions/runs/50336872667), [app artifact](https://github.com/shay2000/Kestrel-chromium/actions/runs/50336872667/artifacts/17247160690).  
**Result:** inventory complete; no update path is ready for release. The configured appcast feed returns Not Found and none of the seven published previews includes an appcast.

**Post-change verification:** the R5 source/test changes were pushed as `e1a4eafb1f6357901bd87e5489e8af3407b89c74` and the [hosted build](https://github.com/shay2000/Kestrel-chromium/actions/runs/50345303420) passed with 682 Swift tests, five named skips and zero failures. The rebuilt app artifact `17250835260` still reports the feed, key, bundle ID, version fields and automatic-check flags listed below.

## Built app values

The values below were read from `Kestrel.app/Contents/Info.plist` inside the nested `Kestrel-Chromium-macOS.zip` in artifact `17247160690`.

| Key | Built value |
|---|---|
| `CFBundleIdentifier` | `com.shayprasad.Kestrel` |
| `CFBundleShortVersionString` | `1.2.2` |
| `CFBundleVersion` | `1.2.2` |
| `LSMinimumSystemVersion` | `14.0` |
| `SUFeedURL` | `https://github.com/shay2000/Kestrel-chromium/releases/latest/download/appcast.xml` |
| `SUPublicEDKey` | `1Fe/NeDkmo8kFRAvGxgma0GKqbad8w3is5pGuHSwkdc=` |
| `SUEnableAutomaticChecks` | `true` |
| `SUEnableInstallerLauncherService` | `true` |
| Sparkle framework | 2.10.0 (`CFBundleVersion` 2064) |
| CEF framework | 156.0.14.0 |
| Helper bundle IDs | `com.shayprasad.Kestrel.helper`, `.helper.alerts`, `.helper.gpu`, `.helper.renderer`, `.helper.plugin` |

The build sets `CFBundleShortVersionString` and `CFBundleVersion` from the single `VERSION` file. That produces `1.2.2` for both fields. This differs from the numeric build sequence described in `docs/releases/public-binary-releases.md`. [The generated feed test](#generated-feed-ordering) confirms Sparkle orders 1.2.2 below 1.3.1. Ordering between two packages with the same version is still unverified.

## Feed and repository findings

- The shipped feed URL pointed at `shay2000/Kestrel-chromium`, but fetching it returned **Not Found**. The latest stable release lookup excludes prereleases. The repository releases API lists seven previews through `v1.0.4-chromium-preview.1`, all marked as prereleases and none with an `appcast.xml` asset.
- `build.sh:102` already set the Chromium feed URL. `KestrelWebKit/Info.plist` still contained the legacy `shay2000/Kestrel-Browser` feed, which the packaged build overwrote. This inventory changes the source plist to match the shipped value so the fallback cannot silently point at the wrong repository.
- `.github/releases/chromium-preview.json` is stale: tag `v1.0.4-chromium-preview.1`, source `9a626633…`, run `48934353883`, artifact `16599104874`. It describes preview asset publication only, not an appcast or an update channel.
- `scripts/publish-public-release.sh` is a legacy WebKit publisher. It targets `shay2000/Kestrel-Browser`, uses the `kestrel-browser` Sparkle keychain account, asserts the private repository’s `main`, expects only README and screenshots, and builds the `KestrelWebKit.xcodeproj` universal scheme. It does not build the CEF app or emit a Chromium appcast. Do not run it as a Kestrel Chromium update step.
- At `6074aa0`, `KestrelWebKit/KestrelUpdater.swift` created `SPUStandardUpdaterController(startingUpdater: true)` with no delegate, no injectable test feed and no error surfacing. There was no Swift or packaged test for updater startup, feed rejection or menu wiring.

## Changes made

- `KestrelWebKit/Info.plist`: source `SUFeedURL` now matches the built Chromium repository feed.
- `scripts/tests/test_update_configuration.py`: new offline regression test asserting that the source plist and `build.sh` agree on the feed URL, public key and automatic-check flags; that the build uses bundle ID `com.shayprasad.Kestrel`; that both version fields are explicitly assigned; and that the native updater starts with Sparkle.

Local validation on these changes: **22 Python tests passed**, `python3 -m py_compile` was clean for the harness, and `git diff --check` passed. The new test does not make network requests or use signing credentials.

## R5 implementation progress

Kilo-assisted implementation passes added loopback fixture primitives and a disposable host for update-decision tests:

- `KestrelWebKit/KestrelUpdater.swift` has a `DEBUG`-only retained `SPUUpdaterDelegate` feed seam and `effectiveFeedURL`. Production `init()` is unchanged and the shipped feed, key and user defaults are not touched. `Tests/KestrelWebKitTests/KestrelUpdaterFeedTests.swift` proves loopback feed precedence, delegate retention, unchanged Sparkle-related standard defaults and no loopback fallback when no test feed is supplied.
- `scripts/appcast_fixture.py` generates and validates loopback-only Sparkle appcast XML with required version, short-version, minimum-OS, enclosure URL and length fields. `scripts/tests/test_appcast_fixture.py` covers round-trip, numeric update selection, malformed XML, missing fields, bad lengths and rejection of the shipped GitHub feed.
- `scripts/serve_appcast_fixture.py` serves the generated appcast and payload over loopback only, with `valid`, `missing-feed` and `bad-length` scenarios. It binds after selecting an ephemeral port so the enclosure URL is deterministic per server but never non-loopback. `scripts/tests/test_serve_appcast_fixture.py` covers valid serving, deterministic fixture bytes, the two failure scenarios, host/scenario/port validation and CLI defaults.
- `KestrelWebKit/KestrelUpdater.swift` gained a DEBUG-only delegate initializer and `checkForUpdateInformationForTesting()`; production `init()` is unchanged. `scripts/updater_fixture_host/` and `scripts/test-updater-fixture-macos.sh` build a disposable `.app` with a throwaway bundle ID/key, inject only a validated loopback feed, isolate Sparkle defaults under a case-local home, and record `didFinishLoading`, `updateFound`, `noUpdate`, `aborted` and cycle completion as JSON. Four local scenarios pass: 1.0.0 finds 2.0.0, 2.0.0 finds no update, a missing feed aborts, and a declared bad length is accepted at decision time. `checkForUpdateInformation()` does not download the enclosure, so download-time length enforcement and installation remain untested.

Local validation after those additions: **37 Python tests passed**, **3 filtered Swift tests passed**, and all **4 disposable-host scenarios passed** with zero failures. The [hosted build](https://github.com/shay2000/Kestrel-chromium/actions/runs/50373687066) at `ab26013` then ran the host scenario step successfully on a runner with the same 685/5/0 Swift totals. The [hosted build](https://github.com/shay2000/Kestrel-chromium/actions/runs/50354065869) at `69e9130` passed with **685 Swift tests, five named skips and zero failures**. The loopback server commit `117865c` also passed the [hosted build](https://github.com/shay2000/Kestrel-chromium/actions/runs/50363692590) with the same 685/5/0 totals; no Swift source changed in that range, and the hosted build does not run the Python suite. The `69e9130` hosted build confirmed that all three new updater tests ran and the packaged `Info.plist` kept the corrected feed, key, bundle ID and Sparkle flags. Every Kilo prompt, result, accepted finding and rejected/overclaimed assertion is recorded in [the R5 Kilo work log](R5_KILO_WORK_LOG_2026-12-18.md).

## Signed loopback checks

[Mac build 50403755295](https://github.com/shay2000/Kestrel-chromium/actions/runs/50403755295) at `d8d5a5a` passed all 12 scenarios on macOS 26.7.3 with Xcode 26.6. The valid download and retry matched both checks. The wrong-length case retained a valid signature. The corrupted payload had the right length and failed signature verification. Sparkle rejected all three invalid feeds. The Swift suite reported 680 passes, five skips and zero failures. All 40 local Python tests passed.

Run `bash scripts/test-updater-fixture-macos.sh` on a Mac after building. The script compiles a test host and an in-memory Ed25519 signer. Each protected case gets a fresh key and temporary home. Only the test host requires a signed feed. The shipped app and its feed settings are unchanged.

- Retain four decision controls with unsigned feeds. Require Sparkle to accept signed update and no-update feeds and reject missing signatures, signatures from another key and same-length XML edits. Check the underlying validation error so network failures cannot count as rejections.
- Download inert data through Sparkle. Close the connection halfway through one transfer and require a download error. Restart the host with the same temporary home and verify a fresh complete transfer. This checks retry, not byte-range resume.
- Exit in `didDownloadUpdate` before extraction. Compare the cached bytes with the declared length and verify their signature independently with CryptoKit. The incorrect length and same-size corrupted payload must fail different checks. These assertions establish what the fixture detects.

## Disposable archive rehearsal · 19 December 2026

[Mac run 50427719888](https://github.com/shay2000/Kestrel-chromium/actions/runs/50427719888) at `f9de239` passed 12 feed and download controls plus six ZIP scenarios. Repeat with `gh workflow run macos-updater.yml --ref main`. The separate `ArchiveDriver.m` uses Sparkle 2.10 to update an ad-hoc signed test app on a hosted Mac. Each case uses a unique ID, an in-memory signing key and a synthetic profile. After the server closes, the harness compares executable bytes and launches the app to read the ID, version and profile marker.

| Case | Observed result |
|---|---|
| Matching ID, different filename | Installed 1.0.0 → 2.0.0. Manual offline rollback and return preserved the marker. |
| Wrong ID, different filename | Sparkle reported no suitable installation (3002). Version 1.0.0 remained runnable. |
| Modified ZIP comment after signing | Sparkle rejected the signature before unarchiving. The original app still worked. |
| Connection closed halfway | Error 2001 left the original app usable. A new download succeeded with the same profile. |
| Signed ZIP with incorrect advertised length | The preflight rejected the length. Sparkle installed the ZIP when the negative test deliberately continued. |
| Signed ZIP with matching filename and wrong ID | The preflight rejected the ID. Sparkle matched the filename and installed the other ID. The harness restored the original app before relaunch. |

### Packaging checks

Run `python3 -m unittest discover -s scripts/tests` for local coverage. The clean build runs `scripts/check_update_archive.py` with `--before-appcast` to check the single top-level app, bundle ID and both version fields against the project settings. Nested helper apps are allowed. The check reads ZIP metadata without extracting the app.

For staging, use the enclosure length and version fields from the appcast and the trusted ID from the build configuration. Fail on any mismatch. Never derive the expected length from the ZIP being checked.

```bash
python3 scripts/check_update_archive.py "$ZIP" --length "$ENCLOSURE_LENGTH" \
  --identifier com.shayprasad.Kestrel --version "$BUILD" --display-version "$DISPLAY"
```

The metadata check does not validate cryptographic signatures. Only the hosted negative fixtures proceed after an expected mismatch. No production update was published or installed.

## Generated feed ordering

[Mac run 50428132029](https://github.com/shay2000/Kestrel-chromium/actions/runs/50428132029) at `ff59c0f` passed all 19 cases. The seventh ZIP case uses the pinned Sparkle `generate_appcast` with an ephemeral key supplied on stdin. It checks the exact loopback URL, byte count, bundle ID, build and display versions, macOS eligibility, minimum OS 14.0 and archive signature before serving the unmodified signed appcast. Sparkle treats an omitted OS attribute as macOS.

The disposable host upgraded from 1.2.2 to 1.3.1, then reported `SPUNoUpdateFoundReasonOnLatestVersion`. The updated probe relaunched with the server closed and read the original profile marker. These are test versions. Kestrel itself remains at 1.2.2.

## Next action

Rehearse packaged Kestrel profile recovery, including interruption during installation and rollback from the last public preview. Developer ID, notarisation, Gatekeeper and the CEF security update owner and cadence remain open.
