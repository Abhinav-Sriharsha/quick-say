# QuickSay

Say "spent 6.70 on a shake" and it is saved. Same for reminders and notes.
A small pixel animal, or just a pair of eyes, lives in your Dynamic Island.

## Put it on your iPhone

You need a Mac with Xcode and an iPhone on iOS 18 or newer.

1. In Xcode, choose **Integrate > Clone…** and clone this repository.
2. Create `Config/Local.xcconfig` with your own app ID and team (this file stays on your Mac):

   ```
   QUICKSAY_BUNDLE_ID = com.yourname.quicksay
   DEVELOPMENT_TEAM = ABCDE12345
   ```

   Your team ID is the 10-character code in an older copy of the project:
   `grep -m1 DEVELOPMENT_TEAM QuickSay.xcodeproj/project.pbxproj`
3. Plug in your iPhone, pick it at the top of the window, and press Run.
4. If the phone asks, turn on Developer Mode (Settings > Privacy & Security) and trust your
   account (Settings > General > VPN & Device Management).

With a free Apple account the app stops opening after 7 days. Press Run again to renew it.

## Getting a new version

Choose **Integrate > Pull…** in Xcode, then press Run. Each version is tagged (`v2`, `v3`, …).
To go back, open the Source Control navigator (Command-2) and check out an older tag.

## No Mac?

1. Put this project in a GitHub repository. The "Build and test" action builds it on
   GitHub's Macs. Open the finished run and download `QuickSay-ipa`, then unzip it once to
   get `QuickSay.ipa`.
2. On a Windows PC, install Sideloadly from sideloadly.io. Connect your iPhone, drop in
   `QuickSay.ipa`, and keep app extensions switched on, because the island is one.
3. Trust your Apple account on the phone, as in step 5 above.

The 7-day limit applies here too.

## Use it

- **Tap the island:** opens the app, already listening.
- **Hold the island:** today's numbers, with Talk and Undo.
- **Talk in the island:** listens without opening the app, for 10 minutes after you last
  talked. After that, Talk opens the app first. This is an iOS limit.
- **Change the animal:** Settings tab in the app.
- **Action button:** iPhone Settings > Action Button > Shortcut > Start talking.

## Check these first on a real phone

This project was written without a Mac, so it has not been compiled or run yet. Try these
in order:

1. It builds. `.github/workflows/build.yml` also builds and tests it on GitHub's Macs.
2. Tap the island, speak, and the expense appears in Today.
3. Swipe away, hold the island, press Talk, and speak over another app.
4. Watch the island for a blink every 5 seconds.
5. Check battery use after a day with "Talk over other apps" on.

Steps 3 and 4 push against what iOS allows, so they are the most likely to need changes.

Before an App Store release: staying ready in the background plays silent audio, and Apple's
review may object to that. Turning off "Talk over other apps" removes it.

## Where things are

| Folder | What is in it |
| --- | --- |
| `App` | Screens, voice, the sorting rules, storage, notifications |
| `Widgets` | The Dynamic Island and Lock Screen |
| `Shared` | Animals, eyes, and what the island shows |
| `Tests` | Phrases the sorting rules must get right (`cases.json`) |

To teach it a new phrase, add it to `Tests/cases.json`, run the tests with Command-U, then
adjust `App/SpeechParser.swift`.
