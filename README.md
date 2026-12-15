# NotchShelf

A free, open-source notch utility for macOS. Hover the notch to get a now-playing
player, a file shelf, clipboard history and live system stats, all in one small
black pill that grows out of the notch.

> NotchShelf is an independent project written from scratch. It is not affiliated
> with, endorsed by, or derived from any other notch app (including paid ones such
> as NotchBox). It contains none of their code or assets.

## Features

- **Now playing** for Spotify and Apple Music: cover art, title, artist, seekable
  progress bar with timestamps, volume slider, play/pause/previous/next.
- **Live equalizer** driven by the real audio output (4 frequency bands, bars grow
  from a centre line), tinted with the colour of the album cover.
- **Mini player** in the resting pill: cover on the left, equalizer on the right.
- **Stats** beside the music controls: CPU, RAM, disk, battery and network speed,
  plus a full stats tab with rings and a CPU history line.
- **File shelf**: drop files on the notch, drag them out later.
- **Clipboard history** (text, in memory only, skips items password managers mark
  as secret).
- **Quick view shortcut** (default ⌃⌥ Space): expands the notch from the keyboard without taking focus, so you can glance at the player and stats while typing. It hides after a configurable idle time counted from your last key press, click, scroll or mouse movement (not a fixed timer), on Esc, or on the same shortcut. F7/F8/F9 also bring it up and keep it open while you keep using them.
- **F7 / F8 / F9** control playback globally (previous / play-pause / next).
- Smooth spring animations, directional tab transitions, staggered open.
- **Settings**: accent colour, sizes, corner radius, animation speed, hover delay,
  which tabs to show, launch at login, and more.
- Starts at login, lives in the menu bar (no Dock icon).

## Requirements

- macOS 13 or later (built and tested on macOS 26 on Apple silicon)
- Swift 5.9+ toolchain (Xcode or Command Line Tools)

## Build and install

```sh
git clone https://github.com/OMMEOW/notchshelf.git
cd notchshelf
./build_app.sh          # builds NotchShelf.app and copies it to /Applications
open -a NotchShelf
```

The app is ad-hoc signed with a fixed designated requirement, so macOS permissions
survive rebuilds.

## Permissions

macOS asks for these the first time they are needed. Nothing leaves your machine.

| Permission | Used for |
|---|---|
| Automation (Spotify / Music) | Reading the current track, artwork and controlling playback |
| Accessibility | Catching F7 / F8 / F9 and the quick-view shortcut globally |
| Screen & System Audio Recording | Measuring audio levels for the equalizer (levels only, nothing is recorded or stored) |

The menu-bar icon shows the status of the last two and links straight to the right
System Settings page.

## Project layout

```
Sources/NotchShelf/
  main.swift       app delegate, panel window, hover detection, menu bar
  Model.swift      app state, music polling (background), clipboard, stats sampling
  Views.swift      notch UI and settings window
  Sys.swift        CPU / RAM / disk / battery / network readers
  AudioMeter.swift system-audio FFT (ScreenCaptureKit + Accelerate)
  MediaKeys.swift  global F7/F8/F9 event tap
build_app.sh       packages and installs the .app
```

## Known limitations

- Spotify and Apple Music only (no browser or other player support yet).
- Clipboard history and the file shelf are not saved between launches.
- Notch size is a fixed layout, not read from the hardware notch geometry.
- Single display (the one with the notch, else the menu-bar display).
- Early release: the shelf, clipboard tab and settings window have had less testing
  than the player and stats.

## Roadmap (more features coming)

- [ ] Support any player via the system Now Playing API (browsers, VLC, podcasts)
- [ ] Persistent clipboard history with search, pinning and image support
- [ ] Persistent shelf, AirDrop target and quick-share actions
- [ ] Calendar and next-event glance, reminders, and a countdown/timer
- [ ] Notifications and "live activities": timers, downloads, charging, AirPods
- [ ] Battery and device widgets (AirPods, keyboard, mouse)
- [ ] Multi-display support and per-display layout
- [ ] Hover gestures: swipe to switch tabs, scroll to change volume
- [ ] Fully custom hotkey recorder and remappable media keys
- [ ] Themes, custom colours, widget order and a drag-to-arrange layout
- [ ] Lyrics view
- [ ] Notarized releases and a Homebrew cask
- [ ] Localisation

Ideas and pull requests are welcome. Open an issue to discuss bigger changes first.

## License

MIT. See [LICENSE](LICENSE).
