# Task Breakdown: Share an Import Key by QR Code

**Spec**: [docs/specs/share-import-key.md](../specs/share-import-key.md)
**PRD**: [docs/features/share-import-key.md](../features/share-import-key.md)
**Priority**: P0 (Features 1, 2, 4, 5), P1 (Features 3, 6)
**Branch**: `feature/share-import-key` (from `main`)

**Complexity scale:** Low means under 1 hour, Medium 1–3 hours, High 3–5 hours. Each task fits in one session and ends with the unit tests passing. Build with `mcp__xcodebuildmcp__build_sim_name_proj` and run tests with `mcp__xcodebuildmcp__test_sim_name_proj`.

## Dependency Overview

```
Phase 0  T0 (spend-limit error check, manual)
Phase 1  T1 ──▶ T2
          └──▶ T3 ──▶ T4
          T5 (uses T0 result; can start with provisional strings)
          T1,T3,T5 ──▶ T6
Phase 2  T2 ──▶ T7 ──▶ T11 ──▶ T12
          T2 ──▶ T8
          T3,T5,T6 ──▶ T9 ──▶ T10 ──▶ T12
          T4,T8,T12 ──▶ T13
Phase 3  T1,T2,T3,T5,T6,T7 ──▶ T14 ──▶ T15 (needs T13)
Phase 4  T12 ──▶ T16
          T8,T10,T13 ──▶ T17
Phase 5  T4,T6 ──▶ T18
          T19 (docs/privacy; any time after T17)
          all ──▶ T20
```

---

## Phase 0: Check the API Error

### Task 0: Record the workspace spend-limit error

**Complexity**: Low
**Dependencies**: None
**Owner**: You (needs Console access). Claude can write the curl command.

#### Description
Find out exactly how the Messages API responds when a workspace's spend limit is used up. The spec's `mapError` substrings depend on this (Open Question 1).

#### Steps
1. In the Claude Console, create a workspace called `oc-limit-test`, set its spend limit to the minimum, and create a key.
2. Send requests until the limit is hit. A Haiku request with a large `max_tokens` uses it up fastest.
3. Record the HTTP status, `error.type`, and `error.message` of the failing response.
4. If you can, also record the "credit balance too low" response for comparison.
5. Archive the workspace and key.

#### Done When
- The status and message are pasted into the spec's Open Question 1 and that question is marked resolved.

---

## Phase 1: Foundation

### Task 1: `APIKeyFormat` and `SharedKeyError`

**Complexity**: Low
**Dependencies**: None

#### Description
Add the key-format rules and the typed errors that every other task uses.

#### Files
- `Features/KeySharing/Models/APIKeyFormat.swift` (new)
- `Features/KeySharing/Models/SharedKeyError.swift` (new)
- `OpenCookbookTests/APIKeyFormatTests.swift` (new)

#### Steps
1. `APIKeyFormat.prefix = "sk-ant-"` and `lengthRange = 20...512`.
2. `normalized(_:)` trims surrounding whitespace and newlines, then returns nil if the prefix is missing, there's whitespace inside, or the length is outside the range.
3. `masked(_:)` returns `"sk-ant-…" + last 4`, or `"••••"` if the key is shorter than 12 characters.
4. Add `SharedKeyError` with all the cases from the spec and their `errorDescription` text from the Error Messages table. `.invalidKeyFormat` uses the "scanned" wording; the owner screen uses its own wording in Task 14.

#### Tests
- Trims leading/trailing whitespace and `\n`. Rejects internal space or tab, a missing prefix, lengths of 19 and 513, and an empty string.
- Masks a short key and a normal key.

#### Done When
- All tests pass and Swift 6 builds with no warnings.

---

### Task 2: `SharedKeyPayload`

**Complexity**: Medium
**Dependencies**: Task 1

#### Description
Add the single value type that encodes and parses `opencookbook://import-key?…`, with sanitized `from` and redacted descriptions.

#### Files
- `Features/KeySharing/Models/SharedKeyPayload.swift` (new)
- `OpenCookbookTests/SharedKeyPayloadTests.swift` (new)

