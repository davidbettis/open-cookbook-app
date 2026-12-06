# Feature Specification: Share an Import Key with iCloud

**Status**: Implemented; device testing in progress (see the manual matrix)
**Priority**: P0
**Builds on**: [share-import-key.md](share-import-key.md) for the key list (Feature 7), the confirmation screen, and the sharer-aware errors (Feature 6).
**PRD Reference**: [docs/features/share-import-key.md](../features/share-import-key.md)
**Author**: Claude Code
**Last Updated**: 2026-12-05

## Overview

A key owner shares a capped Claude API key with one specific person through **CloudKit sharing**. The owner enters the person's email address or phone number, the one they use with Apple. The app saves the key, end-to-end encrypted, as a record in the owner's own private iCloud database, shares that record with that one Apple Account, and hands the owner a link to send with Messages, Mail or any other app. The recipient taps the link, Open Cookbook opens, they review it and tap **Add Key**, and the key is added to their key list. The owner's app then deletes the record, so the link stops working.

There's no server of ours. Apple's iCloud stores the record, and both people's own iCloud accounts take part. The key never appears in an image, a URL, or a message body.

### Why iCloud sharing

The key has to reach one person without anyone else who sees the message, link or screen being able to use it. Hiding the key with a secret built into the app wouldn't help, because the secret can be extracted from the binary, and running our own server is out. A CloudKit share meets these constraints:

- **An intercepted or forwarded link is useless.** Only the invited Apple Account can open it.
- **No other app can claim the link.** Apple routes the share to the app that owns the container.
- **The recipient just taps the link and confirms.** It works remotely, through any app that carries a link.
- **The owner can cancel before pickup,** and the link stops working once it's used.
- **The key is end-to-end encrypted** in the owner's own iCloud.

### What it builds on
- **Key list (Feature 7):** `ImportKeyStore`, `ImportKeyEntry`, Add My Key, and migration. The list now lives on the **Claude Keys** screen.
- **`ConfirmSharedKeyView`** and its view model.
- **`.sharedKeyHost()`,** so the confirmation appears over any open sheet.
- **`SharedKeyCoordinator`,** which holds the incoming share.
- **Errors and verification:** `SharedKeyMessages`, `KeyVerifier`, `APIKeyFormat`, and the `AnthropicAPIService` changes (`.usageLimitReached`, `mapError`).

## User Stories

1. **US-1 (Owner):** As a key owner, I want to send a key to a specific person, so that only that person can receive it.
2. **US-2 (Owner):** As a key owner, I want the app to tell me to set up a separate key with a spending limit first, so that I never hand out my main key by mistake.
3. **US-3 (Owner):** As a key owner, I want to see who I've shared with and cancel invitations that haven't been opened, so that I stay in control.
4. **US-4 (Recipient, non-technical):** As a recipient, I want to tap a link and press one button, so that recipe import just works without my knowing what an API key is.
5. **US-5 (Recipient):** As a recipient, I want to see who is sharing with me and that they're paying, before anything is saved.
6. **US-6 (Recipient):** As a recipient, I want a clear message when the shared key stops working, telling me who to ask.

## Acceptance Criteria

### Feature A: Claude Keys screen and owner setup
- [x] AC-A.1: Settings → Import Recipe has one **Claude Keys** row showing the key imports use (or "None"). It opens `ClaudeKeysView`, with two sections:
  - **Your Keys:** the key list, a **Review Shared Key…** row while an invitation is waiting to be shown, and an **Add Key…** menu with **Enter My Key…** and **Open an Invitation…**.
  - **Shared by You:** a row per invitation, and **Share a Key…**, which opens `ShareImportKeyView` ("Share a Key").
- [x] AC-A.2: `ShareImportKeyView` starts with setup instructions as plain text, not toggles, since the app can't check them: "In the Claude Console at platform.claude.com:" then "1. Create a workspace for this person.", "2. Set a monthly spending limit on that workspace.", "3. Create a new key in that workspace." The footer warns "Never share your main key."
- [x] AC-A.3: **Create Invitation** (the key is checked first) is enabled once there's a valid recipient and key, iCloud is available, and nothing is in progress.
- [x] AC-A.4: There's no name field on either side. The owner sees the recipient's Apple Account name once they accept, and the recipient sees the owner's iCloud name (Phase 0).

