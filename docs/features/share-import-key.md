# PRD: Share an Import Key by QR Code

**Status:** Superseded 2026-12-01. QR delivery was dropped in favor of iCloud sharing; see [../specs/share-import-key-cloudkit.md](../specs/share-import-key-cloudkit.md). Users, problem and goals still apply.

> **As built (2026-12-05):** the owner enters the recipient's Apple email or phone number, and the app creates an iCloud invitation that only that Apple Account can open. The owner sends the link with any app. The recipient taps it, sees who is sharing and who pays, and taps **Add Key**; the key is verified with Anthropic and saved to their Keychain. The owner's app deletes the invitation once it's accepted or expired. There's no QR code, no custom URL scheme, and no name field. Sections 5 onward describe the QR design and are kept for history; the spec is the source of truth.
**Date:** 2026-11-29
**Related:** [import-recipes.md](import-recipes.md), [../specs/import.md](../specs/import.md), [../PRD.md](../PRD.md)

---

## 1. Executive Summary

Importing recipes in Open Cookbook needs a Claude API key, which each person currently supplies themselves. This feature lets a key owner give someone they trust access to recipe import, paid for by the owner, with a cap on how much it can cost. Nothing is built into the app binary and no backend is involved.

The owner creates a separate workspace in the Anthropic Console, sets a spend limit on it, and creates an API key there. Open Cookbook turns that key into a QR code. The recipient adds the key to their app in one of three ways:

- scanning the code inside Open Cookbook
- scanning it with the system Camera app, which opens Open Cookbook through a link
- picking a screenshot or image of the code (this route covers Mac)

The key is saved to the recipient's Keychain, the same as a key they had typed in. The owner can stop the access at any time by disabling the key in the Console.

## 2. Problem Statement

- Recipe import (from websites and photos) is one of the app's most useful features, and it only works with an Anthropic API key. Most people who would enjoy the app will never sign up for an API account.
- The owner wants to give a specific trusted person import access paid for by the owner, without:
  - giving away their main API key, which has no spending cap and can't be revoked separately
  - building a key or "gift code" secret into the app, where anyone could extract it by reverse-engineering
  - running a server, which would break the README promise of "no cloud services we operate"
- The app already lets anyone paste a key into Settings, so the plumbing exists. What's missing is a safe, low-friction way to hand over a key: typing a 100+ character `sk-ant-…` string on a phone is error-prone, and sending it as text makes mistakes easy.

## 3. Target Users

| User | Description | Needs |
|------|-------------|-------|
| **Key owner** | Has an Anthropic account and is comfortable in the Console. Expects to share with one or a few trusted people. | Generate a shareable code from a capped key quickly, without the app keeping the shared key around afterwards. Clear guidance never to share their main key. |
| **Recipient** | A trusted friend or family member. Not technical, and has no Anthropic account. May use iPhone, iPad, or Mac. | Add the key in seconds without typing it. Understand that someone else is paying for their imports. Get a clear message when the shared key stops working. |

## 4. Success Metrics

| Metric | Target |
|--------|--------|
| Time from receiving a QR code to the first successful import (recipient) | Under 2 minutes, with no characters typed by hand |
| Time from having a capped workspace key to showing a QR code (owner) | Under 1 minute |
| API keys or key-derived secrets in the repo or app binary | Zero (checked in code review and with `strings` on the built app) |
| Shared keys written to logs, analytics, or the owner's Keychain | Zero |
| Recipient sees an actionable message when the key is revoked or over its limit | 100% of those failures; never a generic "unknown error" |
| Silent key replacement (a link or scan changes the stored key without confirmation) | Never |

## 5. Core Features

### Shared payload format

All three ways of adding a key (in-app scan, Camera link, image) use a single payload: a URL that is also the content of the QR code.

```
opencookbook://import-key?v=1&provider=claude&key=<api-key>&from=<display-name>
```

| Parameter | Required | Notes |
|-----------|----------|-------|
| `v` | Yes | Payload version. It's `1` for now. If a version is unknown, the recipient is asked to update the app. |
| `provider` | Yes | `claude` for now. Leaves room for other providers later. |
| `key` | Yes | The API key, percent-encoded with `URLComponents`. |
| `from` | No | Who shared it (for example "David"). Shown to the recipient. Limited to 40 characters. |

The payload contains no model choice, expiry, or other settings. Spend limits and expiry are enforced in the Anthropic Console, not by the app.