#### Steps
1. Constants: `scheme`, `host`, `currentVersion = 1`, `maxFromLength = 40`; `Provider` enum with `.claude`.
2. Stored properties `id = UUID()`, `version`, `provider`, `key`, `from`. Write a custom `==` that leaves out `id`.
3. `sanitizeFrom(_:)`: remove `CharacterSet.controlCharacters`, newlines, and U+202A–U+202E and U+2066–U+2069; collapse runs of whitespace; trim; take `prefix(40)`; turn an empty result into nil.
4. `init(key:from:)` normalizes with `APIKeyFormat` or throws `.invalidKeyFormat`.
5. `url`: build `percentEncodedQuery` by hand with a `CharacterSet` of unreserved characters (`A–Z a–z 0–9 - . _ ~`). Put parameters in a fixed order (`v`, `provider`, `key`, `from`) and leave `from` out when it's nil.
6. `init(url:)`: check the scheme (case-insensitive) and host, otherwise throw `.notAShareCode`. Read `URLComponents.queryItems`. A duplicate or missing `v`/`provider`/`key` throws `.malformed`. A `v` that isn't an integer or is below 1 throws `.malformed`; above 1 throws `.unsupportedVersion`. An unknown provider throws `.unsupportedProvider`. Then normalize the key and sanitize `from`.
7. `init(string:)`: trim, `URL(string:)`, then `init(url:)`. A string that isn't a URL throws `.notAShareCode`.
8. `static func isShareKeyURL(_:)`.
9. `CustomStringConvertible`, `CustomDebugStringConvertible`, and `CustomReflectable` (whose `customMirror` shows only the masked key).

#### Tests
- Parameterized round trip over `from` values: nil, `"David"`, `"Ann & Bob"`, `"a=b+c#d%"`, `"🍳 Chef"`, a 41-character string (truncated to 40), `"\u{202E}evil"`, `"  spaced   out  "`, and whitespace only (becomes nil).
- One test per rejection case in AC-P3. Duplicate `key`. Unknown extra parameter ignored. `OPENCOOKBOOK://import-key` accepted.
- `isShareKeyURL` is true for import-key links and false for `file://…/x.recipemd`, `opencookbook://other`, and `https://…`.
- `String(describing:)`, `String(reflecting:)`, and a `dump(_:to:)` string never contain the full key.

#### Done When
- All tests pass. A test checks that encoding uses only the unreserved characters.

---

### Task 3: `SharedKeyRecord` and `ImportKeyStore`

**Complexity**: Medium
**Dependencies**: Task 1

#### Description
Add the single place that owns the `anthropic-api-key` Keychain item and the non-secret shared-key record. Shared status is derived from a fingerprint, so it can't go stale.

#### Files
- `Features/KeySharing/Models/SharedKeyRecord.swift` (new): `SharedKeyRecord` and `SharedKeyStatus`
- `Core/Services/ImportKeyStore.swift` (new): `ImportKeyStoring` protocol and `ImportKeyStore`
- `OpenCookbookTests/ImportKeyStoreTests.swift` (new)
- `OpenCookbookTests/FakeImportKeyStore.swift` (new; the test folder stays flat)

#### Steps
1. `SharedKeyRecord: Codable` with `from`, `keyFingerprint`, `addedAt`.
2. `ImportKeyStore.fingerprint(of:)` returns the SHA-256 of the key's UTF-8 bytes (CryptoKit) as lowercase hex.
3. `@MainActor protocol ImportKeyStoring` with `readKey`, `saveKey(_:)`, `saveSharedKey(_:from:)`, `deleteKey`, and `sharedKeyStatus`.
4. `ImportKeyStore` takes `keychainAccount` (default `"anthropic-api-key"`, overridable so tests can use a unique account) and `defaults` (default `.standard`).
5. Both save methods write the Keychain first. `saveSharedKey` then writes the record as JSON (computing the fingerprint itself); `saveKey` removes it.
6. `deleteKey` removes both the Keychain item and the record.
7. `sharedKeyStatus` returns `.shared(from:)` only when a record exists, a key exists, and the fingerprints match.
8. `FakeImportKeyStore` keeps the key and record in memory and can be set up to throw on save.

#### Tests
Use `UserDefaults(suiteName: UUID().uuidString)` and a unique Keychain account per test, cleaned up with `defer`.
- Save with a record gives `.shared("David")`.
- A manual save (`saveKey`) gives `.notShared` and removes the record.
- Changing the key directly through `KeychainService` gives `.notShared`.
- `deleteKey` gives no key and no record.
- A record with nil `from` gives `.shared(from: nil)`.

#### Done When
- All tests pass and the existing `KeychainServiceTests` still pass.

---

### Task 4: Move existing key access onto `ImportKeyStore`

**Complexity**: Low
**Dependencies**: Task 3

#### Description
Replace every direct `KeychainService` call that uses `"anthropic-api-key"` with `ImportKeyStore`, and fix the stale key field in Settings.