### Feature B: Owner creates and sends the invitation
- [x] AC-B.1: The **Send To** section takes "Their email or phone number" (hint: "Use the email or phone number they use with Apple.") and a secure **Workspace API Key** field. Text that isn't an email address or a phone number of at least 7 digits shows "Enter an email address or phone number." The key is trimmed and checked with `APIKeyFormat`.
- [x] AC-B.2: If the key is in the owner's own Claude Keys list, a dialog asks "Share a Key You Use?" ("This key is in your Claude Keys list. Create a separate workspace key with a spending limit for this person instead.") with **Share Anyway** and **Cancel**.
- [x] AC-B.3: If the key's fingerprint was already sent to a *different* person (per the log), the footer warns "You already shared this key with {name}. Give each person their own workspace so you can turn them off separately." The owner can continue.
- [x] AC-B.4: The key is verified with Anthropic first. On failure, the owner-verify messages appear and nothing is created.
- [x] AC-B.5: The app looks up the recipient's Apple Account (`CKFetchShareParticipantsOperation`), then saves the record and a share with that person as the only participant, read-only, in one request. Only then does the **Invitation Ready** sheet offer **Send Link…** (`ShareLink` with the share URL): "Send the link to {recipient} with Messages or Mail. It only works for their Apple Account, and stops working once they've added the key." The link works for that Apple Account whatever app carries it. Apple's collaboration sheet isn't used (Phase 0).
- [x] AC-B.5a: If no Apple Account matches an email address, the screen says "Couldn't find an Apple Account for that email address or phone number. Use the one they use with Apple." Phone numbers never fail here: CloudKit invites the number and verifies whoever opens the link (Phase 0).
- [x] AC-B.6: The owner's app never writes the key to its Keychain, `UserDefaults`, or disk. It exists only in the encrypted record and in memory, and the view model clears it when the screen closes.
- [x] AC-B.7: Without iCloud, the button is disabled and the screen says "Sign in to iCloud in Settings to share a key." If saving fails: "Couldn't create the invitation. Check your connection and try again."
- [x] AC-B.8: Closing the **Invitation Ready** sheet returns to Claude Keys, where the new invitation is listed as *Waiting*.

### Feature C: Recipient receives the invitation
- [x] AC-C.1: `Info.plist` has `CKSharingSupported = YES`. A scene delegate, installed through `UIApplicationDelegateAdaptor`, takes the metadata from `windowScene(_:userDidAcceptCloudKitShareWith:)` or, on a cold launch, `connectionOptions.cloudKitShareMetadata`, and passes it to `SharedKeyCoordinator.deliver(_:)`.
- [x] AC-C.2: The coordinator ignores shares outside the `KeyShares` zone. Otherwise it sets `pendingShare`, in memory only. `.sharedKeyHost()` presents `ConfirmSharedKeyView` from the topmost host, waiting until onboarding is done.
- [x] AC-C.3: The sheet first reads the record *without accepting* (`CKFetchShareMetadataOperation` with `shouldFetchRootRecord`), showing "Opening the invitation…". Then it shows:
  - "{owner} is sharing recipe import with you", where `{owner}` is the share's iCloud owner name, or "Someone"
  - the masked key
  - "Imports will be billed to {owner}. They can turn it off at any time."
  - if another key is in use, "Imports will use this key instead of {name} ({masked}). You can switch back in Settings."
  - **Add Key**, and **Cancel** in the toolbar

  If the record can't be read before accepting, the sheet still offers **Add Key** and reads it afterwards.
- [x] AC-C.4: **Cancel** changes nothing and doesn't accept. The link keeps working until the owner cancels it, it's used, or it expires.
- [x] AC-C.5: **Add Key**, showing "Checking the key…":
  1. Accepts the share (`container.accept`) and fetches the root record from the shared database.
  2. Checks expiry and the key format, and whether the key is already listed (then the already-added choices of AC-7.4).
  3. Verifies the key with Anthropic, then `store.add(key, source: .shared(from: owner))`, sets `importProvider = "claude"`, and calls `keyDidChange()`.
  4. Shows "Recipe import is ready." with **Done** as the only way out.