---

### Feature 1: Generate a Share Code (P0)

**User story:** As a key owner, I want to paste a capped workspace key and get a QR code, so that I can give import access to someone without typing or texting a raw key.

**Entry point:** Settings → Import Recipe → **Share an Import Key…**

**Acceptance criteria:**
- [ ] The screen opens with brief setup steps and a link to the Anthropic Console:
  1. Create a new workspace for this person.
  2. Set a monthly spend limit on it.
  3. Create an API key in that workspace.
- [ ] A prominent warning says: "Never share your main key. Anyone with this code can use it until you disable it in the Console."
- [ ] Has a secure field for the key (with the same show/hide toggle as Settings) and an optional "Your name" field that fills in `from`.
- [ ] Rejects input that doesn't look like an Anthropic key (empty, wrong prefix, contains whitespace) with an inline error.
- [ ] If the pasted key matches the owner's own key stored in the Keychain, asks for explicit confirmation before going on ("This is the key this app uses. Share your main key anyway?"). Cancel is the default.
- [ ] A **Verify & Create Code** button checks the key with `AnthropicAPIService.verifyAPIKey`. On success, the app shows a QR code (Core Image `CIQRCodeGenerator`, error correction level M) big enough to scan from another device.
- [ ] Under the code, shows the recipient-facing summary (from name and masked key `sk-ant-…abcd`) and a reminder to share it privately.
- [ ] **Share…** (`ShareLink`) sends the QR code as an image, and **Copy Link** copies the `opencookbook://` URL, for sending through a private channel.
- [ ] The shared key exists only in memory for that screen. It isn't written to the Keychain, `UserDefaults`, or disk, and is cleared when the screen closes.
- [ ] When the app goes to the background, the QR code is hidden behind a "Tap to show" overlay so it doesn't show in the app switcher.

### Feature 2: Scan a Share Code in the App (P0)

**User story:** As a recipient, I want to scan the code I was given from inside Open Cookbook, so that the key goes straight into the app.

**Entry point:** Settings → Import Recipe → **Add Shared Key…** → **Scan QR Code**

**Acceptance criteria:**
- [ ] Opens a live camera scanner (VisionKit `DataScannerViewController`, QR only) when `DataScannerViewController.isSupported && isAvailable`.
- [ ] Ignores QR codes that aren't `opencookbook://import-key` payloads and keeps scanning, with a hint like "This isn't an Open Cookbook key code".
- [ ] A valid code stops the scanner and opens the **Confirm Shared Key** sheet (Feature 5).
- [ ] If camera permission is denied, explains why and links to iOS Settings. The existing `NSCameraUsageDescription` is updated to mention scanning codes.
- [ ] Where the live scanner isn't supported (for example on Mac), the scan option is hidden and the image option (Feature 4) is shown first.

### Feature 3: Add a Key from the System Camera (P1)

**User story:** As a recipient, I want to point my iPhone's Camera at the code and tap the banner, so that I don't need to know where the scanner is in Settings.

**Acceptance criteria:**
- [ ] The app registers the `opencookbook` URL scheme (`CFBundleURLTypes`).
- [ ] `onOpenURL` in `OpenCookbookApp` checks the scheme before doing anything else. `opencookbook://import-key` goes to key handling. File URLs keep going to `IncomingRecipeHandler` as they do now.
- [ ] Opening the link never saves a key directly. It always shows the **Confirm Shared Key** sheet (Feature 5).
- [ ] If the app is still onboarding (no folder chosen yet), the key payload is held and the confirmation is shown after onboarding finishes. This works like the existing queued-recipe handling.
- [ ] Invalid or malformed links show a "This link isn't a valid Open Cookbook key" alert and change nothing.
- [ ] The full URL is never logged. Logs record only the event, for example "received import-key link, v=1".

### Feature 4: Add a Key from an Image (P0)

**User story:** As a recipient on Mac (or anyone who was sent a screenshot), I want to pick an image of the code, so that I can add the key without a camera.

**Entry point:** Settings → Import Recipe → **Add Shared Key…** → **Choose Image…**

**Acceptance criteria:**
- [ ] Offers a photo picker (`PhotosPicker`) and, on Mac (`ProcessInfo.processInfo.isiOSAppOnMac`), a file chooser (`fileImporter`, images only), matching the existing photo-import pattern.
- [ ] Finds QR codes in the image with Vision (`VNDetectBarcodesRequest`, symbology `.qr`).
- [ ] If one valid payload is found, opens the **Confirm Shared Key** sheet. If none is found: "No Open Cookbook key code found in this image." If several valid payloads are found, uses the first and logs a debug note.
- [ ] Also works with an image dragged in on Mac and with a screenshot of the owner's QR screen.

