# Feature Specification: Share an Import Key by QR Code

**Status**: Draft. Delivery by QR code is superseded by [share-import-key-cloudkit.md](share-import-key-cloudkit.md) (2026-12-01). Feature 7 (key list) still applies and ships in 1.0.10; everything else here was removed from PR #15 and is kept on `archive/share-import-key-qr`.
**Priority**: P0 (Features 1, 2, 4, 5), P1 (Features 3, 6)
**PRD Reference**: [docs/features/share-import-key.md](../features/share-import-key.md), sections 5–7
**Author**: Claude Code
**Last Updated**: 2026-12-01

## Overview

A key owner turns a capped Claude API key into a QR code. The recipient adds that key to Open Cookbook by scanning the code in the app, by scanning it with the system Camera (which opens an `opencookbook://` link), or by choosing an image of the code. The recipient always confirms on a sheet before anything is saved, and the key is verified before it's stored. Once added, the shared key is stored exactly like a key typed into Settings (Keychain item `anthropic-api-key`). A small non-secret record lets the app say who shared it and show sharer-specific error messages.

There's no backend, nothing secret is compiled into the binary, and the only network call is the existing key verification request to `api.anthropic.com`.

## User Stories

1. **US-KS-1 (Owner):** As a key owner, I want to paste a capped workspace key and get a QR code, so that I can give import access without typing or texting a raw key.
2. **US-KS-2 (Recipient):** As a recipient, I want to scan the code inside Open Cookbook, so that the key goes straight into the app.
3. **US-KS-3 (Recipient):** As a recipient on iPhone, I want to scan the code with the Camera app and tap the banner, so that I don't have to find the scanner in Settings.
4. **US-KS-4 (Recipient on Mac):** As a recipient without a usable camera, I want to choose an image or screenshot of the code, so that I can add the key anyway.
5. **US-KS-5 (Recipient):** As a recipient, I want to see who shared a key and approve it before it's saved, so that a stray code or link can't change my settings.
6. **US-KS-6 (Recipient):** As a recipient, I want to see that my key is shared and get a clear message when it stops working, so that I know who to ask.

## Acceptance Criteria

### Payload (all features)
- [ ] AC-P1: `SharedKeyPayload(key:from:).url` produces `opencookbook://import-key?v=1&provider=claude&key=…&from=…`, with every query value percent-encoded using only RFC 3986 unreserved characters (`A–Z a–z 0–9 - . _ ~`).
- [ ] AC-P2: Parsing the generated URL or its string form gives back an equal payload (round trip), including `from` values with spaces, emoji, `&`, `=`, `+`, and `#`.
- [ ] AC-P3: Parsing rejects:
  - the wrong scheme or host (`.notAShareCode`)
  - a missing, duplicated, or non-integer `v`, `provider`, or `key` (`.malformed`)
  - `v` greater than 1 (`.unsupportedVersion`)
  - a `provider` other than `claude` (`.unsupportedProvider`)
  - a key that fails `APIKeyFormat` (`.invalidKeyFormat`)

  Unknown extra parameters are ignored.
- [ ] AC-P4: `from` is cleaned up: control, newline, and bidi-override characters (U+202A–U+202E, U+2066–U+2069) are removed, runs of whitespace are collapsed, the result is trimmed and cut to 40 characters, and an empty result becomes `nil`.
- [ ] AC-P5: `String(describing:)`, `debugDescription`, and `dump()` of a payload never include the key, only the masked form.

### Feature 1: Generate a share code (owner)
- [ ] AC-1.1: Settings → Import Recipe has a **Share an Import Key…** row that pushes `ShareImportKeyView`.
- [ ] AC-1.2: The screen shows the three Console setup steps (create a workspace, set a monthly spend limit, create a key) with a link to `https://platform.claude.com`, and a warning: "Never share your main key. Anyone with this code can use it until you disable it in the Console."
- [ ] AC-1.3: It has a secure key field with a show/hide toggle and an optional "Your name" field (40 characters max, remembered in `@AppStorage("shareKey.ownerName")`).
- [ ] AC-1.4: Leading and trailing whitespace is trimmed from the key. Keys that fail `APIKeyFormat` show an inline error, and the **Verify & Create Code** button is disabled until the format is valid.
- [ ] AC-1.5: If the entered key equals the key stored in the Keychain, a confirmation dialog appears ("This is the key this app uses. Share your main key anyway?"). **Cancel** is the default, and choosing it stops the flow.
- [ ] AC-1.6: **Verify & Create Code** calls the key verifier. On success it shows the QR code, at least 240 pt square, with interpolation off so edges stay sharp. On failure it shows a mapped message (see Error Messages) and no code.
- [ ] AC-1.7: Under the code it shows "From: {name}" (if set), the masked key, and "Share this privately, e.g. in person or a direct message."
- [ ] AC-1.8: **Share…** uses `ShareLink` to share the QR code as a PNG image. **Copy Link** puts the URL on the pasteboard with `.localOnly: true` (no Universal Clipboard) and a 2-minute expiry, then shows a toast.
- [ ] AC-1.9: When `scenePhase` leaves `.active`, the code is covered by a "Tap to show code" overlay. Tapping it shows the code again.
- [ ] AC-1.10: The key is never written to the Keychain, `UserDefaults`, or disk. The view model drops it in `onDisappear`, and editing the key field clears any code already generated.

