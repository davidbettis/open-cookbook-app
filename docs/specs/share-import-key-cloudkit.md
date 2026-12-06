# Feature Specification: Share an Import Key with iCloud

**Status**: Draft
**Priority**: P0
**Supersedes**: the delivery parts of [share-import-key.md](share-import-key.md) (QR codes, scanning, the `opencookbook://` link). Its Feature 7 (key list) and the confirmation screen are kept.
**PRD Reference**: [docs/features/share-import-key.md](../features/share-import-key.md); target users and goals are unchanged. Delivery changes are recorded under "Why change" below.
**Author**: Claude Code
**Last Updated**: 2026-12-01

## Overview

A key owner shares a capped Claude API key with one specific person through **CloudKit sharing**. The owner's app saves the key, end-to-end encrypted, as a record in the owner's own private iCloud database. It then shares that record with one invited person using Apple's standard share sheet, usually as an iMessage. The recipient taps the link, Open Cookbook opens, they confirm, and the key is added to their key list. Afterwards the record is removed.

There's still no server of ours. Apple's iCloud stores the record, and both people's own iCloud accounts take part. The key never appears in an image, a URL, or a message body.

### Why change (2026-12-01)

The QR code held the raw key, so anyone who saw or kept a copy of the code had the key. That includes a photo of the screen, a screenshot in someone's Photos or iCloud, or a forwarded message. A custom URL scheme can also be claimed by another app. Hiding the key with a secret built into the app wouldn't help, because the secret can be extracted from the binary. A CloudKit share fixes both problems:

| | QR code (old) | CloudKit share (new) |
|---|---|---|
| Intercepted code or link | Gives away the key | Useless: only the invited Apple Account can open it |
| Another app claims the link | Possible (custom scheme) | Not possible (Apple routes the share to the app that owns the container) |
| What the recipient does | Open the Camera or the app, scan, confirm | Tap the link in Messages, confirm |
| Works remotely | Only by sending a picture of the key | Yes, it's designed for this |
| Owner can cancel before pickup | No | Yes |

### Kept from the QR design
- **Key list (Feature 7):** `ImportKeyStore`, `ImportKeyEntry`, the Claude Keys section, Add My Key, and migration.
- **`ConfirmSharedKeyView`** and its view model, with a new loading step.
- **`.sharedKeyHost()`,** so the confirmation appears over any open sheet.
- **`SharedKeyCoordinator`,** now holding an incoming share instead of a parsed URL.
- **Errors and verification:** `SharedKeyMessages`, `KeyVerifier`, `APIKeyFormat`, and the `AnthropicAPIService` changes (`.usageLimitReached`, `mapError`).

### Removed
- `QRCodeService`, `QRScannerView`, and `AddSharedKeyView` with its view model (camera, Photos, file import, drag and drop).
- The `opencookbook://` scheme (`CFBundleURLTypes`) and URL parsing in `SharedKeyPayload`.
- **Copy Link,** the "Tap to show code" overlay, and `ShareCodeSheet`.
- The camera usage string goes back to its original text, which mentions recipe photos only.

The QR version is unreleased: main is on 1.0.9, and 1.0.10 only exists on this branch. So there are no codes in the wild and no compatibility to keep.

## User Stories

1. **US-1 (Owner):** As a key owner, I want to send a key to a specific person from my phone's share sheet, so that only that person can receive it.
2. **US-2 (Owner):** As a key owner, I want the app to make me set up a separate key with a spending limit first, so that I never hand out my main key by mistake.
3. **US-3 (Owner):** As a key owner, I want to see who I've shared with and cancel invitations that haven't been opened, so that I stay in control.
4. **US-4 (Recipient, non-technical):** As a recipient, I want to tap a link in Messages and press one button, so that recipe import just works without my knowing what an API key is.
5. **US-5 (Recipient):** As a recipient, I want to see who is sharing with me and that they're paying, before anything is saved.
6. **US-6 (Recipient):** As a recipient, I want a clear message when the shared key stops working, telling me who to ask.

## Acceptance Criteria

