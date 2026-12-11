# Release History

1.0.10
- Keep several Claude keys and choose which one imports use in Settings. Each key shows its last four characters and when it was added
- New keys are checked with Anthropic before they're saved
- Clearer import messages when a key is invalid or has reached its spending limit
- Share a Claude key with friends or family: enter the email or phone number they use with Apple, and send them the link. Only their Apple Account can open it, and the key is end-to-end encrypted in your iCloud
- See who you've shared with, whether they've added the key, and cancel invitations they haven't opened
- Hand over an invitation in person: show it as a QR code to scan with the iPhone camera, or save it to Photos as a card to print. Invitations waiting to be opened can be sent again or shown as a QR code, and show when they expire
- When sharing a key, tap the eye to check it. Deleting clears the whole key
- Recipients see who is sharing and who pays before adding the key. On a Mac, an invitation link can also be pasted into Settings → Claude Keys → Add Key → Open an Invitation
- Claude keys now have their own screen in Settings
- Claude keys sync to your other devices with iCloud Keychain, so a key added on one is ready on all of them
- Choose Haiku, Sonnet or Opus for imports. Imports always use the newest version of that model, with no app update needed
- Keep recipes in iCloud Drive with one tap: setup and Settings offer an Open Cookbook folder that's on all your devices and shows in Files like Pages or Numbers
- bug: library could stay on "Loading recipes" after iCloud had finished downloading them, most often on first setup
- bug: switching back to the Recipes tab flashed the loading banner

1.0.9
- bug: library could hang on "Loading 0 of N recipes..." at launch, most often on Mac with a large iCloud folder
- bug: library stopped noticing recipes added, changed, or removed outside the app

1.0.8
- bug: app won't startup with large libraries. refresh the library based on filesystem events, don't block at startup
- allow copying parts of of the recipe in the detail view

1.0.7
- Fixed a bug when importing recipes via photo/video

1.0.6
- Add "Choose Files" button for importing recipe photos from disk on macOS
- Add help text to Settings display options and import section
- Widen iPad ingredient panel from 25% to 33% in split view
- Sort tag filter chips by recipe count descending
- Display and scale supplemental amounts (e.g., "1 oz (28 g)") alongside primary amounts when adjusting portions
- Preserve supplemental amounts through recipe edit and markdown edit save cycles
- Add validation warning in ingredient form when amount can't be parsed (e.g., missing space between number and unit)

1.0.5
- Support importing recipes from multiple photos (up to 5) for multi-page cookbook spreads, from both photo library and camera
- Camera now offers "Take Another" after each capture to quickly photograph multiple pages
- Move Edit button into the "..." overflow menu in recipe detail view
- Update tag vocabulary: add bread to baking, remove brunch
- Hide custom tag list in recipe form tag picker (custom tag input field remains)

1.0.4
- Update tag vocabulary: add baking category (cake, cookies, pie), add southern/bbq, simplify cuisine to broad flavor profiles
- Add recipe sharing: share recipes via iMessage (as readable text), AirDrop, or email (as .recipemd file attachment)
- Add "Copy Recipe" option in recipe detail overflow menu
- Add "Paste Recipe" option in the + menu to import a recipe from the clipboard
- Register .recipemd file type so "Open in Open Cookbook" appears when receiving recipe files
- Add import preview with edit form when opening shared recipes

1.0.3
- Add curated tag vocabulary with categories (cuisine, meal, method, diet, protein) and AI-biased suggestions based on usage frequency
- Add structured tag picker with category sections, search, usage counts, and custom tag support
- Add bulk tag editing: select multiple recipes and add or remove tags at once
- Add local default folder option during onboarding
- Add warning banner on Instructions tab when ingredient amounts are detected that won't scale with portion adjustments
- Use slash fractions instead of unicode fractions in AI recipe import

1.0.2
- Add the ability to import a recipe from a website
- Add the ability to import a recipe from a photo (camera or photo library)
- Leverages Claude API (API key needed) to do the extraction
- Uses Claude web helper tool to fetch the website
- Uses Claude vision API to extract recipes from photos

1.0.1
- Add ingredient groups (e.g. one group for a sauce, another group for the core of the dish)
- Add instruction groups (parallel to ingredient groups, but for instructions)
- Add support to view/edit raw markdown. Power user feature only. Hidden behind a "..." menu
- Add optional feature to force quantities into fractions or decimals

1.0 - initial release
- Recipe library stored locally on device
- Create/edit/delete recipes
- Add and search by tags
- Add optional feature to number instructions, if not already present
