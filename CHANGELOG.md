# Changelog

All notable changes to **nxLaunch** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- **Artwork & App Icon Editor:** New **Artwork & App Icon** row in **Game Options** opens a child modal with **Icon**, **Background**, **Cover**, and **Logo** tabs (L1/R1, Q/E, or click). Each slot shows a live preview with a **Custom**/**Automatic** badge and pixel dimensions, and supports **Choose from File…** (PNG, JPEG, WebP, HEIC, TIFF, ICNS), drag & drop onto the preview, **Browse SteamGridDB**, **Reset to Automatic**, and **Reset All Artwork**. Works with controller, keyboard, and mouse.
- **Persistent Artwork Overrides:** Custom artwork is stored per game in `~/Library/Application Support/nxLaunch/artwork/<game-key>/` with a `manifest.json`, isolated from the metadata cache so refreshes and **Clear Cache** never remove it. Custom icons flow through `GameAssetStore` (cards, All Games, hero, screensaver, active-game bar) and re-sample ambient/glow colors immediately; custom backgrounds replace the eShop hero banner and logos replace the hero's text title.
- **macOS App Bundle Icon Sync:** Setting or resetting a game's icon also updates the real `.app` icon in the background. Ad-hoc/unsigned bundles (all `nxnative` builds) get `Contents/Resources/AppIcon.icns` + `CFBundleIconFile`, are re-signed ad-hoc, and are verified with `codesign --verify --strict`, with the original icon backed up under `~/Library/Application Support/nxLaunch/app-icons/` and an atomic rollback on any failure. Developer ID/Apple-signed apps keep their signature and receive a Finder custom icon instead.
- **SteamGridDB Integration:** Search SteamGridDB and pick icons, heroes, grids, or logos from a thumbnail grid (full-resolution images download only when chosen). The API key lives in the macOS Keychain and can be pasted or removed from **Settings › Library › SteamGridDB API Key** or inline in the editor.

## [1.8.7] - 2026-12-24

### Fixed

- **Quick-Return & Game Close Reliability:** Fixed `GameLauncher` bouncing focus back into two-stage games (such as `nxnative` wrapper + `dmhost`) and timing out with _"Could not close …"_ when exiting. Pause/unpause now targets the preferred `dmhost` process, and quitting terminates all matching game instances.
- **Game Options Modal Width:** Locked the **Game Options** card to its scaled `820pt` width (clamped on narrow windows) and synced the footer note's `preferredMaxLayoutWidth` so long helper text wraps cleanly instead of widening the modal.

## [1.8.6] - 2026-12-24

### Added

- **Dedicated Save Data Settings Tab:** Reorganized **Settings** into **Library**, **Save Data**, **Display & Audio**, **Appearance**, and **Controls** tabs with an inline **Save Data** tab for managing backups across profiles and games, revealing backup folders in Finder, and toast feedback.
- **Game Options Reset All:** Added a **Reset All** action in **Game Options** alongside live save status checking for the active profile.

### Changed

- **Merged Toast Notification & Player Profile:** Merged the player profile pill with controller connection, library scan, and error toast notifications into a single top-left notification system with a shared queue, so multiple notifications don't overlap or get lost. It's sweet.
- **Direct Game Launching & Refocusing:** Updated `GameLauncher` to launch game bundles directly and prefer the `dmhost` process when refocusing an active game.
- **Fireworks Screensaver Polish:** Refined shell timing and spark animation handling in the **Fireworks** screensaver.
- **Local Signing Target:** Parameterized `CODESIGN_IDENTITY` in the `Makefile` (with an `install-local` target) and updated CI/CD workflows to explicitly use ad-hoc signing (`-`).

### Fixed

- **Save Backup Progress Bar Scaling:** Fixed the save backup progress bar not scaling properly on 4K displays.
- **Nested Modal Scrims:** Suspended parent modals when opening Save Data as a child modal from **Settings**, **Game Options**, or **Profiles** so scrims don't stack.
- **Game Options Scrolling:** Matched overlay scroller configuration in **Game Options** to hide scrollbars consistently.

## [1.8.5] - 2026-12-23

### Added

- **Per-Player & Global Game Backups & Restore:** Enabled game save file backups and restore via a local directory or network volume. This is done per-player per-game from the Game Options menu, or globally per-player or all players from Settings > Library > Saves. 5 rolling backups are kept per save per player. Kept same nxnative save naming structure for easy manual restore through Finder. Lays the foundation for integrating nxnative Cloud Save features next.
- **Native 4K UI Scaling:** Added a shared `UIScale` system (`1.0×` at 1080p, `1.33×` at 1440p, `2.0×` at native 4K `3840×2160`) across the Home shelf, All Games grid, Hero Details, status bar, footer, scroll dots, player avatar ring, sort icons, empty state, screenshot lightbox, launch overlay, profile startup screen, screensaver HUD & spotlight icon, onboarding flow, and all modals.

### Changed

- **Home Shelf Scrolling Offloaded to GPU:** Home scroll controller moved to `CABasicAnimation`, eliminating CPU spikes when navigating through the Home shelf. Navigation is now buttery smooth.
- **Cached Footer Hints:** Prevented footer hints being rebuilt on every selection change even if the hints themselves don't change.
- **Mouse Cursor Display Suppression:** Hardened `CursorActivity` suppression to greatly reduce the instance of the cursor being shown when controller input is primary.
- **Unified Shell & Overlay Components:** Built shared Modal components for all 9 modals, stripping all hand-rolled garbage from the UI.
- **Smooth In-Place Transitions on Modals:** Modal inner transitions basically look not-shit now.
- **Massive Screensaver Optimizations:** Moved animation calculations to GPU `CAAnimationGroup`s to eliminate CPU stutters for Pixel Dust, Starfield, Fireworks, Constellation, and Icon Bounce.
- **Consistent TV Modal Scrolling:** Hid macOS overlay scrollbars on Folder Picker, Save Data, Settings, and Description modals to match Game Options and the Home/All Games views.

### Fixed

- **Consistent Pointing-Hand Hover Cursors:** Added pointing-hand cursor and hover feedback across game cards, All Games card & label, modal rows, toggles, background swatches, stepper chevrons, shortcut chips, and Skip; refreshed the cursor when waking from keyboard/controller suppression; and moved `HeroDetailsView` above the scroll view so Play, Options, Read More, and screenshot tiles properly receive mouse hover.
- **4K Screensaver & Card Polish:** Scaled Mosaic Wall tile density, 3D perspective (`m34` & z-offset), Fireworks burst sizes and physics, `ProfileStartupView` and `SpotlightTransitionAnimator` perspectives, All Games scroll padding/mask so scrolled-off drop shadows stay cleanly clipped, and matched the All Games tile selection ring stroke width with Home game icons.
- **Screenshot Lightbox 4K Fill:** Allowed 16:9 screenshots to scale up to fill the 4K lightbox frame inside scaled margins without resizing the window.
- **Pixel Dust Renderer Bug:** Fixed a bug in the Pixel Dust screensaver renderer.

## [1.8.1] - 2026-12-22

### Added

- **5-Step First-Launch Onboarding:** Rebuilt onboarding into a cohesive 5-step flow (**Welcome → Library → Profile → Experience → Complete**) with a roadmap intro, a labelled game icon preview card when games are discovered, a dedicated large-avatar **Profile** step with direct **Customize Profile** editing, an **Experience** step reusing Settings rows (Full-Screen Mode, Background Theme, Online Artwork & Details, Hero Backdrop, UI Sounds, and Haptic Feedback), and a final **Complete & Summary** checklist.

### Changed

- **Streamlined Onboarding Scanning:** Eliminated redundant library scans during first launch and removed the artificial completion delay and _"No new games"_ toast when clicking **Start Playing**.
- **Onboarding & Settings Visual Parity:** Aligned onboarding modal scrim, card shadow, row heights, typography, focus fills, and sound cues with **Settings** and **Profiles**.
- **Faster Home Shelf Scrolling:** Added rounded-rect `shadowPath` geometry to game cards, removed redundant view re-parenting on selection, cached resolved backdrop `CGImage` textures, scoped `allowsGroupOpacity` to fade transitions only, and lowered the trackpad scroll step threshold from `48pt` to `30pt`.

### Fixed

- **Folder Picker Shortcut Navigation:** Made the **Home**, **User Apps**, **Applications**, and **Drives** quick-jump pills navigable with controller and keyboard (**Up** from the top row, **Left/Right** to switch, **A/Return** to jump, **Down** to return).

## [1.8.0] - 2026-12-22

### Added

- **Player Profiles:** Added support for up to 4 local player profiles with avatars, curated names full of whimsy, accent colors, an optional startup _"Who's playing?"_ welcome screen, and `nxnative` save-slot syncing. **NOTE** This blows the `.app` size out due to the packaged avatar .png files, soz.
- **Profile Age Restrictions:** Added per-profile age rating limits that filter the library and screensavers and prevent launching restricted games.
- **Per-Profile Appearance:** Added per-profile overrides for background theme, hero backdrop artwork, and screensaver style.
- **Fireworks Screensaver:** Added **Fireworks** as the tenth idle screensaver style, featuring rhythmic pacing, game icon color syncing, and the ability to hypnotize the whole family.

### Changed

- **Screensaver Polish Across All Styles:** Made almost all screensavers 5%-200% better. Faster, prettier, and any other superlative you care to name, please enjoy.
- **Avatar Toasts & Menu Tabs:** Scaled toast notifications with screen resolution, because they we too small. Added player avatars to profile toasts; unified tab styling app-wide (`TabButtonView`) across **Settings** and **Profiles**, because they looked like arse.
- **Screensaver Renderer Architecture:** Split screensavers into discrete renderer components (`Sources/Views/Screensaver/Renderers/`). Basically made the `/Screensaver` directory less like a dump.

### Fixed

- **Menu Corner Borders & Profile Heading Clipping:** Switched focus/border strokes to circular corners to eliminate squircle edge `arse-ifacts`, and fixed slight bottom clipping on headings in **Profile** menus.
- **Fullscreen Hint Label:** Updated the **Fullscreen** setting confirm hint from **Cycle** to **Toggle**, because it didn't make sense.

## [1.7.1] - 2026-12-19

### Changed

- **Simplified Home <> All Games Switching** Removed the 5x4 grid view in the **All Games** view to allow **Select** (`G`) to instantly return to the Home self.
- **Streamlined Quitting an Active Game** When using Quick-Return to go back to the Home shelf, players can now quit the active game by pressing **X** (`O`) with a confirmation. Players are no longer blocked from other games Options Menu while a game is active, and can freely change game options, launch a game with a quit confirmation for the current active game.
- **Return Player to Slot 0 on Home Shelf After Quitting a New Games** If a player quits or uses Quick-Return from an previously unplayed game, they are returned to slot 0 of the Home shelf, and the Home self is refreshed with the new game placed into slot 0.
- **More Accurate Color Extraction from Game Icons** Accent plus primary, secondary, and tertiary colors are now extracted from game icons for use across the nxLaunch UI and screensavers. Previous method only extracted an average color and accent. Applied to `Kaleidoscope` screensaver for enhanced player comfort.

### Fixed

- **Active Game Audio Buffer Burst on Quit** When quitting a game from the Home shelf, sometimes the audio buffer from the active game would cause a momentary burst of noise when (`SIGSTOP`) is sent. Created a temporary mute on the main audio output device during this process to prevent player discomfort.
- **Duplicate Key Bug Dropping Game from sorted All Games View** When sorting games in All Games view, some slop code in `LauncherCardSync` would duplicate game key ID on occasion, booting a game from the grid, leaving an empty slot. Deslopped the code, now working.

## [1.7.0] - 2026-12-16

### Added

- **12-Item Home Shelf & All Games View:** Capped the Home shelf to your 12 most recently played games, the first being your active game, and added a 13th **All Games** tile that takes you to your full library.

### Changed

- **Simplified Grid & Shelf Modes:** Removed the 4-card Shelf layout in favor of the 6-card-wide Home shelf and **Grid M** (`4x3`) and **Grid S** (`5×4`) modes inside **All Games**. Pressing **Select** (`G`) on Home now opens **All Games** directly, and toggles the grid sizes inside **All Games**.
- **Settings Polish:** Renamed Settings toggles to **Online Game Info**, **Rescan Library**, and **Backdrop Artwork** for clarity.

## [1.6.0] - 2026-12-16

### Added

- **In-Game Switcher & Quick-Return:** Return to **nxLaunch** while a game is running using **`Start + Select`** or **`Home`** with an active game notification bar (**Resume** / **Quit**), **PLAYING / PAUSED** card badges, and Hero **Resume** / **Quit** controls.
- **Pause Game in Background:** Automatically suspend the running game (`SIGSTOP` / `SIGCONT`) when returning to **nxLaunch**, configurable under **Controllers → In-Game Switcher** (automatically disabled when **Quick-Return Button** is **Off**).
- **Low-Latency Audio Engine:** Replaced per-play `NSSound` decoding with pre-prepared `AVAudioPlayer` instances for instant UI sound effects across game launches and exits, and filtered hidden CoreAudio aggregate devices from **Output Device**.

### Changed

- **Settings Relayout:** Added a dedicated **In-Game Switcher** section (**Quick-Return Button**, **Pause Game in Background**) to the **Controllers** tab.
- **TV-Scaled Overlays & Pulsing Status Dot:** Scaled toast notifications, the active game notification bar, and card **PLAYING / PAUSED** pills across 720p, 1080p, 1440p, and 4K displays, with a pulsing green dot while a game is running.
- **Soundscape Polish:** Refined modal, navigation, game launch/exit, and mid-game return/resume cues, and suppressed duplicate controller-connect sounds on startup.

### Fixed

- **Smooth Display Mode Transitions:** Faded the display across resolution and refresh-rate switches and deferred initial UI reveal until saved startup display preferences finish applying, eliminating desktop flashes and layout shifts (including when switching resolutions mid-game).
- **Top-Edge Clipping, Cmd+Q & Animations:** Prevented the active game bar from clipping above the top edge on 1440p HiDPI, fixed **Cmd+Q** leaving a paused game running, fixed toast dismissal snap-back, and smoothed active game bar dismissal when quitting a game.

## [1.5.2] - 2026-12-15

### Changed

- **Header & Footer Layout:** Moved the controller/keyboard status strip to the bottom-left, moved **Settings** to a controller-focusable gear icon next to the clock, and replaced footer **Sort** / **View** text hints with compact icon buttons showing sort direction indicators.
- **Hero Scrollwheel Navigation:** Scrolling with a mouse wheel or trackpad over the Hero shelf now steps selection left/right so the backdrop, game details, and screenshots stay in sync.
- **Hints & Haptics Consistency:** Aligned **Settings** and **Game Options** input hints, and refined all clickable UI elements with appropriate hover and click feedback.
- **Description & Screenshot Gallery Controls:** Upgraded close and gallery prev/next buttons with hover highlights, pointer cursors, and click feedback.

### Fixed

- **Screensaver Icon Transitions:** Fixed black/white flashes on transitions.
- **Hidden Cursor & Background Hovering:** Prevented mouse cursor from triggering hover states or text select for background elements when the Settings or Game Options menus are open.
- **Combined Video & Sound Apply:** Fixed pressing **Apply** in **Video & Sound** only applying the highlighted row's change when both display mode and audio output changes were staged.

## [1.5.1] - 2026-12-14

### Fixed

- **Controller Detection on Launch:** Fixed a startup race where the initial library scan could overwrite connected controller status with a pre-scan keyboard snapshot, keeping button glyphs and the top-right status icon stuck on keyboard when launching with a controller already connected.
- **Launch Overlay Controller Gating:** Blocked secondary controller buttons (`Menu`, `Options`, `Rescan`, `Sort`, `View`, and `Page`) while the game launch overlay is active, leaving only `Back` (`B`) / `Esc` cancellation active.

## [1.5.0] - 2026-12-14

### Added

- **Video & Sound Settings Tab:** Settings is now tabbed (**General** / **Video & Sound**). Switch tabs with LB/RB (or LT/RT), Tab or `[` / `]`, or by clicking a tab.
- **TV Display Settings:** Change the resolution (e.g. `1920×1080 (HiDPI)`), refresh rate and HDR from the controller. Left/Right selects a mode; (A) applies it.
- **Audio Output Switching:** Switch the active macOS audio output device directly from **Video & Sound** (`Output Device`).
- **Keep-or-Revert Countdown:** Every display, HDR, or audio output change asks for confirmation and reverts automatically after 15 seconds, so an unsupported option never leaves you with a blank screen or silent output.
- **Desktop Display & Audio Restore:** The original display and audio configuration is saved before the first change and restored on quit (**Restore Desktop Settings on Quit**, on by default), on demand (**Revert to Desktop Settings**), and on the next launch after a crash or force-quit.
- **Per-Display Settings Preserved:** Each display has its settings saved and recalled on launch.
- **Kaleidoscope Screensaver:** Added **Kaleidoscope** as a ninth idle screensaver style (also included in **Random**).

## [1.4.0] - 2026-12-08

### Added

- **Idle Screensavers:** Added an automatic idle screensaver system with configurable timeouts.
- **Eight Screensaver Styles + Random:** Added **Constellation**, **Icon Bounce**, **Attract Mode** (eShop screenshots), **Pixel Dust**, **Starfield**, **Mosaic Wall**, **Color Aura**, **Waves**, and **Random**, all sharing a **Clock / Title / Publisher · Year / Play** HUD.

### Changed

- **Hero Play Row:** Moved the _Last Played_ and _Time Played_ chips inline with the Play button row and refined Play button width.

### Fixed

- **Notch-Safe Toast Positioning:** Updated top-center toast notifications (controller connection, library scan, and error toasts) to respect the top safe area so they are no longer obscured by the MacBook notch in fullscreen mode.
- **Hero Backdrop Render Order:** Fixed backdrop render order when opening the app.
- **Screensaver Launch Cancel:** Restored the selected card's zoomed/lifted state when cancelling a game launch triggered from a screensaver.

## [1.3.0] - 2026-12-07

### Added

- **Multi-Controller Status UI:** Displays all connected controllers in the header bar with player numbers, battery percentages, charging state, and low-battery warnings (`<= 20%`).
- **Controller Player LEDs:** Automatically syncs player indices and updates controller player LEDs and lightbars over USB and Bluetooth for Nintendo Switch / Switch 2 (Pro Controller, Joy-Con, and combined Joy-Con pairs), DualSense, and DualShock 4.
- **Cancellable Game Launch Overlay:** Added a 1.5-second cancellable launch window (`Esc`, `B`, or click) with in-flight launch cancellation support.

### Changed

- **Launch Animations & Hero Artwork:** Refined launch overlay animations and added instant cached hero artwork display when switching games.

### Fixed

- **UI Clock Sync:** Fixed the header clock pausing and failing to resync after quitting a game.
- **Launch Cancel Hint Alignment:** Fixed the launch overlay cancel hint aligning left instead of center on subsequent launches after aborting or quitting a game.
- **Game Options Scrolling:** Fixed the Game Options modal not scrolling the expanded Advanced section into view and refined modal layout behavior.

## [1.2.0] - 2026-12-03

### Added

- **Hero Layout & Backdrop:** Added a new Hero layout with full-screen game artwork backdrops, along with a setting to turn the backdrop on or off.
- **Game Details & Screenshot Gallery:** Added automatic online lookup for game descriptions, genres, release dates, publishers, and screenshots, with a full game details view and screenshot gallery.
- **Play Time & Last Played:** Added automatic tracking for total play time and when each game was last played.

### Changed

- **Sound Effects & App Icon:** Switched UI sound effects to a cleaner minimal sound set and refreshed the app icon.

## [1.1.0] - 2026-12-03

### Added

- **Per-Game Options:** Added controller-, keyboard-, and mouse-navigable `GameOptionsView` modal overlay and `GameSettings` model for per-game launch configuration (`launcher.json` and `env.txt` overrides), plus unit tests in `Tests/GameSettingsTests.swift`.
- **GitHub Automation:** Added CI workflow (`.github/workflows/ci.yml`) and tag-triggered release workflow (`.github/workflows/release.yml`).
- **Code Hygiene:** Added shared `.swiftformat` and `.swiftlint.yml` configurations.

### Changed

- **Repository Alignment:** Standardized project layout onto `Sources/{App,Models,Services,Views}/`, `Tests/`, `Resources/`, and `docs/`, outputting to `dist/nxLaunch.app` via `Makefile`.
- **Settings & Documentation:** Refined the Settings menu layout and updated `README.md` and settings screenshots.