- [x] AC-C.6: The recipient never leaves the share. Leaving sets them back to *pending*, so the owner couldn't tell the key was received (Phase 0). The owner's app deletes the record instead (Feature D), which ends the link for everyone.
- [x] AC-C.7: Messages, with **Close** for those that can't be retried and **Try Again** for the rest:

  | Condition | Text |
  |---|---|
  | The sender opens their own invitation (`participantRole == .owner`) | You sent this invitation. Open it on the device of the person you sent it to. |
  | Expired (`expiresAt` in the past) | This invitation has expired. Ask {owner} to send a new one. |
  | Not a participant, canceled, or already used | This invitation isn't available. It may have been canceled, or sent to a different Apple Account. Ask {owner} to send it again. |
  | No iCloud account | Sign in to iCloud in Settings to receive this key. |
  | Bad key, or a newer `version` | This invitation can't be used with this version of Open Cookbook. Update the app and try again. |
  | Network | Couldn't reach iCloud. Check your connection and try again. |
  | Any other iCloud error | Something went wrong with iCloud. Try again in a moment. |

  Anthropic verification failures use the confirm messages ("This key isn't valid anymore. Ask {owner} to send a new one.", and so on).
- [x] AC-C.8: Closing the sheet during **Add Key** cancels the task, and a cancelled task never writes to the key list. If the share was already accepted, it stays accepted and the link can be opened again.
- [x] AC-C.9: **Open an Invitation…** lets a recipient paste the link, or a whole message containing it, when tapping it opened a web page instead of the app (Mac browsers, Phase 0). Only `icloud.com/share/` links are accepted; other text shows "Paste the iCloud link from the invitation. It starts with https://www.icloud.com/share/." The app looks up the invitation from the link (`CKFetchShareMetadataOperation`), refuses shares outside the `KeyShares` zone ("This link isn't an Open Cookbook invitation."), shows the same confirmation sheet, and returns to Claude Keys when it closes. The message sent with the link mentions this option.

### Feature D: Owner sees and cleans up invitations
- [x] AC-D.1: **Shared by You** lists a row per invitation in this device's log: the recipient (their Apple Account name once accepted, otherwise what the owner typed), the masked key, and "Waiting", "Received" or "Expired" with the date sent.
- [x] AC-D.2: Swiping a *Waiting* row, or its context menu (right-click on Mac), offers **Cancel** (**Cancel Invitation** in the menu), which asks "Cancel the invitation to {name}?" ("The link will stop working.") and deletes the record and share. *Received* and *Expired* rows offer **Remove** the same two ways, which only drops the row. The footer reads "To turn off someone's access, disable their key in the Claude Console." once any key has been received, and otherwise: "Share a Claude key with friends or family. They can quickly import recipes using websites or photos. Spare them the complexity of getting a Claude account and key. You are financially responsible for keys from your account."
- [x] AC-D.3: Refreshing lists the `KeyShares` zone (`recordZoneChanges`). For each invitation:
  - An accepted participant marks the row *Received* with their name, and the record and share are deleted, ending the link.
  - Past `expiresAt` (7 days), the record and share are deleted and a *Waiting* row becomes *Expired*.
  - Invitations missing from iCloud whose expiry has passed are marked *Expired*.
  - An invitation that isn't in this device's log was sent from another device on the same account. It's left for that device to mark *Received*, and only deleted here once it has expired.

  Refresh runs when Claude Keys appears, and when the app comes to the front while it's on screen.
- [x] AC-D.4: The same cleanup runs in the background when the app starts or comes to the front, but only if this device has a *Waiting* invitation or a week has passed since the last try (`keyShareLastCleanup`). The weekly check catches invitations this device doesn't know about, such as ones sent before the app was reinstalled. It never blocks the app and fails silently; the attempt is recorded either way, so someone without iCloud isn't checked on every launch.
- [x] AC-D.5: The log is a non-secret JSON list in `UserDefaults` (`keyShareLog`): id, record and share names, the recipient as typed, their Apple Account name, masked key, fingerprint, created and expiry dates, and status. It never holds the key, and it's per device.