### Feature 2: Scan in the app (recipient)
- [ ] AC-2.1: Settings → Import Recipe has an **Add Shared Key…** row that pushes `AddSharedKeyView`, which offers **Scan QR Code** and **Choose Image…**.
- [ ] AC-2.2: **Scan QR Code** is shown only when `!isiOSAppOnMac && DataScannerViewController.isSupported`. When it's hidden, **Choose Image…** is the primary action.
- [ ] AC-2.3: Camera permission:
  - `.notDetermined`: the app asks for access.
  - `.denied` or `.restricted`: the app explains why and offers **Open Settings** (`UIApplication.openSettingsURLString`).
  - `DataScannerViewController.isAvailable == false` after permission is granted: the app shows "The camera isn't available right now."
- [ ] AC-2.4: The scanner recognizes QR codes only. A code that doesn't parse shows the hint "This isn't an Open Cookbook key code" and scanning continues; the same rejected string isn't reported twice in a row.
- [ ] AC-2.5: The first valid payload stops scanning and presents `ConfirmSharedKeyView`.
- [ ] AC-2.6: `NSCameraUsageDescription` reads: "Open Cookbook uses the camera to photograph recipes for import and to scan shared import-key codes."

### Feature 3: System Camera link (recipient)
- [ ] AC-3.1: `CFBundleURLTypes` registers the scheme `opencookbook` (`CFBundleURLName` = `com.opencookbook.import-key`).
- [ ] AC-3.2: `OpenCookbookApp.onOpenURL` passes every URL to `SharedKeyCoordinator.handle(_:)` first. Only URLs it doesn't take go on to `handleIncomingURL` (recipe files), so file handling behaves exactly as before.
- [ ] AC-3.3: A valid link sets `coordinator.pendingPayload`. The confirmation sheet appears at the app root once a folder has been chosen; during onboarding it waits in memory and appears after onboarding finishes. The pending payload is **never** saved to disk.
- [ ] AC-3.4 (revised 2026-12-01): Every `opencookbook://` link goes to the coordinator; unknown routes show the "not a key code" alert instead of a file error. An invalid `opencookbook://import-key` link shows the alert "This link isn't a valid Open Cookbook key" (or the version or provider message) and changes nothing.
- [ ] AC-3.5: The confirmation sheet and link alert are shown by `.sharedKeyHost()`, attached to the app root and inside each sheet and full-screen cover. Only the newest host presents, so a link that arrives while the Import sheet or the recipe editor is open appears over it. While a payload is pending, Settings shows a **Review Shared Key…** row as a fallback for screens without a host (for example the camera or another key confirmation).
- [ ] AC-3.6: Logs record only `"received import-key link"` plus the parse result category. They never include the URL, the query, or `from`.

### Feature 4: Read from an image (recipient)
- [ ] AC-4.1: **Choose Image…** uses `PhotosPicker` (one image) on iOS and `fileImporter` (`[.image]`) when `isiOSAppOnMac`, matching `ImportRecipeView`. File URLs are read inside `withSecurityScopedAccess`.
- [ ] AC-4.2: Codes are found with `VNDetectBarcodesRequest` (symbologies `[.qr]`), run off the main actor.
- [ ] AC-4.3: The first payload string that parses as valid opens the confirmation sheet. If no QR code is found: "No Open Cookbook key code found in this image." If codes are found but none are valid: "This isn't an Open Cookbook key code." If the image can't be decoded: "Couldn't read this image."
- [ ] AC-4.4 (P2): On Mac, dropping an image onto `AddSharedKeyView` works the same way.

### Feature 5: Confirm and save (recipient)
- [ ] AC-5.1: The sheet shows:
  - the headline "{from} is sharing recipe import with you", or "Someone is sharing recipe import with you" when `from` is nil
  - the masked key
  - "Imports will be billed to the person who shared this key. They can turn it off at any time."
- [ ] AC-5.2: If a different key is already stored, the sheet warns "This will replace your current API key" and the button reads **Replace Key**; otherwise it reads **Add Key**.
- [ ] AC-5.3: If the stored key equals the payload's key, the sheet says "This key is already set up." The only action is **Done**, which updates the sharer record if `from` changed.
- [ ] AC-5.4: Confirming shows a progress indicator and calls the verifier.
  - On success: the key is saved, the shared-key record is written, `importProvider` is set to `"claude"`, `claudeModel` is left unchanged, `coordinator.keyDidChange()` is called, and the success state "Recipe import is ready" is shown with **Done**.
  - On failure: a mapped message is shown, **nothing is written**, and **Try Again** is offered.
- [ ] AC-5.4a: A shared key never restricts or overrides the model. The payload has no model field, and recipients pick any model in Settings, the same as with their own key. The owner controls cost only through the workspace spend limit. *(Decided 2026-11-29.)*
- [ ] AC-5.5: Closing the sheet during verification cancels the task, and a cancelled task never writes.
- [ ] AC-5.6: **Cancel** leaves all state unchanged.

> **Revised 2026-12-01:** Feature 7 replaces the single stored key. Where Features 5 and 6 say a shared key replaces the current key, or describe a lone "Shared by" status row and **Remove Shared Key**, Feature 7's list, selection, and per-key remove apply instead.

### Feature 6: Shared-key status and errors (recipient)
- [ ] AC-6.1: When `ImportKeyStore.sharedKeyStatus()` is `.shared(from:)`, the Import section shows "Shared by {from}" ("Using a shared key" when `from` is nil) and a destructive **Remove Shared Key** button. The button asks for confirmation, then deletes the Keychain item and the record.
- [ ] AC-6.2: Shared status is derived, not just a flag. It's `.shared` only while the SHA-256 fingerprint in the record matches the key currently in the Keychain. Any other way the key changes, such as typing in Settings or deleting it, makes the status `.notShared` without extra bookkeeping.
- [ ] AC-6.3: Any save through `ImportKeyStore.saveKey(_:)` (the manual Settings path) removes the record.
- [ ] AC-6.4: When an import fails and the status is `.shared`:
  - `APIError.invalidAPIKey` shows "The key shared by {from} no longer works. Ask them for a new code."
  - `APIError.usageLimitReached` shows "{from}'s shared key has reached its spending limit for now. Ask them to raise it, or try again later."

  When the status is `.notShared`, the existing messages are kept, and `usageLimitReached` shows its own generic message.
