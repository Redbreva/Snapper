# Snapper — v1.3 (2027 Hi-Res & BBC Micro Edition for macOS)

A native macOS port of **Snapper**, Jonathan Griffiths' 1982 Acornsoft classic for the BBC Micro. Play it with sculpted neon-bevel 2027 Hi-Res HDR artwork, or press **F12** at any time for the authentic 1982 BBC Micro MODE 2 look and sound.

![Snapper title screen](docs/guide/images/00_title.png)

**[Download the latest version](https://github.com/Redbreva/Snapper/releases/latest)** — includes the illustrated PDF User Guide inside the `.dmg` and `.zip` download.

## The game

Steer Snapper around the neon corridor maze to clear all **206 pellets** and all **4 pulsing corner power orbs** while dodging four pursuing ghosts (Green, Magenta, Cyan, and Red):

1. **Power Orbs:** Eating a corner power orb temporarily turns normal ghosts blue so you can chase and eat them for escalating bonuses: **200**, **400**, **800**, and **1600** points. Eaten eyes race back to the central pen.
2. **Bonus Fruit:** Periodically appears beneath the central pen for **100** to **5000** points.
3. **Side Tunnels:** Leave through the left or right tunnel to wrap immediately to the opposite side.

## What's New in v1.3

- **A new title page**, like the other games in the series: the title, how to start and the best three scores, over the maze.
- **The Hi-Res fanfare keeps the BBC's timing**: the **READY!** tune now has the same notes and lengths in both pictures.
- **No music on the title page**: the Hi-Res title is silent, as on the BBC. The music starts with the game.

## What Was New in v1.2

- **The game starts in the BBC Micro picture the first time** you play, in place of Hi-Res. After that it starts in whichever you last chose with `F12`, as before; a choice you have already saved is kept.

The game is unchanged.

## Gallery

| Gameplay in Hi-Res | Energized chase & fleeing eyes |
|---|---|
| ![Gameplay in Hi-Res](docs/guide/images/01_gameplay_hires.png) | ![Energized chase and fleeing eyes](docs/guide/images/02_energized_hires.png) |
| **BBC Micro mode (F12)** | **Controls (F6)** |
| ![The same scene in BBC Micro mode](docs/guide/images/03_bbc_micro.png) | ![Controls page](docs/guide/images/05_controls.png) |

## Features

- **Two editions in one:** live **F12** (or **G**) toggle between **2027 Hi-Res HDR** and authentic **1982 BBC Micro MODE 2**.
- **Translucent Hi-Res ghosts:** spectral translucent bodies with glowing rims and crisp opaque eyes/faces in both normal and frightened modes (plus matching app icon).
- **Dual-mode stereo audio:** stereo synthwave music and effects in Hi-Res, authentic chip-style sound in BBC Micro mode.
- **Controller support:** DualSense and Xbox controllers with haptics, light bar cues, and auto-pause on disconnect.
- **Top Eight high scores:** saved automatically between games.

## Installing

You need an Apple Silicon Mac with macOS 14 or later.

1. Download the `.dmg` from the [latest release](https://github.com/Redbreva/Snapper/releases/latest) and open it.
2. Drag **Snapper.app** to **Applications**.
3. The app is not notarised by Apple, so macOS may block it the first time. If it does, open **System Settings > Privacy & Security** and choose **Open Anyway**.

## Controls

| Action | Keyboard | PlayStation / Xbox |
|---|---|---|
| Move | Arrow keys, `W` `A` `S` `D`, or `Z` `X` `:` `/` | D-pad or left stick |
| Start / Resume | `Space`, `Return`, or `F1` | Cross / A |
| Pause | `P`, `Esc`, or `F2` | Options / Menu |
| Sound / Music | `F3` / `F4` (Hi-Res) | — |
| Hi-Scores / Controls / Briefing | `F5` / `F6` / `F7` | Circle / B to return |
| Input mode (Keys / Joystick) | `F8` | — |
| Full screen | `F10` | — |
| End game | `F11` | — |
| Hi-Res / BBC Micro | `F12` or `G` | — |

## Building from source

You need Xcode or the Swift 5.10 (or later) toolchain. The shared [BBCGameKit](https://github.com/Redbreva/BBCGameKit) package is fetched automatically.

```zsh
./bundle_app.sh         # build and sign Snapper.app
./package_release.sh    # also make the .dmg, .zip and checksums
```

Everything is built in `~/Developer/Builds/Snapper`. Set `SNAPPER_BUILD_DIR` to use another folder.

## Credits

- **Original game:** *Snapper* (1982) by **Jonathan Griffiths**, published by **Acornsoft**.
