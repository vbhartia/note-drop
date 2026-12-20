# Note Drop for Android

The Android app runs the same game as the website, bundled inside the app, so it works offline.
The game files (`index.html`, `stickers.html`, fonts and so on) live at the top of the repo
and are copied into the app on every build, so the app always ships the current game.

- The microphone hears the real piano. Sound is analysed on the device and never recorded or sent anywhere.
- Saved progress and settings stay on the device (and come back with Android's normal device backup).
- The screen stays on while the app is open, so it doesn't sleep on the music stand.
- Printing the key stickers uses Android's print screen.
- Like the iPhone app, it never leaves the app: outside links are blocked, and there are no analytics.

## Try it on a phone or tablet (no Android Studio needed)

Every push builds a test APK on GitHub.

1. Open the repo on GitHub → **Actions** → **Android build** → the latest green run.
2. Download **note-drop-debug-apk** (a zip) and unzip it to get `app-debug.apk`.
3. Send it to the Android device (email, Google Drive, USB) and open it there.
   Android will ask to allow installing apps from that source; allow it once.

## Build it yourself

You need Android Studio (Ladybug or newer).

1. Open the `android` folder in Android Studio (File → Open).
2. Wait for Gradle to sync, plug in a device with USB debugging on (or start an emulator), and press **Run**.

## Publish on Google Play

1. Create a Google Play developer account (one-time fee) at play.google.com/console.
2. Make an upload key once: Android Studio → **Build → Generate Signed App Bundle** → create a new key store.
   Keep the `.jks` file and passwords safe and **never commit them**.
3. To let Gradle sign release builds, create `android/keystore.properties` (it's ignored by git):

   ```
   storeFile=/full/path/to/upload-key.jks
   storePassword=...
   keyAlias=upload
   keyPassword=...
   ```

4. Build the bundle: `./gradlew bundleRelease` → `app/build/outputs/bundle/release/app-release.aab`.
5. In Play Console, create the app, fill in the store listing, content rating, **Target audience** (choose the
   kids' ages to join the Families program), data safety (no data collected), and upload the `.aab`
   to a testing track first.

Before each new release, raise `versionCode` (and `versionName` if it's a new version) in `app/build.gradle.kts`.

## How it's put together

- `app/src/main/java/com/vbhartia/notedrop/MainActivity.kt`: shows the game in a web view served from a
  secure in-app address, asks for the microphone when the player taps Listen, handles printing, the back
  button and safe areas around the camera and system bars.
- `app/build.gradle.kts`: app settings, and the step that copies the game files into the app.
- The page knows it's inside the Android app from `NoteDropAndroid` in the user agent: it skips analytics
  and shows the app's privacy note.
