<p align="center">English | <a href="README.fa.md">فارسی</a></p>

![Makista: a control pad, a Dock and an Island for your Mac. A cream pebble with an orange sprout sits on a laptop's trackpad](Docs/images/posters/hero-en.jpg)

<p align="center"><a href="https://github.com/abolfazlirani/makista/releases/latest/download/Makista.dmg"><img src="Docs/images/posters/download-en.png" width="300" alt="Download for Mac"></a></p>

<p align="center">For macOS 14 and later, on Apple silicon and Intel. Signed, and checked by Apple.</p>

Makista is a native Mac app that puts several tools in one place. Each part is a module: turn on the ones you want and set them up your way. It speaks English and Persian, right to left included.

## Trackpad

![Edges slide, the top taps, draw in the middle: a trackpad with glowing sliders, buttons and a drawn shape](Docs/images/posters/trackpad-en.jpg)

Hold a key (the right Command key, unless you pick another) and the trackpad becomes a control pad. Let go and it is a trackpad again.

- **The left, right and bottom edges are sliders:** volume, brightness, keyboard light, scrolling, zoom, tabs, apps, desktops, undo, place in a song, or two actions of your own.
- **The top holds buttons:** music, screenshots, editing, windows, an app, a link, a keyboard shortcut, some text or one of your Shortcuts.
- **The middle takes shapes.** Draw one three times to teach it, then choose what it does.
- **Every app can have its own layout.** There are 42 ready templates: 11 general ones and 31 for particular apps.

<details>
<summary>See the settings and some templates</summary>

![The Trackpad page: a diagram of the pad and the settings of its right edge](Docs/images/trackpad-en.png)

![Six of the ready templates](Docs/images/templates-en.png)

</details>

## Dock

![A Dock that shows more than icons: Makista's Dock with apps, a folder and widgets, and the open card of the timer](Docs/images/posters/dock-en.jpg)

A Dock you can shape: at the bottom or on a side, in one bar or with each widget apart, with glass, frosted or solid material.

- **Folder cards** show what is inside a folder without opening Finder.
- **Up to nine profiles** change with a shortcut, with the app in front, or by display.
- **It can stand in for the Mac's Dock.** If you like, it hides that one while it is on, and puts it back when you turn it off or quit. A small helper puts it back if Makista crashes.

![49 widgets: a wall of clocks, timers, meters and tools](Docs/images/posters/widgets-en.jpg)

There are 49 widgets, among them clock, timer, to-do, notes, calculator, battery, activity, Git and containers.

## Island

![An Island at the top of your screen: the open Island with four timers, and Makista sitting on the edge of the display](Docs/images/posters/island-en.jpg)

A black pill at the top centre of the screen, around the notch on Macs that have one. Rest the pointer on it or click it, and it opens.

- **17 small apps:** home, now playing, lyrics, timer, battery, up next, shelf, clipboard, notes, terminal, AI usage, color picker, keep awake, mirror, downloads, devices and stats.
- **Live activities** stay beside the pill while something goes on, such as a timer, a download or a song.
- **Signs** appear for a moment when something changes: volume, brightness, Caps Lock, microphone, camera, connection, screen recorder and Focus.

<p align="center"><img src="Docs/images/signs-en.png" width="660" alt="The closed Island showing a timer, volume, a download, the microphone, charging and the camera"></p>

## Windows

![Windows, side by side: four panes with the shortcuts for each corner of the screen](Docs/images/posters/windows-en.jpg)

Put windows side by side with a shortcut, by dragging them to an edge of the screen, or on a small grid. Save the windows as they stand as a layout and bring them all back with one key. Off until you turn it on.

## Menu Bar

![33 readings beside the clock: Makista next to a row of glowing gauges](Docs/images/posters/menubar-en.jpg)

Processor, memory, network, battery, the next event, timers and more. Each reading has its own look and opens a panel, and several can be combined into one. Off until you turn it on.

The menu of Makista's own icon can also wake another computer over the network (Wake-on-LAN) and tell you when it is on. Add it in Sources, under Computers to Wake.

## Makista, the guide

![This is Makista: five pebbles, calm, happy, looking aside, looking up and asleep](Docs/images/posters/guide-en.jpg)

The little pebble is Makista itself. It lives at the foot of the settings window, shows you around on the first day and has a tip for every page. On the Island it comes down to tell you that a timer has ended, a download is in or the battery is low. It is a real 3D figure: it looks at the pointer, blinks, hops, and falls asleep when nothing happens. You can hide it, or have it keep still, in General.

## Privacy

![No account, no analytics: Makista guards a closed laptop](Docs/images/posters/private-en.jpg)

There is no account, no analytics and no update check. Settings, notes, to-dos and the like are files in `~/Library/Application Support/Makista` on your Mac. Music, lyrics, calendar, clipboard history, the downloads folder, Git projects, GitHub and web addresses are all off or empty until you turn them on in one page, Sources.

<details>
<summary>What is read, and what goes to the network</summary>

What is read:

- **Touches** are used as they happen and are never saved or sent.
- **Clipboard history** is off at first. It is kept in memory only and forgotten when you quit. Copies that apps mark as private, as password managers do, are skipped.
- **Calendar** events are read and stay on the Mac.
- **Screen Time** counts which app is in front only after you turn it on, and keeps the count on the Mac.
- **Battery, load, storage, local servers and the like** are read from macOS for the widgets and Island apps that show them.
- **AI usage** reads the usage limits that coding tools keep on this Mac, while a widget, Island app or page shows them. This one is not off at first. It doesn't read your conversations. You can hide each tool in Sources.

What goes to the network, and when:

| What | When | What is sent |
| --- | --- | --- |
| Lyrics, from [LRCLIB](https://lrclib.net) | Only if you turn lyrics on, while they are showing | The song's title, artist, album and length |
| Spotify cover art | Only if you turn it on | A request for the picture's address |
| GitHub | Only if you turn it on | Requests made by GitHub's own tool, `gh`, with the account you signed in to there |
| Addresses you add | While something on screen shows them | A plain request to that address |
| Computers you add under Computers to Wake | When you open the menu of Makista's icon, or press a button for one | A question to the service you chose, such as Remote Desktop, and the packet that wakes it. For a computer on the same network, that packet goes to every device on it and holds the computer's hardware address |
| Response Time in the Menu Bar | Only if you add that item, while it is shown | One small ping to the address set there, 1.1.1.1 unless you change it |

As with any request, the server sees your IP address. Makista sends no cookies with its own requests. Links, Shortcuts and commands that you run yourself, for example in the Island's terminal, do whatever they do.

</details>

## Installing

1. [Download Makista](https://github.com/abolfazlirani/makista/releases/latest/download/Makista.dmg) and open the disk image.
2. Drag Makista to Applications and open it from there.
3. Choose a module. macOS asks for a permission only when a part needs it.

New versions are on the [releases page](https://github.com/abolfazlirani/makista/releases). Makista doesn't look for them by itself.

You need macOS 14 or later, and a built-in trackpad or a Magic Trackpad for the Trackpad module. The other modules work without one. So far Makista has been tried on Apple silicon with macOS 27; on Intel Macs and older systems it is built but not yet tried. If something goes wrong there, please [open an issue](https://github.com/abolfazlirani/makista/issues).

Finger positions, the trackpad's haptics, screen brightness, keyboard light, locking the screen, Mission Control and the system's shortcuts, temperatures and telling windows apart use private parts of macOS, because Apple offers no public way to do these. An update of macOS can break them.

## Permissions

**Accessibility gives wide control.** An app that has it can read the windows of other apps, follow the keyboard and pointer, and press keys and click in your place. macOS has no smaller permission for what the Trackpad and Windows modules do. Give it only if you trust the app. The other modules work without it, apart from the few features named in the table below.

<details>
<summary>Every permission and what it is for</summary>

macOS asks for each of these separately. You can refuse any of them; only the part that needs it stops working.

| Permission | What it is for |
| --- | --- |
| Accessibility | Trackpad: holding the pointer still and pressing keys for you. Windows: moving and resizing the windows of other apps. Dock: badges, the list of an app's windows, and the widget that switches desktops. Island: noticing Caps Lock at once. |
| Automation | Showing and controlling Music or Spotify, emptying the Trash through Finder, and switching light and dark mode through System Events. |
| Calendars | Showing your next events and their call links. Events are only read. |
| Reminders | Showing what is due in the Menu Bar, and ticking it off when you ask. |
| Camera | The Mirror, only while it is open. Nothing is recorded. |
| Location | Sunrise and sunset in the Menu Bar, if you press the button for it. Makista keeps a rough place, on your Mac only. |
| Local network | Checking the addresses and waking the computers that you add yourself. |
| Pasteboard | The clipboard history, if you turn it on. Newer versions of macOS ask about this. |
| Folders | Showing a folder such as Downloads or Desktop that you put in the Dock or choose in Sources. |
| Login items | Opening at login. Hiding the Mac's Dock needs it, so that the Dock can come back after a power cut. |

macOS 27 calls this page "Device Control and Data Access", and 27.3 calls it "System & App Protection Override". Makista's settings show the name your Mac uses.

</details>

## Building it yourself

You need Xcode 27.3 or later, because the code uses names from the macOS 27.3 SDK.

```sh
Tools/build.sh    # builds the Debug app and prints only the errors
Tools/check.sh    # runs the checks on that build, in temporary folders
```

The app is placed at `/private/tmp/makista-build/Build/Products/Debug/Makista.app`. Run `build.sh` before `check.sh`. The checks need neither the pointer nor any permission.

Without a signing identity the app is signed for this Mac only, and macOS may ask for the permissions again after each build. To keep them, create `Config/Local.xcconfig` with an identity of your own:

```
CODE_SIGN_IDENTITY = <your identity>
```

`security find-identity -v -p codesigning` lists the ones you have. That file is not in the repository and shouldn't be.

<details>
<summary>Getting the Mac's Dock back by hand</summary>

Normally you don't need this: turning the option off or quitting Makista puts the Dock back. In the app, the button is under Dock, Behavior, "Restore My Dock".

If the Dock is still missing, quit Makista and run this in Terminal:

```sh
defaults delete com.apple.dock autohide-delay
defaults write com.apple.dock autohide -bool false
killall Dock
```

Makista changes only these two settings. If your Dock used to hide by itself, turn that on again in System Settings. If the first line says the setting doesn't exist, carry on with the next.

</details>

<details>
<summary>Project layout</summary>

| Folder | Contents |
| --- | --- |
| `Makista/App` | Start-up, the settings window and the Sources page |
| `Makista/Trackpad` | The control pad, its templates and its settings |
| `Makista/Dock` | The Dock; its widgets are in `Widgets` |
| `Makista/Island` | The Island and its apps |
| `Makista/Windows` | Putting windows side by side |
| `Makista/MenuBar` | The readings in the menu bar and their panels |
| `Makista/AppStore` | What only the App Store edition has |
| `Makista/Guide` | Makista, its words and its 3D figure |
| `Makista/Services` | Everything that reads data: the system, files and the network |
| `Makista/Shared` | Notes, timers and other things the modules share |
| `Makista/Core` | Settings, languages, permission and system controls |
| `Makista/Debug` | Tests and off-screen pictures, in Debug builds only |
| `MakistaKit` | A Swift package with the logic that needs no interface, and its tests |
| `Config` | Build settings, Info.plist and entitlements |
| `Tools` | Scripts for building, checking and making a release |
| `Docs` | Documents and pictures |

</details>

## What comes next

A clipboard page, desktop widgets, Files and Wallpaper are planned. A smaller edition, in English, is made for the App Store; it can't control the Mac's Dock or other apps.

## More to read

- [How it is built](Docs/ARCHITECTURE.md)
- [Working on it](Docs/DEVELOPMENT.md)
- [Making a release](Docs/RELEASING.md)
- [The story so far, in Persian](Docs/HISTORY.fa.md)

## Licence

Makista is released under the MIT licence. See [LICENSE](LICENSE).