- [ ] AC-6.5: When the key changes (`coordinator.keyRevision`), `SettingsView` reloads its key field, so the field never shows a stale key after a shared key is added or removed.

### Feature 7: Key list (added 2026-12-01)

Open Cookbook keeps a list of Claude keys and uses the selected one for imports. This replaces the single `anthropic-api-key` item. A shared key no longer overwrites the person's own key.

- [ ] AC-7.1: The list can hold any number of the person's own keys and shared keys. The same key (same fingerprint) is never listed twice.
- [ ] AC-7.2: Exactly one key is selected, or none. Imports, `hasAPIKey`, and sharer-aware errors all use the selected key.
- [ ] AC-7.3: Adding a key (own or shared) verifies it first, then adds it and selects it.
- [ ] AC-7.4: Scanning a shared key that's already in the list shows "already in your list". If imports already use it, **Done** refreshes who shared it. Otherwise the person chooses **Use This Key** or **Keep Current Key** (Cancel also keeps the current key). A key never switches between being the person's own and being shared.
- [ ] AC-7.5: Removing the selected key selects the newest remaining **own** key, or none. A shared key is never selected automatically, so nobody's account is billed without the person choosing it. Imports never fall back to another key on failure.
- [ ] AC-7.6: Settings shows a **Claude Keys** section: one row per key (`My Key` or `Shared by {from}`, the masked key, and "Added {date}", with the time when two keys were added the same day), a checkmark on the selected key, tap to select, and swipe or context menu to remove (with a confirmation). Below the rows: **Add My Key…**, **Add Shared Key…**, and **Review Shared Key…** while a link is pending. **Share an Import Key…** moves to its own **Share Access** section. Keys are never shown unmasked in Settings.
- [ ] AC-7.7: **Add My Key…** opens a screen with a secure field. **Add Key** verifies the key with Anthropic before saving it and shows the existing error messages on failure.
- [ ] AC-7.8: Migration runs on reads of the list until it succeeds, including the read inside `add`. The legacy key is trimmed first, isn't added twice, and doesn't replace a selection the person already made. If the legacy `anthropic-api-key` item exists, it becomes a list entry (shared if the legacy `sharedKeyRecord` fingerprint matches, otherwise own) and is selected. Then the legacy item and record are deleted. Running it again does nothing.
- [ ] AC-7.9: With keys in the list but none selected, Import says "Choose a key in Settings." With no keys, it keeps today's "Add your key in Settings" message.
- [ ] AC-7.10: The owner's "you're sharing the key this app uses" warning appears when the key typed into Share an Import Key matches any key in the list.

#### Storage

```swift
struct ImportKeyEntry: Codable, Identifiable, Equatable, Sendable {
    enum Source: Codable, Equatable, Sendable { case own, shared(from: String?) }
    let id: UUID
    var source: Source
    let fingerprint: String      // SHA-256 hex, as before
    let maskedKey: String        // "sk-ant-…abcd", for display without a Keychain read
    let addedAt: Date
}
```

- **Keychain:** one item per entry, account `import-key.<uuid>`, in the existing `com.opencookbook.api-keys` service.
- **UserDefaults:** `importKeys`, one JSON value (`ImportKeyList`) holding the entries and the selected ID, so the two can't get out of step. It holds no secret; `maskedKey` keeps only the last four characters.
- **Add:** write the Keychain item first, then the list. If the app stops between the two, an unlisted Keychain item can be left behind. It's never read.
- **Remove:** update the list first, then delete the Keychain item. A failed delete leaves an unlisted item, never a listed entry without a key.
- **Read:** an entry whose Keychain item is definitely missing is dropped from the list. A Keychain read error keeps the entry, because losing it would lose the key.
- **Testing:** `ImportKeyStore` takes a `SecretStorage` (Keychain in the app) and a `DataDefaults` (UserDefaults in the app). Tests and previews use in-memory versions of both, so they run the real list rules instead of a fake.

`ImportKeyStoring` becomes `entries()`, `selectedEntry()`, `readSelectedKey()`, `entry(matching:)`, `add(_:source:) -> ImportKeyEntry`, `select(id:)`, and `remove(id:)`. `SharedKeyStatus` is replaced by `ImportKeyEntry.Source`.

## Technical Design

### Architecture

```
                      ┌─────────────────────── OpenCookbookApp ───────────────────────┐
 opencookbook://  ──▶ │ onOpenURL ─▶ SharedKeyCoordinator.handle(url) ──(false)──▶ handleIncomingURL (files, unchanged)
 import-key link      │                     │ (true)                                   │
                      │                     ▼                                          │
                      │   pendingPayload ─▶ root .sheet(item:) ─▶ ConfirmSharedKeyView │
                      └───────────────────────────────────────────────────────────────┘

 Settings ▸ Import Recipe (SharedKeySettingsRows)
   ├─ Share an Import Key… ─▶ ShareImportKeyView ── ShareImportKeyViewModel
   │                              uses APIKeyFormat, KeyVerifier, QRCodeService.makeImage
   ├─ Add Shared Key…      ─▶ AddSharedKeyView ──── AddSharedKeyViewModel
   │                              ├─ QRScannerView (DataScannerViewController)
   │                              └─ PhotosPicker / fileImporter ─▶ QRCodeService.decodePayloads
   │                                         └──▶ ConfirmSharedKeyView ── ConfirmSharedKeyViewModel
   ├─ Review Shared Key…  (only while coordinator.pendingPayload != nil)
   └─ Shared by {from} / Remove Shared Key  (status from ImportKeyStore)

 ConfirmSharedKeyViewModel ─▶ KeyVerifier ─▶ AnthropicAPIService.verifyAPIKey
                           ─▶ ImportKeyStore.saveSharedKey(_:from:) ─▶ KeychainService + UserDefaults record
 ImportRecipeViewModel     ─▶ ImportKeyStore (read key, status) ─▶ SharedKeyMessages for errors
```

