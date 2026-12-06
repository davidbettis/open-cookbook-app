# Feature Spec: Folder Selection

**Priority**: P0 (Must Have)
**Feature ID**: F001

## Description
On first launch, users choose a storage location for their recipes: an Open Cookbook folder in iCloud Drive (when iCloud is on), a default local folder, or a custom folder via the native document picker. The custom picker allows selecting local or iCloud Drive folders. The app persists this selection and monitors the chosen folder for changes.

## User Stories

### US-001: Quick default setup
**As a** new user
**I want** a one-tap setup that creates a folder for me
**So that** I can start using the app immediately without navigating a file picker

### US-004: Recipes on all my devices
**As a** new user
**I want** one tap to keep my recipes in iCloud Drive
**So that** they're on all my devices without finding a folder in a file picker

### US-002: First-time folder selection
**As a** new user
**I want** to select where my recipes are stored
**So that** I have full control over my data

### US-003: Existing RecipeMD user onboarding
**As an** existing RecipeMD user
**I want** to point the app to my existing recipe folder
**So that** I can immediately access my collection

## Acceptance Criteria

- [x] App presents the storage selection screen on first launch
- [ ] The first option is "iCloud Drive". It creates `Documents/Recipes` in the app's iCloud container and selects it. Files and Finder show it as **iCloud Drive › Open Cookbook › Recipes**; the Open Cookbook folder has the app's icon, like Pages or Numbers
- [ ] When iCloud is off, the option is still shown; choosing it explains how to turn on iCloud Drive and offers Open Settings (apps can only open the Settings app, not its iCloud screen). Back in the app, setup finishes on its own once iCloud is on
- [ ] Settings shows the folder as "iCloud Drive › Open Cookbook › Recipes"
- [ ] Settings › Change Folder Location offers "Use Open Cookbook in iCloud Drive" unless that is already the folder
- [ ] Recipes iCloud hasn't downloaded yet are listed and downloaded, including hidden `.Name.md.icloud` placeholders
- [x] Option 1 ("On This iPhone Only", or iPad or Mac; subtitle "Deleted if you delete the app") auto-creates `Documents/Recipes` and selects it
- [x] Option 2 ("Choose a Folder") opens the native document picker
- [x] Document picker allows selecting local or iCloud Drive folders
- [x] Selected folder path is persisted via security-scoped bookmark in UserDefaults
- [x] App's Documents folder is visible in Files app via UIFileSharingEnabled and LSSupportsOpeningDocumentsInPlace
- [x] User can change folder location in Settings
- [x] Settings folder picker defaults to the currently selected folder
- [x] App handles permission errors gracefully with clear messaging

## Technical Requirements

### Implementation Details
- Auto-create default local folder with `FileManager.default.createDirectory(at:withIntermediateDirectories:true)`
- Use `UIDocumentPickerViewController` for the "Choose a Folder" option
- Store bookmark data for security-scoped resource access
- `UIFileSharingEnabled` and `LSSupportsOpeningDocumentsInPlace` in Info.plist to expose Documents in Files app
- iCloud Drive entitlement enabled in Xcode project for users who choose an iCloud Drive folder via the picker

### Open Cookbook folder in iCloud Drive
- Container `iCloud.com.opencookbook.OpenCookbook`, already in the entitlements (`CloudDocuments` and `CloudKit` services) and shared with key sharing
- `NSUbiquitousContainers` in Info.plist makes the container's `Documents` folder public (`NSUbiquitousContainerIsDocumentScopePublic`) and names it "Open Cookbook" (`NSUbiquitousContainerName`)
- **iCloud reads `NSUbiquitousContainers` only when the build number (`CFBundleVersion`) changes.** The build number was always 1, so devices that installed the app before the key was added never showed the folder. Bump `CURRENT_PROJECT_VERSION` whenever these keys change, above any build number already uploaded: Xcode's "Manage Version and Build Number" option rewrites build numbers on upload, so App Store builds can be higher than the project's
- Resolve the container with `FileManager.url(forUbiquityContainerIdentifier:)` off the main thread; the first call can be slow
- Recipes go in `Documents/Recipes`, shown as iCloud Drive › Open Cookbook › Recipes
- The folder is saved with the same bookmark as any other folder

### Security
- Security-scoped bookmarks must be properly managed
- Handle permission revocation gracefully

### Error Handling
- **Folder creation failure** (local) → show alert: "Could not create folder. Please check available storage and try again."
- **User cancels document picker** → return to storage selection screen
- **Permission denied** → show alert with instructions to grant access in Settings
- **Invalid folder selected** → show error and return to storage selection screen

## UI/UX Requirements

### First Launch Flow
1. Welcome screen explaining OpenCookbook and the RecipeMD format
2. Storage selection screen with these options:
   - **"iCloud Drive"** — creates and selects iCloud Drive › Open Cookbook › Recipes; if iCloud is off, explains how to turn it on
   - **"On This iPhone Only"** — creates `Documents/Recipes`
   - **"Choose a Folder"** — launches native document picker (supports local and iCloud Drive folders)
3. Once a folder is chosen, go straight to the library. There's no confirmation screen; Settings shows the folder

### Settings Integration
- Settings screen has "Change Folder Location" option
- Folder picker defaults to the currently selected folder
- Changing folder shows warning about switching collections
- Confirmation dialog before switching

## Dependencies
- UIDocumentPickerViewController (UIKit bridge) for custom folder selection
- FileManager for folder creation and bookmark storage
- iCloud Drive entitlement (for users who select iCloud Drive folders via picker)

## Test Cases

### TC-001: Select default local folder
1. Launch app for first time
2. Tap "Get Started" on welcome screen
3. Verify storage selection screen appears with two options
4. Tap "On This iPhone Only"
5. Verify `Documents/Recipes` is created
6. Verify folder path is saved via security-scoped bookmark
7. Verify app proceeds to main screen

### TC-002: Pick custom local folder
1. Launch app for first time
2. Tap "Get Started", then "Choose a Folder"
3. Select a local folder in the document picker
4. Verify folder path is saved
5. Verify app proceeds to main screen

### TC-003: Pick iCloud Drive folder
1. Launch app for first time (iCloud signed in)
2. Tap "Get Started", then "Choose a Folder"
3. Navigate to iCloud Drive and select or create a folder
4. Verify folder path is saved
5. Verify app proceeds to main screen
6. Verify folder is visible in Files app under iCloud Drive

### TC-004: Cancel document picker
1. Launch app for first time
2. Tap "Get Started", then "Choose a Folder"
3. Cancel the document picker
4. Verify user is returned to the storage selection screen

### TC-005: Folder creation failure
1. Simulate a write-protected or full-disk scenario
2. Tap "On This iPhone Only"
3. Verify appropriate error alert is shown
4. Verify user remains on the storage selection screen

### TC-006: Change folder in Settings
1. Navigate to Settings
2. Tap "Change Folder Location"
3. Verify folder picker opens to the currently selected folder
4. Select different folder
5. Verify confirmation dialog appears
6. Confirm change
7. Verify new folder is loaded

### TC-007: Local folder visible in Files
1. Select "On This iPhone Only" during onboarding
2. Open Files app on iPhone
3. Navigate to On My iPhone > Open Cookbook
4. Verify the Recipes folder is visible
