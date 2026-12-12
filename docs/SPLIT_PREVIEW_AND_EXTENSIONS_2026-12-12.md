# Split views, live pages and extension testing

## What to try

1. On a loaded page press ⌘T, enter another address and press ⌘→ to place the destination on the right. Drag the seam. Use Tabs → Equal Split Widths, then Tabs → Separate Split View. Close the active tab and check the original page.
2. On the development branch, press ⌘T, type a URL or search and choose Preview. Escape, the close control and a click on the dimmed background dismiss it. Open in Tab or ⌘Return keeps it. The tab context menu also offers Preview Webpage for an HTTP(S) address. This loads a fresh copy of that address. Promotion of the preview retains the live page. Switching away from the source tab while previewing leaves the preview as an ordinary tab.
3. Use the Chrome Web Store to install an extension you trust. Check the requested site access. For a local ZIP use Settings → Extensions → Allow WebExtension imports. Review the permissions and restart when prompted. The two install paths have different permission screens.

## Diagnostic evidence

The [first native run](https://github.com/shay2000/Kestrel-chromium/actions/runs/48924267927) used the sidebar timing build before adding the webpage preview. The [Mac screenshots and events](https://github.com/shay2000/Kestrel-chromium/actions/runs/48924267927/artifacts/16595431189) confirm all of the split steps in item 1. The MV3 content script wrote to chrome.storage.local and displayed different markers for each pane. The markers stayed visible after resizing. Separation kept the selected destination and closing it restored the original.

Two text checks failed. In live-google.png, Google answered “kestrel bird habitat” with information about grasslands, meadows, pastures and nesting sites described as tree cavities. The test required “falcon” or “nesting”. In live-pages-failure.png, example.org rendered a multilingual documentation notice without the old “Example Domain” heading. Neither screenshot showed an empty page. The failure prevented the Wikipedia step in that run. The revised driver checks several habitat terms and runs Wikipedia and MDN independently.

The [first preview run](https://github.com/shay2000/Kestrel-chromium/actions/runs/48924787207) contains [the preview and promotion screenshots](https://github.com/shay2000/Kestrel-chromium/actions/runs/48924787207/artifacts/16596105034). The old example.org text check still failed. Google returned a result with an image, links and a habitat description. Escape closed the first preview. The second showed its own extension marker and promoted without a third request to the no-store page. Closing that tab returned to the source.

### Chrome Web Store

The [Store evidence](https://github.com/shay2000/Kestrel-chromium/actions/runs/48924267927/artifacts/16595321248) is independent of the live-page text failures. The installation driver opened the Store from Kestrel's Extensions menu, visited known listings directly and used the Add to Chrome control and native permission dialog. It did not search the catalogue. The Store advertised Chrome even while installation worked. The diagnostic user-agent override was unused.

- Dark Reader injected 11 styles and a metadata tag on example.com, with a computed background of rgb(24, 26, 27) before and after restart.
- Google Translate's popup reported example.com and later example.org through chrome.tabs.query. The native action test opened options, changed sidebar placement, cold launched, opened the popup again and quit with it open. This does not establish translation quality or a complete implementation of Chrome's tabs/windows APIs.
- The local Manifest V3 ZIP used synthetic data in the disposable runner profile. The test cancels a permission review, repeats it, grants storage and the host separately, approves and restarts. Do not reuse a personal profile for this test.

### Implementation map

- [ChromiumTabStore](../KestrelChromium/ChromiumTabStore.swift) owns the preview as an unselected tab. Promote by selecting its existing identifier. Dismiss through normal page closure so Chromium can ask about unsaved work. Do not add dismissed previews to Recently Closed.
- [ContentView](../KestrelWebKit/ContentView.swift) offers Preview on ordinary search rows without attachments, filters the temporary tab from the rail and hosts WebpagePreview above the source. [ChromiumBrowserView](../KestrelChromium/ChromiumBrowserView.swift) supplies the native overlay and header. [ChromiumWindowAttachment](../KestrelChromium/ChromiumWindowAttachment.swift) handles window order.
- [BrowserShortcut](../KestrelWebKit/BrowserShortcut.swift) scopes Escape, Close Tab and Command–Return to the owning window or its preview. Check focus in a text field before changing keyboard routing.
- [Interaction tests](../scripts/macos-interaction-audit.py) write result.json, events.json and screenshots. Compare the paired captures to diagnose a failure. The [Store](../scripts/test-chrome-web-store-macos.swift) and [extension actions](../scripts/test-extension-actions-macos.swift) tests have separate result files.

## Published download

[1.0.2 Preview 2](https://github.com/shay2000/Kestrel-chromium/releases/tag/v1.0.2-chromium-preview.2) uses the existing [packaged DMG at 7c7ed5e](https://github.com/shay2000/Kestrel-chromium/actions/runs/48914720809). The new floating webpage preview and the later 180 ms timing change are development-only. Apple silicon, macOS 14+, ad-hoc signed and not notarised. The [publication verification](https://github.com/shay2000/Kestrel-chromium/actions/runs/48924932633) checked the source tag, mounted signature, architecture and downloaded hashes. The workflow token could upload but could not create the tag or publish the release. The authenticated repository session completed those operations.

DMG SHA-256 `5717274c138e75ad969dbdaf552d8ec35610d4d0312d86017bfbaeca2fa5810a`

## Final native checks at aa9c56e

[Desktop diagnostics](https://github.com/shay2000/Kestrel-chromium/actions/runs/48926577235) produced [screenshots, events and the interaction result](https://github.com/shay2000/Kestrel-chromium/actions/runs/48926577235/artifacts/16596119179). The interaction result passed with zero failed phases.

- Google displayed a habitat description and a photo. Wikipedia displayed the Kestrel article, photograph and classification. MDN displayed the CSS article and navigation. Earlier Wikipedia captures showed a fundraising banner filling the viewport. The driver now permits four scrolls and still requires article text. The final capture already showed the article without scrolling, so the banner fallback remains unverified.
- A click in the live preview and native text entry produced “Field journal”. The value and the extension marker remained after Open in Tab. Two preview visits caused exactly two requests to the no-store endpoint. Opening a preview from a blank dashboard, promoting with Command–Return and closing the tab restored the dashboard. The Assistant fallback, tab context-menu route and unsaved-work confirmation inside a preview still need dedicated checks.
- The same server was opened as localhost and 127.0.0.1. The extension matched only 127.0.0.1. The excluded page retained its own unmodified message, then the approved page showed its original marker.
- The workflow completed successfully. Both [Store result files](https://github.com/shay2000/Kestrel-chromium/actions/runs/48926577235/artifacts/16596189433) reported success, including restart and quitting with a popup. Dark Reader again injected 11 styles before and after restart. No diagnostic user-agent override was used.