**Design principles**
- **One payload type.** Every entry point turns its input (a URL, a scanned string, or text decoded from an image) into a `SharedKeyPayload` through the same parser and ends at the same confirmation sheet.
- **One key store.** `ImportKeyStore` becomes the only code that touches the `anthropic-api-key` Keychain item. The four call sites that use the string literal today (`SettingsView`, `ImportRecipeViewModel` ×2, and the `hasAPIKey` check) are moved onto it.
- **Injectable side effects.** Every view model takes an `ImportKeyStoring` and a `KeyVerifier`, so unit tests use fakes instead of the Keychain or the network.
- **Main-actor UI, off-main image work.** View models are `@MainActor @Observable`. Vision decoding runs in `Task.detached`.

### File Layout

The project uses file-system-synchronized groups, so new files are picked up without editing `project.pbxproj`.

```
src/OpenCookbook/Features/KeySharing/
├── Models/
│   ├── SharedKeyPayload.swift        // payload value type: encode/parse/mask/redaction
│   ├── SharedKeyError.swift          // typed errors + user-facing messages
│   ├── APIKeyFormat.swift            // format validation + masking
│   └── SharedKeyRecord.swift         // non-secret record + SharedKeyStatus
├── Services/
│   ├── SharedKeyCoordinator.swift    // URL routing, pending payload, key revision
│   ├── QRCodeService.swift           // CIQRCodeGenerator + VNDetectBarcodesRequest
│   └── SharedKeyMessages.swift       // APIError → sharer-aware text
├── ViewModels/
│   ├── ShareImportKeyViewModel.swift
│   ├── AddSharedKeyViewModel.swift
│   └── ConfirmSharedKeyViewModel.swift
└── Views/
    ├── ShareImportKeyView.swift
    ├── AddSharedKeyView.swift
    ├── ConfirmSharedKeyView.swift
    ├── QRScannerView.swift           // UIViewControllerRepresentable (no SwiftUI equivalent)
    └── SharedKeySettingsRows.swift   // rows embedded in SettingsView's Import section

src/OpenCookbook/Core/Services/
└── ImportKeyStore.swift              // Keychain item + shared-key record

Modified:
  App/OpenCookbookApp.swift                     // coordinator, URL routing, root sheet
  Core/Services/AnthropicAPIService.swift       // .usageLimitReached, testable status mapping
  Features/Settings/Views/SettingsView.swift    // SharedKeySettingsRows, route destinations, reload on revision
  Features/Import/ViewModels/ImportRecipeViewModel.swift  // ImportKeyStore + SharedKeyMessages
  Info.plist                                    // CFBundleURLTypes
  OpenCookbook.xcodeproj/project.pbxproj        // INFOPLIST_KEY_NSCameraUsageDescription (both configs)
  PRIVACY.md
```

New UI is kept in `SharedKeySettingsRows`, so the new rows don't add to `SettingsView`, which is already over 300 lines.

### Data Models

```swift
// APIKeyFormat.swift
enum APIKeyFormat {
    static let prefix = "sk-ant-"
    static let lengthRange = 20...512

    /// Trims surrounding whitespace; returns nil unless the result has the prefix,
    /// contains no whitespace, and is within `lengthRange`. Deliberately loose —
    /// `KeyVerifier` is the real check.
    static func normalized(_ raw: String) -> String?

    /// "sk-ant-…abcd"; "••••" for anything shorter than 12 characters.
    static func masked(_ key: String) -> String
}
```

```swift
// SharedKeyPayload.swift
struct SharedKeyPayload: Sendable, Identifiable {
    enum Provider: String, Sendable { case claude }

    static let scheme = "opencookbook"
    static let host = "import-key"
    static let currentVersion = 1
    static let maxFromLength = 40

    /// Fresh per received code so `.sheet(item:)` re-presents for a new scan. Excluded from ==.
    let id = UUID()
    let version: Int
    let provider: Provider
    let key: String
    let from: String?

    /// Owner side. Normalizes the key and sanitizes `from`.
    init(key: String, from: String?) throws(SharedKeyError)
    /// Recipient side.
    init(url: URL) throws(SharedKeyError)
    /// Scanned/decoded text; must be the URL form.
    init(string: String) throws(SharedKeyError)

    /// Cheap check used for routing: scheme == "opencookbook" (case-insensitive) && host == "import-key".
    static func isShareKeyURL(_ url: URL) -> Bool

    var url: URL               // built from percentEncodedQuery with the unreserved set
    var maskedKey: String { APIKeyFormat.masked(key) }

    static func sanitizeFrom(_ raw: String?) -> String?
}

extension SharedKeyPayload: Equatable {          // compares version, provider, key, from
    static func == (lhs: Self, rhs: Self) -> Bool
}
extension SharedKeyPayload: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    // All three render "SharedKeyPayload(v1, claude, sk-ant-…abcd, from: …)"
}
```