### Feature 5: Confirm and Save a Shared Key (P0)

**User story:** As a recipient, I want to see who shared a key and approve it before it's saved, so that a stray code or link can't change my settings without my knowledge.

**Acceptance criteria:**
- [ ] The sheet shows "*{from}* is sharing recipe import with you", or "Someone is sharing…" if `from` is missing.
- [ ] Shows the masked key (`sk-ant-…abcd`) and a plain-language note: "Imports will be billed to the person who shared this key. They can turn it off at any time."
- [ ] If a key is already stored, warns: "This will replace your current API key." The confirm button then reads **Replace Key**.
- [ ] Pressing confirm verifies the key with `verifyAPIKey` and shows progress while that runs.
  - On success: saves to the Keychain under the existing `anthropic-api-key` item, sets the import provider to Claude, keeps the current model choice, and shows "Recipe import is ready."
  - On failure: shows the reason (invalid key, network error) and **saves nothing**.
- [ ] Saves the sharer's name (`from`) in `UserDefaults` as `sharedKeyFrom`. It isn't secret. Typing or pasting a different key in Settings by hand clears it.
- [ ] Cancel leaves everything as it was.

### Feature 6: Shared Key Status and Errors (P1)

**User story:** As a recipient, I want to know my import access is shared and what to do when it stops working.

**Acceptance criteria:**
- [ ] When `sharedKeyFrom` is set, the Settings Import section shows "Shared by *{from}*" with a **Remove Shared Key** button, which removes the key from the Keychain and clears `sharedKeyFrom`.
- [ ] When an import fails because the key is revoked (401), the error names the sharer: "The key shared by *{from}* no longer works. Ask them for a new code."
- [ ] When an import fails because the workspace spend limit has been reached, the error says: "*{from}*'s shared key has reached its spending limit for now. Ask them to raise it, or try again later."
- [ ] These messages are only used when `sharedKeyFrom` is set. People using their own key keep the existing messages.

## 6. Non-Functional Requirements

### Security and privacy
- No API key, code, or other secret is ever compiled into the app or committed to the repo.
- Shared keys never reach logs, crash reports, analytics, the pasteboard (except when the owner taps **Copy Link**), or the owner's persistent storage.
- The only network call is the verification request to `api.anthropic.com`, which already exists. Nothing goes to any other service.
- Every way of adding a key requires explicit confirmation in the app (Feature 5). This protects against links or codes made by someone else.
- **Accepted risks:**
  - A QR code holds a plain key, so anyone who photographs or receives it can use it. The workspace spend limit and the ability to revoke the key cover this.
  - Another installed app could register the `opencookbook://` scheme and receive Camera-launched links. The in-app scanner and image import aren't affected. Universal links would close this gap, but they need a hosted domain (see Open Questions).
- `PRIVACY.md` is updated to describe key sharing (no new data collected; the key stays on the device in the Keychain).

### Usability and accessibility
- All new screens support Dynamic Type, Dark Mode, and VoiceOver. The QR image has an accessibility label ("QR code for sharing your import key") and isn't the only way to share (**Copy Link** is an alternative).
- Error and warning text is written for non-technical people and avoids API terms like "401".

### Performance
- A QR code is detected within 1 second of being in frame in normal light.
- QR codes are generated instantly; no network is needed after verification.

### Platform
- Works on iPhone, iPad, and Mac ("Designed for iPad"). Mac relies on image import (Feature 4).
- Builds with Swift 6 strict concurrency and no new warnings.

### Testing (per CLAUDE.md)
- Unit tests (Swift Testing) for:
  - building and parsing payloads: round trips, percent-encoding, missing or unknown `v`/`provider`/`key`, oversized `from`, wrong scheme or host
  - key format validation and masking
  - the confirm/save view model: replace vs. new, verification failure saves nothing, `sharedKeyFrom` lifecycle
  - URL routing in `onOpenURL`: key links vs. file URLs
  - mapping shared-key error messages
- A test that generates a QR image and reads it back with Vision.
- Manual test pass on a device with a camera, on Mac with image import, and with the system Camera link.