#### Files
- `Features/Settings/Views/SettingsView.swift`: `loadAPIKey`, `saveAPIKey`
- `Features/Import/ViewModels/ImportRecipeViewModel.swift`: `hasAPIKey`, `callAPI`
- `OpenCookbookTests/ImportRecipeViewModelTests.swift` (update if needed)

#### Steps
1. `ImportRecipeViewModel` gets `keyStore: any ImportKeyStoring`, injected through `init` with a default of `ImportKeyStore()`. Keep the current initializer callable with no arguments.
2. `SettingsView`: `loadAPIKey` sets `apiKey = (try? store.readKey()) ?? ""` and the same for `savedAPIKey`. `saveAPIKey` calls `store.saveKey(apiKey)`, or `deleteKey()` when the field is empty.
3. `grep -rn '"anthropic-api-key"' src/OpenCookbook` should now match only `ImportKeyStore`.

#### Tests
- The existing import view-model tests pass. Add one test where a fake store with no key gives the "No API key configured" error.

#### Done When
- The build is clean, all tests pass, and a manual check shows that typing, verifying, and clearing the key in Settings works as before.

---

### Task 5: API error mapping, `.usageLimitReached`, and `KeyVerifier`

**Complexity**: Low
**Dependencies**: Task 0. You can start with the provisional substrings from the spec and update them once Task 0 is done.

#### Files
- `Core/Services/AnthropicAPIService.swift`
- `Features/KeySharing/Services/KeyVerifier.swift` (new): `KeyVerifier` typealias and `KeyVerifiers.anthropic`
- `OpenCookbookTests/AnthropicAPIServiceTests.swift` (extend)

#### Steps
1. Add `case usageLimitReached(message: String)`, update `==`, and add the generic description from the spec.
2. Move the status mapping out of `sendRequest` into `static func mapError(statusCode:message:) -> APIError`, and call it from `sendRequest`.
3. On HTTP 400, map to `.usageLimitReached` when the lowercased message contains `"usage limits"` (confirmed in T0) or `"credit balance"` (unverified). In the test, use the exact message recorded in spec Open Question 1.
4. Add `KeyVerifier` and `KeyVerifiers.anthropic`, which wraps `verifyAPIKey`.

#### Tests
- `mapError`: 401, 429, 400 with each substring (mixed case), 400 with other text, 403 with a limit message, and 500.

#### Done When
- All tests pass. If Task 0 isn't done yet, the TODO is tracked in this file's checklist.

---

### Task 6: `SharedKeyMessages`

**Complexity**: Low
**Dependencies**: Tasks 1, 3, 5

#### Files
- `Features/KeySharing/Services/SharedKeyMessages.swift` (new)
- `OpenCookbookTests/SharedKeyMessagesTests.swift` (new)

#### Steps
1. `importFailure(_:status:) -> String?` returns the sharer-specific message for `.invalidAPIKey` and `.usageLimitReached` when the key is shared, and nil otherwise.
2. `confirmFailure(_:from:)` and `ownerVerifyFailure(_:)` cover every row of the spec's Error Messages table, falling back to `errorDescription`.
3. The `{from}` fallbacks are "the person who shared it" and "them".

#### Tests
- One case per table row, each with and without `from`.

#### Done When
- All tests pass.

---

## Phase 2: Recipient Core

### Task 7: `QRCodeService`

**Complexity**: Medium
**Dependencies**: Task 2 (its tests use payload URLs)

#### Files
- `Features/KeySharing/Services/QRCodeService.swift` (new)
- `OpenCookbookTests/QRCodeServiceTests.swift` (new)

#### Steps
1. `makeImage(from:scale:)`: `CIFilter.qrCodeGenerator()` with the message as UTF-8 data and `correctionLevel = "M"`, an integer-scale `CGAffineTransform`, then `CIContext().createCGImage` and `UIImage`.
2. `decodePayloads(in:)`: in `Task.detached(priority: .userInitiated)`, make `UIImage(data:)` and get its `cgImage` (throw `.imageUnreadable` if that fails), then run `VNImageRequestHandler(cgImage:)` with `VNDetectBarcodesRequest` and `symbologies = [.qr]`. Collect `payloadStringValue`s in order and throw `.noCodeInImage` if there are none. If Vision's `perform` throws (it does in the Simulator: "Could not create inference context"), fall back to `CIDetector(ofType: CIDetectorTypeQRCode)`. Unit tests on the Simulator therefore cover only the fallback; T20 covers Vision on a device.