**Encoding notes**
- Query values are encoded by hand (`addingPercentEncoding(withAllowedCharacters: .urlUnreserved)`), because `URLComponents.queryItems` leaves `+`, `&` in names, and some other characters unescaped in ways that other decoders read differently.
- Parsing uses `URLComponents(url:resolvingAgainstBaseURL: false)?.queryItems`, which percent-decodes values and treats `+` as a literal character. That matches the encoder.
- A value that appears more than once (`key`, `v`, `provider`) is `.malformed`, so an ambiguous payload is never read as a valid one.

```swift
// SharedKeyRecord.swift
struct SharedKeyRecord: Codable, Equatable, Sendable {
    let from: String?
    let keyFingerprint: String   // lowercase hex SHA-256 of the key (CryptoKit)
    let addedAt: Date
}

enum SharedKeyStatus: Equatable, Sendable {
    case notShared
    case shared(from: String?)
}
```

```swift
// SharedKeyError.swift
enum SharedKeyError: LocalizedError, Equatable {
    case notAShareCode
    case malformed
    case unsupportedVersion(Int)
    case unsupportedProvider(String)
    case invalidKeyFormat
    case noCodeInImage
    case imageUnreadable
    case cameraUnavailable
    case cameraPermissionDenied

    var errorDescription: String? { /* see Error Messages */ }
}
```

### Services

```swift
// ImportKeyStore.swift
@MainActor
protocol ImportKeyStoring {
    func readKey() throws(KeychainService.KeychainError) -> String?
    /// Manual key: removes any shared-key record.
    func saveKey(_ key: String) throws(KeychainService.KeychainError)
    /// Shared key: the store computes the fingerprint, so callers can't record a mismatched one.
    func saveSharedKey(_ key: String, from: String?) throws(KeychainService.KeychainError)
    func deleteKey() throws(KeychainService.KeychainError)   // also removes the record
    func sharedKeyStatus() -> SharedKeyStatus                 // fingerprint must match current key
}

@MainActor
struct ImportKeyStore: ImportKeyStoring {
    static let keychainAccount = "anthropic-api-key"          // unchanged item name: no migration
    static let recordDefaultsKey = "sharedKeyRecord"          // JSON-encoded SharedKeyRecord
    let defaults: UserDefaults                                // default .standard; tests use a suite

    static func fingerprint(of key: String) -> String         // SHA256 hex
}
```

Writes happen in this order: Keychain first, then the record. If the Keychain write fails, nothing else is written. If the app dies between the two writes, the fingerprint check means a stale or missing record can only make the status read `.notShared`, never wrongly `.shared`.

```swift
// Key verification seam
typealias KeyVerifier = @MainActor (String) async throws(AnthropicAPIService.APIError) -> Void

enum KeyVerifiers {
    static let anthropic: KeyVerifier = { key in
        _ = try await AnthropicAPIService().verifyAPIKey(key)   // existing 1-token Haiku call
    }
}
```

```swift
// SharedKeyCoordinator.swift — injected via .environment from OpenCookbookApp
@MainActor @Observable
final class SharedKeyCoordinator {
    var pendingPayload: SharedKeyPayload?      // memory only
    var linkError: SharedKeyError?
    private(set) var keyRevision = 0

    /// Returns true if the URL was an import-key link (valid or not) and has been consumed.
    func handle(_ url: URL) -> Bool
    func keyDidChange()                        // keyRevision += 1
}
```

Root presentation in `OpenCookbookApp`. Attaching the sheet to the `Group` that switches between onboarding and `MainTabView` gives the "wait until onboarding is done" behavior for free:

```swift
.sheet(item: Binding(
    get: { folderManager.selectedFolderURL != nil ? sharedKeyCoordinator.pendingPayload : nil },
    set: { sharedKeyCoordinator.pendingPayload = $0 }
)) { payload in
    ConfirmSharedKeyView(payload: payload)
}
.alert("Shared Key", isPresented: /* linkError != nil */) { … }
.onOpenURL { url in
    guard !sharedKeyCoordinator.handle(url) else { return }
    handleIncomingURL(url)
}
```

```swift
// QRCodeService.swift
enum QRCodeService {
    /// CIFilter.qrCodeGenerator(), correctionLevel "M", scaled with an integer
    /// CGAffineTransform, rendered through CIContext. Returns nil on failure.
    static func makeImage(from string: String, scale: CGFloat = 10) -> UIImage?

    /// Runs VNDetectBarcodesRequest(.qr) in Task.detached(priority: .userInitiated), falling
    /// back to CIDetector(CIDetectorTypeQRCode) when Vision can't run (the Simulator fails
    /// with "Could not create inference context"). Returns payload strings in detection order.
    /// Throws .imageUnreadable if the data isn't a decodable image, .noCodeInImage if no QR was found.
    static func decodePayloads(in imageData: Data) async throws(SharedKeyError) -> [String]
}
```

`Task.detached` is used on purpose. Under Swift 6.2's `nonisolated(nonsending)` defaults, a plain `nonisolated async` function might stay on the caller's actor and run Vision on the main thread.

```swift
// SharedKeyMessages.swift
enum SharedKeyMessages {
    /// Sharer-aware text for import/verify failures; nil means "use error.errorDescription".
    static func importFailure(_ error: AnthropicAPIService.APIError, status: SharedKeyStatus) -> String?
    static func confirmFailure(_ error: AnthropicAPIService.APIError, from: String?) -> String
    static func ownerVerifyFailure(_ error: AnthropicAPIService.APIError) -> String
}
```