### Feature E: Keys on all the recipient's devices
An invitation is for an Apple Account, but it's deleted once accepted, so it can only be opened on one device. The key list therefore syncs instead.
- [x] AC-E.1: Each key is one iCloud Keychain item (`kSecAttrSynchronizable`, service `com.opencookbook.import-keys`, account = entry id), holding the key and its `ImportKeyEntry` details (`kSecAttrGeneric`, JSON) together, so they always arrive on another device at the same time. Which key imports use is a separate synced item (service `com.opencookbook.import-key-selection`).
- [x] AC-E.2: A key added on one device, typed in or from an invitation, is listed and selected on the person's other devices. Removing a key removes it everywhere, and the remove confirmation says "It's removed from all your devices."
- [x] AC-E.3: If the same key was added on two devices before they synced, the list keeps the older copy and deletes the other, moving the selection to it if needed.
- [x] AC-E.4: Once per device, keys that earlier builds kept on that device only (the `importKeys` list and its `import-key.<id>` Keychain items, or the single `anthropic-api-key` item) move into iCloud Keychain with their ids, sources and dates. Keys already there aren't copied twice, and a selection made on another device is kept. If anything can't be read or copied, the local keys stay and the move is retried on the next read. Afterwards the local copies are deleted and `importKeysMovedToVault` is set.
- [x] AC-E.5: With iCloud Keychain off, the items stay in this device's Keychain and everything else works the same.

### Carried over unchanged
AC-5.4a (model choice), Feature 6 (sharer-aware import errors, with the owner name taken from iCloud), and Feature 7, except that its list now lives in iCloud Keychain (Feature E).

## Technical Design

### Architecture

```
OWNER                                                RECIPIENT
ClaudeKeysView ─ Share a Key…                        Link in Messages / Mail
ShareImportKeyView ─ ShareImportKeyViewModel            │ tap                  │ opens a browser instead
  recipient + key ─ verify (Anthropic)                  ▼                      ▼
  CloudKitKeySharing.createShare(inviting:)          SceneDelegate          OpenInvitationView
    CKFetchShareParticipantsOperation                   │ CKShare.Metadata    │ CKFetchShareMetadataOperation
    owner private DB, zone "KeyShares":                 ▼                      ▼
      SharedImportKey (encryptedValues.key)          SharedKeyCoordinator.pendingShare ─► .sharedKeyHost()
      CKShare, one read-only participant                │
  InvitationReadySheet ─ ShareLink(share URL)           ▼
                                                     ConfirmSharedKeyView ─ ConfirmSharedKeyViewModel
ShareAccessSection ─ ShareAccessViewModel               preview (no accept) ─► Add Key: accept ─► fetch
  KeyShareLog (UserDefaults)                            ─► verify (Anthropic) ─► ImportKeyStore.add
  refresh: accepted/expired ─► delete record
.keyShareCleanup() at launch / foreground
```

### CloudKit layout
- **Container:** `iCloud.com.opencookbook.OpenCookbook`, with `CloudKit` added to `com.apple.developer.icloud-services` alongside `CloudDocuments`.
- **Owner's private database:** a custom zone `KeyShares` (record-level shares need one), holding one `SharedImportKey` record and its `CKShare` per invitation.

| Field | Storage | Purpose |
|---|---|---|
| `key` | `encryptedValues` | The API key. End-to-end encrypted, so Apple can't read it. |
| `version` | plain `Int64` (1) | Lets newer apps refuse formats they don't understand. |
| `provider` | plain `String` ("claude") | Room for other import services later. |
| `expiresAt` | plain `Date` | Seven days after creation; checked on both sides. |

- **Share:** `CKShare(rootRecord:)`, title "Recipe import", `publicPermission = .none`, with the recipient added as a `.readOnly` participant before it's saved. The link never admits anyone else.
- **Recipient:** reads through `sharedCloudDatabase` and stays in the share, so the owner sees it as accepted.
- **Schema:** deployed to Production on 2026-12-05. A field can't be removed once it's in Production, so new fields need care.

### Services

```swift
/// Key sharing through iCloud, behind a protocol so view models can be tested without it.
@MainActor
protocol KeySharing {
    func accountAvailable() async -> Bool
    func createShare(key: String, inviting recipient: CKUserIdentity.LookupInfo) async throws(KeyShareError) -> CreatedShare
    func outgoingShares() async throws(KeyShareError) -> [OutgoingShare]
    func deleteShare(recordName: String, shareRecordName: String) async throws(KeyShareError)
    func incomingShare(from url: URL) async throws(KeyShareError) -> IncomingShare
    func preview(_ share: IncomingShare) async -> SharedKeyRecordContents?
    func receive(_ share: IncomingShare) async throws(KeyShareError) -> SharedKeyRecordContents
}
```

- **Models** (`KeyShareModels.swift`):
  - `IncomingShare`: the owner name, whether the opener is the owner, and the `CKShare.Metadata` (nil in tests).
  - `SharedKeyRecordContents`, `CreatedShare` (URL and record names), and `OutgoingShare` (record names, expiry, invitees with name and status).
  - `KeyShareError`: `noAccount`, `unavailable`, `network`, `unsupported`, `expired`, `saveFailed`, `recipientNotFound`, `unexpected`, `notKeyInvitation`.
