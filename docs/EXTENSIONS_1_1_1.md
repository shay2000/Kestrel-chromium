# Extension compatibility in 1.1.1

## Install and check

- For a Store listing, choose **Extensions → Open Chrome Web Store…** and inspect the publisher, requested access and Chromium confirmation. Open the extension from **Extensions** on a regular website. Escape should return focus to the website.
- For a local package, choose **Extensions → Extension Settings and Imports…**. If the menu is hidden, use **Kestrel Settings → Extensions**. Opt in, choose a Manifest V3 folder, ZIP or CRX3, review the name and site list, and approve only a package you trust. Cancel discards the staged copy. Restart Kestrel after approval or disabling a local import.
- Finder ZIPs may wrap the extension in one folder. Keep one manifest. Finder metadata is ignored for unsigned ZIPs only. Localized names come from the extension's own message files. A display name proves no publisher identity.
- Check **Extensions → Manage Extensions…** for Chromium's enabled state and errors. An installed folder alone cannot establish that the worker or action works. An extension may have no action. Some actions run a command instead of displaying a popup.
- A verified CRX3 preserves the developer ID. It does not establish Store provenance or enable a vendor's native helper. Folder and ZIP imports have no verified signature. Optional permissions are shown separately from the required approval checklist.

## Reproduce on a disposable Mac

Run the following GitHub Actions commands from a checkout of the pushed development branch. Each starts a fresh hosted Mac. Do not use a personal profile, sign into accounts or upload personal data.

```sh
branch=audit/motion-and-extension-install
gh workflow run macos-desktop-diagnostics.yml --ref "$branch" -f extension_matrix=true
gh workflow run macos-desktop-diagnostics.yml --ref "$branch" -f audit_interactions=true -f migration_only=true
gh workflow run macos-desktop-diagnostics.yml --ref "$branch" -f audit_interactions=true -f migration_only=true -f signed_import=true
gh workflow run macos-chromium-build.yml --ref "$branch"
```

The matrix starts with an empty checkout and no Swift build cache. It compiles Kestrel and its Swift dependencies against the pinned CEF binary. It does not compile Chromium from source. Keep the sandbox, patched CefSwift revision, default client, native toolbar and main-frame routing intact.

1. Inspect the matrix artifact's `events.jsonl`, `enabled.json`, action screenshots and `result.json`. Match each expected extension ID and version. Require a native confirmation, restart, enabled state, genuine popup context, rendered content and Escape dismissal. Keep the Dark Reader style check and the separate Chromium window census.
2. For a local failure, inspect `import-review`, `import-ready`, `import-active` and the final screenshot. Confirm required access starts unchecked. The signed worker stops if its ID differs from the signing key hash. The content script sends a message, the worker finds the sender tab and window, reads back storage, runs a script in that tab and sets a session network rule. The loopback server must see the control request and zero blocked requests.
3. If enablement passes but a popup fails, compare Chromium's native Extensions menu with Kestrel's menu on the same ordinary page. Check the localized title and the catalog path before changing the accessibility matcher. Never navigate to a popup URL to fake an action. A side panel or command-only extension needs a separate test.
4. Use the packaged build to verify options, cold start without forced accessibility, popup quit and lifecycle tests. Keep real sign-in, autofill, passkeys, native messaging, store updates and cross-window tab ID continuity as separate acceptance cases. Do not infer those from a rendered popup.

## Mac evidence, 13 December 2026

- [Clean Store baseline at 169fc71](https://github.com/shay2000/Kestrel-chromium/actions/runs/49121322733) installed Google Translate 2.0.18, Dark Reader 4.9.135, uBlock Origin Lite 2026.1210.1510 and Bitwarden 2026.11.1. Chromium reported all four enabled after a normal quit and relaunch. No user-agent override was used. Dark Reader injected styles before and after restart. This first run did not test the four popups.
- [Local MV3 baseline](https://github.com/shay2000/Kestrel-chromium/actions/runs/49121425767), [wrapped Finder ZIP at e2b2e55](https://github.com/shay2000/Kestrel-chromium/actions/runs/49121599256) and [signed CRX3 at 365fa8a](https://github.com/shay2000/Kestrel-chromium/actions/runs/49121939086) passed. The latter two entered via the new menu, resolved the localized name, displayed optional site access, cancelled once, approved required access individually and exercised the worker after restart. The CRX3 worker checked the ID derived from a temporary RSA key. Disabling and restarting removed the active marker. These packages are purpose-built fixtures.
- [First extended action attempt](https://github.com/shay2000/Kestrel-chromium/actions/runs/49121771738) stopped at all four listings. The Store promotion covered Add to Chrome and the display clipped the unrelated Get Chrome label. The runner now checks the promotion copy and unique visible dismissal on the foreground Kestrel window. Keep this separate from failures in Chromium's own confirmation dialog.
- [The 1.1.1 package at 2310ab7](https://github.com/shay2000/Kestrel-chromium/actions/runs/49121681965) built on macOS 26.7.3 with Xcode 26.6. 630 Swift passes, five opt-in skips and zero failures. Native Google Translate actions, placement, cold restart and popup quit passed. [ARM64 DMG](https://github.com/shay2000/Kestrel-chromium/actions/runs/49121681965/artifacts/16679378901).
- [Four settled action screenshots](https://github.com/shay2000/Kestrel-chromium/actions/runs/49123498084) show Google Translate, Dark Reader, uBlock Origin Lite and Bitwarden onboarding. The run confirmed the popup contexts, Escape dismissal and six active uBO Lite rulesets. Its filtering assertion failed. All the initial test filenames ran. The test now includes two specific paths from the pinned EasyList rules instead of inferring that a filename containing “ads” should be blocked.
- [Corrected matrix at 4827333](https://github.com/shay2000/Kestrel-chromium/actions/runs/49144767225) passed all four native installations, popup and Escape checks. Both real EasyList paths were blocked after installation and after restart. All twelve scripts ran before installation. The ten controls ran at every stage. This run used the Store copy before bundling was added.
