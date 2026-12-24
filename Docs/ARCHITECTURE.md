# How Makista is built

One Mac app, Swift 5 mode, SwiftUI for what is drawn and AppKit for windows, events and the menu bar. macOS 14 or later. No third-party code. About 42,000 lines, tests included.

## The parts

| Folder | What it does |
| --- | --- |
| `Makista/App` | Start-up, the settings window, the menu bar menu, the Sources page. `MakistaApp.swift` starts and stops every module and makes sure only one copy runs. |
| `Makista/Core` | Settings (`Store`), languages (`t(english, persian)`), the accessibility permission, volume, brightness, haptics, sending keys, keyboard layouts. |
| `Makista/Trackpad` | Reads touches, holds the pointer still while the hold key is down, and runs what a slide, tap or drawn shape means. |
| `Makista/Dock` | The bar, its cards, profiles, folder cards, and `DockGuard`, which hides the Mac's Dock and puts it back. `Widgets` holds the 49 widgets. |
| `Makista/Island` | The pill at the top, its 17 apps, live activities, signs, and the terminal with its own VT100 screen. |
| `Makista/Windows` | Puts windows side by side: shortcuts, dragging to an edge, the grid and saved layouts. |
| `Makista/MenuBar` | The 33 kinds of readings in the menu bar, their looks and their panels. |
| `Makista/Guide` | Makista itself: a SceneKit figure built from the logo's outline, its tour and its tips. |
| `Makista/Services` | Everything that reads data. `System*` reads the Mac, `Data*` reads files, other apps and the network. Readers count who is watching and stop when nobody is. |
| `Makista/Shared` | Notes, to-dos, timers and the shelf, used by both the Dock and the Island. |
| `Makista/AppStore` | What only the App Store edition has: access to kept files in the sandbox, a plain message panel, the addresses of its privacy and support pages, its privacy manifest and permission texts. |
| `Makista/Debug` | Checks and off-screen pictures. Debug builds only; the release script refuses a build that contains them. |
| `MakistaKit` | A Swift package with logic that needs no interface, and its unit tests. `MakistaKit` holds what both editions share: key combinations, notes and timers, lenient reading. `PadKit` holds layouts, shape recognition, the pad's state machine and the Dock's journal. |

## Ideas that run through the code

- **Settings outlive versions.** Every settings type reads leniently (`MakistaKit/Sources/MakistaKit/Decoding.swift`): a missing value takes its default and an unknown one costs only itself. Files that can't be read are set aside, never overwritten.
- **Two languages everywhere.** Each visible text is written in English and Persian side by side: `t(english, persian)` for a text, `Words(…)` for one in a table, `pick(…)` for anything else that differs. Persian sentences that begin with a Latin word get a right-to-left mark. The App Store edition has English only, see below.
- **Nothing runs unseen.** Readers, timers and drawing stop when their view or panel is not on screen.
- **Permissions follow a click.** macOS is only made to ask after the user presses a button that says so.
- **Panels don't steal focus.** The Dock and the Island are non-activating panels and take the keyboard only for a text field.

## Three places to be careful

**The event tap** (`Trackpad/EventTap.swift`) can swallow the pointer and clicks. It has its own thread, gives everything back when the key goes up, when touches fall silent for 1.5 seconds, when the permission goes, and before the Mac sleeps or locks. Never do slow work on the way to a release.

**Hiding the Mac's Dock** (`Dock/DockGuard.swift`) writes `autohide` and `autohide-delay` of `com.apple.dock`. The old values are on disk before anything is written. They come back when the option is turned off, on quit, on SIGTERM, SIGINT and SIGHUP, through a small helper process if Makista is killed, and at the next login after a power cut, which is why hiding also has Makista open at login. In Debug runs with a test argument these settings live in memory only.

**SceneKit actions** run on SceneKit's drawing thread. Nothing in them may belong to the main actor.

## Private parts of macOS

