# Feature Specification: Hand Over a Key Invitation in Person

**Status**: Draft
**Priority**: P2
**Builds on**: [share-import-key-cloudkit.md](share-import-key-cloudkit.md). The invitation, its link and everything about accepting it are unchanged.
**Author**: Claude Code
**Last Updated**: 2026-12-07

## Overview

Today a key owner sends an invitation link with Messages or Mail. This adds a QR code for the same link, so the owner can hand an invitation over in person: on their screen, or as a printed card.

The QR code holds only the invitation link, never the key. The link already opens only for the invited Apple Account, stops working once used, and expires after 7 days, so a lost, photographed or forwarded card is useless to anyone else. The retired QR design in [share-import-key.md](share-import-key.md) put the key itself in the code; that design is not coming back.

### The open question this spec is built around

When the recipient scans the code with the iPhone Camera, does the link open Open Cookbook, or a web page in Safari? Tapping an invitation in Messages opens the app, but the current send message already warns that a link can open a web page instead. **Phase 0 answers this on devices before anything else is built**, and decides whether the code holds the plain iCloud link or an `opencookbook://` link (Feature E).

## User Stories

1. **US-1 (Owner):** As a key owner sitting with someone, I want to show a QR code on my screen, so they can scan it and add the key without my sending them anything.
2. **US-2 (Owner):** As a key owner, I want to print or save a card with the code, so I can give someone a physical invitation.
3. **US-3 (Owner):** As a key owner who closed the invitation screen, I want to get the code back from the invitation's row, so I don't have to create a new invitation.
4. **US-4 (Recipient, non-technical):** As a recipient, I want to point my camera at the code and land in Open Cookbook, ready to add the key.
5. **US-5 (Recipient):** As a recipient whose camera opened a web page, I want to scan the code from inside the app instead.

## Acceptance Criteria

### Feature A: Show QR Code
- [ ] AC-A.1: The **Invitation Ready** sheet has a **Show QR Code** button below **Send Link…**. It opens a sheet with the code, at least 260 pt square on iPhone, black on white with a 4-module quiet zone, drawn with interpolation off so edges stay sharp.
- [x] AC-A.2: The sheet shows only the code and, below it, "Expires: {date, time}". No other text: the owner is with the recipient and explains it.
- [ ] AC-A.3: The code stays black on a white card even in Dark Mode, so cameras can read it.
- [ ] AC-A.4: The code has the accessibility label "QR code for the invitation to {recipient}".
- [ ] AC-A.5: If the code can't be generated, the sheet says "Couldn't create the QR code. Send the link instead." and nothing else changes.

### Feature B: Print or Save Card
- [ ] AC-B.1: The QR code sheet has **Print or Save Card…**, a `ShareLink` with a PNG card. The share sheet supplies Print, Save Image, AirDrop and Files.
- [x] AC-B.1a: The QR code sheet has a **Save to Photos** icon (`square.and.arrow.down`, no text) at the top right, which saves the card to the photo library. It asks only for permission to add photos (`PHPhotoLibrary.requestAuthorization(for: .addOnly)`; `NSPhotoLibraryAddUsageDescription`: "Open Cookbook saves invitation QR codes to your photo library."). After saving the icon becomes a checkmark; if access is off: "Open Cookbook can't add to your photos. Turn it on in Settings › Open Cookbook › Photos." with **Open Settings**.
- [x] AC-B.2: The card shows, top to bottom: "Open Cookbook", "Recipe import, ready to add", the code, "1. Install Open Cookbook from the App Store.", "2. Scan this code with your iPhone camera.", and "Expires: {date, time}".
- [x] AC-B.3: **The card shows no personal information**: not the recipient's email address or phone number, and not the owner's name. Paper gets left around.
- [ ] AC-B.4: The card prints well on Letter and A4 paper and as a photo: portrait, light background, the code at least 2 inches (5 cm) wide when printed full-page.

