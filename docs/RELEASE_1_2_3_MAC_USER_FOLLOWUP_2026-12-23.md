# Kestrel 1.2.3 Preview 1 Mac user follow-up

- **Date:** 23 December 2026
- **Release tested:** [`v1.2.3-chromium-preview.1`](https://github.com/shay2000/Kestrel-chromium/releases/tag/v1.2.3-chromium-preview.1), source `ae4ee550a595ce91785577920d24f95ca71d49f0`
- **Runner:** GitHub-hosted `macos-26`, Apple Silicon, macOS 26.7.3

The published release was downloaded and opened with a fresh runner profile to follow the first-use path. The app was exercised at MacBook-sized window dimensions, with a student-style mix of searching, opening sites, using extensions, and checking media and settings. No app source was changed for this review.

## Results

| Area | Result | Evidence and scope |
| --- | --- | --- |
| Everyday browsing | Passed | [Full interaction run](https://github.com/shay2000/Kestrel-chromium/actions/runs/51387156175) covered searches, live Wikipedia and MDN pages, a local extension, and a real Chrome Web Store extension. |
| Media controls | Passed with a local fixture | [Media run](https://github.com/shay2000/Kestrel-chromium/actions/runs/51387391915) repeated play, seek, fullscreen, sleep, and automatic Picture in Picture checks twice. It used a local WebM fixture; it did not play a YouTube video. |
| Window layout | Passed at the tested sizes | [Laptop geometry run](https://github.com/shay2000/Kestrel-chromium/actions/runs/51390914181) checked 700 × 552, 1512 × 982, and 1728 × 1117 logical points on a virtual 1920 × 1280 display. Search and Assistant controls stayed visible, split-pane resizing worked, and seeded YouTube and Gmail tiles restored in a fresh window. |
| Extension toolbar pinning | Passed | [Signed extension run](https://github.com/shay2000/Kestrel-chromium/actions/runs/51389334947) pinned and unpinned a toolbar action, restarted the app, checked persistence, and pinned it again. This verifies extension-action pinning; it does not verify adding and removing a pinned site tile. |
| Full settings/menu audit | Workflow failed | In [the settings run](https://github.com/shay2000/Kestrel-chromium/actions/runs/51390373222), “Capture layouts and click every safe menu item in Kestrel” and screenshot retention passed, but “Report full menu audit failures” failed. The [Kestrel settings artifact](https://github.com/shay2000/Kestrel-chromium/actions/runs/51390373222/artifacts/17689876280) was retained. Job metadata does not expose the underlying assertion, so this run cannot be counted as a settings pass. |

## What felt off on first use

The starter links appear in the pinned sidebar and again in the central row, which makes the opening screen feel repetitive. The “Bring your links to Kestrel” hint is easy to overlook while scanning the page. This is a usability observation from the first-use flow, not a functional failure.

## Coverage still open

- Direct playback of a YouTube video was not exercised. The media controls passed only with the local WebM fixture.
- The seeded YouTube and Gmail tiles restored, but this pass did not add or remove a site tile. Extension toolbar pin and unpin did pass.
- The runner used a virtual display. Its window-size checks do not simulate a physical MacBook notch or confirm that content avoids the camera housing.
- The full settings/menu workflow ended in failure at its final report step. The failure needs its detailed job output reviewed before the settings audit can be called clean.

These results support basic use of the published preview on a hosted Mac runner. They do not establish complete website playback coverage, physical-notch layout, or a clean full settings audit.
