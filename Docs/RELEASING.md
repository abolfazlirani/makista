# Making a release

1. Set `MARKETING_VERSION` in `Config/Makista.xcconfig`, and raise `CURRENT_PROJECT_VERSION`.
2. Run `Tools/check.sh`, then `Tools/live.sh` and `Tools/live.sh --dock`.
3. Sign in to Xcode with an Apple Account that is in your team: Settings, Apple Accounts. The account must be allowed to make Developer ID certificates.
4. Build, sign and send it to Apple's automatic check. This takes about 15 minutes, and longer the first time:

   ```sh
   MAKISTA_TEAM=<your team identifier> Tools/release.sh
   ```

   Xcode makes the Developer ID certificate if there is none. The app comes back with Apple's answer stapled to it. The disk image and its SHA-256 are in `build/release`.
5. Open the disk image on a Mac that has never run Makista.
6. Write the notes in `Docs/releases/<version>.md`, tag the commit and attach the disk image to a GitHub release. It is always called `Makista.dmg`, because the README links to that name:

   ```sh
   gh release create v<version> build/release/Makista.dmg build/release/SHA256.txt --title "Makista <version>" --notes-file Docs/releases/<version>.md
   ```

`Tools/release.sh --local` does the same without Apple's part, for trying on your own Mac. Other Macs will warn about such a copy.

A release build uses your own settings and closes a copy of Makista that is running, also with `CFFIXED_USER_HOME` set. Only Debug builds with a test argument keep to a temporary folder.

## App Store

The App Store gets an edition of its own, from the same sources. What is different is in [ARCHITECTURE.md](ARCHITECTURE.md#two-editions-one-project).

1. Run its checks, see [DEVELOPMENT.md](DEVELOPMENT.md#the-app-store-edition). Then try by hand what no test can: Music, the calendar, the camera, choosing a folder and dragging files, each with the real question from macOS. The list is [below](#tried-by-hand).
2. `Tools/store.sh` makes a copy of the sources in English, archives it for both kinds of Mac and searches it for private interfaces, other programs, missing rights, missing links and other languages. This edition has its own `MARKETING_VERSION`, in `Config/Store.xcconfig`. It must say `SCAN: clean` and `LANGUAGE: only English`. Archive only this way, never from `Makista.xcodeproj` in this folder.
3. Signing for the App Store, exporting and uploading are written at the end of `Tools/store.sh`, as steps you take yourself with your team identifier in `MAKISTA_TEAM`.
4. The texts, the answers about privacy and age, the notes for App Review and the pictures are in [store](store/listing.md). `privacy.md` and `support.md` are the pages at the addresses named there. `Tools/listing.sh` checks them all.
5. Raise `CURRENT_PROJECT_VERSION` for every upload.

### Tried by hand

Reviewers follow the notes for App Review line by line, and none of this can be tested without a person. Go through it on a fresh user account with a build signed by the team (TestFlight, or a development build with `Config/Store.entitlements`), on macOS 14, on the newest macOS and on an Intel Mac. If one of these isn't at hand, raise the minimum version or limit the architectures to what was tried. Allow each question once, and refuse it once. Write the date and the macOS version in the last column.

| Step | Expected | Tried |
| --- | --- | --- |
| Music open, then Sources, Music, Connect | macOS asks; then the song, its artwork, pause and skip work | |
| Refuse Music, then allow it under Privacy & Security, Automation | Makista is in that list, and Now Playing comes back | |
| Sources, Calendar, Connect | macOS asks; events appear; a click opens Calendar | |
| The Mirror in the Island and as a widget | macOS asks after "Use the Camera"; the camera's light goes out when it closes | |
| Clipboard history on, then copy in another app | The copies are listed; a password from a password app is not | |
| Bar: add a folder, quit, open Makista again | The folder's card opens without choosing again | |
| Bar: a folder on a USB drive or server that is connected after login | The card opens once the drive is there | |
| Drop files from Finder on the pill, on the bar, and on the open Shelf card | They are on the shelf or in the bar, also after a restart of Makista | |
| Shelf: convert, remove a background, PDF, zip, Share, AirDrop | The new files are in the results folder; the originals are unchanged | |
| Shortcuts widget: run a Shortcut by name while typing in another app | It runs, and the app being typed in stays in front | |
| Desktop Icons with a wallpaper of one's own | Choose the Picture… shows it over the icons | |
| Endpoints with an address in the local network | macOS asks once about the local network | |
| Focus filter in System Settings | The Island names the Focus | |
| Camera and microphone signs, Caps Lock, volume | Each shows beside the pill | |
| Open at login, then log out and in | Makista starts without a window | |
| About and Sources | Privacy Policy and Support open the right pages | |

A short screen recording of the first five steps helps the reviewer.