#### Tests
- Round trip: make an image from a payload URL, turn it into PNG data, decode it, and get the same string back.
- Garbage `Data` gives `.imageUnreadable`. A plain white 200×200 PNG gives `.noCodeInImage`.
- A QR code for `https://example.com` decodes, so filtering out invalid payloads is the caller's job.

#### Done When
- All tests pass on the simulator.

---

### Task 8: `SharedKeyCoordinator`

**Complexity**: Low
**Dependencies**: Task 2

#### Files
- `Features/KeySharing/Services/SharedKeyCoordinator.swift` (new)
- `OpenCookbookTests/SharedKeyCoordinatorTests.swift` (new)

#### Steps
1. `@MainActor @Observable final class` with `pendingPayload`, `linkError`, and `private(set) keyRevision`.
2. `handle(_:)`: if `!isShareKeyURL`, return false. Otherwise parse: success sets `pendingPayload`; failure sets `linkError`. Return true either way. Log only `"received import-key link"` and the result category (`Logger` category `"KeySharing"`).
3. `keyDidChange()` increments `keyRevision`.

#### Tests
- A valid link is consumed and sets the pending payload. An invalid import-key link is consumed and sets `linkError`. A file URL isn't consumed and changes nothing. A second valid link replaces the first. `keyDidChange` increments the revision.

#### Done When
- All tests pass.

---

### Task 9: `ConfirmSharedKeyViewModel`

**Complexity**: Medium
**Dependencies**: Tasks 3, 5, 6

#### Files
- `Features/KeySharing/ViewModels/ConfirmSharedKeyViewModel.swift` (new)
- `OpenCookbookTests/ConfirmSharedKeyViewModelTests.swift` (new)

#### Steps
1. `init` reads the stored key and sets `replacesExistingKey` and the initial state: `.alreadyInstalled` if the stored key equals the payload's key, otherwise `.review`.
2. Computed `headline` and `confirmTitle`.
3. `confirm()`: set `.verifying` and call `try await verifier(key)`. Then `guard !Task.isCancelled`. Then `store.saveSharedKey(key, from: payload.from)`, `defaults.set("claude", forKey: "importProvider")`, and `onKeyChanged()`, and set `.saved`. On error, set `.failed(SharedKeyMessages.confirmFailure(…))` and write nothing.
4. `finishAlreadyInstalled()` saves the record again if `from` changed.
5. Never touch `claudeModel` (AC-5.4a).

#### Tests
Use `FakeImportKeyStore`, a fake verifier, and a suite `UserDefaults`.
- New key: success saves the key, record, and provider, calls `onKeyChanged` once, and leaves `claudeModel` unchanged.
- An existing different key gives `replacesExistingKey` and "Replace Key".
- The same key gives `.alreadyInstalled`. A new `from` updates the record.
- Verifier throws `.invalidAPIKey` or `.networkError`: the matching message and no writes.
- Cancellation: a verifier that waits on a continuation, then cancel the task and resume. No writes.
- A store that throws on save gives `.failed`.

#### Done When
- All tests pass.

---

### Task 10: `ConfirmSharedKeyView`

**Complexity**: Low
**Dependencies**: Task 9

#### Files
- `Features/KeySharing/Views/ConfirmSharedKeyView.swift` (new)

#### Steps
1. Takes a `payload`. Builds the view model with `onKeyChanged` from the `SharedKeyCoordinator` in the environment.
2. Layout: headline, masked key (monospaced), billing note, and replace warning when needed. The primary button switches between Add/Replace, a progress view, **Done**, and **Try Again**. **Cancel** sits in the toolbar.
3. Store the confirm `Task` and cancel it in `onDisappear`. Use `.interactiveDismissDisabled()` while verifying.
4. Add previews for each state.
5. Check accessibility labels and Dynamic Type.

#### Done When
- The previews render, the build is clean, and the view is under 100 lines (extract subviews if not).

---

### Task 11: `AddSharedKeyViewModel` (image path)

**Complexity**: Medium
**Dependencies**: Tasks 2, 7

#### Files
- `Features/KeySharing/ViewModels/AddSharedKeyViewModel.swift` (new)
- `OpenCookbookTests/AddSharedKeyViewModelTests.swift` (new)