## 7. Technical Constraints

| Area | Constraint / Approach |
|------|-----------------------|
| Deployment target | iOS 17.6 (app target). All APIs used are available there: `DataScannerViewController` (iOS 16+), `CIQRCodeGenerator`, `VNDetectBarcodesRequest`, `ShareLink`, `PhotosPicker`. |
| Scanner UI | SwiftUI has no QR scanner, so wrapping `DataScannerViewController` in `UIViewControllerRepresentable` is justified under the "no UIKit when SwiftUI suffices" rule. Its availability depends on hardware (A12+ with a camera) and is checked at runtime. |
| Mac | Runs as "Designed for iPad". Use `ProcessInfo.processInfo.isiOSAppOnMac`, never `#if os(macOS)`. Don't assume the live scanner works on Mac. |
| Key storage | A list of keys (revised 2026-12-01; this replaced the original one-key rule). Each key is its own `KeychainService` item, and imports use the one the person selects. Adding a shared key adds to the list and never replaces the person's own key. The existing `anthropic-api-key` item moves into the list on first launch. See Feature 7 in the spec. |
| Verification | Reuse `AnthropicAPIService.verifyAPIKey` (a one-token Haiku request). |
| URL handling | `OpenCookbookApp.handleIncomingURL` currently treats every URL as a recipe file. It needs to check the scheme first. |
| Info.plist / build settings | Add `CFBundleURLTypes` for `opencookbook`. Update `NSCameraUsageDescription` (set through `INFOPLIST_KEY_` in the project file). |
| Error typing | New typed errors (for example `SharedKeyError: LocalizedError`) for payload parsing and scanning, following the CLAUDE.md pattern. |
| Architecture | MVVM with `@Observable`: a `ShareKeyViewModel` (owner) and an `AddSharedKeyViewModel` (recipient), and a pure `SharedKeyPayload` value type for encoding and decoding. New code goes in `Features/Settings/` (or a new `Features/KeySharing/`), and the payload type in `Core/`. |
| Anthropic usage | The owner is responsible for all use of keys on their account. The feature is meant for sharing with a few trusted people, not for distributing keys widely. |

## 8. Timeline

Estimates assume one developer working with Claude Code. The phases can be released on their own, in this order.

| Phase | Scope | Estimate |
|-------|-------|----------|
| 1. Foundation | `SharedKeyPayload` encode/parse, validation, masking, typed errors, unit tests | 0.5 day |
| 2. Recipient core | Confirm Shared Key sheet and view model (Feature 5); image import (Feature 4); Settings entry point | 1 day |
| 3. Owner generator | Share an Import Key screen (Feature 1): QR generation, ShareLink, Copy Link, own-key guard, background hiding | 1 day |
| 4. Live scanning and links | In-app scanner (Feature 2); URL scheme and `onOpenURL` routing (Feature 3), including queuing during onboarding | 1 day |
| 5. Status and polish | Shared key status and errors (Feature 6), `PRIVACY.md`, accessibility pass, manual device and Mac testing, `RELEASES.md` | 0.5–1 day |
| **Total** | | **About 4–4.5 days** |

---

## Out of Scope

- Gift codes, redemption servers, or any backend proxy
- Encrypted or passphrase-protected QR payloads
- Expiry, per-recipient limits, or usage tracking inside the app (use Console workspace limits instead)
- Several stored keys or switching between them
- Universal links (would need a hosted domain)
- Apple Intelligence import (tracked separately on `feature/apple-intelligence-import`)

## Open Questions & Risks

1. **Spend-limit error shape.** Which HTTP status and error body does the API return when a workspace hits its spend limit? Feature 6 has to tell this apart from other 400/429 errors. Confirm with a test workspace that has a tiny limit.
2. **Live scanner on Mac.** Is `DataScannerViewController.isSupported` ever true for "Designed for iPad" on Mac? We expect not; Feature 4 covers Mac either way.
3. **URL scheme collision.** Is `opencookbook` already used by another app? Consider a more distinctive scheme, such as `opencookbook-recipemd`.
4. **Universal links later.** If the project ever hosts a domain (for example for the README or privacy page), switching Feature 3 to a universal link would remove the scheme-hijack risk.
5. **Key prefix stability.** Format validation assumes the `sk-ant-` prefix. Keep the check loose (prefix plus no whitespace) so a future key format doesn't lock people out, and rely on `verifyAPIKey` for the real check.