### Feature A: Owner setup checklist
- [ ] AC-A.1 (revised 2026-12-05): Settings → Import Recipe has one **Claude Keys** row showing the key imports use. It opens `ClaudeKeysView`, with two sections: **Your Keys** (the key list, and an **Add Key…** menu with **Enter My Key…** and **Open an Invitation…**) and **Shared by You** (the invitations, and **Share a Key…**, which opens `ShareImportKeyView`).
- [ ] AC-A.2 (revised 2026-12-05): The screen starts with setup instructions as plain text, not toggles, since the app can't check them:

  In the Claude Console at platform.claude.com:
  1. "Create a workspace for this person."
  2. "Set a monthly spending limit on that workspace."
  3. "Create a new key in that workspace."

  The footer warns "Never share your main key."
- [ ] AC-A.3 (revised 2026-12-05): The fields are always enabled. **Check Key & Create Invitation** is enabled once there's a valid recipient and key and iCloud is available.
- [ ] AC-A.4 (revised 2026-12-02): There's no name field on either side. The recipient's email or phone (AC-B.5) identifies them, and the Shared With list switches to their Apple Account name once they accept. The recipient sees the owner's iCloud name (Phase 0).

### Feature B: Owner creates and sends the share
- [ ] AC-B.1: The key is trimmed and checked with `APIKeyFormat`, and the inline format error is unchanged.
- [ ] AC-B.2: If the key matches any key in the owner's own Claude Keys list, a confirmation dialog appears (unchanged from AC-7.10). **Cancel** is the default.
- [ ] AC-B.3: If the key's fingerprint matches an earlier share to a *different* person (see Feature D's log), the screen warns: "You already shared this key with {name}. Give each person their own workspace so you can turn them off separately." The owner can continue.
- [ ] AC-B.4: **Share…** first verifies the key with Anthropic. On failure, it shows the owner-verify messages and creates nothing.
- [ ] AC-B.5 (revised 2026-12-02): The owner enters the recipient's email address or phone number, the one they use with Apple. The app looks up that Apple Account (`CKFetchShareParticipantsOperation`), creates the record and share, and adds that person as the only participant, read-only, before anything is sent. Only then does it offer **Send Link…** (`ShareLink` with the share URL), so the owner can send it with any app: Messages, Mail, Gmail. The link works only for that Apple Account. The app doesn't use Apple's collaboration sheet (`CKShareTransferRepresentation`): sending through an app it doesn't recognize makes a link that the first person to open it claims, and its **Add Access** button closes the sheet without sending (Phase 0).
- [ ] AC-B.5a: If no Apple Account matches, the screen says "Couldn't find an Apple Account for that email address or phone number. Use the one they sign in to iCloud with." and creates nothing.
- [ ] AC-B.6: The owner's app never writes the key to its Keychain, `UserDefaults`, or disk. It exists only in the encrypted CloudKit record and in memory, and the view model drops it on disappear.
- [ ] AC-B.7: If iCloud isn't available (`accountStatus != .available`), **Share…** is replaced by "Sign in to iCloud in Settings to share a key." If the share can't be saved, the screen shows "Couldn't create the invitation. Check your connection and try again."

### Feature C: Recipient receives the share
- [ ] AC-C.1: `Info.plist` has `CKSharingSupported = YES`. A scene delegate, installed via `UIApplicationDelegateAdaptor`, implements `windowScene(_:userDidAcceptCloudKitShareWith:)` and passes the metadata to `SharedKeyCoordinator.receive(_:)`.
- [ ] AC-C.2: The coordinator ignores shares whose root record type isn't `SharedImportKey`. Otherwise it sets `pendingShare` in memory only. `.sharedKeyHost()` presents `ConfirmSharedKeyView`, waiting until onboarding is done, exactly as the old link did.
- [ ] AC-C.3: Before anything is accepted, the sheet shows:
  - the headline "{owner} is sharing recipe import with you"
  - the billing note "Imports will be billed to {owner}. They can turn it off at any time."
  - **Add Key** and **Cancel**

  `{owner}` comes from the share's iCloud owner identity (`metadata.ownerIdentity.nameComponents`, formatted). If that's missing, it uses the share title, then "Someone".