- **`CloudKitKeySharing`** is the real implementation, a nonisolated `Sendable` struct. `FakeKeySharing` (DEBUG) backs tests and previews. The operation-based APIs are used where the async forms need iOS 26.
- **`CKError` mapping:**
  - `.notAuthenticated` → `.noAccount`
  - `.unknownItem`, `.zoneNotFound`, `.participantMayNeedVerification`, `.alreadyShared`, `.tooManyParticipants` → `.unavailable`
  - `.networkUnavailable`, `.networkFailure`, `.serviceUnavailable`, `.requestRateLimited`, `.zoneBusy` → `.network`
  - anything else → `.unexpected`, shown as `.saveFailed` when creating
- **`KeyShareLog`**: one JSON value in `UserDefaults`, behind `DataDefaults` for tests, plus the last cleanup date.
- **`CloudKitKeySharing.invitationURL(in:)`** finds an `icloud.com/share/` link in pasted text with `NSDataDetector` and normalizes it to `https://www.icloud.com`. Look-alike hosts are rejected.

### Share acceptance plumbing

SwiftUI has no modifier for accepting CloudKit shares, so `AppDelegate` (through `UIApplicationDelegateAdaptor`) sets `SceneDelegate` as the scene's delegate class. The scene delegate implements only the cold-launch path (`scene(_:willConnectTo:options:)`) and `windowScene(_:userDidAcceptCloudKitShareWith:)`; both call `SharedKeyCoordinator.deliver(_:)`.

- **Reaching the coordinator:** the delegate can't read SwiftUI's environment, so the app's coordinator registers itself as a weak static `current` when the root view appears. An invitation that arrives first waits in a static slot until then.
- **Existing behaviour:** `onOpenURL` still handles recipe files; opening a `.recipemd` file was checked on device.

### View models

| View model | Responsibility |
|---|---|
| `ShareImportKeyViewModel` | Recipient and key input and validation, the own-key dialog, the duplicate warning, verify then create, the log entry. `state`: `editing`, `working`, `ready(CreatedShare)`, `failed`. Editing during work abandons its result. `clear()` drops the key. |
| `ConfirmSharedKeyViewModel` | Takes an `IncomingShare` and `KeySharing`. `state`: `loading`, `review`, `alreadyAdded`, `verifying`, `saved`, `failed`, `unavailable`. `load()` previews without accepting; `confirm()` accepts, verifies and saves. Never leaves the share. |
| `OpenInvitationViewModel` | Pasted text, link validation, and the lookup that produces an `IncomingShare`. |
| `ShareAccessViewModel` | The log rows, `refresh()`, `cleanUpIfDue()`, `cancel(_:)` and `remove(_:)`. |
| `SharedKeyCoordinator` | `keyRevision`, `pendingShare`, the host stack, and delivery from the scene delegate. |

### Views
- **`ClaudeKeysView`** holds `ImportKeysSection` and `ShareAccessSection`. **`ClaudeKeysRow`** is its Settings entry.
- **`ShareImportKeyView`**: `ShareKeySetupSection`, `ShareKeyInputSection`, and the create section. **`InvitationReadySheet`** offers **Send Link…**.
- **`ShareAccessSection`** with **`KeyShareRow`**.
- **`ConfirmSharedKeyView`** with `SharedKeyDetails` and `ConfirmSharedKeyActions`.
- **`OpenInvitationView`**: the link field, a `PasteButton`, and **Open Invitation**.
- **`.sharedKeyHost()`** is applied at the app root and inside each sheet's content. **`.keyShareCleanup()`** is applied at the app root.

