# Cookie choices in 1.1.3

In **Settings → Privacy**, enable **Handle cookie banners with Consent-O-Matic** and restart Kestrel. This choice is per profile and starts off because the extension can read and change data on every site and answer consent prompts for you. Ad blocking remains independent.

- The bundled extension starts with all six optional categories off. For supported banners it requests only necessary processing. Use **Customize cookie categories…** after restart to change the extension's own choices. Saved choices persist when you disable and re-enable it.
- Use **Third-party cookies…** to open Chromium's browser-level controls. Necessary cookies and third-party cookies are different classifications. Blocking all third-party cookies may disrupt embedded sign-in. Consent-O-Matic cannot prevent a site from setting a cookie before consent or ignoring a refusal. Existing cookies remain until cleared.
- To handle banners yourself, turn off the switch and restart. A previously stored refusal may mean the website does not immediately ask again. If the Chrome Web Store version is already installed, manage that extension separately.

## Release and privacy review

[Consent-O-Matic on the Chrome Web Store](https://chromewebstore.google.com/detail/consent-o-matic/mdjildafknihdffpkfmmpnpoiajfjnjd) is maintained by CAVI at Aarhus University. Kestrel bundles the [official v1.1.5 unpacked Chromium release](https://github.com/cavi-au/Consent-O-Matic/releases/tag/v1.1.5). The [MIT license](../ThirdParty/Consent-O-Matic-LICENSE.txt) is included in the app. The release contains a Manifest V3 service worker and content scripts. Its permissions include tabs, activeTab, storage and access to all sites. The upstream extension fetches banner rules from GitHub. The packaged code is pinned, while the default rule list can change. First use needs a network connection for rules.

For offline builds set `KESTREL_CONSENT_ARCHIVE` to the pinned ZIP. The packaging script verifies its SHA-256 digest before extraction. Keep `options.html`, the lack of a manifest key, the default consent values and the first-run behavior under review when updating. The unpacked extension ID is derived from its own stable directory. Never derive a signed package's identity this way.

## Mac acceptance

Use `gh workflow run macos-desktop-diagnostics.yml --ref audit/motion-and-extension-install -f cookie_banners=true`. The disposable page implements Cookiebot-style controls. It starts with three optional categories checked and a necessary cookie. The test uses the native Settings switch, restarts, verifies the extension submits only necessary choices, inspects its options and Chromium's separate controls, then disables the integration and restarts. Only synthetic test-cookie presence is checked on loopback. No real site's consent is given. This is a single banner pattern and makes no promise of universal detection.