- [ ] AC-C.4: **Cancel** changes nothing and doesn't accept the share. The link keeps working until the owner cancels it or it expires.
- [ ] AC-C.5: **Add Key** runs these steps, showing progress:
  1. Accept the share (`CKAcceptSharesOperation`).
  2. Fetch the root record from the shared database.
  3. Read and validate the key with `APIKeyFormat`.
  4. If it's already in the list, go to the existing already-added states (AC-7.4).
  5. Otherwise verify the key with Anthropic, then `store.add(key, source: .shared(from: owner))`, set `importProvider = "claude"`, and call `keyDidChange()`.
  6. Show the success state.
- [ ] AC-C.6 (revised 2026-12-02): The recipient does **not** leave the share. Leaving sets their status back to *pending*, so the owner's app couldn't tell the key had been received (Phase 0). The share stays accepted until the owner's app deletes the record (AC-D.3), which ends access to the link for everyone.
- [ ] AC-C.7: If the record's `expiresAt` is in the past, the sheet shows "This invitation has expired. Ask {owner} to send a new one." and nothing is saved.
- [ ] AC-C.8: Errors:

  | Condition | Text |
  |---|---|
  | No iCloud account | Sign in to iCloud in Settings to receive this key. |
  | Not a participant, or the share was deleted | This invitation isn't available. It may have been canceled, or sent to a different Apple Account. Ask {owner} to send it again. |
  | Network | Couldn't reach iCloud. Check your connection and try again. |
  | Bad key, or a newer `version` | This invitation can't be used with this version of Open Cookbook. Update the app and try again. |

  Anthropic verification failures use the existing confirm messages.
- [ ] AC-C.9: Closing the sheet during **Add Key** cancels the task, and a cancelled task never writes to the key list (unchanged from AC-5.5). If the share was already accepted, it stays accepted, and the link can be opened again.

