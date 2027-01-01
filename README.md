<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset=".github/assets/banner-dark.png">
    <img src=".github/assets/banner-light.png" width="100%" alt="Isola: the same old Dynamic Island, but it's free, open source, and cross-platform.">
  </picture>
</p>

<p align="center">
  <a href="https://github.com/Natuworkguy/Isola/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/Natuworkguy/Isola?label=release&color=14B8A6"></a>
  <a href="https://github.com/Natuworkguy/Isola/actions/workflows/build.yml"><img alt="Build" src="https://github.com/Natuworkguy/Isola/actions/workflows/build.yml/badge.svg"></a>
  <img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14%2B-111?logo=apple&logoColor=white">
  <img alt="Windows 10 and 11" src="https://img.shields.io/badge/Windows-10%20%26%2011-0078D4?logo=windows&logoColor=white">
</p>

<p align="center">
  <a href="https://www.youtube.com/watch?v=arPCowm-AFM"><b>Watch the video</b></a> &nbsp;·&nbsp;
  <a href="#download"><b>Download</b></a> &nbsp;·&nbsp;
  <a href="#features"><b>Features</b></a> &nbsp;·&nbsp;
  <a href="#notifications"><b>For developers</b></a> &nbsp;·&nbsp;
  <a href="#build-and-run"><b>Build</b></a> &nbsp;·&nbsp;
  <a href="Windows/README.md"><b>Windows</b></a>
</p>

<p align="center">
  Isola is a toolkit for your Mac or PC, and a Dynamic Island is one of its features.<br>
  Capture, dictation, the Ring, your files and your clipboard, with music, widgets and Live Activities in an island
  you can turn off.
</p>

<p align="center">
  <sub>Isola's other name is <b>XNTK</b>: the ToolKit used by XN Software, plus some other fun gadgets.</sub>
</p>

<br>

<table align="center">
  <tr>
    <td align="center" width="33%"><b>Tools</b><br><sub>Capture, Copy text, Dictation, the Ring and window snapping</sub></td>
    <td align="center" width="33%"><b>File Tray and Basket</b><br><sub>Drop files in, or shake a file or link for actions</sub></td>
    <td align="center" width="33%"><b>Clipboard</b><br><sub>Everything you copied, as cards you can search</sub></td>
  </tr>
  <tr>
    <td align="center"><b>Dynamic Island</b><br><sub>Optional: glass or black, notch or no notch, with 26 widgets</sub></td>
    <td align="center"><b>Media</b><br><sub>Whatever is playing, with artwork and controls</sub></td>
    <td align="center"><b>Live Activities</b><br><sub>Timers that ring, privacy dots, drives, downloads and more</sub></td>
  </tr>
</table>

## Download

<table align="center">
  <tr>
    <th>Mac</th>
    <th>Windows (Intel and AMD)</th>
    <th>Windows on ARM</th>
  </tr>
  <tr>
    <td align="center"><a href="https://github.com/Natuworkguy/Isola/releases/latest"><code>Isola-macOS.dmg</code></a></td>
    <td align="center"><a href="https://github.com/Natuworkguy/Isola/releases/latest"><code>Isola-Windows-x64-Setup.exe</code></a></td>
    <td align="center"><a href="https://github.com/Natuworkguy/Isola/releases/latest"><code>Isola-Windows-arm64-Setup.exe</code></a></td>
  </tr>
  <tr>
    <td align="center"><sub>macOS 14 or later, Apple silicon and Intel</sub></td>
    <td align="center"><sub>Windows 10 and 11</sub></td>
    <td align="center"><sub>Windows 11</sub></td>
  </tr>
</table>

Or install it with one line, which picks the right download for your computer, installs it and starts it. Where a
release has no download for your system yet, it builds Isola from source, installing what that needs first (the Xcode
Command Line Tools on a Mac, the .NET 8 SDK on Windows). `--dev` (`-Dev`) installs the dev version, built from source,
and `--uninstall` (`-Uninstall`) takes Isola back out.

Mac:

    curl -fsSL https://raw.githubusercontent.com/Natuworkguy/Isola/main/install.sh | bash

Windows (PowerShell):

    irm https://raw.githubusercontent.com/Natuworkguy/Isola/main/install.ps1 | iex