### Feature C: Scan an Invitation in the App
- [ ] AC-C.1: **Open an Invitation** (Claude Keys → Add Key) gets a **Scan QR Code** button above the link field, shown only when `!isiOSAppOnMac && DataScannerViewController.isSupported && .isAvailable`.
- [ ] AC-C.2: The scanner recognizes QR codes only. A code holding an invitation (Feature E's form or a plain `icloud.com/share/` link, via `CloudKitKeySharing.invitationURL(in:)`) closes the scanner and opens the invitation exactly as pasting does.
- [ ] AC-C.3: Any other code shows "This isn't an Open Cookbook invitation." and scanning continues. The same rejected code isn't reported twice in a row.
- [ ] AC-C.4: The camera permission prompt reads: "Open Cookbook uses the camera to scan invitation codes and photograph recipes." (`INFOPLIST_KEY_NSCameraUsageDescription` in the project's build settings, which photo import already sets to "OpenCookbook uses the camera to photograph recipes for import."; update it in both configurations.)
- [ ] AC-C.5: If camera access is denied, the scanner is replaced by "Camera access is off. Turn it on in Settings › Open Cookbook, or paste the link instead." with an **Open Settings** button.
- [ ] AC-C.6: The footer of **Open an Invitation** changes to: "If an invitation opened a web page instead of Open Cookbook, scan its code here or paste its link."

### Feature D: Send or Show an Invitation Again Later
- [x] AC-D.1: A *Waiting* row in **Shared by You** has two icons on the right: **Send Link Again** (`square.and.arrow.up`), which sends the same link with the same message as **Send Link…**, without creating a new invitation; and **Show QR Code** (`qrcode`), which opens the Feature A sheet. Both are also in the row's context menu ("Send Link Again…", "Show QR Code").
- [x] AC-D.2: Each row shows when it stops working: "Waiting · expires {date, time}", "Received · sent {date}", "Expired {date}".
- [x] AC-D.3: `KeyShareLogEntry` stores the invitation link (`shareURL: URL?`). Entries saved before this change decode with `nil`; the next refresh fills the link in from iCloud (`OutgoingShare.url`, from the `CKShare`), so invitations sent before this change get the icons too.
- [x] AC-D.4: *Received* and *Expired* rows never offer them.

### Feature E: Open Cookbook Link (only if Phase 0 shows the Camera opens Safari)
- [ ] AC-E.1: The app registers the URL scheme `opencookbook`.
- [ ] AC-E.2: The QR code holds `opencookbook://invite?link={percent-encoded iCloud link}` instead of the plain link. **Send Link…** keeps sending the plain iCloud link, which works in Messages.
- [ ] AC-E.3: Opening such a link anywhere (Camera, Safari, Notes) routes to the same handling as an accepted share: the invitation opens over whatever is on screen, through `SharedKeyCoordinator` and `.sharedKeyHost()`.
- [ ] AC-E.4: The `link` value must pass `CloudKitKeySharing.invitationURL(in:)`. Anything else, or any other `opencookbook://` path, is ignored without an alert, since anyone can make such a link.
- [ ] AC-E.5: A link that arrives during onboarding waits in `SharedKeyCoordinator` and appears once a folder is chosen, like an accepted share today.
- [ ] AC-E.6: `handleIncomingURL` checks for the scheme before treating a URL as a recipe file.

## Technical Design

### Architecture

```
Owner                                              Recipient
─────                                              ─────────
InvitationReadySheet ─┐                            iPhone Camera
ShareAccessSection    ├─▶ InvitationQRSheet          │ Phase 0: opens app?  ─▶ userDidAcceptCloudKitShareWith (today)
 (Waiting row)        ┘    ├ QRCodeService.makeImage │ Feature E          ─▶ onOpenURL ─▶ SharedKeyCoordinator
                           └ InvitationCard ─▶ PNG   │ otherwise
                                ShareLink            ▼
                                                   OpenInvitationView ─▶ InvitationScannerView ─▶ open(url)
```

### Code to bring back from `archive/share-import-key-qr`
- `QRCodeService.makeImage(from:scale:)`: generation only. Image decoding (`decodePayloads`) isn't needed, since there's no "choose an image" path.
- `QRScannerView` (`DataScannerViewController` wrapper), renamed `InvitationScannerView`. UIKit is justified because SwiftUI has no scanner.

### New pieces
- **`InvitationQRContent`** (struct): the string the code holds. Built from `CreatedShare.url` or `KeyShareLogEntry.shareURL`, plain or in Feature E's form, chosen by one static flag set after Phase 0. Pure and unit tested.
- **`InvitationQRSheet`** (view): Feature A, plus Feature B's `ShareLink`.
- **`InvitationCard`** (view): Feature B's layout. Rendered with `ImageRenderer` at 3× into a PNG `Transferable`, off the critical path when the sheet appears.
- **`KeyShareLogEntry.shareURL`**: optional, so old JSON decodes. The link alone grants nothing, so `UserDefaults` is acceptable, as it is for the rest of the log.
- **Feature E only:** a `CFBundleURLTypes` entry in Info.plist, and `InvitationLink.parse(_ url: URL) -> URL?` for `opencookbook://invite?link=…`, unit tested.

### Security notes
- The code, the card and the stored link contain only the invitation link. The key is never in any of them, and the existing guarantees (one invited Apple Account, single use, 7-day expiry, owner can cancel) still apply.
- The card carries no names, email addresses or phone numbers.
- Feature E: any app or web page can open an `opencookbook://` link. The handler only ever opens an `icloud.com/share/` link through the normal confirmation screen, so a crafted link can at worst show "This invitation isn't available."
- Another app claiming the `opencookbook` scheme would get only the link, which it can't accept: CloudKit shares are accepted only by the app that owns the container, and only for the invited account.

## Dependencies
| Framework | Use | Availability |
|---|---|---|
| Core Image `CIFilter.qrCodeGenerator()` | The code | iOS 13+ |
| SwiftUI `ImageRenderer` | The card | iOS 16+ |
| VisionKit `DataScannerViewController` | In-app scanning | iOS 16+, A12+, checked at runtime; not on Mac |

## Testing Strategy

### Unit tests
- `InvitationQRContent`: plain and Feature E forms; percent-encoding round-trips through `InvitationLink.parse`.
- `InvitationLink.parse`: accepts a valid invitation; rejects other hosts, other paths, other schemes, a missing or empty `link`, and `http://` lookalikes such as `icloud.com.example.com`.
- `QRCodeService.makeImage`: non-nil for a share URL; output is square and module edges are whole pixels.
- `KeyShareLogEntry`: old JSON without `shareURL` still decodes; new entries round-trip.
- Scanner handling (the view model, not the camera): an invitation code opens; other codes show the hint once.

### Manual matrix (devices)
| # | Case | Expected |
|---|---|---|
| M1 | Phase 0: iPhone Camera scans the plain iCloud link, app installed | Record: app or Safari |
| M2 | Phase 0: same, app not installed | Record what the web page offers |
| M3 | Camera scans a code shown on the owner's iPhone, invited account | Invitation opens; Add Key works |
| M4 | Same code, scanned by a different Apple Account | "This invitation isn't available…" |
| M5 | Print the card on Letter; scan the paper | Same as M3 |
| M6 | In-app scanner, then a non-invitation QR code | Hint once, keeps scanning |
| M7 | Show QR Code from a *Waiting* row after relaunch | Same code as before |
| M8 | Scan after the owner cancels | "This invitation isn't available…" |
| M9 | Mac: Show QR Code and print the card | Works; no scanner button on Mac |

## Implementation Phases
1. **Phase 0 (no app changes shipped):** a debug build with **Show QR Code** holding the plain link; run M1 and M2. Record the results below and decide on Feature E.
2. **Phase 1:** Features A and B, plus Feature E if Phase 0 calls for it.
3. **Phase 2:** Feature C, required if Phase 0 shows Safari opening and Feature E isn't built; otherwise a fallback.
4. **Feature D** was built alongside Phase 0, on request.

## Phase 0 Results
- **M1 (2026-12-11): passed.** The iPhone Camera scanning the plain iCloud link, with the app installed, opened Open Cookbook with the invitation. Feature E isn't needed for this case.
- **M2 (2026-12-11): passed.** Without the app installed, the Camera offers to visit the App Store to see whether Open Cookbook is available for iPhone.
- **Decision:** the plain iCloud link is enough. Feature E (`opencookbook://`) isn't needed, and Universal Links (Open Question 3) add nothing for cards. Feature C (in-app scanner) is only a fallback now.

## Open Questions
1. ~~Does the Camera open iCloud share links in the app?~~ Yes (M1), and without the app it points to the App Store (M2).
2. Should **Show QR Code** turn screen brightness up while it's showing? It helps scanning in bright rooms, but changing brightness needs the window's `UIScreen` and must be restored reliably. Leaning no unless M3 struggles.
3. Universal Links (`https://{domain}/invite#{link}` with an `apple-app-site-association` file) would also help people who don't have the app yet, with a web page pointing to the App Store. They need a domain and static hosting, which relaxes the "no server of ours" rule, and cards stop working if the domain lapses. Out of scope unless cards for people without the app become important.

## Risks
- **A card outlives its invitation.** It stops working after 7 days, when used, or when canceled. The card shows its use-by date; the error on scanning an old one already says to ask for a new invitation.
- **Wrong recipient.** A card made for one person and given to another won't work for them. That's the intended protection, but it should be explained by the existing "sent to a different Apple Account" message.
- **Printed links are long.** iCloud share links are about 70 characters; Feature E's form roughly doubles that with encoding. Level M correction keeps the code dense but readable at 2 inches; M5 verifies it.