### `AnthropicAPIService` changes
- Add `case usageLimitReached(message: String)` to `APIError`, update `==`, and add the description "Your Anthropic account has reached its usage or credit limit. Check your plan in the Claude Console."
- Move the status mapping out of `sendRequest` into a function tests can call:
  ```swift
  static func mapError(statusCode: Int, message: String) -> APIError
  // 401 → .invalidAPIKey
  // 429 → .rateLimited
  // 400 where message (lowercased) contains "usage limits" (confirmed in Phase 0: "You have reached
  //      your specified workspace API usage limits…") or "credit balance" (unverified)
  //      → .usageLimitReached
  // else → .invalidResponse
  ```
  The "usage limits" substring was confirmed against a real capped workspace (Open Question 1). Tests should use the exact message recorded there.

### View Models

```swift
@MainActor @Observable
final class ShareImportKeyViewModel {
    enum State: Equatable {
        case editing
        case verifying
        case ready(SharedKeyPayload)        // qrImage held separately (UIImage isn't Equatable)
        case failed(String)
    }

    var keyInput = ""     { didSet { if case .ready = state { state = .editing; qrImage = nil } } }
    var fromName = ""
    private(set) var state: State = .editing
    private(set) var qrImage: UIImage?
    var isCodeHidden = false             // set by scenePhase != .active
    var showOwnKeyConfirmation = false

    var keyFormatError: String?          // non-nil when keyInput is non-empty and fails APIKeyFormat
    var canCreate: Bool                  // valid format && state != .verifying

    init(store: any ImportKeyStoring = ImportKeyStore(), verifier: @escaping KeyVerifier = KeyVerifiers.anthropic)

    func createCode() async              // own-key check → (maybe) confirmation → verify → build
    func confirmShareOwnKey() async      // continues after the user accepts the dialog
    func copyLink()                      // UIPasteboard, .localOnly, 120 s expiry
    func clear()                         // onDisappear: wipe keyInput, payload, image
}
```

```swift
@MainActor @Observable
final class AddSharedKeyViewModel {
    let canScanLive: Bool                // !isiOSAppOnMac && DataScannerViewController.isSupported
    var isScanning = false
    var scanHint: String?
    var error: SharedKeyError?
    var isReadingImage = false
    var payloadToConfirm: SharedKeyPayload?   // drives .sheet(item:)

    func startScanning() async           // permission check (AVCaptureDevice) → isScanning = true
    func handleScanned(_ string: String) // parse; valid → stop + payloadToConfirm; invalid → hint (deduped)
    func handleImageData(_ data: Data) async
    func handleImageFile(_ url: URL) async   // security-scoped read → handleImageData
}
```

```swift
@MainActor @Observable
final class ConfirmSharedKeyViewModel {
    enum State: Equatable { case review, alreadyInstalled, verifying, saved, failed(String) }

    let payload: SharedKeyPayload
    let replacesExistingKey: Bool        // stored key exists and != payload.key
    private(set) var state: State

    var headline: String                 // "{from} is sharing…" / "Someone is sharing…"
    var confirmTitle: String             // "Replace Key" / "Add Key"

    init(payload: SharedKeyPayload,
         store: any ImportKeyStoring = ImportKeyStore(),
         verifier: @escaping KeyVerifier = KeyVerifiers.anthropic,
         defaults: UserDefaults = .standard,
         onKeyChanged: @escaping @MainActor () -> Void)

    func confirm() async                 // verify → if !Task.isCancelled: save, record, provider, onKeyChanged
    func finishAlreadyInstalled()        // refresh `from` in record if changed
}
```

The view keeps the `confirm()` task and cancels it in `onDisappear` (AC-5.5).

### Views

| View | Notes |
|------|-------|
| `SharedKeySettingsRows` | Inserted into `SettingsView.importRecipeSection` below **Verify Key**. Reads `SharedKeyCoordinator` and `ImportKeyStore` from the environment. Shows the status row with **Remove**, **Review Shared Key…** (while a payload is pending), `NavigationLink(value: SettingsRoute.addSharedKey)`, and `NavigationLink(value: SettingsRoute.shareImportKey)`. |
| `SettingsView` | Adds `enum SettingsRoute: Hashable { case addSharedKey, shareImportKey }` and `.navigationDestination(for: SettingsRoute.self)`, following the CLAUDE.md navigation pattern. Adds `.onChange(of: coordinator.keyRevision) { loadAPIKey() }`. `loadAPIKey` sets `apiKey = ""` when no key is stored (today it leaves a stale value). `saveAPIKey` goes through `store.saveKey(_:)`. Footer text adds: "Got a code from someone? Use Add Shared Key." |
| `ShareImportKeyView` | Form with a setup steps section, the warning, inputs, the button, and a result section with the QR image (`.interpolation(.none)`, `.accessibilityLabel("QR code for sharing your import key")`), `ShareLink(item: Image(uiImage:), preview: SharePreview("Open Cookbook import key", image:))`, and **Copy Link**. Uses a `.confirmationDialog` for the own-key warning, a `scenePhase` observer that sets `isCodeHidden`, and `.onDisappear { viewModel.clear() }`. The key field doesn't use `.textContentType(.password)`, so iOS won't offer to save the shared key to Passwords. |
| `AddSharedKeyView` | Two large buttons (Scan / Choose Image), an inline scanner area when scanning, hint and error text, `PhotosPicker` or `.fileImporter` by platform, and `.sheet(item: $vm.payloadToConfirm)`. Calls `dismiss()` after a successful confirmation. |
| `QRScannerView` | Wraps `DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], qualityLevel: .balanced, recognizesMultipleItems: false, isHighFrameRateTrackingEnabled: false, isHighlightingEnabled: true)`. The coordinator conforms to `DataScannerViewControllerDelegate`; `didAdd` sends `payloadStringValue` to `onScan`. Calls `startScanning()` once it appears and `stopScanning()` on dismantle. UIKit is justified because SwiftUI has no scanner. |
| `ConfirmSharedKeyView` | Headline, masked key, billing note, replace warning, and a primary button that switches between progress, success (**Done**), and failure (**Try Again**). `.interactiveDismissDisabled()` while verifying. |