#### Steps
1. Make `canScanLive` injectable for tests. Its default is `!ProcessInfo.processInfo.isiOSAppOnMac && DataScannerViewController.isSupported`.
2. `handleScanned(_:)`: parse. Success sets `isScanning = false` and `payloadToConfirm`. Failure sets `scanHint`, deduplicated against the last rejected string.
3. `handleImageData(_:)`: set `isReadingImage`, call `QRCodeService.decodePayloads`, and take the first string that parses. Otherwise set `error`: `.notAShareCode` if codes were found but none were valid, or the error thrown by the service.
4. `handleImageFile(_:)`: read the data inside `withSecurityScopedAccess`, then call `handleImageData`.
5. Write `startScanning()` as a stub here; Task 16 fills in the permission handling.

#### Tests
- Valid scanned string, invalid string, the same invalid string twice (one hint).
- Image data for a valid payload QR code sets `payloadToConfirm`. Image data for an `https://` QR code gives `.notAShareCode`. A white image gives `.noCodeInImage`.

#### Done When
- All tests pass.

---

### Task 12: `AddSharedKeyView` (image path)

**Complexity**: Medium
**Dependencies**: Tasks 10, 11

#### Files
- `Features/KeySharing/Views/AddSharedKeyView.swift` (new)

#### Steps
1. Show a short explanation and a **Choose Image…** button: `PhotosPicker` with one image on iOS, or `.fileImporter(allowedContentTypes: [.image])` when `isiOSAppOnMac`, the same as in `ImportRecipeView`.
2. Leave a placeholder for **Scan QR Code** (hidden until Task 16).
3. Show `scanHint` and `error` inline, with a progress view while reading.
4. Use `.sheet(item: $vm.payloadToConfirm) { ConfirmSharedKeyView(payload: $0) }`, and `dismiss()` after a successful confirmation.
5. (P2, optional) `.dropDestination(for: Data.self)` on Mac sends the data to `handleImageData`.

#### Done When
- A manual check on the simulator works: choose a screenshot of a generated QR code (from the Task 7 test output, or `QRCodeService` in a preview), see the confirmation sheet, add the key, and see it in Settings.

---

### Task 13: Settings rows and routing

**Complexity**: Medium
**Dependencies**: Tasks 4, 8, 12

#### Files
- `Features/KeySharing/Views/SharedKeySettingsRows.swift` (new)
- `Features/Settings/Views/SettingsView.swift`
- `App/OpenCookbookApp.swift`: create `SharedKeyCoordinator` and add it to the environment (routing comes in Task 17)

#### Steps
1. Add `enum SettingsRoute: Hashable { case addSharedKey, shareImportKey }` and `.navigationDestination(for:)`. For now `shareImportKey` goes to a placeholder until Task 15.
2. `SharedKeySettingsRows`:
   - The status row ("Shared by {from}" or "Using a shared key") with **Remove Shared Key**, which asks for confirmation, calls `deleteKey()`, then `coordinator.keyDidChange()`.
   - **Review Shared Key…** when `coordinator.pendingPayload != nil` (presents `ConfirmSharedKeyView`).
   - NavigationLinks for **Add Shared Key…** and **Share an Import Key…**.
3. Place the rows below **Verify Key** inside `importRecipeSection`.
4. `.onChange(of: coordinator.keyRevision) { loadAPIKey(); keyVerified = false }`.
5. Update the footer text.
6. Refresh the status when the view appears and when the key revision changes, because the store isn't observable.

#### Done When
- Adding a key through an image updates the Settings key field and shows "Shared by …" right away. Remove clears both. Typing a different key by hand makes "Shared by" disappear.

---

## Phase 3: Owner Generator

### Task 14: `ShareImportKeyViewModel`

**Complexity**: Medium
**Dependencies**: Tasks 1, 2, 3, 5, 6, 7

#### Files
- `Features/KeySharing/ViewModels/ShareImportKeyViewModel.swift` (new)
- `OpenCookbookTests/ShareImportKeyViewModelTests.swift` (new)

#### Steps
1. Properties as in the spec. `keyInput.didSet` resets `.ready` to `.editing` and clears `qrImage`.
2. `keyFormatError` and `canCreate` come from `APIKeyFormat`. Use the owner wording: "That doesn't look like a Claude API key…"
3. `createCode()`: if the normalized key equals `store.readKey()`, set `showOwnKeyConfirmation = true` and return. Otherwise call `verifyAndBuild()`.
4. `confirmShareOwnKey()` calls `verifyAndBuild()`.
5. `verifyAndBuild()`: `.verifying`, then the verifier, then `SharedKeyPayload(key:from:)`, then `QRCodeService.makeImage(from: payload.url.absoluteString)`, then `.ready`. Errors map through `ownerVerifyFailure`.
6. `copyLink()`: `UIPasteboard.general.setItems([[UTType.url.identifier: url]], options: [.localOnly: true, .expirationDate: .now + 120])`. Inject a pasteboard-writer closure so tests can check it.
7. `clear()` empties `keyInput`, the state, and `qrImage`.

