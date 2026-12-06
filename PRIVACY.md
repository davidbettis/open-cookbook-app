---
title: "Open Cookbook - Privacy Policy"
layout: base
---

# Privacy Policy for Open Cookbook

Last updated: 2026-12-06

## No Data Collection by Us

Open Cookbook does not collect, store, transmit, or share any personal information or usage data with us, the app developers. We respect your privacy and have designed our app to operate entirely on your device.

What This Means:

* No analytics or tracking
* No advertising networks
* No crash reporting that sends data to us
* No user accounts or authentication
* No data stored on external servers controlled by us
* All processing happens locally on your device, except for the optional Import features (see below)

## Your Recipe Data

Open Cookbook allows you to create and store recipes within the app. This recipe data is yours and stays with you. We, the developers and maintainers of Open Cookbook, have no access to it.

You can choose where your recipe data is stored:

* **On your device:** Your recipes are stored locally and remain entirely on your device.
* **On iCloud Drive:** If you choose to store your recipes on iCloud Drive, your recipes are stored in your personal Apple account for backup and syncing across your devices. This data is subject to Apple's privacy policy, and we have no access to it.

## Import from Website (Optional)

Open Cookbook includes an optional feature that lets you import recipes from websites using the Anthropic Claude API. This feature is entirely opt-in and requires you to provide your own Anthropic API key.

**When you use this feature:**

* The URL you enter is sent to Anthropic's API servers, where Claude visits the web page and extracts the recipe content.
* Your API key is sent to Anthropic to authenticate the request.
* No other personal data is sent — only the URL and your API key.

## Import from Photo (Optional)

Open Cookbook includes an optional feature that lets you import recipes from photos (such as cookbook pages, handwritten recipes, or screenshots) using the Anthropic Claude API. This feature is entirely opt-in and requires you to provide your own Anthropic API key.

**When you use this feature:**

* The photo you select or capture is sent to Anthropic's API servers, where Claude analyzes the image and extracts the recipe content.
* Your API key is sent to Anthropic to authenticate the request.
* No other personal data is sent — only the image and your API key.
* The photo is not stored by Open Cookbook after the import is complete.

## Anthropic API Key and Data Processing

The Import from Website and Import from Photo features both use the Anthropic Claude API. The following applies to both features:

**How your API key is stored:**

* Your API key is stored in iCloud Keychain, Apple's end-to-end encrypted credential storage, so it's available on all your devices signed in to your Apple Account. If iCloud Keychain is turned off, the key stays in the Keychain on your device. It is never stored in plain text or transmitted to us.
* You can keep more than one key. Each key's Keychain item also holds a short description so Settings can tell the keys apart: its last four characters, when you added it, the name of the person who shared it (if someone did), and a one-way fingerprint used to spot the same key added twice. The Keychain also remembers which key imports use. The full key is never stored outside the Keychain.
* Removing a key removes it from all your devices.
* When you add a key, Open Cookbook checks it with Anthropic before saving it. That check goes only to Anthropic.
* Once a day at most, when you import, Open Cookbook uses your key to ask Anthropic which Claude models it can use, so imports use the newest version of the model you chose. Only your key is sent, and only to Anthropic.
* We have no access to your API key.

**Third-party data processing:**

* Recipe extraction is performed by Anthropic's Claude API. When you use these features, the data you provide (URLs or photos) and the content Claude processes are subject to [Anthropic's privacy policy](https://www.anthropic.com/privacy) and [usage policy](https://www.anthropic.com/policies/usage-policy).
* We do not receive, log, or have access to any data exchanged between your device and Anthropic's servers.

**If you do not use these features**, no data is ever sent to Anthropic or any other third-party AI service.

## Sharing a Claude Key (Optional)

You can share a Claude API key with a friend or family member so they can import recipes, billed to your Anthropic account. This uses Apple's iCloud sharing, and nothing passes through servers we control.

**When you share a key:**

* You enter the email address or phone number the other person uses with Apple. Apple uses it to find their Apple Account and to limit the invitation to that account.
* The key is saved in your own private iCloud database, end-to-end encrypted, so Apple can't read it. Only the person you invited can open it.
* You send the invitation link yourself, with Messages, Mail, or any app you choose.
* Before sharing, Open Cookbook checks the key with Anthropic. That check goes only to Anthropic.
* Once the person adds the key, or the invitation expires after 7 days, Open Cookbook deletes it from your iCloud the next time it checks.
* Your device keeps a list of who you've shared with: the email address or phone number you entered, the name on their Apple Account once they accept, the key's last four characters, a one-way fingerprint used to warn you if you share the same key twice, and the dates. It never includes the full key, and it stays on your device.

**When someone shares a key with you:**

* Opening the invitation shows the sharer's name from their iCloud account. Nothing is saved until you choose **Add Key**.
* The key is checked with Anthropic, then stored in your iCloud Keychain like a key you entered yourself, so it's on all your devices.
* Your imports are billed to the person who shared the key, and they can turn it off at any time in their Anthropic account.

iCloud sharing is subject to [Apple's privacy policy](https://www.apple.com/legal/privacy/). We have no access to shared keys, invitations, or the people you share with.

## Images in Recipes

You may choose to include images in your recipes by providing URLs to external image sources. When the app renders these images, it retrieves them directly from those external servers. Those servers may see standard web request information (such as your IP address), but this is not collected or controlled by us.

## Children's Privacy

Since we do not collect any data from users, our app is safe for users of all ages, including children under 13.

## Changes to This Policy

If we ever change our data practices, we will update this privacy policy and notify users through an app update.

## Contact

If you have questions about this privacy policy, please contact us at: opencookbook@davidbettis.com