### Security notes
- **Interception:** a forwarded or screenshotted link doesn't work for anyone else. The share has no public permission and one participant, and Apple's servers check the opener's Apple Account. An account that doesn't own an invited phone number is asked to verify it and can't get in (Phase 0).
- **Who the "target" is:** whoever controls that email address or phone number with Apple. A mistyped but real address reaches someone else; the owner sees the accepting account's name in **Shared by You**.
- **At rest:** the key is in `encryptedValues`, encrypted with keys in iCloud Keychain. Apple can't read it. Records only live in the owner's own iCloud, and only Open Cookbook can read the container.
- **Synced keys:** received and typed keys are in iCloud Keychain, which is end-to-end encrypted. The owner's app still never stores a key it shares (AC-B.6).
- **What deleting does and doesn't do:** deleting the record ends the link. It doesn't revoke a key the recipient already saved; the Claude Console does that, and the footer says so.
- **Expiry:** apps enforce it, not a server. The recipient's app refuses expired invitations, and the owner's apps delete them.
- **Malicious invitation:** the sheet shows the sender's iCloud name and the masked key before anything is accepted, and nothing is saved without **Add Key**.
- **Logging:** no log contains the key, the share URL, or names. Logs record the step that failed and the error domain and code.

## Dependencies

| Dependency | Use | Availability |
|---|---|---|
| `CKShare`, `encryptedValues`, `CKContainer.accept` | Delivery | iOS 15+ |
| `CKFetchShareParticipantsOperation` | Looking up the recipient | iOS 15+ (the async form needs iOS 26) |
| `CKFetchShareMetadataOperation` | Preview before accepting; pasted links | iOS 15+ |
| `UIWindowSceneDelegate.windowScene(_:userDidAcceptCloudKitShareWith:)` | Receiving | iOS 15+ |
| `ShareLink`, `PasteButton` | Sending the link; pasting it | iOS 16+ |
| Existing: `ImportKeyStore`, `KeyVerifier`, `AnthropicAPIService` | | `ImportKeyStore` now keeps keys in iCloud Keychain (Feature E) |

There are no new packages, and the deployment target is unchanged. `PrivacyInfo.xcprivacy` needs no change, because CloudKit isn't a required-reason API.

## Testing Strategy

Unit tests use Swift Testing with `FakeKeySharing`, `InMemoryKeyVault`, `InMemorySecretStorage` and `InMemoryDefaults`.

| File | Covers |
|---|---|
| `ShareImportKeyViewModelTests` | Required fields; recipient and key validation; no iCloud; create success and the secret-free log; verify failure; recipient not found; own-key dialog; duplicate warning; editing during the check; start over and clear |
| `ConfirmSharedKeyViewModelTests` | Preview without accepting; owner name fallback; no preview; expired; own invitation; selection note; already listed before and after accepting; add success; verify failure; unavailable and network errors with retry; cancel during the check; Use This Key and Keep Current Key; own keys never relabeled |
| `OpenInvitationViewModelTests` | Finding the link in pasted text; rejecting other and look-alike links; hint; opening; failure messages |
| `ShareAccessViewModelTests` | Accepted, pending and expired invitations; invitations gone from iCloud; other devices' invitations; launch and weekly cleanup; silent failure; cancel and remove; the log's duplicate lookup |
| `CloudKitKeySharingTests` | Decoding records (built in memory), refusing unsupported ones, `CKError` mapping, lookup info |
| `SharedKeyCoordinatorTests`, `SharedKeyMessagesTests` | Coordinator state and hosts; message text |
| `ImportKeyStoreTests` | The list and selection; keys reaching and leaving another device (a shared vault); duplicates from two devices; unreadable items; moving device-only keys from earlier builds, with retries; a round trip through the real synced Keychain |

**Manual matrix.** CloudKit sharing needs real devices signed in to *different* Apple Accounts.

| Scenario | Result |
|---|---|
| iPad → other device: send through Gmail, recipient taps, adds the key | ✓ 2026-12-02 |
| Recipient's app not running (cold launch) | ✓ 2026-12-02 |
| Invitation to a phone number, opened by an account that doesn't own it → verification wall | ✓ 2026-12-02 |
| Owner refresh after pickup → Received, link no longer works | ✓ 2026-12-05 |
| Sender opens their own invitation → "You sent this invitation…" | Fixed after a Mac test; recheck |
| Mac receives through Messages and adds the key | ✓ 2026-12-05 |
| Mac sends an invitation | ✓ 2026-12-05 |
| Mac: link opened in a browser → nothing; **Open an Invitation…** with the pasted link works | ✓ 2026-12-05 |
| iPhone sends through Messages | ✓ 2026-12-05 |
| Opening a `.recipemd` file still works | ✓ 2026-12-02 |
| Claude Keys screen: Settings row, **Add Key…** menu, **Share a Key…** | To do |
| Launch cleanup: reopen the app without opening Claude Keys → Received | To do |
| Invitation to an email address, opened by a different account → "isn't available" | To do |
| Recipient doesn't have the app installed | To do |
| Owner cancels before pickup → "isn't available" | To do |
| Recipient taps Cancel, then opens the link again | To do |
| Link arrives while the Import sheet is open → appears over it | To do |
| Recipient not signed in to iCloud | To do |
| TestFlight build against the Production schema | To do |
| Recipient adds a shared key on iPhone → it appears, selected, on their iPad and Mac | To do |
| Add a key on Mac → appears on iPhone (Mac sync works) | ✓ 2026-12-06 |
| Remove a key on iPhone → gone from the Mac | ✓ 2026-12-06 |
| Update from a build with device-only keys → keys kept, now on other devices | To do |