#### Tests
- Gating on invalid format. Own-key match shows the confirmation with zero verifier calls, and confirming continues the flow. Success gives `.ready` with a non-nil image whose decoded payload matches. A verifier failure gives the mapped message. Editing after `.ready` resets. `clear()` empties everything. `copyLink` sends the URL with `.localOnly` and an expiry.

#### Done When
- All tests pass.

---

### Task 15: `ShareImportKeyView`

**Complexity**: Medium
**Dependencies**: Tasks 13, 14

#### Files
- `Features/KeySharing/Views/ShareImportKeyView.swift` (new), with subviews extracted to stay under 100 lines each
- `Features/Settings/Views/SettingsView.swift`: swap the placeholder destination for the real view

#### Steps
1. Sections: setup steps with the Console `Link`, the warning (a red or orange label), the key `SecureField` with a show/hide toggle (no `.password` content type), and "Your name" (`@AppStorage("shareKey.ownerName")`, 40 characters max).
2. The **Verify & Create Code** button.
3. Result section: the QR `Image` at 240 pt or more with `.interpolation(.none)` and an accessibility label; the "From" and masked-key text; the "share privately" note; `ShareLink` with the PNG image; **Copy Link** with the existing `ToastView`.
4. A `.confirmationDialog` for the own-key warning, with Cancel as the default.
5. `@Environment(\.scenePhase)`: anything other than `.active` sets `isCodeHidden = true`. Show a "Tap to show code" overlay.
6. `.onDisappear { vm.clear() }`.

#### Done When
- A manual check works: generate a code on the simulator, scan it from a device in Task 16 (or screenshot it and use the image path), and get the key saved on the other side. The app switcher shows the hidden overlay.

---

## Phase 4: Live Scanning and Links

### Task 16: `QRScannerView` and camera permission

**Complexity**: High
**Dependencies**: Task 12

#### Files
- `Features/KeySharing/Views/QRScannerView.swift` (new)
- `Features/KeySharing/ViewModels/AddSharedKeyViewModel.swift`: fill in `startScanning()`
- `Features/KeySharing/Views/AddSharedKeyView.swift`: show the **Scan QR Code** button and the scanner area
- `OpenCookbook.xcodeproj/project.pbxproj`: update `INFOPLIST_KEY_NSCameraUsageDescription` in both build configs

#### Steps
1. Wrap `DataScannerViewController` in `UIViewControllerRepresentable` with the spec's settings. The coordinator conforms to `DataScannerViewControllerDelegate`; `didAdd` sends the first barcode's `payloadStringValue` to `onScan`. Call `startScanning()` in `updateUIViewController` when not already scanning, and `stopScanning()` in `dismantleUIViewController`.
2. `startScanning()`:
   - `.notDetermined`: `await AVCaptureDevice.requestAccess(for: .video)`.
   - `.denied` or `.restricted`: `.cameraPermissionDenied`, shown with an **Open Settings** button that uses `openURL` with `UIApplication.openSettingsURLString`.
   - Authorized but `!DataScannerViewController.isAvailable`: `.cameraUnavailable`.
   - Otherwise set `isScanning = true`.
3. Show the scan button only when `canScanLive` is true.
4. Add unit tests for the permission branches by injecting an authorization provider into the view model.

#### Done When
- On a physical iPhone: scanning a generated code opens the confirmation; scanning a different QR code shows the hint and keeps scanning; denying camera access shows the Settings path. On Mac the scan button is hidden.

---

### Task 17: URL scheme, `onOpenURL` routing, and root sheet

**Complexity**: Medium
**Dependencies**: Tasks 8, 10, 13

#### Files
- `src/Info.plist`: add `CFBundleURLTypes`. Commit or discard the existing reordering on `fix/bug-hunt-2026-10` first.
- `App/OpenCookbookApp.swift`
- `OpenCookbookTests/SharedKeyCoordinatorTests.swift` (extend if routing logic changes)

