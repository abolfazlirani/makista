# Working on Makista

## Build and check

```sh
Tools/build.sh      # Debug build in /private/tmp/makista-build, errors only
Tools/check.sh      # all checks that need neither the pointer nor a permission
Tools/install.sh    # puts the Debug build in Applications and starts it
Tools/live.sh       # keys, pointer and clicks for real; uses the pointer for about half a minute
Tools/live.sh --dock   # the same for the Dock, the Island and Makista's news
Tools/release.sh    # the copy for other people, see RELEASING.md
Tools/store.sh      # the App Store edition: a copy in English, an archive and a search for what must not be in it
Tools/edition_test.py  # tests of the script that makes that copy
Tools/listing.sh    # lengths and language of the App Store texts, sizes of the pictures
```

`Config/Local.xcconfig` holds your own `CODE_SIGN_IDENTITY` and is not in the repository. A fixed identity keeps macOS permissions from one build to the next.

## What the checks cover

| Command | Covers |
| --- | --- |
| `swift test` in `MakistaKit` | 42 unit tests for both libraries: layouts, shapes, the pad's states, the Dock's journal, lenient reading, the packet and the answers for waking a computer |
| `--selftest` | The trackpad controller with made-up fingers; changes volume and brightness for a moment and puts them back |
| `--docktest --snapshot DIR` | Layout, hiding rules, drag and drop, and the Dock guard with settings in memory, crashes included |
| `--snapshot DIR --island PART` | `shell`, `work`, `pills`, `apps` and more, with pictures |
| `--snapshot DIR --widgets` | The widgets; with `MK_WIDGETS=check` their sums, dates and the calculator |
| `--snapshot DIR --window` | Every settings page in both languages and two heights must fit the window; Makista's moods |
| `--snapshot DIR --wake` | Waking a computer, against a made-up one on this Mac |
| `--snapshot DIR --posters` | No checks: the Dock and the Island in both languages, sharp and on a clear ground, for the posters in the README |
| `--livetest LOG [--dock]` | The real screen, through `Tools/live.sh` |

Runs with one of these arguments keep their files in a temporary folder and never touch the user's settings. Set `CFFIXED_USER_HOME` to an empty folder for pictures that could show something personal.

The live test does not start beside a full-screen app.

## The App Store edition

It is built from a copy with one language, see [ARCHITECTURE.md](ARCHITECTURE.md#two-editions-one-project). `Tools/store.sh --debug` makes the copy and builds the variant with the checks. To work on it in Xcode, open the project in the copy, but change the files here: the next run writes over the copy.

The scheme **Makista App Store** runs `AppStoreDebug` and archives `AppStore`. The debug variant has the identifier `app.makista.store.debug`, so its container is not the real one, and may also write to `/private/tmp/mk-store`, where test runs leave their pictures. `Store.entitlements`, the real one, has no such exception.

```sh
Tools/store.sh --debug /private/tmp/mk-store-app
M=/private/tmp/mk-store-app/Build/Products/AppStoreDebug/Makista.app/Contents/MacOS/Makista
$M --snapshot /private/tmp/mk-store/shots                       # checks in the sandbox and pictures of every page, card and widget
MK_STORE=checks $M --snapshot /private/tmp/mk-store/shots       # only some parts: checks, pages, bar, cards, island, widgets, stage
$M --snapshot /private/tmp/mk-store/fa -AppleLanguages "(fa)" -AppleLocale fa    # still English, from left to right
MK_STORE=checks $M --snapshot /private/tmp/mk-store/de -AppleLocale de_DE            # a region that writes 1.234,5
```

To see that bookmarks last, run the part `keep`, then `reopen` from a copy signed with `Config/Store.entitlements`: that copy may not open the test folder by itself, only through the bookmark. The part `late` does the same for a disk that comes after launch: run `keep` with a folder on a disk image, eject the image, start `late` from the copy, and attach the image again when it says so.

### Pictures for the store page

They are captures of the app in use. `--stage SCENE` covers the main screen with one plain backdrop and a caption, and shows the app's real panels and windows above it, with made-up content. It takes no permission, keeps its files in a temporary folder, and quits by itself after 12 seconds. It prints `READY` when everything stands.

| Scene | Shows | Picture |
| --- | --- | --- |
| `bar` | The bar with widgets and an open folder card | 1 |
| `island` | The Island open with timers | 2 |
| `card` | A widget's card, open beside its widget | 3 |
| `shelf` | The shelf with files | 4 |
| `settings` | The settings window with the guide in its corner | 5 |

The screen must be 16 to 10 and look like 1440 × 900, so that a capture has 2880 × 1800 pixels. Whoever sits there sees nothing else on that screen for 12 seconds. macOS may ask once whether the terminal may record the screen.

```sh
N=0; OUT=/private/tmp/mk-store/pictures; mkdir -p $OUT
for SCENE in bar island card shelf settings; do
  N=$((N+1)); $M --stage $SCENE -AppleLocale en_US & sleep 7
  screencapture -x -m $OUT/raw.png; wait
  # The App Store takes no picture with an alpha channel.
  sips -s format jpeg -s formatOptions 100 $OUT/raw.png --out $OUT/raw.jpg > /dev/null; sips -s format png $OUT/raw.jpg --out $OUT/en-$N.png > /dev/null
done
rm $OUT/raw.*
```

The part `stage` of the checks sets up every scene far outside the screen and leaves rough pictures of them, without glass, shadows and Makista itself. Run it after changing a scene.

When you add a file with something Apple doesn't allow, add its name to `Config/Store.xcconfig`, and a word for it to the search in `Tools/store.sh`.

`Tools/store.sh --scan APP` also fails when a file of the app holds Arabic script or one of the words in `Tools/edition.py`. Strings of up to 15 bytes are inside the instructions of a Swift program, where no search finds them; the check of the sources covers those.

## Lessons that cost time

- Ask a SwiftUI page for its least height at no width and wrapped text answers with thousands of points; the window then cuts off its own top. The root view sets `minHeight: 0`.
- `NSHostingController` resizes its window to fit the content unless `sizingOptions` is empty.
- Two builds with the same bundle identifier are one app to AppleScript. Address an app by its path.
- `terminate` called from a block on the main queue can't wait for work on the main actor. Call it from the run loop.
- Shortcuts sent by key position are wrong on French or German keyboards. `KeyboardKeys` finds the key that types the character.
- Timers of the run loop stand still while the Mac sleeps; look again on wake.
- `/private/tmp` is emptied when the Mac restarts. Keep nothing there that can't be made again.
- `EXCLUDED_SOURCE_FILE_NAMES` matches names and whole paths; a `*` doesn't reach into a folder's folders. It also keeps a package product out of the link, by the product's name.
- `#if` can't split an `if`/`else`, a ternary, or a list of values. Put the difference in a property or function of its own.
- A window with a title bar that is put wholly outside the screen is brought back onto it by macOS when it is shown. In tests such a window is made invisible instead, see `makeWindow`.
- An app with the hardened runtime needs the entitlement `automation.apple-events` to ask another app for anything, also when the sandbox already allows it through `scripting-targets`. Without it macOS refuses and never asks the user.
- In a sandbox `NSHomeDirectory()` is the container. `KeptFile.home` is the user's own folder.
- In a sandbox the icon of `/Applications/Safari.app` carries a link's arrow, because that place is a link.
- With any shared scheme in the project Xcode no longer makes the others by itself, so both are in the repository.
