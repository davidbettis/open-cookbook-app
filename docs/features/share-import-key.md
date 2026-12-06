# PRD: Share an Import Key

**Status:** Implemented; device testing in progress. The spec is [../specs/share-import-key-cloudkit.md](../specs/share-import-key-cloudkit.md).
**Date:** 2026-11-29 (revised 2026-12-05)
**Related:** [import-recipes.md](import-recipes.md), [../specs/import.md](../specs/import.md), [../PRD.md](../PRD.md)

---

## 1. Executive Summary

Importing recipes in Open Cookbook needs a Claude API key, which each person currently supplies themselves. This feature lets a key owner give someone they trust access to recipe import, paid for by the owner, with a cap on how much it can cost. Nothing is built into the app binary and no backend of ours is involved.

The owner creates a separate workspace in the Claude Console, sets a spending limit on it, and creates an API key there. In Open Cookbook, they enter the recipient's email address or phone number, the one the recipient uses with Apple, and the key. The app saves the key, end-to-end encrypted, in the owner's own iCloud and shares it with that one Apple Account. The owner sends the link with Messages, Mail or any other app. The recipient taps it, sees who is sharing and who pays, and taps **Add Key**. The key is saved to their iCloud Keychain, the same as a key they had typed in, so it reaches all their devices from one invitation. The owner can stop the access at any time by disabling the key in the Console.

## 2. Problem Statement

- Recipe import (from websites and photos) is one of the app's most useful features, and it only works with a Claude API key. Most people who would enjoy the app will never sign up for an API account.
- The owner wants to give a specific trusted person import access paid for by the owner, without:
  - giving away their main API key, which has no spending cap and can't be revoked separately
  - building a key or "gift code" secret into the app, where anyone could extract it by reverse-engineering
  - running a server, which would break the README promise of "no cloud services we operate"
- The app already lets anyone add a key in Settings, so the plumbing exists. What's missing is a safe, low-friction way to hand over a key: typing a 100+ character `sk-ant-…` string on a phone is error-prone, and a key sent as plain text works for anyone who sees the message.

## 3. Target Users

| User | Description | Needs |
|------|-------------|-------|
| **Key owner** | Has an Anthropic account and is comfortable in the Console. Expects to share with one or a few trusted people. | Send a capped key to one person quickly, without the app keeping the shared key around afterwards. Clear guidance never to share their main key. See who has received a key. |
| **Recipient** | A trusted friend or family member. Not technical, and has no Anthropic account. May use iPhone, iPad, or Mac. | Add the key in seconds without typing it. Understand that someone else is paying for their imports. Get a clear message when the shared key stops working. |

## 4. Success Metrics

| Metric | Target |
|--------|--------|
| Time from receiving the link to the first successful import (recipient) | Under 2 minutes, with no characters typed by hand |
| Time from having a capped workspace key to sending the link (owner) | Under 1 minute |
| API keys or key-derived secrets in the repo or app binary | Zero (checked in code review and with `strings` on the built app) |
| Shared keys written to logs, analytics, or the owner's Keychain | Zero |
| A forwarded or intercepted link that works for someone other than the invited person | Never |
| Recipient sees an actionable message when the key is revoked or over its limit | 100% of those failures; never a generic "unknown error" |
| A shared key added without the recipient's confirmation | Never |

## 5. Core Features

The spec has the full acceptance criteria. In summary:

1. **Claude Keys screen.** Settings has one **Claude Keys** row. Its screen has **Your Keys** (the key list, and **Add Key…** for your own key or a pasted invitation) and **Shared by You**.
2. **Share a key (owner).** Setup steps for the Console, the recipient's email or phone number, and the key. The key is verified with Anthropic, saved encrypted in the owner's iCloud, and shared with that Apple Account only. **Send Link…** sends it with any app. Sharing a key the owner uses, or one already sent to someone else, prompts a warning.
3. **Add a shared key (recipient).** Tapping the link opens the app and shows the sender's iCloud name, the masked key, and who pays, before anything is accepted. **Add Key** verifies and saves it. Where tapping the link opens a browser instead (Mac), the link can be pasted into **Open an Invitation…**.
4. **Shared by You (owner).** Each invitation shows as Waiting, Received or Expired. Received and expired invitations are deleted from iCloud, so their links stop working; this also runs quietly when the app starts. Waiting invitations can be canceled.
5. **Shared key status and errors (recipient).** Each key in the list shows who shared it. Import errors name the sharer: "The key shared by *{from}* no longer works. Ask them to send a new one." and the spending-limit equivalent.
6. **Several keys (Feature 7 in the spec).** People can keep more than one key and choose which one imports use. Adding a shared key never replaces their own.
7. **Keys on every device.** Keys, their details, and which one imports use are kept in iCloud Keychain, so a key added on one device (typed in or from an invitation) is ready on the person's others. Removing a key removes it everywhere.

## 6. Non-Functional Requirements

### Security and privacy
- No API key or other secret is ever compiled into the app or committed to the repo.
- Shared keys never reach logs, crash reports, analytics, or the owner's persistent storage.
- The key travels only through the owner's and recipient's iCloud, end-to-end encrypted, and to `api.anthropic.com` for verification. Nothing goes to any service of ours.
- Only the invited Apple Account can open an invitation. Apple's servers check this, not the app.
- Every shared key requires explicit confirmation in the app before it's saved.
- **Accepted risks:**
  - Once received, the key is an ordinary key on the recipient's device. The workspace spending limit and the ability to disable the key in the Console cover this.
  - The invitation goes to whoever controls that email address or phone number with Apple. The owner sees the accepting account's name.
- `PRIVACY.md` describes key sharing.

### Usability and accessibility
- All new screens support Dynamic Type, Dark Mode, and VoiceOver.
- Error and warning text is written for non-technical people and avoids API terms like "401".

### Platform
- Works on iPhone, iPad, and Mac ("Designed for iPad"). Use `ProcessInfo.processInfo.isiOSAppOnMac`, never `#if os(macOS)`.
- Builds with Swift 6 strict concurrency and no new warnings.
- Both people need iCloud. The CloudKit schema must be deployed to Production before TestFlight or App Store builds.

### Testing (per CLAUDE.md)
- Unit tests (Swift Testing) for every view model, with a fake sharing service.
- A manual matrix on real devices signed in to different Apple Accounts, including Mac and TestFlight. See the spec.

## Out of Scope

- Gift codes, redemption servers, or any backend proxy
- Per-recipient limits or usage tracking inside the app (use Console workspace limits instead)
- Our own invitation links on a hosted domain (shelved; see the spec's Open Questions)
- Apple Intelligence import (tracked separately on `feature/apple-intelligence-import`)

## Open Questions & Risks

1. **Spend-limit error shape.** Which HTTP status and error body does the API return when a workspace hits its spending limit? The error messages have to tell this apart from other 400/429 errors. Confirm with a test workspace that has a tiny limit.
2. **Recipient without the app.** What Apple's link shows when Open Cookbook isn't installed, especially before it's on the App Store.
