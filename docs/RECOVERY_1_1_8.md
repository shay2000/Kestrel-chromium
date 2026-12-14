# 1.1.8 · Keeping work across restarts

## What changes

- Pins use their saved home, custom name and order. Large favicons and site titles are expendable. If all 48 pins together would exceed 256 KiB even after trimming decorative data, Kestrel refuses the edit. An individual address must fit in 8,192 UTF-8 bytes.
- **Settings → General → Restore web tabs on launch** remains optional. The launch window keeps up to 200 eligible pages per workspace within 512 KiB. At the limit, eligible members of the selected split have priority, including a third pane. The remaining space goes to other eligible tabs in rail order. A session never includes assistant tabs, floating previews, URLs containing a query or fragment, or form contents. This feature cannot recover text typed into a form.
- **Settings → Extensions → Unavailable extensions** lists local approvals whose package folder or manifest failed the startup checks. Kestrel no longer passes them to Chromium at launch. **Forget** clears the local record without deleting files. To restore an import, choose the package again and review the requested access. Previously installed packages without a stored label use a short folder identifier. These checks concern local imports. Chrome Web Store installs remain under Chromium’s manager.

## Reproduce on a disposable Mac

1. Run the macOS Chromium build. Check the actual Swift test output. In TabOrganisationTests verify 48 saved destinations and custom names after oversized website metadata. In BrowserSessionTests check both the byte budget and the selected three-pane split beyond the normal page count. In CRXPackageTests check that removing one unavailable approval keeps a second import intact.
2. Run macOS desktop diagnostics with audit_settings and reading_only. Inspect session-restored, cleanup, undo, clean-relaunch and crash-relaunch screenshots. The script checks the saved page count after removing a duplicate and terminating the disposable process. The full-relaunch case opens a new URL with 200 eligible pages, quits normally and checks the new page is still selected in a 200-entry archive.
3. Run audit_settings with panels_only. The helper seeds one missing import called Meadow Tools. Verify the unavailable message, click Forget, verify the row disappears, then open Compatibility and permissions. Never use a personal profile for this run.
4. Run audit_interactions. Review the two pin swaps, ordinary tab reorder, local extension activation and live Store action after quit. Repeat with laptop_only for the larger virtual display and last-window test.

## If a check fails

- In BrowserSession.encode, filter for eligibility before reserving active split members. Build pairs and selection from the final IDs on each size attempt. Preserve the opt-out clearing path in TabStore.flushSession.
- In PinnedTabArchive.encode, validate the URL separately from optional metadata. Check add, pin and rename against the proposed collection before mutating it. Keep the archive format compatible with 1.1.7.
- In BrowserExtensionHost, keep unavailable records separate from approved paths. Check package availability before creating launch switches. Neither a matching display name nor a returned folder establishes approval.