Touches and haptics (`MultitouchSupport`), brightness (`DisplayServices`), keyboard light (`CoreBrightness`), locking the screen, Mission Control and the system's own shortcuts, temperatures, and telling windows apart (`_AXUIElementGetWindow`) use interfaces that Apple does not publish. They can stop working after an update of macOS. Each one is looked up at run time and its feature steps back when it is missing. None of them is in the App Store edition.

That edition uses public calls only, but three of its readings still depend on names Apple doesn't document. They stay on purpose, because there is no documented way, and each one only leaves a gap when it is missing:

- graphics load, from `PerformanceStatistics` of the graphics driver in the I/O registry (`SystemLoad.swift`);
- batteries of wireless keyboards, mice and trackpads, from `AppleDeviceManagementHIDEventService` in the I/O registry (`SystemBattery.swift`);
- Music's own notice `com.apple.Music.playerInfo`, which says that the song changed (`DataNowPlaying.swift`).

Where a documented way exists it is used instead: `DispatchSource` for memory pressure, the workspace's notices for sleeping displays and other users in place of the lock notices, and plain Calendar in place of its address for one event.

## Two editions, one project

The App Store edition is the same sources built with the configuration `AppStore`, which sets the compile condition `APPSTORE`, the identifier `app.makista.store` and the App Sandbox. `Config/Store.xcconfig` says what stays out:

- **Whole files** through `EXCLUDED_SOURCE_FILE_NAMES`: the trackpad, the permission, the Dock guard, reading other apps' windows, the terminal, the developer widgets, everything that starts another program, and `PadKit`.
- **Smaller differences** through `#if APPSTORE` in the file itself. Code that must not be in one edition gets a file of its own where that is possible.

**One language.** The App Store edition is in English. It is never built from this folder, but from a copy that `Tools/edition.py` makes: without the files that stay out, without comments, with `#if APPSTORE` decided, and with only the first argument of `t`, `Words` and `pick`. The script stops with file and line when Persian is left in the copy, so a second wording must always be inside one of those three calls or in `#if !APPSTORE`. `AppLanguage` in that edition is always English, from left to right, with the region and the clock of the Mac. Building the scheme from this folder stops with an error that says so.

| Full edition | App Store edition |
| --- | --- |
| The Dock, which can stand in for the Mac's | The Bar, beside the Mac's Dock. The name comes from `Bar` in `Core/Localization.swift` |
| 49 widgets, 17 Island apps, 8 signs | 38 widgets, 14 Island apps, 7 signs |
| Begins with the apps of the Mac's Dock, shows open apps, and icons bounce | Begins with widgets and an invitation to add apps; open apps and bouncing are off at first |
| Lyrics from LRCLIB, when turned on | No lyrics |
| Keeps the list of recent apps while the Dock is on | Keeps it only while recent apps are shown, and removes it when they are not |
| The widget Screen Time | The same widget as Time in Apps |
| Hides when a window needs the space | Always hides or never does; it doesn't look at other apps' windows |
| Hide, quit and list the windows of an app | Open it and show it in Finder |
| English and Persian | English; the Mac's region for dates and figures |
| Music and Spotify | Music, through its own scripting groups for playback and reading the library |
| Runs a Shortcut with Apple's tool and lists them | Runs one by its name through `shortcuts://run-shortcut` |
| Packs archives with `ditto` | Packs them with `NSFileCoordinator` |
| Temperatures from the sensors | macOS's own verdict on the heat |
| New files from the shelf may go beside the original | They go to Makista's folder or one the user chose |

**Files in the sandbox.** Every file or folder that is kept (bar items, photo frames, Downloads, the shelf and its results) has a security-scoped bookmark, made and read through `Core/KeptFile.swift`. `AppStore/FileAccess.swift` starts access when a file is first needed or its disk is connected, keeps it while the file is kept anywhere, and stops it when it is removed or Makista quits. A new place that keeps files must be added to `KeptAccess.all`, or its access is stopped after a few seconds. That a file can be seen says nothing in a sandbox, so ask its bookmark before its path. The list of open files has a lock; never ask a disk while holding it.
