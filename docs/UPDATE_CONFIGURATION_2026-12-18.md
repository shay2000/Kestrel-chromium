# R5 update configuration inventory · 18 December 2026

**Task:** R5 / 1.3.1 — inventory update configuration before any signing, publishing or live-account work.  
**Candidate inspected:** `6074aa0` (Kestrel 1.2.2, arm64), [build](https://github.com/shay2000/Kestrel-chromium/actions/runs/50336872667), [app artifact](https://github.com/shay2000/Kestrel-chromium/actions/runs/50336872667/artifacts/17247160690).  
**Result:** inventory complete; no update path is ready for release. The configured appcast feed returns Not Found and no release exists in `shay2000/Kestrel-chromium`.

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

The build sets `CFBundleShortVersionString` and `CFBundleVersion` from the single `VERSION` file. That produces `1.2.2` for both fields. It is not the increasing numeric build number described in `docs/releases/public-binary-releases.md`, so Sparkle ordering from the current artifact to a future one is unverified. Do not assume `1.3.1` will compare correctly until a staged appcast proves it.

## Feed and repository findings

- The shipped feed URL pointed at `shay2000/Kestrel-chromium`, but fetching it returned **Not Found**. `gh release view --repo shay2000/Kestrel-chromium` reported no release. Every launch of the review build can attempt a 404 check; that is not a signed update path.
- `build.sh:102` already set the Chromium feed URL. `KestrelWebKit/Info.plist` still contained the legacy `shay2000/Kestrel-Browser` feed, which the packaged build overwrote. This inventory changes the source plist to match the shipped value so the fallback cannot silently point at the wrong repository.
- `.github/releases/chromium-preview.json` is stale: tag `v1.0.4-chromium-preview.1`, source `9a626633…`, run `48934353883`, artifact `16599104874`. It describes preview asset publication only, not an appcast or an update channel.
- `scripts/publish-public-release.sh` is a legacy WebKit publisher. It targets `shay2000/Kestrel-Browser`, uses the `kestrel-browser` Sparkle keychain account, asserts the private repository’s `main`, expects only README and screenshots, and builds the `KestrelWebKit.xcodeproj` universal scheme. It does not build the CEF app or emit a Chromium appcast. Do not run it as a Kestrel Chromium update step.
- `KestrelWebKit/KestrelUpdater.swift` creates `SPUStandardUpdaterController(startingUpdater: true)` with no delegate, no injectable test feed and no error surfacing. There is no Swift or packaged test for updater startup, feed rejection or menu wiring.

## Changes made

- `KestrelWebKit/Info.plist`: source `SUFeedURL` now matches the built Chromium repository feed.
- `scripts/tests/test_update_configuration.py`: new offline regression test asserting that the source plist and `build.sh` agree on the feed URL, public key and automatic-check flags; that the build uses bundle ID `com.shayprasad.Kestrel`; that both version fields are explicitly assigned; and that the native updater starts with Sparkle.

Local validation on these changes: **22 Python tests passed**, `python3 -m py_compile` was clean for the harness, and `git diff --check` passed. The new test does not make network requests or use signing credentials.

## R5 implementation progress

A Kilo-assisted implementation pass added two primitives for later disposable-fixture recovery tests:

- `KestrelWebKit/KestrelUpdater.swift` has a `DEBUG`-only retained `SPUUpdaterDelegate` feed seam and `effectiveFeedURL`. Production `init()` is unchanged and the shipped feed, key and user defaults are not touched. `Tests/KestrelWebKitTests/KestrelUpdaterFeedTests.swift` proves loopback feed precedence, delegate retention, unchanged Sparkle-related standard defaults and no loopback fallback when no test feed is supplied.
- `scripts/appcast_fixture.py` generates and validates loopback-only Sparkle appcast XML with required version, short-version, minimum-OS, enclosure URL and length fields. `scripts/tests/test_appcast_fixture.py` covers round-trip, numeric update selection, malformed XML, missing fields, bad lengths and rejection of the shipped GitHub feed.
- `scripts/serve_appcast_fixture.py` serves the generated appcast and payload over loopback only, with `valid`, `missing-feed` and `bad-length` scenarios. It binds after selecting an ephemeral port so the enclosure URL is deterministic per server but never non-loopback. `scripts/tests/test_serve_appcast_fixture.py` covers valid serving, deterministic fixture bytes, the two failure scenarios, host/scenario/port validation and CLI defaults.

Local validation after those additions: **37 Python tests passed** and **3 filtered Swift tests passed** with zero failures. The [hosted build](https://github.com/shay2000/Kestrel-chromium/actions/runs/50354065869) at `69e9130` later passed with **685 Swift tests, five named skips and zero failures**; all three new updater tests ran and the packaged `Info.plist` kept the corrected feed, key, bundle ID and Sparkle flags. Every Kilo prompt, result, accepted finding and rejected/overclaimed assertion is recorded in [the R5 Kilo work log](R5_KILO_WORK_LOG_2026-12-18.md). These primitives do **not** close 1.3.1: no live update check, signed appcast, bad-signature rejection, interrupted download or profile-preserved recovery has been executed.

## Not yet established

1. A reachable staging appcast generated from final bytes with Sparkle tooling.
2. Enclosure URL, length, platform, minimum OS, build ordering and EdDSA signature for that appcast.
3. Clean-install → N+1, no update, interrupted download, offline restart, wrong signature and wrong bundle cases.
4. Recovery with the profile intact.
5. A distribution app with Developer ID, notarisation and Gatekeeper acceptance.
6. A documented CEF security-update cadence and owner.

The numbered list above is intentionally not marked complete as a group. Each item needs its own disposable-fixture evidence before 1.3.1 can close.

## Next action

Connect the loopback fixture server to a disposable host `.app` and verify startup, a valid update decision, a bad signature, a missing feed and an interrupted download without changing the shipped `SUFeedURL` or accessing protected signing resources. The feed seam, fixture generator and loopback server are in place; the packaged-host acceptance is not. Keep all signing and publishing steps separate and authorised.