On the Mac, open the disk image and drag Isola to Applications. The Mac app is Swift, SwiftUI and AppKit. It is not
notarised, so the first time, right-click it and choose Open. On Windows, the installer needs no administrator rights
and adds Isola to the Start menu, with an uninstaller in Settings, Apps. The Windows app is C# and WPF, a single
self-contained `Isola.exe`, also in a zip to run without installing; see [Windows/](Windows/README.md) for everything
specific to it.

Isola keeps itself up to date. Once a day it looks for a new release (Settings, General, Updates), shows it in the
island, and Update installs it in place and restarts Isola. Turn on Follow dev builds, in the menu bar or tray menu or
in Settings, to follow the dev branch instead: each new commit that changes your platform's app is built on your
computer and put in place the same way. A copy installed with `--dev` (`-Dev`), or built from a clone with dev
checked out, starts with Follow dev builds on. A copy from before the updater gets onto dev with the dev installer,
run once:

    curl -fsSL https://raw.githubusercontent.com/Natuworkguy/Isola/dev/install.sh | bash -s -- --dev

    & ([scriptblock]::Create((irm https://raw.githubusercontent.com/Natuworkguy/Isola/dev/install.ps1))) -Dev

## Works on every Mac

- **Notched MacBooks:** the island grows out of the hardware notch.
- **iMac, Studio Display, external monitors (no notch):** a virtual island. Choose a pill attached to the top edge or
  a capsule floating in the menu bar, in black or Dynamic Glass, how big it is when idle, and whether it hides
  until you reach for it.
- **Several displays:** pin it to the notched or main display, or let it follow the pointer.

## Features

Isola is a toolkit first, and the Dynamic Island is one of its features, with its own switch in Settings, General (and
in the menu bar menu on a Mac, or the tray icon's menu on Windows). Turned off, the island stays out of sight:
Control-Option-A (Ctrl+Alt+A on Windows), the Ring or the tray icon still opens it, and it shows for a moment when a
tool or a ringing timer needs to tell you something. When the island shrinks or goes away, it melts back up into the
notch or the top edge.

The island moves as one piece: springs that carry on from wherever they are when you interrupt them, a cover that grows
from the closed island into the player, and a swipe it follows under your fingers. News that fits in a few words stays
as low as the closed island. When two things go on at once, the second gets a small bubble beside it. It follows Reduce
Motion, Increase Contrast, Reduce Transparency and VoiceOver.

- **Home:** a row of live widgets, and a pencil that arranges them right in the island. The widgets shrink with dashed
  outlines; drag them into a new order, or drag new ones up from the gallery. 26 widgets: clock, analog clock, world
  clock, now playing, weather, battery, system graphs, network speed, storage, uptime, next event, today, month,
  day and year progress, timer, Focus sessions, stopwatch, clipboard, File Tray, shortcuts, Keep Awake, moon phase,
  dice, counter, a colour picker, the batteries of your Bluetooth devices, and your TV. Separators, as many as you like, split them into groups.
- **Media:** whatever macOS reports as now playing: Music, Spotify, podcasts, VLC, and videos in Safari, Chrome and
  other browsers. Artwork, the source app, a draggable seek bar and transport controls, and a card for each app when
  several play: every app making sound gets one, Music and Spotify with their track and their own controls, others by
  name with a click that brings them forward. Click a card and it grows into the big player, with a back button to the
  list. Helper processes (a browser's GPU process, say) are never taken for a player. Pop it out into a floating player that stays on the desktop, on every
  Space; it grows a row for each other app playing. Turn on lyrics and the line being sung shows under the artist.
- **Flash:** music Flash plays itself shows like any other player, with a seek bar, play and pause, and previous and
  next: on this Mac, on Flash Bot or on speakers, with where it plays beside Flash's name. A song
  another app plays shows as that app's, never as Flash's. Flash pairs Isola by itself, through an `isola://pair`
  link, once the Isola extension is in Flash: nothing to type.
- **TV and Cast:** the TV widget finds the Chromecasts, Google TVs, Android TVs, Nest speakers, Apple TVs and AirPlay
  TVs on your network. For a Cast TV it shows what is on (the app, and the title, artwork and progress when the app
  says), with play and pause, back 10 and ahead 30 seconds, a seek bar, the TV's volume and mute, and Stop. Drop a
  video, song or picture from the Mac on it and it plays on the TV (Isola serves the file on your network while it
  plays, so seeking works). Or send Safari's page or a copied link: YouTube links open in the TV's YouTube, and links
  straight to a video, stream, song or picture play as they are. For an AirPlay TV: send Music's sound to it, or mirror
  the screen. When something new starts on the TV, from anyone's phone or from the Mac, the island says what, with
  Pause. A Google TV or Android TV also gets a remote, over adb once the TV has allowed this Mac: arrows and OK,
  Back, Home, power, volume, typing into its search boxes, and opening its apps. The Mac's arrow keys work it too.
- **Safari:** when the sound is Safari's, the card has Tab (brings forward the tab that plays it), back and ahead ten
  seconds, Speed and Picture in Picture (those last three need Develop, Allow JavaScript from Apple Events in Safari;
  Isola says so if it's off). Downloads show their progress in the ears while they come in, with the speed and the
  time left (Chrome's and Firefox's too, by size). In Tools: put the page in front into the File Tray as a link to drag
  anywhere, add it to the Reading List, copy its link, or AirDrop it. Safari web apps (Add to Dock) and Safari
  Technology Preview are recognised as themselves.
- **Live Activities:** the island answers what is happening on your Mac.
  - Volume and brightness as a bar beside the notch.
  - Timers and alarms ring in the island with Stop and Repeat or Snooze: Isola's own Timer and Focus sessions, and
    the Clock app's alarms and timers, whose banner Isola moves out of sight.
  - A running timer, Focus session or stopwatch counts in the ears.
  - Green and orange privacy dots while the camera or microphone is in use.
  - Banners for charging and battery, any Bluetooth device connecting (keyboards, mice, trackpads, headphones,
    controllers, with their battery) and running low, drives (with Eject), VPNs, downloads
    finishing, screenshots and screen recordings, going offline and coming back, displays, Caps Lock, the keyboard
    layout, meetings about to start, low storage and Focus.
  - AirPods arrive in a small animated card, with the separate left/right/case levels macOS actually reports (missing
    levels stay missing). Optional charge reminders use individual reported levels at 15% or less, rearm after 30%,
    and announce readiness when both earbuds are reported at 80% or more after a lower reading. This is not a
    charging-state or Find My integration. If this Mac changes audio output away from AirPods, an optional
    local-route banner names the new output on this Mac, not an inferred remote device.
  - Each has its own switch. Optionally Isola takes over the volume, mute and brightness keys so the macOS overlay
    never appears.
- **Live Activities from anything:** apps and scripts can start their own activity with a checklist that ticks off
  in place, a progress ring or a countdown, using `isola://activity` links. See
  [Live Activities from anything](#live-activities-from-anything).
- **Lock screen:** macOS hides the text of notifications while the Mac is locked, so Isola draws its own cards over the
  lock screen for those Live Activities from apps and scripts, updating in place. Pick their look in Settings,
  Notifications, with a preview: Island (a black pill under the clock), Glass, Minimal, Colour, or plain macOS
  notifications. Dismiss, above the cards, sends them away until the Mac locks again, and unlocking clears them.
  One switch, in Settings or the menu bar menu, turns this off.
- **File Tray:** drop files in, drag them back out, AirDrop or share them, zip them to Downloads, convert images,
  shrink them to send, combine PDFs and images into one PDF, or copy the text in an image. It takes Mail messages and
  pictures from web pages too. Watched folders (Downloads, say) put their new files in it by themselves.
  `open -a Isola report.pdf` adds a file from the command line. Files are never moved or copied.
- **Basket:** shake a file or web link while dragging to open the menu at the pointer. Files offer Tray, AirDrop,
  Convert or Zip; links offer Tray (as a .webloc), AirDrop, Copy Link or Open Link. Drop onto an action to use it.
- **Clipboard:** text, links, colours and images you copy, as preview cards you can search. Click one to copy it
  again, or copy the text in an image. Concealed copies from password managers are skipped.
- **Tools,** each on a Control-Option shortcut, in the island's Tools tab and the Ring, and each can be turned off:
  - **The Ring** (⌃⌥Space): a circle of tools around the pointer.
  - **Capture** (⌃⌥⇧S): pick an area and mark it up (pen, arrow, box, highlighter, blur, text), then copy, save
    or drop it in the tray. **Copy text** (⌃⌥⇧T) reads the text in an area and copies it.
  - **Dictation** (⌃⌥⇧D): what you say shows in the island as you say it, then is typed where you were.
  - **Window snapping:** ⌃⌥ and an arrow for halves, U I J K for quarters, D F G for thirds, Return to fill.
  - **Calls** in Zoom, Teams and FaceTime: a call timer, with Mute and Leave; ⌃⌥⇧M mutes the microphone.
  - **Menu bar tidying:** icons dragged left of Isola's divider hide behind a chevron.
- **Calendar** and **System** tabs: your next events, and CPU, memory, disk and battery gauges.
- **Gestures and a shortcut:** swipe down on the island to open it and up on its top edge to close it, swipe sideways
  over the music to skip tracks, or press Control-Option-A from anywhere.
- **Full screen:** in a full-screen app, game or video the island fades away, and comes back after. Banners still
  show. One switch in Settings, Look.
- **Look:** black, or Dynamic Glass, in every style: floating in the menu bar or attached to the top edge.
  Dynamic Glass blurs and takes on the colour of whatever is behind the island; on macOS 26 it is the system's own
  `glassEffect`. The album art lends the open player a little of its colour.
- **Notifications from anything:** apps and scripts can show a short banner with an `isola://notify` link. See
  [Notifications](#notifications).

Everything is configurable under the menu bar icon, Settings: a search that finds each setting on any page and takes
you to it, and a live preview of the island that follows the size, style and material as you change them. A welcome
tour shows the way the first time (its keys press down as you press yours, and its last page offers to move the
installer to the Trash), and Isola says when a newer version is out. Opening Isola again from Applications, Launchpad or
Spotlight opens Settings too. While Settings or the welcome tour is open, Isola is in the Dock, Command-Tab and
Mission Control like any app, with its own menu bar. On a Mac with Screen Time limits, that window is where
macOS asks for more time, and opening it once puts Isola in Screen Time's list of apps, so it can be Always Allowed.

### What it won't do

Isola never sends your clipboard, files or music anywhere. Two things go online, and only when you use them: the
Weather widget asks a public service for a rough location from your network address, then Open-Meteo for the
forecast, while it is on your Home tab; and lyrics, off until you turn them on, ask LRCLIB for the words of the song
playing, sending its title, artist and length. macOS gives apps no way to read other apps' notifications or the current Focus, so Clock
alerts use Accessibility and Focus needs Full Disk Access; Settings says so beside each, and both are optional.

## Build and run

```bash
cd Isola/macOS
./build_app.sh
open build/Isola.app
```

Works with the Xcode Command Line Tools alone. `UNIVERSAL=1 ./build_app.sh` makes an arm64 + x86_64 build,
`VERSION=1.2.0` stamps a version, `ZIP=1` also writes `build/Isola-macOS.zip`, and `DMG=1` the installer,
`build/Isola-macOS.dmg`, laid out by [dmgbuild](https://github.com/dmgbuild/dmgbuild) over a background drawn in
`Resources/DMGBackground.html` (`Resources/render_dmg_background.py` renders it again after a change). The Windows app builds with `Windows/build.ps1`, or `Windows/build.sh` from Linux or macOS.

The build downloads a pinned commit of [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter)
(BSD-3-Clause), compiles it with `clang`, and bundles it in `Isola.app/Contents/Resources/Adapter`. It is how the
Media tab reads system-wide Now Playing on macOS 15.4 and later, by running Apple's own `/usr/bin/perl`. At launch
Isola tests it, and if it does not work (or could not be built) it falls back to polling Music and Spotify only.

macOS may ask for permission to control Music or Spotify (only used for that fallback), to read your calendar, to use
Bluetooth (only to notice headphones connecting), to see your Downloads and Desktop folders (only to notice downloads
and screenshots arriving), and for Accessibility (the media keys and Clock alerts). All are optional.

## Notifications

Open an `isola://notify` link and the island grows into a banner for a few seconds. From a script:

```bash
open -g "isola://notify?title=Build%20done&text=All%20tests%20pass&symbol=checkmark.circle.fill&color=green"
```

`-g` keeps whatever you are doing in front. Encode spaces as `%20` (or `+`).

| Parameter | Meaning |
| --- | --- |
| `title` | First line, bold. |
| `text` | Second line. With no title it becomes the only line. |
| `symbol` | Any [SF Symbol](https://developer.apple.com/sf-symbols/) name. Default `bell.fill`. |
| `color` | `red`, `orange`, `yellow`, `green`, `mint`, `teal`, `cyan`, `blue`, `indigo`, `purple`, `pink`, `brown`, `gray`, or hex like `ff9500`. Default mint. |
| `duration` | Seconds on screen, 1 to 30. Default 4. |
| `sound` | A macOS sound, such as `Glass`, `Ping` or `Hero`. Default none. |

Click the banner to put it away. Since any app can open the link, a banner only ever shows text: no buttons, links or
actions. Banners can be switched off in Settings, Island, Notifications.

A voice's cues are left out of the text of banners and Live Activities alike: a word or two in brackets, like `[warm]`,
`[ laugh ]` or `[bot:love]`, and stage directions like `*laughs*`. A markdown link's `[words](address)` stays.

## Live Activities from anything

Open an `isola://activity` link to start a Live Activity, open the same id again to update it in place, and end it
when you are done:

```bash
open -g "isola://activity?id=build&title=Build&subtitle=Release&symbol=hammer.fill&color=orange&steps=done:Fetch|active:Compile|todo:Test"
open -g "isola://activity?id=build&steps=done:Fetch|done:Compile|active:Test&progress=0.66"
open -g "isola://activity/end?id=build"
```

The activity sits in the ears beside the notch. When it starts, and each time its steps change, it grows into a card
for a few seconds: its icon, title and subtitle, then the steps as a checklist, done ones ticked and the current one
playing. Click the island to see the card again.

An activity can hold a conversation instead, as it goes: `lines` lists who said what, and each time it changes the
card shows the latest three, the newest brightest and the activity's own speaker (the one its `title` names) in its
colour. Send the whole conversation each time, and the words still being said as its last line, with `mic=talking`
while someone speaks into it:

```bash
open -g "isola://activity?id=talk&title=Flash&symbol=waveform&color=d97757&mic=listening&lines=You:what's%20on%20today|Flash:Two%20meetings,%20at%2010%20and%203."
```

| Parameter | Meaning |
| --- | --- |
| `id` | Required: letters, digits, `.`, `-` and `_`, up to 64. The same id updates the activity. |
| `title`, `subtitle` | The card's header. The subtitle follows a dot, in the activity's colour. |
| `symbol`, `color` | As for notify. Default `sparkles` and mint. |
| `steps` | Up to 12, separated by `\|`, each `done:`, `active:`, `todo:` or `failed:` and its text. |
| `lines` | A conversation: up to 6, separated by `\|`, each a speaker, `:`, and what they said. Shown instead of steps. |
| `progress` | 0 to 1: a ring in the ears and a bar on the card. Empty clears it. |
| `trailing` | Up to 8 characters for the right ear, such as `2/5`. |
| `countdown`, `elapsed` | Seconds: count down to zero, or up from that many, in the ears. Empty clears. |
| `priority` | `low` lets music keep the ears while this runs. |
| `mic` | `talking`, `listening`, `on` or `off`: the activity is using the microphone, so Isola's own orange dot and "Microphone in use" banner stay away while it runs. While `listening` or `talking`, live bars take the place of its icon, calm while it waits and lively while you speak. |
| `peek` | `1` shows the card now, `0` keeps it in the ears. By default it shows when the steps or lines change. |
| `ttl` | Seconds the activity lasts without another link, 10 to 7200. Default 300. Kept until a link changes it. |
| `pid` | The process keeping the activity, such as your script or app: it ends as soon as that process quits. |

Only the parameters you give change. Your app keeps its activity going: an activity that hears nothing for its `ttl`
ends (a countdown runs out first), and so does one whose `pid` quits, so an app that stopped or crashed never leaves
it behind counting up. A link with only the id keeps it going and changes nothing, so a long quiet stretch needs one
now and then:

```bash
open -g "isola://activity?id=build"
```

End it yourself with `/end` when the work is over. At most eight activities from links run at once. Like notify links, activities only ever show text. They can be switched off in
Settings, Island, Notifications. [flash-isola](https://github.com/Natuworkguy/flash-isola) uses this to show
[Flash](https://github.com/Natuworkguy/Flash)'s plan as a live checklist, and a "Hey Flash" conversation as it is
spoken.

## Releases and contributing

`main` is the current stable release; `dev` holds everything since. Contributions go in as pull requests into `dev`,
and a release is a pull request from `dev` into `main`, tagged from `main`. GitHub Actions builds both apps on every
push and pull request, and the **Release** workflow publishes the tagged version with its installers and zips attached. See
[CONTRIBUTING.md](CONTRIBUTING.md).

<details>
<summary><b>Where everything lives</b></summary>
<br>

| Folder | What |
| ------ | ---- |
| `macOS/` | The Mac app: Swift, SwiftUI and AppKit, built with `macOS/build_app.sh` |
| `Windows/` | The Windows app: C# and WPF on .NET 8, built with `Windows/build.ps1` (or `build.sh`) |

In `macOS/Sources/Isola`:

| File | Role |
| --- | --- |
| `main.swift`, `AppDelegate.swift` | Entry point, menu bar item, settings window |
| `Prefs.swift` | Preference keys, defaults and option enums |
| `AppState.swift` | Shared state and the list of tabs |
| `NotchController.swift` | Panel placement, notch and notchless layout, pointer polling |
| `IslandView.swift`, `IslandChrome.swift` | The island and its bubble, glass material, tab bar, collapsed live activity |
| `IslandShape.swift`, `Motion.swift` | The island's outline, and every spring and transition in one place |
| `NowPlayingMonitor.swift`, `NowPlayingView.swift` | Media tab state and UI, AppleScript fallback |
| `MediaRemoteStream.swift` | Bridge to the bundled adapter: stream, play/pause, skip, seek |
| `FlashConnection.swift` | Pairing with Flash, what it plays from its event stream, and its controls |
| `FileTray.swift`, `TrayView.swift` | File tray |
| `FileActions.swift` | AirDrop, image conversion and zip, shared by the tray and the Basket |
| `Basket.swift` | The drop target that appears when a dragged file or web link is shaken |
| `ClipboardMonitor.swift`, `ClipboardView.swift` | Clipboard history: text, links, colours and images, with search |
| `CalendarMonitor.swift`, `CalendarView.swift` | EventKit |
| `SystemStats.swift`, `SystemView.swift` | System gauges |
| `SettingsView.swift` | Settings window |
| `MediaKeys.swift` | Optional takeover of the volume and brightness keys, hiding the macOS overlay |
| `LiveActivities.swift` | Volume, brightness, power, headphones, drives and VPN, shown as a bar or a banner |
| `SystemActivities.swift` | Camera and microphone, downloads, screenshots, network, displays, Caps Lock, keyboard, meetings, storage, Focus, Clock alerts |
| `ActivityViews.swift` | Live Activities in the ears, their cards and the privacy dots |
| `HomeView.swift`, `HomeWidgets.swift` | The Home tab, arranging it, and every widget |
| `HotKey.swift` | The keyboard shortcut |
| `FloatingPlayer.swift` | The floating player window |
| `Notify.swift` | `isola://notify` and `isola://activity` links, and the banners they show |
| `MemoryGuard.swift` | The memory limit: caches go, then a fresh copy of Isola, if it ever uses too much |

</details>

<br>

<p align="center"><sub>Made by Natuworkguy. Free and open source, for Mac and PC.</sub></p>

### AirPods controls for YouTube Shorts (macOS)

In **Settings → Tools → YouTube Shorts**, independently enable head gestures,
experimental volume swipes, or Siri shortcuts. Open a Short in Safari or Chrome
and click its video. Isola requests normal macOS Accessibility and browser
Automation access; Motion & Fitness is needed only for head gestures.

- Nod down and return to centre for the next Short; nod up and return for the
  previous one. Flip the direction switch if your device reports reversed tilt.
- Swipe up/down on supported AirPods for next/previous. This uses changes to the
  AirPods master volume, not a raw touch API, so keyboard volume keys and other
  volume changes while Shorts is active also count. Isola restores the old
  volume after sending the navigation command. At minimum/maximum volume or on
  headphones without a settable master volume, a swipe may do nothing.
- Choose **Add Next Short to Siri** and **Add Previous Short to Siri** and confirm
  the Shortcuts imports. Then say “Hey Siri, Next Short in Isola” (or “Previous
  Short in Isola”) to Siri on the Mac. If signing/importing is unavailable, use
  **Copy link** and create an Open URLs shortcut with the indicated name.
- Off by default. Only the verified active Shorts tab accepts navigation, no
  background videos, text fields or lock screen. No microphone is opened by Isola.
