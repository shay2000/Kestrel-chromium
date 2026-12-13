# Kestrel 1.0.8 · Moving to Kestrel

Open New Tab and choose **Bring your links to Kestrel**, or go to **Settings → General → Browser data**. Choose a source for format guidance and then **Choose file**. The parser uses the file itself. The picker never scans a browser profile, requests Full Disk Access or tries to unlock a database.

| Source | Formats to select |
| --- | --- |
| Chrome | Exported bookmarks HTML, Chromium Bookmarks JSON or Takeout Browser History JSON |
| Safari | Exported bookmarks HTML or a copy of Bookmarks.plist |
| Arc, Dia, Edge | Exported bookmarks HTML or Chromium-format bookmark JSON where available |
| Firefox | Exported bookmarks HTML |

These are supported file formats. Availability of export controls varies by browser and version. Kestrel does not read native Arc spaces, Firefox session backups, Safari history databases, cookies, saved passwords or credentials. Exported files can contain private information. Keep them local and remove your copy after use if appropriate.

## Kestrel Links JSON

For tabs, pins or a mix of fields, use a JSON file with the following structure. A title is optional. All identifiers are generated afresh. An omitted field contributes zero records.

```json
{
  "kestrelLinks": 1,
  "bookmarks": [{"url": "https://example.org/guide", "title": "Guide"}],
  "history": [{"url": "https://example.org/read"}],
  "tabs": [{"url": "https://example.org/today"}],
  "pins": [{"url": "https://example.org/start"}]
}
```

Review the counts and expand the previews before selecting categories. All categories start off. Cancel writes nothing. Only HTTP(S) links without embedded usernames or passwords are eligible. Tabs, pins and history suggestions also omit queries and fragments. History suggestions stay in this profile and are separate from Chromium visits. Use General → Clear history to remove imported suggestions and recent searches. Clearing native Chromium history alone does not remove these imported links.

Files are limited to 10 MiB. The review considers up to 10,000 bookmarks, 500 imported suggestions, 200 total tabs and 48 pins, with additional pin archive size limits. Existing entries win. A pin wins over an ordinary tab for the same address if both categories are selected.

Use **Undo last import** in the same window and workspace before closing Settings or importing again. Opened, renamed, grouped or changed tabs and edited bookmarks are protected. Ordinary tabs only return after quitting if session restoration is enabled and they qualify for the normal session archive.

## Extensions and recovery

In Extensions, expand **Tested Store extensions** to open a single listing. Installation still requires Chromium's own prompt. Local ZIPs and unpacked folders have no verified identity. Kestrel only associates two approved CRX3 versions if both were verified under the same signing identity since 1.0.8. Check added and removed required access, select each permission, then approve. A disabled package stays disabled across replacement. Restart after installation, disabling, enabling or removal.

Use **Privacy → Site permissions** to inspect camera, microphone or site decisions. A site can also restrict access through its Permissions Policy. macOS controls device access separately. A failed navigation offers **Try Again**. Retry navigates to the failed address.

## Verification

- Run the macOS package workflow. TransferTests covers a read-only source, an invalid export, repeat imports, cancellation, undo, capacity and upgrade dismissal. CRXPackageTests covers signature verification and changes to required host and API permissions. Its managed installation test uses a temporary key on a disposable GitHub-hosted Mac.
- Run desktop diagnostics with audit_interactions. Inspect migration-preview, permission denial, offline-retry, recovered, extension review, local injection and Store results. A policy denial verifies the browser cannot open a device on that page. It does not exercise a macOS permission dialogue.
