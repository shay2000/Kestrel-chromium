# Settings and agent connections · 12 December 2026

**Build** 1.0.4 development. Use [the setup guide](CONNECT_AGENTS.md) for the differences from published 1.0.3 Preview 1. No external client account or persistent user configuration was used in the desktop audit.

## Reproduce the review

1. Dispatch [macOS desktop diagnostics](../.github/workflows/macos-desktop-diagnostics.yml) on the working branch with only `audit_settings` selected. It builds Kestrel and runs `scripts/test-menu-hierarchy-macos.py` with `--settings-only` on a disposable Mac.
2. Download **Kestrel-settings**. Check `result.json` first. In `screens`, compare General, Dark and System. All seven labels should be legible in every image. Then compare the seven category titles. Each page should start at the top, with one selection highlight.
3. Check the search and assistant menus, the four disclosure rows and the MCP client menu. Click text anywhere in a detail row. The chevron and content should move together. Under Reduce Motion the change should be immediate. On a short display scroll to see fields below the fold.
4. Compare the Start, Test and Stop server screenshots. Test must show a tool count with sharing off. Manual Codex setup must reveal a button without displaying the token. Stop should hide both permission switches. Test the selected client separately using the guide above.
5. For the remaining menus dispatch `audit_full_menus` alone. Review each browser’s `result.json`, `menus`, `actions.json` and `events.json` in **Kestrel-full-menu-visual-audit**. A successful pointer click alone does not verify the entire command workflow.

## What changed

- **System appearance**. The [previous capture](https://github.com/shay2000/Kestrel-chromium/actions/runs/48933313649) showed white labels disappearing on white after Dark → System. In `KestrelBranding.swift`, publish the concrete scheme from the existing application appearance subscription. Both app scenes consume it. The branding test now checks the scheme during user and system changes.
- **Details**. The [first check](https://github.com/shay2000/Kestrel-chromium/actions/runs/48932648425) showed that clicking the label missed the native arrow. `SettingsDisclosureStyle` in `SettingsView.swift` gives the row a single button with a spoken state, a 26-point minimum height and a 160 ms transition that honours Reduce Motion. The sidebar uses one native selection highlight. The MCP picker shares the other pickers’ 220-point layout column. Native control widths vary with text.
- **Clients**. `MCPClientSetup.swift` owns instructions and configuration formats. `scripts/KestrelMCPBridge.swift` translates Claude Desktop stdio to the existing local server. Codex supports managed registration. Other clients use copyable configuration or a command. Starting and stopping the server is independent of client choice.
- **Test reliability**. The assistant provider picker has a distinct accessible name. Dynamic chat rows are resolved again on a pre-click hover timeout. Browser commands run before system panels. The previous lifecycle run showed Python’s Local Network prompt over the browser. `scripts/loopback_fixture.py` avoids reverse DNS for the bridge and page fixtures.

## Evidence and limits

The [focused audit](https://github.com/shay2000/Kestrel-chromium/actions/runs/48933772167) passed at e97305e on macOS 26.7.3 with Xcode 26.6. The app was ad-hoc signed. The codesign display reported no app entitlement entries. The 28 screenshots include General, About me, Shortcuts, Assistant, Privacy, Connections and Extensions. Accessibility frames put each title at (277, 106) with height 26 on the 1024 × 768 desktop. The three pop-up controls measured 24 points high. The local server returned two tools with both sharing switches off. The optional in-app Codex runtime was absent.

The [menu audit](https://github.com/shay2000/Kestrel-chromium/actions/runs/48934351511) at 9a62663 opened 20 Kestrel menus including nine submenus and enumerated 175 rows. All nine submenu clicks and 48 command clicks passed. The saved-chat hover failure from the [first comparison](https://github.com/shay2000/Kestrel-chromium/actions/runs/48932405683) did not recur. The 103 skipped entries comprised 31 disabled initially, 28 disabled later, 20 overlapping alternates, 15 system items and nine service or share handoffs.

These are native desktop captures and automated clicks. Real agent sessions, enterprise policy, physical passkeys, animation frame pacing on hardware and VoiceOver still need direct testing. Before shipping, verify all four disclosure buttons via keyboard and check both motion settings on a physical Mac. For a failed agent connection first confirm **Test server**, then check the individual client's tool list, then run the read-only prompt with tab metadata enabled. Keep the URL out of logs.

### Comparison and packaged build

Ardia 0.2.50 exposed 33 menu paths and 278 rows. It puts profile and window moves in Tabs. Kestrel keeps tab selection in a submenu and split commands one level up. Ardia passed 91 command clicks and 21 of 22 submenu clicks. Hover exposed View → Browser Layout → Show Bookmarks Bar, but the click check failed twice. A Kestrel Local Network prompt covered part of the Ardia captures. The combined job is red for that Ardia check. This does not establish a defect in Ardia.

The [packaged build](https://github.com/shay2000/Kestrel-chromium/actions/runs/48934353883) passed at 9a62663. SwiftPM reported 595 tests, five skipped, zero failures. The bridge fixture, draft retention on cancelled tab close and quit, synthetic WebAuthn, drag selection, first-click focus, Chrome Web Store installs, action placement and cold restart passed. [DMG and checksum](https://github.com/shay2000/Kestrel-chromium/actions/runs/48934353883/artifacts/16599104874) are temporary development artifacts.
