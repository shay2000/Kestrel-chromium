# Research after 1.1.0

These are design proposals and acceptance tests. No sync service, new account, background request or exchange-rate download is enabled.

## Encrypted sync

Start with a single, explicitly enabled profile and a synthetic bookmark collection. Leave credentials, cookies, browsing history, form fields, conversations, MCP grants and agent records out of the first format. Show the exact data classes and destination before enabling sync.

1. **Recovery.** Generate a random vault key on the first device. Use audited platform crypto for authenticated encryption and store each device key in Keychain. Wrap the vault key for authorised devices and for a separately saved recovery secret. Require a recovery check before turning sync on. Explain the loss of access if all devices and the recovery secret are lost. Never put the recovery secret in the same synced vault.
2. **Conflicts.** Give records random stable IDs. Keep a per-device change counter and compare causal versions. Merge independent field edits. Present conflicting title or destination edits side by side and retain both versions until resolution. A clock rollback must not make an older edit silently win.
3. **Offline deletion.** Retain versioned deletion records until every active device has acknowledged the deletion. A device returning after compaction needs a fresh baseline. Concurrent editing of a deleted item needs a restore decision. Never resurrect an item merely because the offline client uploads later.
4. **Lost device.** Revoke the device, rotate keys for future updates, distribute new material only to the remaining devices and reject old device writes. State clearly that revocation cannot erase a previously downloaded copy.
5. **Exit test.** On three disposable devices create, rename, delete and reorder overlapping items with one device offline. Reconnect in both orders. Repeat with a lost device, unavailable Keychain, corrupted ciphertext, interrupted migration and a recovery-only install. Verify identical final records, no stale write after revocation and zero traffic after turning sync off. Obtain an independent cryptographic review before using personal data.

### Synthetic checks in the test target

Run `swift test --filter BookmarkSyncModelTests` after preparing the pinned Swift dependencies. All bookmark sync code lives under `Tests/KestrelWebKitTests`. The browser cannot upload bookmarks through this fixture.

- `BookmarkSyncModelTests.swift` merges changes by record, field and causal version. Concurrent titles survive in either delivery order. A concurrent deletion requires a restore decision. Explicitly confirming the deletion supersedes the older edit.
- `BookmarkSyncFixture.swift` keeps each synthetic replica and its pending encrypted packets in one atomically replaced file. It uses random per-store keys, a separate shared vault key and a separate recovery key. The in-memory relay accepts identical retries once and rejects a changed packet with the same identifier. It assumes an authenticated caller. A test clock drives retry delays from one to sixty seconds.
- `BookmarkSyncLifecycleTests.swift` restarts stores before sending and after delivery, partitions devices, reverses reconnect order and verifies disabled clients make no relay requests. It exercises failed authentication, corrupted batches, offline deletion, revocation, generation changes and recovery into an empty store.

For compaction, the simulation pauses writers and requires every remaining member to acknowledge the entire packet set. It then changes generation and drops the old log. A stale device must install the current encrypted baseline. Pending local edits block replacement. Revocation prevents new relay requests and the old vault key cannot decrypt future writes. Previously downloaded data stays with the device.

The test process supplies device identities and keys and holds the checkpoint in memory. A clean store tests recovery without reading the original store. Real enrolment, Keychain failure handling, durable checkpoint publication, interrupted migration, secure key distribution, a user-facing conflict flow and physical-device acceptance remain open. Keep the service disabled pending decisions on account ownership, recovery, retention and key custody and an independent cryptographic review.

## Currency lookup

Evaluate the [European Central Bank reference rates](https://www.ecb.europa.eu/stats/policy_and_exchange_rates/euro_reference_exchange_rates/html/index.en.html) for an optional daily table. Confirm redistribution terms, coverage and publication timing before implementation. Display source, reference date, retrieval time and a clear estimate label. These are reference rates, not bank quotes.

- Fetch the complete published table only on explicit refresh. Keep input, amounts, search history, URLs and selected currencies local. Do not send conversion text to remote search suggestions.
- Reject duplicate codes, nonpositive rates, missing source dates, unexpected schema changes and dates in the future. Store the last valid complete table atomically. Convert via EUR using decimal arithmetic and round only for display.
- Offline, show the cached reference date and label the result as cached. Require confirmation to use a table older than seven days. With no table, an unsupported currency or missing pairs, explain what is unavailable without launching a search.
- Test weekends, holidays, a daylight-saving transition, malformed responses, unsupported codes, identical currencies, zero, large amounts, decimal separators, reverse conversion and an empty cache. Record network requests to verify that a local calculation makes none.