- [ ] AC-C.10 (added 2026-12-05): **Settings → Claude Keys → Add Key… → Open an Invitation…** lets a recipient paste the link, or a whole message containing it, when tapping it opened a web page instead of the app (Mac browsers, Phase 0). Only `icloud.com/share/` links are accepted; anything else shows "Paste the iCloud link from the invitation." The app looks up the invitation from the link (`CKFetchShareMetadataOperation`), refuses shares outside the `KeyShares` zone ("This link isn't an Open Cookbook invitation."), then shows the same confirmation sheet, and returns to Claude Keys when it closes. The message sent with the link tells recipients about this option.
### Feature D: Owner sees and cleans up shares
- [ ] AC-D.1: The **Shared by You** section lists a row for each share in the local log: the recipient's name, the masked key, the date, and a status of *Waiting*, *Received* or *Expired*.
- [ ] AC-D.2: Swiping a *Waiting* row offers **Cancel Invitation**, which deletes the record (and with it the share). For *Received* rows, the action is **Remove from List** and the footer says "To turn off their access, disable this key in the Claude Console", with a link to the Console.
- [ ] AC-D.3: Each time Settings appears and the app comes to the foreground, the owner's app refreshes its shares from the `KeyShares` zone:
  - If any participant other than the owner is `.accepted`, the log is marked *Received* and the record is deleted. (A participant who leaves goes back to `.pending`, which is why the recipient doesn't leave.)
  - Shares with no invited participants after 1 hour (the share sheet was dismissed) are deleted, and their log entry is removed.
  - Shares past `expiresAt` (7 days) are deleted and marked *Expired*.
- [ ] AC-D.3a (added 2026-12-05): The same cleanup also runs when the app starts or comes back to the front, but only if this device's log has an invitation still *Waiting*, or a week has passed since the last try (stored in `keyShareLastCleanup`). The weekly check catches invitations this device doesn't know about, such as ones sent before the app was deleted and reinstalled. It runs in the background, never blocks the app, and fails silently; the attempt is recorded even when it fails, so someone without iCloud isn't checked on every launch. The log is per device while iCloud is per account, so an invitation that isn't in this device's log was sent from another device: it's left for that device to mark *Received*, and only deleted here once it has expired.
- [ ] AC-D.4: The log is a non-secret list in `UserDefaults` (`keyShareLog`): id, record name, recipient name, masked key, fingerprint, created date, and status. It never holds the key.

### Carried over unchanged
AC-5.4a (model choice), Feature 6 (sharer-aware import errors, now with the owner name taken from iCloud), and all of Feature 7.

## Technical Design

### Architecture

```
OWNER                                              RECIPIENT
ShareImportKeyView                                 Messages link (iCloud share URL)
  checklist ─ key ─ verify (Anthropic)                    │ tap
  ShareLink(item: KeyShareItem)                           ▼
     │ CKShareTransferRepresentation.prepareShare  SceneDelegate.userDidAcceptCloudKitShareWith
     ▼                                                    │ CKShare.Metadata
KeyShareService.createShare ──► owner private DB         ▼
  zone "KeyShares"                                 SharedKeyCoordinator.receive ─► pendingShare
  SharedImportKey record (encryptedValues.key)            │ .sharedKeyHost()
  CKShare(rootRecord:) participants: invited only         ▼
     ▲                                             ConfirmSharedKeyView ─ ViewModel
     │ refresh(): accepted/expired → delete               │ Add Key
     │                                                    ▼
ShareAccessSection (Shared With log)               KeyShareService.accept ─► shared DB fetch
                                                    → verify → ImportKeyStore.add
```

### CloudKit layout
- **Container:** the existing `iCloud.com.opencookbook.OpenCookbook`. Add `CloudKit` to `com.apple.developer.icloud-services`, alongside `CloudDocuments`.
- **Owner's private database:** a custom zone `KeyShares`, since record-level shares require a custom zone. It holds one `SharedImportKey` record for each invitation.

| Field | Storage | Purpose |
|---|---|---|
| `key` | `encryptedValues` | The API key. End-to-end encrypted, so Apple can't read it. |
| `version` | plain `Int64` (1) | Lets newer apps refuse formats they don't understand. |
| `provider` | plain `String` ("claude") | Room for other import services later. |
| `expiresAt` | plain `Date` | Checked on both sides. |

- **Share:** `CKShare(rootRecord:)` with `publicPermission = .none` and title `"Recipe import from {from}"`. The share sheet's options are limited with `CKAllowedSharingOptions(allowedParticipantPermissionOptions: .readOnly, allowedParticipantAccessOptions: .specifiedRecipientsOnly)`, so the owner can't make it open to anyone with the link.
- **Recipient:** reads through `sharedCloudDatabase` and stays in the share, so the owner sees it as accepted (AC-C.6).
- **Schema:** the record type must be deployed to the Production environment in the CloudKit Console before any TestFlight or App Store build. See Phase 5.

### Services

```swift
/// Everything that touches CloudKit, behind a protocol so view models are testable.
@MainActor
protocol KeySharing {
    func accountAvailable() async -> Bool
    /// Owner: saves record + share in one CKModifyRecordsOperation; returns the share for ShareLink.
    func createShare(key: String, from: String?, recipient: String) async throws(KeyShareError) -> CKShare
    /// Owner: reconciles the KeyShares zone with the local log (AC-D.3).
    func refreshOutgoing() async
    func cancel(logID: UUID) async throws(KeyShareError)
    /// Recipient: accept, fetch root record, decode. Doesn't touch the key list.
    func receive(_ share: IncomingShare) async throws(KeyShareError) -> SharedKeyPayload
}

/// What the coordinator holds. Wraps CKShare.Metadata, which tests can't build,
/// behind plain values.
struct IncomingShare: Identifiable, Sendable {
    let id: UUID
    let ownerName: String?          // formatted ownerIdentity.nameComponents
    let title: String?
    let metadata: CKShare.Metadata? // nil in tests and previews
}

enum KeyShareError: LocalizedError, Equatable {
    case noAccount, unavailable, network, unsupported, expired, saveFailed
}
```

- `CloudKitKeySharing` is the real implementation. `FakeKeySharing` (DEBUG) backs tests and previews, alongside `InMemorySecretStorage`.
- `CKError` mapping:
  - `.notAuthenticated` → `.noAccount`
  - `.unknownItem`, `.participantMayNeedVerification`, `.zoneNotFound` → `.unavailable`
  - `.networkUnavailable`, `.networkFailure`, `.serviceUnavailable` → `.network`
- `SharedKeyPayload` is replaced by `SharedKeyRecordContents` (`key`, `version`, `provider`, `expiresAt`). The sender's name comes from `CKShare.Metadata.ownerIdentity`.
- `KeyShareLog`, stored in `UserDefaults` under `keyShareLog`, follows the `ImportKeyList` pattern: one JSON value, behind `DataDefaults` for tests.

### Share acceptance plumbing

SwiftUI has no modifier for accepting CloudKit shares, so the app adds a small UIKit adaptor:

```swift
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ app: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: session.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ scene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        Task { @MainActor in SharedKeyCoordinator.shared?.receive(metadata) }
    }
}
```

- **Cold launch:** the metadata can arrive in `connectionOptions.cloudKitShareMetadata` instead. The scene delegate's `scene(_:willConnectTo:options:)` sends it the same way.
- **Reaching the coordinator:** the delegate can't read SwiftUI's environment, so the app sets a weak static reference to the coordinator when it starts. This is the one place a global is used.
- **Existing behaviour:** adding a scene delegate mustn't break `onOpenURL` for recipe files. A test confirms that file opening still works.

### View models

| View model | Change |
|---|---|
| `ShareImportKeyViewModel` | Adds `checklist: [Bool]` (3), `recipientName`, and `duplicateShareWarning`. `canShare` requires the checklist, the recipient name, a valid key format, and an available account. QR state is replaced by `state: editing, verifying, readyToShare(KeyShareItem), failed`. `clear()` is kept. |
| `ConfirmSharedKeyViewModel` | Takes an `IncomingShare` and `KeySharing`. Adds a `.receiving` state before verifying. The masked key and the already-added check happen after `receive`. It never leaves the share (AC-C.6). |
| `ShareAccessViewModel` (new) | Holds the log rows, `refresh()`, `cancel(_:)` and `removeFromList(_:)`. |
| `SharedKeyCoordinator` | `pendingPayload` becomes `pendingShare: IncomingShare?`. `handle(_ url:)` is removed, along with `linkError` and its alert. The host stack and `keyRevision` are kept. |

### Views
- **`ShareImportKeyView`:** the checklist section, then the recipient and owner names, the key field, and `ShareLink`. It stays under 100 lines by keeping `ShareKeySetupSection` (rewritten as the checklist) and `ShareKeyInputSection`.
- **`ShareAccessSection`:** gains the **Shared With** rows, extracted as `KeyShareRow`.
- **`ImportKeysSection`:**
  - **Add Shared Key…** is replaced by footer text: "Got an invitation from someone? Open the link they sent you."
  - **Review Shared Key…** stays as the fallback while a share is pending.
- **`ConfirmSharedKeyView`:** adds the receiving progress state and the new error rows.
- **Removed:** `OpenCookbookApp.onOpenURL` no longer calls the coordinator. It goes straight to `handleIncomingURL`.

### Security notes
- **Interception:** a forwarded or screenshotted link doesn't work for anyone else, because the share admits only the invited participant's Apple Account. This rests on `.specifiedRecipientsOnly`, which the share sheet options enforce.
- **At rest:** the key is in `encryptedValues`, which are encrypted with keys held in iCloud Keychain. Apple can't read it. A record nobody cleans up only lives in the owner's own iCloud.
- **What deleting does and doesn't do:** deleting the record stops new pickups. It doesn't revoke a key the recipient already saved; the Console still does that, and the UI says so (AC-D.2).
- **Expiry:** an app enforces it, not a server. The owner's app deletes expired records when it next runs, and the recipient's app refuses them.
- **Malicious invitation:** a stranger can't add their own key without the person noticing. The confirmation sheet shows the sender's iCloud name before anything is accepted, and nothing is saved without **Add Key**.
- **Logging:** no logs mention the key, the share URL, or names. Only state transitions and `CKError` codes are logged.
- **Code review checklist:** carry over the old spec's checklist, minus the URL and pasteboard items. Add one: `grep` finds no logging of `encryptedValues`.

## Dependencies

| Dependency | Use | Availability |
|---|---|---|
| CloudKit `CKShare`, `CKAcceptSharesOperation`, `encryptedValues` | Delivery | iOS 15+ |
| `CKShareTransferRepresentation`, `ShareLink` | Owner share sheet | iOS 16+ |
| `UIWindowSceneDelegate.windowScene(_:userDidAcceptCloudKitShareWith:)` | Receiving | iOS 15+ |
| Existing: `ImportKeyStore`, `KeyVerifier`, `AnthropicAPIService` | | Unchanged |

There are no new packages. The deployment target stays at iOS 17.6. The changes to entitlements and `Info.plist` are listed above. `PrivacyInfo.xcprivacy` needs no change, because CloudKit isn't a required-reason API.

## Testing Strategy

Unit tests use Swift Testing with `FakeKeySharing`, `InMemorySecretStorage` and `InMemoryDefaults`.

| File | Covers |
|---|---|
| `ShareImportKeyViewModelTests` | Checklist gating; recipient required; own-key dialog; duplicate-share warning; verify failure creates nothing; no-account state; `clear()` |
| `ConfirmSharedKeyViewModelTests` | Cancel doesn't call `receive`; Add Key → receive → verify → add, never leaving the share; already listed → existing choice states; expired; each `KeyShareError` message; cancelled during receive or verify writes nothing; owner name fallbacks |
| `ShareAccessViewModelTests` | Log rows; cancel deletes and drops the row; Received rows show the Console note |
| `KeyShareLogTests` | Encode, decode and corrupt-data handling, like `ImportKeyStoreTests` |
| `CloudKitKeySharingTests` | `CKError` → `KeyShareError` mapping; record ↔ payload encoding (with `CKRecord` built in memory, no network) |
| `SharedKeyCoordinatorTests` | `receive` sets `pendingShare`; wrong record type ignored; host stack unchanged |
| Remove | `SharedKeyPayload` URL tests, `QRCodeServiceTests`, `AddSharedKeyViewModelTests` |

**Manual matrix.** CloudKit sharing needs two real devices signed in to *different* Apple Accounts. The Simulator can't accept shares reliably.

| Scenario | iPhone → iPhone | iPhone → Mac (Designed for iPad) |
|---|:-:|:-:|
| Share via Messages, recipient taps, app already open | ✓ | ✓ |
| Recipient's app not running (cold launch) | ✓ | ✓ |
| Recipient doesn't have the app installed | ✓ | |
| Link forwarded to a third account → "isn't available" | ✓ | |
| Owner cancels before pickup → "isn't available" | ✓ | |
| Recipient cancels, then opens the link again | ✓ | |
| Owner refresh after pickup → Received, record gone (CloudKit Console) | ✓ | |
| Invitation over 7 days old → Expired on both sides (use a test hook to shorten it) | ✓ | |
| Recipient not signed in to iCloud | ✓ | |
| Link arrives while the Import sheet is open → appears over it | ✓ | |
| TestFlight build against the Production schema | ✓ | |

## Implementation Phases

0. **Spike (half a day).** Prove these on two devices before building anything else:
   - `ShareLink` with `CKShareTransferRepresentation` and `.specifiedRecipientsOnly`
   - the scene-delegate callback in a SwiftUI app, cold and warm
   - fetching the root record and reading `encryptedValues` as the participant
   - the same on Mac (Designed for iPad)

   Record the answers to Open Questions 1–4.
1. ~~**Remove the QR delivery.**~~ Done in PR #15. That removal went further than planned: the confirmation sheet, `.sharedKeyHost()`, the coordinator's pending state, `SharedKeyPayload`, the **Share Access** section, and the confirm and owner error messages were removed too, because nothing could reach them. Restore them from `archive/share-import-key-qr` in Phases 2–4.
2. **CloudKit foundation.** Entitlements, `CKSharingSupported`, `KeySharing`, `CloudKitKeySharing`, `FakeKeySharing`, `KeyShareError`, `KeyShareLog`, the AppDelegate and SceneDelegate, and coordinator changes, with tests.
3. **Recipient.** Receiving states in `ConfirmSharedKeyViewModel` and the view, leaving the share, and errors, with tests.
4. **Owner.** The checklist, the recipient field, the duplicate warning, `ShareLink`, the **Shared With** rows, refresh and cancel, with tests.
5. **Ship prep.**
   - ~~Deploy the schema to Production.~~ Done 2026-12-05.
   - Update `PRIVACY.md`: the key passes through the owner's and recipient's iCloud, end-to-end encrypted, never through our servers.
   - Update `README.md`, `RELEASES.md` and the feature PRD.
   - Run the manual matrix, including the TestFlight row.

## Phase 0 Results

**2026-12-02, iPad (owner) → second device on a different Apple Account, debug builds**
- The share sheet shows "People you can choose can view", so the invited-only, read-only options hold.
- Messages didn't appear in the iPad's sheet; Mail, Gmail and other apps did. Cause: iMessage isn't set up on that iPad (Messages → Sign In is greyed out). The owner screen's hint should not assume Messages: "Send it with Messages or Mail." Still to check how sending from an iPhone through Messages behaves.
- **Add Access** adds people to the share and closes the sheet without sending anything. The owner then has to send the link another way. The real screen should steer owners toward picking Messages or Mail in the sheet.
- The link sent through Gmail (after **Add Access**) opened the app on the recipient's device, which accepted the share and read the encrypted secret.
- After **Leave Share**, the recipient could open the same link and read the secret again. Leaving removes the acceptance, not the invitation, so this is expected; only the owner deleting the record ends access to the link. The test screen now shows whether leaving succeeded, and the owner's **My Invitations** list shows each invited person's status, to confirm what the owner's app can detect for AC-D.3.
- **My Invitations** on the owner's device: *pending* after sharing, *accepted* after the recipient accepts, and back to *pending* after they leave. So the recipient must not leave (AC-C.6 revised), or the owner can't detect pickup.
- After the owner deleted the invitation (**Delete All My Test Invitations**), the recipient could no longer open the link. Deleting the record after acceptance makes the link single-use (AC-D.3).
- Apple's collaboration sheet warns that a link sent through an app like Gmail, without adding a person first, grants access to the first person with an Apple Account who opens it. So protection against interception would depend on which option the owner taps. The app now adds the recipient itself before sending (AC-B.5 revised), so the link is tied to them whatever app carries it. The test screen's **Send to One Person** section does this; the forwarded-link test should be run against it.
- **Before accepting, the record is readable** (`CKFetchShareMetadataOperation` with `shouldFetchRootRecord`): the test secret's 14 characters came back. So the confirmation sheet can show the masked key and the already-in-list check before **Add Key** (Open Question 1). Reading doesn't require accepting, so the owner's *accepted* status reflects our app accepting as part of **Add Key**, not every read; only the invited person can read either way.
- **An invitation to a phone number not linked to the opening account** showed Apple's phone-verification screen with an untranslated header (`CLOUDKIT_VETTING_HEADER_PHONES`), and the account couldn't get in. So an account that wasn't invited can't open the link without proving it controls the invited number. Looking up a phone number doesn't fail when it isn't linked to an Apple Account: CloudKit invites it anyway and verifies whoever opens the link. AC-B.5a's "not found" message therefore can't catch a mistyped number, and the owner screen should say "Use the phone number or email they use with Apple."
- The owner's **My Invitations** list showed the recipient's name from their Apple Account, with status *accepted*. So the **Shared With** rows (AC-D.1) can show the person's real name once they accept, rather than only the handle the owner typed.
- Opening a `.recipemd` file from Files still works with the app and scene delegates installed.
- **Cold launch:** with the app fully closed, opening an invitation launches the app and shows the sheet. The scene delegate's `connectionOptions.cloudKitShareMetadata` path and the coordinator's queued delivery work.
- **The recipient sees the owner's name** from the share's iCloud owner identity. The confirmation sheet uses it, so the owner doesn't type their own name.
**2026-12-05, real screens, debug builds**
- After the invitee added the key, the owner's **Shared With** refresh saw *accepted* and deleted the invitation. Opening the same link afterward, as the owner, showed an error. So the link stops working once it's been used (AC-D.3).
- **Mac (Designed for iPad):** with the app running from Xcode, opening the link from Gmail opened the browser at an iCloud sign-in page, not the app. macOS doesn't hand share links to Designed-for-iPad apps, so Mac recipients need a way to paste the link into the app (Open Question 3).
- **Mac, link sent through Messages:** the link opened the app, so the Mac does hand invitation links to the app when they're opened outside a browser. The Mac was signed in to the sender's account, and accepting failed with `CKError.invalidArguments` (underlying `CKInternalErrorDomain 2006`): iCloud won't let the owner accept their own share. The sheet now checks `CKShare.Metadata.participantRole` and tells the sender to open the link on the other person's device. A Mac signed in to the recipient's account, with the invitation from a different owner, opened it through Messages and added the key: sharing works on Mac (Open Question 3). Creating and sending an invitation from the Mac works too.
- **iPhone → Messages:** sending the link through Messages from an iPhone works.
- **Mac browser, already signed in to iCloud:** opening the link does nothing. Apple's iCloud page doesn't offer to open the app (it isn't on the App Store yet, so this may change), so a browser is a dead end for recipients today.
- **Open an Invitation… on Mac:** pasting a link that did nothing in the browser opened the invitation, and the key was added.
- Still to check: a link tied to an email address opened by a different account (the phone-number version is covered above); a device without the app.

## Open Questions

1. ~~**Can the masked key be shown before accepting?**~~ **Resolved 2026-12-02: yes** (see Phase 0 Results). `CKFetchShareMetadataOperation` with `shouldFetchRootRecord` may return the root record before the share is accepted. If it does, the sheet can show the masked key up front, and already-listed keys can be detected before **Add Key**. The design works either way.
2. **Recipient without the app.** What does tapping the link show when Open Cookbook isn't installed? Apple usually offers the App Store; confirm this, and write the owner's hint text to match.
3. ~~**Mac (Designed for iPad).**~~ **Resolved 2026-12-05:** sending and receiving both work on Mac, so **Share…** stays available there. A link opened from Messages reaches the app; a link opened in a browser (Gmail) goes to iCloud's sign-in page instead, so Mac recipients may need to paste the link into the app. Original question: Do sharing and acceptance work there? If not, hide **Share…** on Mac, and have a Mac recipient open the link on their iPhone or iPad. iCloud Keychain doesn't sync the key list, which is stored per device, so that recipient would need a second invitation for the Mac.
4. **Participant handles.** The invitation must go to an email address or phone number attached to the recipient's Apple Account. That can be their sign-in email (which needn't be @icloud.com), a verified phone number, or another address they've added. Sending through Messages to their iPhone number usually matches. An address that isn't attached, like an old work email, can't be accepted. How clear is the failure, and should the owner's screen say "Send it to the phone number or email they use with Apple"?
5. ~~**Branch plan.**~~ **Decided 2026-12-01:** PR #15 ships only the key list and Add My Key, with the QR delivery removed (Phase 1). iCloud sharing is built on a new branch, `feature/share-import-key-cloudkit`. The QR version is kept on the local branch `archive/share-import-key-qr`, so the confirmation sheet, `.sharedKeyHost()`, the coordinator's host stack, `SharedKeyPayload` and their tests can be restored from it with `git checkout archive/share-import-key-qr -- <path>`.
6. **Our own invitation link (shelved 2026-12-05).** Sending `https://davidbettis.com/open-cookbook/invite#<iCloud link>` instead of the bare iCloud link would open the app from more places (a universal link, plus a page with an **Open in Open Cookbook** button using a custom scheme, and an App Store link). It needs `/.well-known/apple-app-site-association` at the domain root and the Associated Domains entitlement, and its behavior on Mac is untested. Shelved in favor of **Open an Invitation…** (AC-C.10); revisit before the App Store release.

## Risks

| Risk | Mitigation |
|---|---|
| The recipient's Apple Account doesn't match the handle the owner sent to | Clear "sent to a different Apple Account" message; the owner can resend to the phone number or email the recipient uses with Apple (Open Question 4) |
| The schema isn't deployed to Production, so sharing fails in TestFlight or the App Store | Phase 5 checklist item, and a TestFlight row in the manual matrix |
| The owner never reopens the app, so expired records stay in their iCloud | The records are encrypted, only the invited person could open them, and the recipient's app refuses expired ones |
| Scene-delegate plumbing interferes with SwiftUI's lifecycle or `onOpenURL` | Phase 0 spike, and a regression test for file opening |
| Both people need iCloud | Most people already have it; show clear "Sign in to iCloud" messages |
| The spending limit only takes effect about a minute later (Phase 0 of the old spec) | Unchanged; the checklist and the PRD already accept this |