#### Steps
1. Add `CFBundleURLTypes` with `CFBundleURLName = com.opencookbook.import-key` and `CFBundleURLSchemes = [opencookbook]` (from `SharedKeyPayload.scheme`). The scheme `opencookbook` was confirmed on 2026-11-30.
2. `onOpenURL`: `guard !sharedKeyCoordinator.handle(url) else { return }`, then the existing `handleIncomingURL(url)`.
3. The root `.sheet(item:)` binding only shows the sheet once a folder is chosen (see the spec).
4. A `linkError` alert.
5. Check the **Review Shared Key…** fallback from Task 13 while a pending payload is waiting.

#### Done When
- On a device, with links to the generated URL opened from the Camera app and Notes: a warm launch shows the sheet; a cold launch shows the sheet; a link during onboarding shows the sheet after a folder is picked; a link while the import sheet is open shows the **Review** row (record whether the sheet also appears after dismissal, for Open Question 3). Opening a `.recipemd` file still imports as before.

---

## Phase 5: Status, Polish, Release

### Task 18: Sharer-aware errors in import and Settings verify

**Complexity**: Low
**Dependencies**: Tasks 4, 6

#### Files
- `Features/Import/ViewModels/ImportRecipeViewModel.swift`
- `Features/Settings/Views/SettingsView.swift`: `verifyKey()`
- `OpenCookbookTests/ImportRecipeViewModelTests.swift` (extend)

#### Steps
1. In `callAPI`'s `APIError` catch: `state = .error(SharedKeyMessages.importFailure(error, status: keyStore.sharedKeyStatus()) ?? error.errorDescription ?? …)`.
2. Do the same mapping in Settings `verifyKey()`.

#### Tests
- A shared key with `.invalidAPIKey` gives the sharer message. A shared key with `.usageLimitReached` gives the sharer limit message. A key that isn't shared gives the existing messages.

#### Done When
- All tests pass.

---

### Task 19: Privacy, docs, and release notes

**Complexity**: Low
**Dependencies**: Task 17

#### Files
- `PRIVACY.md`
- `src/OpenCookbook/PrivacyInfo.xcprivacy` (related finding in the spec)
- `RELEASES.md`
- `README.md` (Features list)

#### Steps
1. `PRIVACY.md`: describe sharing a key. Nothing new is collected, the key stays on the device in the Keychain, and verification goes only to Anthropic.
2. `PrivacyInfo.xcprivacy`: add `NSPrivacyAccessedAPICategoryUserDefaults` with reason `CA92.1`.
3. `RELEASES.md`: add an entry under the next version.
4. `README.md`: add "Share recipe import with someone you trust using a QR code".

#### Done When
- The docs are updated and the privacy manifest passes validation (`plutil -lint`).

---

### Task 20: Security review and manual test matrix

**Complexity**: Medium
**Dependencies**: All previous tasks

#### Steps
1. Go through the spec's Security Checklist:
   - `grep -rn "sk-ant-" src/OpenCookbook`
   - `strings` on the Release `.app`
   - grep for `Logger`/`print` near payload, URL, or `from` uses
   - check that the pasteboard is written in only one place
   - check that no `UserDefaults` or file write ever includes the key or pending payload
2. Run the full unit suite. `FolderManagerTests/createDefaultLocalFolderIsIdempotent()` is known to be flaky; re-run it once if it fails.
3. Run the spec's manual test matrix on an iPhone, an iPad, and the Mac (Designed for iPad). The spend-limit row reuses the Task 0 workspace approach.
4. Run `/code-review` on the branch diff.

#### Done When
- Every checklist item and matrix cell is checked off or has a written note, and the PR is ready.

---

## Phase 6: Key List (added 2026-12-01)

The single-key design is replaced by a list of keys (spec Feature 7). Done in this PR so `opencookbook://` links never ship with "replace your key" behavior.

### Task 21: `ImportKeyEntry`, list-based `ImportKeyStore`, migration
**Complexity**: Medium. Store, fakes, and `ImportKeyStoreTests` rewritten: add/select/remove rules (AC-7.1–7.5), migration from the legacy item (AC-7.8), crash-order safety.

### Task 22: Move callers onto the list
**Complexity**: Medium. `ImportRecipeViewModel` (selected key, AC-7.9), `SharedKeyMessages` (takes `Source`), `ConfirmSharedKeyViewModel` (add, and "already added" updates the sharer and selects it), `ShareImportKeyViewModel` (AC-7.10), and their tests.

### Task 23: Settings **Claude Keys** and **Share Access** sections, **Add My Key** screen
**Complexity**: Medium. AC-7.6 and AC-7.7. Removes the API key field and **Verify Key** from Settings.

