<div align="center">

<img src="Resources/nxLaunch.svg" alt="nxLaunch Icon" width="128" height="128" />

# nxLaunch

### Pick up. Press play.

A pure native macOS TV launcher that turns your **[nxCompile](https://github.com/LowRezBandit/nxcompile)** and **[nxnative](https://github.com/seedds/nxnative)** library into a living-room console.

[![Platform](https://img.shields.io/badge/macOS-14%2B-blue.svg)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-5-orange.svg)](https://swift.org)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](LICENSE)
[![CI](https://github.com/LowRezBandit/nxlaunch/actions/workflows/ci.yml/badge.svg)](https://github.com/LowRezBandit/nxlaunch/actions/workflows/ci.yml)

<br />

<img src="docs/screenshots/showcase-hero.jpg" alt="nxLaunch Hero Dashboard" width="100%" />

</div>

---

## Your Mac, now a living-room console.

Hook your Mac up to a TV, or sit down at your desk, and step straight into your games. **nxLaunch** replaces Finder folders and the macOS Dock with a fast, full-screen console home screen built around your controller, complete with reactive backdrops, rich game details, screenshot galleries, and instant fullscreen launch.

### Browse effortlessly. Launch in an instant.

Your 12 most recently played titles sit front and center on the **Home** shelf. Need your entire collection? Press a single button to open **All Games** and switch between layouts on the fly.

<p align="center">
  <img src="docs/screenshots/showcase-library.jpg" alt="Home Shelf and All Games Grid" width="100%" />
</p>

When you press **Play**, nxLaunch glides straight into fullscreen.

<p align="center">
  <img src="docs/screenshots/showcase-launch.jpg" alt="Cancellable Fullscreen Game Launch" width="100%" />
</p>

---

## Jump out. Jump right back in.

Need to check something or switch titles mid-session? Tap Quick-Return to go back to nxLaunch without losing your place.

- **Auto-Paused in Background:** Your active game pauses so you can resume right where you left off.
- **Switch Games in One Tap:** Pick another title and nxLaunch closes the paused game and launches the next one automatically.

<p align="center">
  <img src="docs/screenshots/showcase-quick-return-1.jpg" alt="In-Game Quick-Return and Fast Switching Step 1" width="100%" />  
</p>

<p align="center">  
  <img src="docs/screenshots/showcase-quick-return-2.jpg" alt="In-Game Quick-Return and Fast Switching Step 2" width="100%" />
</p>

<p align="center"> 
  <img src="docs/screenshots/showcase-quick-return-3.jpg" alt="In-Game Quick-Return and Fast Switching Step 3" width="100%" />
</p>

---

## Atmosphere that adapts to every game.

nxLaunch samples each game's artwork to shift the entire room's mood as you browse—or lock in one of **9 built-in color themes** to match your setup.

<p align="center">
  <img src="docs/screenshots/showcase-themes.jpg" alt="Dynamic Backdrops and 9 Built-In Themes" width="100%" />
</p>

---

## Player profiles. Built for the whole family.

Share one Mac without mixing up saves, preferences, or age ratings. Create up to **4 local profiles** with avatars, accent colors, and optional _"Who's playing?"_ welcome screen—each synced to its own `nxnative` save slot.

- **Age Gating:** Set a per-profile age rating limit to filter the library and screensavers and block restricted games from launching.
- **Personal Appearance:** Give each profile its own background theme, hero backdrop artwork, and idle screensaver style.
- **Separate Home Shelves:** Switching profiles returns straight to your own Home shelf, with your games, playtime, and saves.

<p align="center">
  <img src="docs/screenshots/showcase-profiles.jpg" alt="Player Profiles, Age Gating, and Avatar Picker" width="100%" />
</p>

---

## Tuned for your TV.

Manage your entire living-room setup without ever reaching for a mouse.

- **Native 4K Scaling:** The whole UI scales cleanly from 1080p up to native 4K, keeping everything sharp and readable from the couch.
- **Display & Audio:** Switch TV resolution, refresh rate, HDR, and audio output right from your controller. Every display change includes a **15-second keep-or-revert** safety timer and automatically restores your desktop settings when you quit.
- **Save Backups & Restore:** Manage backups from the dedicated **Save Data** tab or per game. Back up and restore saves to a local folder or network volume with 5 rolling backups using `nxnative`'s naming structure.

<p align="center">
  <img src="docs/screenshots/showcase-tv-audio.jpg" alt="TV Video and Sound Settings and Per-Game Options" width="100%" />
</p>

---

## Tailored to every game.

Tweak game settings and manage save files with ease.

- **Per-Game Options:** Fine-tune docked or handheld mode, language, rumble, LAN play, and advanced options for each title before you launch.
- **Copy Saves Between Players:** Share your save files from any game with the other players. Or take one of theirs!

<p align="center">
  <img src="docs/screenshots/showcase-game-options.jpg" alt="Per-Game Options and Save Management" width="100%" />
</p>

---

## Controllers that feel alive.

Pick up an Xbox, PlayStation, or Nintendo Switch controller over Bluetooth or USB and start playing immediately.

- **Adaptive Button Icons:** On-screen button prompts automatically match your connected Xbox, PlayStation, or Switch controller.
- **Player LEDs & Lightbars:** Player assignment LEDs and lightbar colors for Switch Pro, Joy-Con pairs, DualSense, and DualShock 4.
- **CoreHaptics & Audio:** Subtle controller feedback and sound effects give every scroll, toggle, and launch a crisp feel.
- **Three-Way Input Parity:** Every screen works seamlessly with controller, keyboard, mouse, or trackpad.

---

## Ten screensavers.

Step away and your TV transforms into a living gallery. Choose from **10 crafted screensavers**—including _Fireworks_, _Mosaic Wall_, _Kaleidoscope_, _Constellation_, _Waves_, _Attract Mode_, _Starfield_, _Pixel Dust_, _Color Aura_, and _Icon Bounce_—complete with a clock and one-press **Play** prompt.

<p align="center">
  <img src="docs/screenshots/showcase-screensavers.jpg" alt="Ten Idle Screensaver Styles" width="100%" />
</p>

<p align="center">
  <img src="docs/screenshots/showcase-screensavers-1.jpg" alt="Ten Idle Screensaver Styles" width="100%" />
</p>

<p align="center">
  <img src="docs/screenshots/showcase-screensavers-2.jpg" alt="Ten Idle Screensaver Styles" width="100%" />
</p>

---

## Pure speed. Plug-and-play storage.

Built natively in Swift and AppKit with zero background bloat. nxLaunch opens instantaneously, uses under **15 MB** of memory at idle, and drops to effectively **0% CPU** the moment your game starts—so every ounce of Apple Silicon performance goes to your frame rate.

Store your games on an external SSD? Point nxLaunch at any folder—or plug in a removable drive—and your library appears automatically, with out-of-the-box detection for **[nxCompile](https://github.com/LowRezBandit/nxcompile)** directories.

---

## Better Together: nxLaunch + nxCompile

Turning your Switch dumps into a polished living-room library takes just two apps. **[nxCompile](https://github.com/LowRezBandit/nxcompile)** packs your base games, updates, and DLC into native macOS apps—and **nxLaunch** detects them the moment they're built.

<p align="center">
  <img src="docs/screenshots/showcase-nxcompile.jpg" alt="Build with nxCompile and Play in nxLaunch" width="100%" />
</p>

<div align="center">

<a href="https://github.com/LowRezBandit/nxcompile">
  <img src="https://raw.githubusercontent.com/LowRezBandit/nxcompile/main/Resources/nxCompile.svg" alt="nxCompile Icon" width="72" height="72" />
</a>

**Ready to build your library?**

[![View nxCompile](https://img.shields.io/badge/Get_nxCompile_on_GitHub-1663B8?style=for-the-badge&logo=github&logoColor=white)](https://github.com/LowRezBandit/nxcompile)

</div>

---

## Controls

<table width="100%">
  <thead>
    <tr>
      <th align="left" width="32%">Action</th>
      <th align="left" width="30%">Controller</th>
      <th align="left" width="38%">Mouse / Keyboard</th>
    </tr>
  </thead>
  <tbody>
    <tr>
      <td><strong>Navigate</strong></td>
      <td><kbd>✚ D-Pad</kbd> / <kbd>🕹️ L-Stick</kbd></td>
      <td><kbd>↑</kbd> <kbd>↓</kbd> <kbd>←</kbd> <kbd>→</kbd> / Click / Scroll</td>
    </tr>
    <tr>
      <td><strong>Launch Game</strong></td>
      <td><kbd>Ⓐ</kbd></td>
      <td>Double-Click / <kbd>⏎ Return</kbd></td>
    </tr>
    <tr>
      <td><strong>Game Options</strong></td>
      <td><kbd>Ⓧ</kbd></td>
      <td>Right-Click</td>
    </tr>
    <tr>
      <td><strong>Page Jump</strong></td>
      <td><kbd>L1</kbd> <kbd>R1</kbd> / <kbd>L2</kbd> <kbd>R2</kbd></td>
      <td>Click Dots / <kbd>PgUp</kbd> <kbd>PgDn</kbd> / <kbd>[</kbd> <kbd>]</kbd></td>
    </tr>
    <tr>
      <td><strong>Jump to First / Last</strong></td>
      <td>—</td>
      <td><kbd>Home</kbd> / <kbd>End</kbd></td>
    </tr>
    <tr>
      <td><strong>Sort</strong> (<code>Recent</code> · <code>A–Z</code> · <code>Z–A</code>)</td>
      <td><kbd>Ⓨ</kbd></td>
      <td>Click Sort / <kbd>⇥ Tab</kbd></td>
    </tr>
    <tr>
      <td><strong>Jump to All Games / Home</strong></td>
      <td><kbd>⧉ Options</kbd> / <kbd>Ⓡ3</kbd></td>
      <td>Click Home / All Games / <kbd>G</kbd></td>
    </tr>
    <tr>
      <td><strong>Rescan Library</strong></td>
      <td><kbd>Ⓛ3</kbd></td>
      <td>Click Rescan / <kbd>R</kbd></td>
    </tr>
    <tr>
      <td><strong>Settings</strong></td>
      <td><kbd>☰ Menu</kbd></td>
      <td>Click Settings / <kbd>,</kbd></td>
    </tr>
    <tr>
      <td><strong>Quick-Return to nxLaunch</strong></td>
      <td><kbd>Start</kbd> + <kbd>Select</kbd> / <kbd>Home</kbd></td>
      <td><kbd>⌘⇧⎋</kbd></td>
    </tr>
    <tr>
      <td><strong>Quit / Back</strong></td>
      <td><kbd>Ⓑ</kbd></td>
      <td>Click Quit / <kbd>⎋ Esc</kbd></td>
    </tr>
  </tbody>
</table>

### Controller Home Button

On macOS the controller **Home** button opens Apple's Games app. With **Settings → Controls → Intercept Home Button (Replace Apple Games)** on (the default), nxLaunch closes the Games app as it opens and comes to the front instead. If a game is running it does a Quick-Return; if you are already back in nxLaunch mid-game it just stays in front (it never jumps you back into the game). Turn the setting off to use Apple's Games app normally.

This only works while nxLaunch is running. Closing the nxLaunch window quits the app, so to have the Home button work right after you log in, add nxLaunch under **System Settings → General → Login Items & Extensions → Open at Login**.

---

## Installation

### Download Pre-built Binary (Recommended)

No Xcode or external dependencies are required—just **macOS 14.0+** on **Apple Silicon**:

1. Download the latest `.zip` from the **[Releases](https://github.com/LowRezBandit/nxlaunch/releases)** page, unzip it, and move **nxLaunch.app** to `/Applications`.
2. **Allow the unsigned app in macOS Gatekeeper:** Because the app is not notarized with an Apple Developer ID, clear the quarantine attribute before opening:
   ```bash
   xattr -cr "/Applications/nxLaunch.app"
   ```
   _(Alternatively, open **System Settings → Privacy & Security** after attempting to launch and click **Open Anyway**.)_
3. Open **nxLaunch**, press **`☰ Menu`** on your controller or **`,`** on your keyboard to open **Settings**, and select your games folder.

### Build from Source

Requires **macOS 14.0+** (Apple Silicon) and **Xcode**.

```bash
git clone https://github.com/LowRezBandit/nxlaunch.git
cd nxlaunch
make
make install
```

To build and run the test suite via Swift Package Manager:

```bash
swift build
swift test
```

---

## Contributing

Contributions are welcome! See [CONTRIBUTING.md](CONTRIBUTING.md) for development setup and PR guidelines, and [AGENTS.md](AGENTS.md) if you use an AI coding assistant.

---

## License

This project is licensed under the **GNU General Public License v3.0** — see [LICENSE](LICENSE) for details.

### Credits

- The Apple Games Home-button interception pattern is adapted from **[vTanco/nxnative-console](https://github.com/vTanco/nxnative-console)** (MIT License, Copyright (c) 2026 vTanco). See [Resources/LICENSES/nxnative-console-MIT.txt](Resources/LICENSES/nxnative-console-MIT.txt).

---

## Disclaimer

nxLaunch is a companion frontend for **[nxnative](https://github.com/seedds/nxnative)** and **[nxCompile](https://github.com/LowRezBandit/nxcompile)**. It does **not** include any copyrighted game files, firmware, or encryption keys.

nxLaunch / nxCompile is an independent, open-source project and is not affiliated with, endorsed, or sponsored by Nintendo Co., Ltd. All product names, logos, game titles, screenshots, and artwork shown in this repository are the property of their respective owners and are used solely for illustrative, educational, and compatibility-demonstration purposes.
