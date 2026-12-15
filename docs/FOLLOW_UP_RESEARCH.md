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

Run `swift test --filter BookmarkSyncModelTests` after the pinned Swift dependencies are prepared. The three replicas exchange synthetic changes in both orders with duplicates and a stale replay. The fixture keeps concurrent titles, merges a separate address and position change and asks for a decision on a deletion concurrent with an offline edit. Confirming deletion advances the causal version and suppresses the stale edit.

The separate CryptoKit experiment wraps a new random key under a recovery key and associates the ciphertext with the vault and generation. It checks old key rejection, failed recovery, corrupted and incomplete input, and recovery-only decryption. It assumes authenticated device membership. It does not implement identity verification, distribution of rotated keys, Keychain storage, durable recovery, deletion acknowledgements, transport or a conflict UI. No code from this experiment ships in the browser.

## Currency lookup

Evaluate the [European Central Bank reference rates](https://www.ecb.europa.eu/stats/policy_and_exchange_rates/euro_reference_exchange_rates/html/index.en.html) for an optional daily table. Confirm redistribution terms, coverage and publication timing before implementation. Display source, reference date, retrieval time and a clear estimate label. These are reference rates, not bank quotes.

- Fetch the complete published table only on explicit refresh. Keep input, amounts, search history, URLs and selected currencies local. Do not send conversion text to remote search suggestions.
- Reject duplicate codes, nonpositive rates, missing source dates, unexpected schema changes and dates in the future. Store the last valid complete table atomically. Convert via EUR using decimal arithmetic and round only for display.
- Offline, show the cached reference date and label the result as cached. Require confirmation to use a table older than seven days. With no table, an unsupported currency or missing pairs, explain what is unavailable without launching a search.
- Test weekends, holidays, a daylight-saving transition, malformed responses, unsupported codes, identical currencies, zero, large amounts, decimal separators, reverse conversion and an empty cache. Record network requests to verify that a local calculation makes none.