### Error Messages

| Condition | Text |
|-----------|------|
| `.notAShareCode` | This isn't an Open Cookbook key code. |
| `.malformed` | This link isn't a valid Open Cookbook key. |
| `.unsupportedVersion` | This code was made by a newer version of Open Cookbook. Update the app and try again. |
| `.unsupportedProvider(p)` | This code is for an import service this version doesn't support. |
| `.invalidKeyFormat` (owner input) | That doesn't look like a Claude API key. Keys start with "sk-ant-". |
| `.invalidKeyFormat` (scanned) | This code contains an invalid key. Ask for a new code. |
| `.noCodeInImage` | No Open Cookbook key code found in this image. |
| `.imageUnreadable` | Couldn't read this image. |
| `.cameraPermissionDenied` | Open Cookbook needs camera access to scan codes. You can turn it on in Settings. |
| `.cameraUnavailable` | The camera isn't available right now. |
| Confirm: `.invalidAPIKey` | This key isn't valid anymore. Ask {from} for a new code. |
| Confirm: `.usageLimitReached` | This key has reached its spending limit. Ask {from} to raise it. |
| Confirm: `.networkError` | Couldn't reach Claude to check the key. Check your connection and try again. |
| Owner verify: `.invalidAPIKey` | Claude rejected this key. Make sure you copied the whole key from the Console. |
| Owner verify: `.usageLimitReached` | This key's workspace has already hit its spend limit. Raise it before sharing. |
| Import, shared: `.invalidAPIKey` | The key shared by {from} no longer works. Ask them for a new code. |
| Import, shared: `.usageLimitReached` | {from}'s shared key has reached its spending limit for now. Ask them to raise it, or try again later. |

`{from}` falls back to "the person who shared it" (or "them" inside "Ask them…").

### Security Checklist (code review gate)
- [ ] `grep -rn "sk-ant-" src/OpenCookbook` matches only `APIKeyFormat.prefix` and comments.
- [ ] Running `strings` on the built `.app` finds no key material.
- [ ] No `Logger` interpolation of `SharedKeyPayload.key`, `url`, query strings, or `from`. Payload descriptions are redacted (AC-P5).
- [ ] The owner's shared key never reaches `KeychainService`, `UserDefaults`, or the file system.
- [ ] No pending payload is ever saved to disk.
- [ ] Every path to `saveSharedKey(_:from:)` goes through `ConfirmSharedKeyViewModel.confirm()`, after the user confirms and verification succeeds.
- [ ] The pasteboard is written only by **Copy Link**, with `.localOnly` and an expiry.
- [ ] Recipe-file URL handling is unchanged for non-`opencookbook` URLs. Covered by tests.

## Dependencies

| Dependency | Use | Availability |
|------------|-----|--------------|
| VisionKit `DataScannerViewController` | Live QR scanning | iOS 16+, A12+; checked at runtime |
| Vision `VNDetectBarcodesRequest` | QR codes from images | iOS 11+ |
| Core Image `CIFilter.qrCodeGenerator()` | QR generation | iOS 13+ |
| CryptoKit `SHA256` | Key fingerprint | iOS 13+ |
| AVFoundation `AVCaptureDevice` | Camera permission state | Existing |
| PhotosUI `PhotosPicker`, `fileImporter`, `ShareLink` | Image input and sharing | iOS 16+ |
| `AnthropicAPIService.verifyAPIKey` | Verification | Existing |
| `KeychainService` | Storage | Existing; item name unchanged |

No new packages. Deployment target stays iOS 17.6.

## Testing Strategy

Swift Testing (`@Test`, `#expect`), flat in `src/OpenCookbookTests/`.

| File | Covers |
|------|--------|
| `SharedKeyPayloadTests.swift` | Round trip (AC-P1/P2) with a parameterized `from` (spaces, emoji, `&=+#%`, 41+ characters, bidi and control characters, whitespace only); every rejection case in AC-P3; duplicate params; unknown params ignored; uppercase scheme accepted; `isShareKeyURL` against file URLs and other schemes; redacted `description`, `debugDescription`, and `dump()` (AC-P5) |
| `APIKeyFormatTests.swift` | Trimming, prefix, internal whitespace, length bounds, masking of short and normal keys |
| `ImportKeyStoreTests.swift` | Uses a private `UserDefaults(suiteName:)` and a unique Keychain account. Covers save with a record → `.shared`; manual save → `.notShared` and record removed; key changed underneath → `.notShared` (fingerprint); delete removes both |
| `QRCodeServiceTests.swift` | `makeImage` → PNG data → `decodePayloads` gives back the exact URL string; empty or garbage data → `.imageUnreadable`; a plain white image → `.noCodeInImage` |
| `SharedKeyCoordinatorTests.swift` | Valid link → consumed and pending set; invalid import-key link → consumed and `linkError` set; file URL → not consumed and nothing changed; a second link replaces the pending one; `keyDidChange` increments the revision |
| `ConfirmSharedKeyViewModelTests.swift` | Fake store and verifier. Covers new vs. replace vs. already installed; success writes the key, record, and provider and calls `onKeyChanged`; verifier failure writes nothing and maps the message; cancellation during verification writes nothing; the model setting is untouched |
| `ShareImportKeyViewModelTests.swift` | Format gating; own-key match → confirmation, cancel → no verify call; verify success → `.ready` with an image; verify failure messages; editing the key after `.ready` → `.editing` and the image cleared; `clear()` empties everything |
| `AddSharedKeyViewModelTests.swift` | `handleScanned` valid, invalid, and deduped hints; image data with a valid code → `payloadToConfirm`; an image with a non-Open Cookbook QR → `.notAShareCode` |
| `SharedKeyMessagesTests.swift` | Every row of the Error Messages table, with and without `from` |
| `AnthropicAPIServiceTests.swift` (extend) | `mapError` for 401, 429, 400 with each limit substring, 400 otherwise, 500 |
| `ImportRecipeViewModelTests.swift` (extend) | With a fake store: shared status plus `.invalidAPIKey` gives the sharer message; not shared gives the existing message |