### Task 24: Docs and verification
**Complexity**: Low. Privacy policy wording, release notes, full unit suite, and add list cases to the manual matrix (migration from an existing install, switching keys, removing the selected key).

---

## Progress Checklist

- [x] T0 Record spend-limit error (2026-11-30: HTTP 400, "workspace API usage limits"; limit takes effect within about 1 minute)
- [x] T1 `APIKeyFormat` and `SharedKeyError`
- [x] T2 `SharedKeyPayload`
- [x] T3 `SharedKeyRecord` and `ImportKeyStore`
- [x] T4 Move key access onto `ImportKeyStore`
- [x] T5 `mapError`, `.usageLimitReached`, `KeyVerifier`
- [x] T6 `SharedKeyMessages`
- [x] T7 `QRCodeService`
- [x] T8 `SharedKeyCoordinator`
- [x] T9 `ConfirmSharedKeyViewModel`
- [x] T10 `ConfirmSharedKeyView`
- [x] T11 `AddSharedKeyViewModel`
- [x] T12 `AddSharedKeyView` (image)
- [x] T13 Settings rows and routing
- [x] T14 `ShareImportKeyViewModel`
- [x] T15 `ShareImportKeyView`
- [x] T16 `QRScannerView` and camera permission
- [x] T17 (code; device check pending) URL scheme, routing, root sheet
- [x] T18 Sharer-aware errors
- [x] T19 Privacy, docs, release notes
- [x] T20 Security review and manual matrix
  - [x] 2026-12-01 `grep sk-ant-` in source: only `APIKeyFormat.prefix` and a doc comment
  - [x] 2026-12-01 `strings` on Release `.app`: only the bare `sk-ant-` prefix; no full key-shaped strings
  - [x] 2026-12-01 Logging: only `SharedKeyCoordinator`'s two category-only lines; no URL, query, or `from`
  - [x] 2026-12-01 Pasteboard: key written only in `ShareImportKeyViewModel.writeToSystemPasteboard` (local only, 2-minute expiry)
  - [x] 2026-12-01 `UserDefaults`: only the record (SHA-256 fingerprint), the owner's name, and the provider; never the key or a pending payload
  - [x] 2026-12-01 Unit suite passes (iPhone 17 Pro / iOS 26.2; the iOS 27 runtime's files are missing on this Mac)
  - [x] 2026-12-01 Manual matrix on iPhone, iPad, Mac (includes T17's link checks, plus key list: upgrade from an install with a typed key, upgrade with a shared key, add a shared key alongside your own, switch keys, remove the selected key)
  - [x] 2026-12-01 `/code-review` on the branch diff. Fixed: a stale failed check overrode a newer key's check; HTTP 402 not mapped to `.usageLimitReached`; Cancel or swipe on an already-set-up or saved key skipped `finish()`; camera start failures were silent; a `keyRevision` change overwrote unsaved typing in Settings; a committed editor swap file.
    Left for now: the root sheet while another sheet is open (Open Question 3, check on device); view models rebuilt on parent refresh (one Keychain read each time)

- [x] 2026-12-01 Second `/code-review` (xhigh) on the full branch; all 13 findings addressed: an already-listed key no longer switches imports without a choice; legacy-key migration retries until it succeeds and trims the key; Add My Key resets after a cancelled check and keeps the running check's task; a Keychain read failure during import says so; own and shared keys never relabel each other; removing a key never reports a failed Keychain cleanup as a failure; unknown `opencookbook://` links get the link alert; only `entries()` reads the Keychain per key; the invalid-key message no longer points to a removed field; `ImportKeysSection` and `AddSharedKeyView` are under 100 lines; and `.sharedKeyHost()` shows links over open sheets.
- [x] 2026-12-01 Scope cut: QR delivery (scanner, image import, `opencookbook://` link, share-code screen, confirmation sheet and host) removed from PR #15 after a security review: the code carried the raw key, so anyone who saw or kept it had the key. PR #15 ships the key list and Add My Key. Sharing moves to iCloud ([spec](../specs/share-import-key-cloudkit.md)); the QR version is on `archive/share-import-key-qr`.
- [x] T21 `ImportKeyEntry`, list store, migration
- [x] T22 Move callers onto the list
- [x] T23 Settings sections and Add My Key
- [x] T24 Docs and verification (code and docs; list cases still to run in the manual matrix)

**Estimated total:** 7 Low, 11 Medium, 1 High, plus T0. That's about 25–35 focused hours, a bit above the PRD's 4–4.5 days because it includes the move to `ImportKeyStore` and the security pass.