## Implementation Phases

0. ~~**Spike.**~~ Done 2026-12-02; see Phase 0 Results.
1. ~~**Ship the key list on its own.**~~ Done in PR #15.
2. ~~**CloudKit foundation.**~~ Done.
3. ~~**Recipient.**~~ Done, plus **Open an Invitation…**.
4. ~~**Owner.**~~ Done, plus the Claude Keys screen and launch cleanup.
4a. ~~**Keys on every device.**~~ Done 2026-12-06 (Feature E).
5. **Ship prep.**
   - ~~Deploy the schema to Production.~~ Done 2026-12-05.
   - ~~Update `PRIVACY.md`, `README.md`, `RELEASES.md` and the feature PRD.~~ Done 2026-12-05.
   - Finish the manual matrix, including the TestFlight row.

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
2. **Recipient without the app.** What does tapping the link show when Open Cookbook isn't installed? Apple usually offers the App Store, which needs the app to be published. Still to check.
3. ~~**Mac (Designed for iPad).**~~ **Resolved 2026-12-05:** sending and receiving both work on Mac, so **Share a Key…** stays available there. A link opened from Messages reaches the app; a link opened in a browser (Gmail) goes to iCloud's sign-in page instead, so Mac recipients may need **Open an Invitation…** (AC-C.9). Original question: Do sharing and acceptance work there? If not, hide **Share…** on Mac, and have a Mac recipient open the link on their iPhone or iPad. (The key list syncs through iCloud Keychain since Feature E, so one invitation covers all the recipient's devices.)
4. **Participant handles.** The invitation must go to an email address or phone number attached to the recipient's Apple Account. That can be their sign-in email (which needn't be @icloud.com), a verified phone number, or another address they've added. Sending through Messages to their iPhone number usually matches. An address that isn't attached, like an old work email, can't be accepted. How clear is the failure? **Partly resolved:** the owner's screen now says "Use the email or phone number they use with Apple." An unattached phone number gets Apple's verification screen (Phase 0); an unattached email address is still to check.
5. ~~**Branch plan.**~~ **Decided 2026-12-01:** PR #15 ships only the key list and Add My Key (Phase 1). iCloud sharing is built on `feature/share-import-key-cloudkit`.
6. **Our own invitation link (shelved 2026-12-05).** Sending `https://davidbettis.com/open-cookbook/invite#<iCloud link>` instead of the bare iCloud link would open the app from more places (a universal link, plus a page with an **Open in Open Cookbook** button using a custom scheme, and an App Store link). It needs `/.well-known/apple-app-site-association` at the domain root and the Associated Domains entitlement, and its behavior on Mac is untested. Shelved in favor of **Open an Invitation…** (AC-C.9); revisit before the App Store release.

## Risks

| Risk | Mitigation |
|---|---|
| The recipient's Apple Account doesn't match the handle the owner sent to | Clear "sent to a different Apple Account" message; the owner can resend to the phone number or email the recipient uses with Apple (Open Question 4) |
| The schema isn't deployed to Production, so sharing fails in TestFlight or the App Store | Deployed 2026-12-05; a TestFlight row in the manual matrix confirms it |
| The owner never reopens the app, or reinstalls it and loses the log, so records stay in their iCloud | The weekly launch check deletes expired records the device doesn't know about (AC-D.4). Records are encrypted, only the invited person could open them, and the recipient's app refuses expired ones |
| Scene-delegate plumbing interferes with SwiftUI's lifecycle or `onOpenURL` | Phase 0 spike, and a regression test for file opening |
| Both people need iCloud | Most people already have it; show clear "Sign in to iCloud" messages |
| The spending limit only takes effect about a minute later (Phase 0 of the old spec) | Unchanged; the setup steps and the PRD already accept this |