**Manual test matrix** (no UI tests, per CLAUDE.md scaffolding rules):

| Scenario | iPhone (device) | iPad | Mac (Designed for iPad) |
|----------|:---:|:---:|:---:|
| Owner generates code, Share and Copy Link | ✓ | ✓ | ✓ |
| Code hidden in app switcher | ✓ | ✓ | – |
| In-app scan (allow / deny / revoked in Settings) | ✓ | ✓ | hidden |
| System Camera → link → confirm (cold launch and warm) | ✓ | ✓ | – |
| Link during onboarding → sheet after folder chosen | ✓ | | |
| Link while the import sheet is open → **Review Shared Key…** fallback | ✓ | | |
| Image from Photos / Files / drag-and-drop (on device this exercises Vision; unit tests on the Simulator only reach the Core Image fallback) | ✓ | ✓ | ✓ |
| Revoked key → import error names sharer | ✓ | | ✓ |
| Workspace spend limit hit → limit message | ✓ | | |

## Implementation Phases

Phase 0 is a quick check; the rest match the PRD timeline.

0. **Check the API error.** Create a test workspace with a $0.01 limit, use it up, and record the HTTP status and error body. Pin the `mapError` substrings to what comes back.
1. **Foundation.** `APIKeyFormat`, `SharedKeyPayload`, `SharedKeyError`, `SharedKeyRecord`, `ImportKeyStore` (moving the existing call sites onto it), `AnthropicAPIService.mapError` and `.usageLimitReached`, with tests.
2. **Recipient core.** `QRCodeService.decodePayloads`, `ConfirmSharedKeyViewModel` and view, `AddSharedKeyViewModel` and view with image input, `SharedKeySettingsRows`, and Settings routing, with tests.
3. **Owner generator.** `QRCodeService.makeImage`, `ShareImportKeyViewModel` and view (ShareLink, Copy Link, own-key guard, hiding the code), with tests.
4. **Live scanning and links.** `QRScannerView` with permission handling; `SharedKeyCoordinator`, `CFBundleURLTypes`, `onOpenURL` routing, root sheet, and the **Review** fallback; camera usage string, with tests.
5. **Status and polish.** Shared status and remove, `SharedKeyMessages` in `ImportRecipeViewModel` and Settings verify, `PRIVACY.md`, accessibility pass, manual matrix, `RELEASES.md`.

## Open Questions

1. ~~**Spend-limit error shape.**~~ **Resolved 2026-11-30 (Phase 0):** a workspace over its spend limit returns:
   - **HTTP 400**, header `x-should-retry: false`
   - body `{"type":"error","error":{"type":"invalid_request_error","message":"You have reached your specified workspace API usage limits. You will regain access on 2026-12-01 at 00:00 UTC."}}` (request `req_011ChZeCaYuXFtiYG7ShfVsa`)

   Also observed: **the limit takes effect after a delay.** 21 back-to-back requests (about $3.15 estimated) all succeeded within 14 seconds while the Console already showed the workspace as over its limit. Requests were refused again within about 1 minute (the owner's observation; a probe about 90 seconds later confirmed the refusal). The overshoot is roughly however much a key can spend in a minute. The "credit balance too low" response wasn't tested.
2. ~~**Scheme name.**~~ **Resolved 2026-11-30:** the scheme is `opencookbook`.
3. **Root sheet while another sheet is open.** SwiftUI won't present a second sheet from the root while, for example, the import sheet is up. The **Review Shared Key…** row (AC-3.5) is the fallback. Testing will show whether SwiftUI presents the sheet once the other one closes.

## Risks

| Risk | Mitigation |
|------|-----------|
| A plain key in the QR code can be photographed or forwarded | The workspace spend limit and Console revocation; "share privately" text; the code is hidden in the background (accepted in the PRD) |
| Another app claims the `opencookbook://` scheme and receives Camera links | The in-app scanner and image import are unaffected; universal links later if a domain is hosted (accepted in the PRD) |
| A malicious link swaps someone's key for an attacker-controlled one | A confirmation sheet with the sharer name, masked key, and replace warning is required; nothing is ever saved silently |
| Swift `String` can't be securely wiped from memory | The key's lifetime is limited to the screen. This is an acceptable leftover risk for a key that is already capped and revocable. |
| A recipient picks a costlier model (e.g. Opus) | Accepted by design (AC-5.4a). The workspace spend limit caps the owner's total cost. |
| Heuristic spend-limit detection gets it wrong | It falls back to the existing `invalidResponse` message, so it's never worse than today. Phase 0 checks the real error. |

## Related Findings (not part of this feature)

- `PrivacyInfo.xcprivacy` has an empty `NSPrivacyAccessedAPITypes`, but the app uses `UserDefaults` / `@AppStorage`, a required-reason API that needs `NSPrivacyAccessedAPICategoryUserDefaults` with reason `CA92.1`. This feature adds more `UserDefaults` use, so fix it alongside or before it.
- `src/Info.plist` has an uncommitted key reordering on `fix/bug-hunt-2026-10`. Commit or discard it before adding `CFBundleURLTypes`, to keep the diff clean.
