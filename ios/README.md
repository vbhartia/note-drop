# Note Drop for iPhone and iPad

The native app runs the same game as the website, bundled inside the app, so it works offline.
iOS handles the microphone and sound directly:

- The mic is reliable: no Safari permission settings, and listening keeps working after the app goes to the background and comes back.
- Note detection uses native, faster audio code. The rules for what counts as a note are shared with the web version.
- Sound plays even with the silent switch on.
- Printing the key stickers uses the normal iOS print sheet.

## Run it on your iPad or iPhone

You need a Mac with Xcode 15 or newer.

1. `git clone https://github.com/vbhartia/note-drop.git`
2. Open `note-drop/ios/NoteDrop.xcodeproj` in Xcode.
3. Click the **NoteDrop** project → **Signing & Capabilities** → choose your **Team**
   (a free Apple ID works for your own devices; add it in Xcode → Settings → Accounts).
   If Xcode says the bundle ID is taken, change `com.vbhartia.notedrop` to anything unique.
4. Plug in the iPad or iPhone, pick it at the top of Xcode, and press **Run** (⌘R).
5. The first time, on the device: Settings → General → VPN & Device Management → trust your developer profile.

With a free Apple ID the app stops opening after 7 days; press Run again to refresh it.
A paid Apple Developer account ($99/year) removes that limit and lets you use TestFlight and the App Store.

## How it's put together

- `NoteDrop/NoteDropApp.swift`: app entry point.
- `NoteDrop/GameWebView.swift`: shows the game and connects it to iOS (mic on/off, printing, links).
- `NoteDrop/PitchEngine.swift`: reads the mic about 60 times a second and sends pitch, clarity and loudness to the game.
- Build phase **Copy game files**: copies `index.html`, `stickers.html` and the images from the repo root into the app
  on every build, so the app always ships the current game.

## Before submitting to the App Store

- Apps for children go in the **Kids** category, which bans third-party analytics and ads, and needs a privacy policy URL.
- The microphone text shown to parents is set in the build settings (`NSMicrophoneUsageDescription`).
- Bump **Version** and **Build** in the target's General tab for each upload.
