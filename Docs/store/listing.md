# The App Store page

Texts for App Store Connect. `Tools/listing.sh` counts them against Apple's limits. The pictures are in `screenshots`, `en-1.png` to `en-5.png`, each 2880 × 1800.

| Address | |
| --- | --- |
| Support | https://abolfazlirani.github.io/makista-site/support/ |
| Privacy policy | https://abolfazlirani.github.io/makista-site/privacy/ |
| Contact | https://github.com/abolfazlirani/makista-site/issues |

## Name

<!-- max 30 -->
```text
Makista
```

## Subtitle

<!-- max 30 -->
```text
App bar, timers and widgets
```

## Promotional text

<!-- max 170 -->
```text
A bar for your apps and folders, an Island for timers, notes and files, and 38 widgets to put where you like. No account, no ads and no tracking.
```

## Description

<!-- max 4000 -->
```text
Makista adds two things to your Mac: a bar for apps, folders and widgets, and an Island at the top of the screen. Turn on the one you want, or both, and shape them your way.

THE BAR
Keep your apps, folders and files in a bar beside the Mac’s own Dock. Put it at the bottom, on the left or on the right. Choose the size, the material and the color, and what an icon does under the pointer.
• Click a folder to see what is in it, look at a file or drag it out.
• Drop files on a folder to put them there.
• Make up to nine profiles, each with its own widgets and, if you like, its own apps. Switch with a shortcut, by display or by the app you are using.

38 WIDGETS
Click a widget for its quick job. Press and hold it for its card.
• Time: clock, up next, countdown, progress, moon
• Focus: timer, stopwatch, pomodoro, to-do, counter, breathe, time in apps
• Media: now playing, photo frame, mirror
• Your Mac: battery, sound, keep awake, activity, network, mic and camera, storage, desktop icons, profile
• Tools: note, color picker, shortcuts, calculator, emoji, clipboard, dictionary, converter, QR code, generator, text tools, shelf
• For developers: endpoints, timestamp

THE ISLAND
A small pill at the top of the screen. Rest the pointer on it and it opens.
• Run several timers at once.
• Write notes that save as you type.
• Drag files onto it and they wait on the shelf. Convert pictures, remove a background, make a PDF, zip or share them.
• See your next events, what Music is playing, your downloads and your battery.
• Short signs tell you when the microphone or a camera comes on, when the volume or Caps Lock changes, and when the internet drops.

MAKISTA, YOUR GUIDE
A small pebble with a sprout lives in the settings window. It shows you around on the first day and has a tip for every page. You can send it away whenever you like.

PRIVATE
Makista has no account, no ads and no tracking. Your notes, files and events stay on your Mac. It opens only the folders you choose, and asks for your calendar, camera or Music only after you press a button that needs them.
One thing uses the network, and only if you set it up: the endpoints widget asks the addresses you add whether they answer.

Now Playing works with Music. macOS will ask you to allow it.
```

## Keywords

<!-- max 100 -->
```text
timer,notes,clipboard,shelf,launcher,folders,calendar,pomodoro,todo,battery,zip,emoji,calculator
```

## What’s new

<!-- max 4000 -->
```text
The first version of Makista for the App Store: the bar, the Island, 38 widgets and a guide to show you around.
```

## Category

Primary: Utilities. Secondary: Productivity.

## Price

Free. No in-app purchases.

## Age rating

| Question | Answer |
| --- | --- |
| Violence, sexual content, nudity, horror, drugs, alcohol, tobacco, medical information | None |
| Profanity or crude humor | None |
| Gambling, contests, loot boxes | No |
| Unrestricted web access | No. There is no browser in the app |
| User-generated content, messaging, chat | No |
| Advertising | No |
| Made for Kids | No |

## App Privacy

Answer: **Data Not Collected.** The reasons:

- Makista has no server. Neither the developer nor anyone working for the developer receives anything from the app.
- There is no account, no analytics, no crash reporting, no advertising and no third-party code in it.
- What the app reads or keeps stays on the Mac. The one thing that goes out is a plain request to an address the user typed in, and its answer is only used to say whether the address answered, with what code and how fast.

What the code does with each kind of data:

| What | Where it goes | In the code |
| --- | --- | --- |
| Notes, to-dos, timers, settings, bookmarks of chosen files | Files in the app’s own container on this Mac | `Core/Store.swift`, `Shared/SharedStore.swift` |
| Calendar events | Read and shown. Not saved, not sent | `Services/DataCalendar.swift` |
| Camera picture | Shown while the Mirror is open. Not saved, not sent | `Island/IslandMacApps.swift`, `Dock/Widgets/MediaWidgets.swift` |
| Clipboard history | Off at first. In memory only, gone when the app quits | `Services/DataClipboard.swift` |
| Time in apps | Off at first. Totals per day, in the container | `Dock/Widgets/WidgetMemory.swift` |
| Addresses the user adds | Each address is asked whether it answers. Nothing else is sent | `Services/DataEndpoints.swift` |

The privacy manifest `Makista/AppStore/PrivacyInfo.xcprivacy` says the same.

## Notes for App Review

```text
Makista needs no account. On a new Mac everything below can be tried in about five minutes.

WHERE IT IS
Makista lives in the menu bar (a small pebble with a sprout). Its window opens when you open the app, and later with Settings… in the menu bar item. The Bar and the Island are off until they are turned on. The menu bar item has a switch for each, and Quit Makista. If the menu bar item is hidden in General, opening the app again brings the window back.

THE BAR
Turn it on in the Bar page. It is an extra bar of apps, folders and widgets beside the Dock. It does not change, hide or replace the Dock and reads none of its settings. It starts with five widgets and a tile named Add apps. Click that tile, or right-click the empty part of the bar, to add apps, a folder or a widget. Press and hold a widget to open its card.

THE ISLAND
Turn it on in the Island page. A pill appears at the top of the screen, in the middle. Rest the pointer on it or click it. Try Timer, Notes and Shelf: drag a picture onto the pill, then use the wand button to convert or zip it. New files go to the app's own folder, or to a folder chosen under Island, Options.

PERMISSIONS
Each question from macOS follows a button that says so. The rest of the app works without any of them.
- Calendar: Sources, Calendar, Connect. Shows the next events and their call links. Read only.
- Camera: the Mirror, in the Island or as a widget; the button is Use the Camera. Shows the picture while it is open. Nothing is recorded.
- Music (Apple Events): open Music, then Sources, Music, Connect. Shows the song, with buttons to pause and skip. The entitlements are com.apple.security.automation.apple-events, and com.apple.security.scripting-targets for com.apple.Music, limited to playback and reading the library, which holds the artwork.
- Pasting from other apps: only if clipboard history is turned on in Sources. The history is in memory and is gone when the app quits. Items marked as private are skipped.
- Local network: only if an address in the local network is added under Sources, Addresses to Check.
- Files: only what is chosen in an open panel or dropped on the app. Security-scoped bookmarks open them again after a relaunch.
- Login item: only with the switch in General.

NETWORK
One feature uses it, and does nothing until the user adds an address: Addresses to Check. NSAllowsArbitraryLoads is set for it: people check their own servers, and many of those in a home or an office answer over plain http. Nothing is loaded into a web view and no content is shown from these addresses, only whether they answered, with what code and how fast.

PRIVACY POLICY AND SUPPORT
Linked in About; the policy also at the foot of Sources.

FOCUS
The app offers a Focus Filter, so the Island can tell when a Focus starts and ends.
```
