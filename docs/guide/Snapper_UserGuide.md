---
title: Snapper
subtitle: macOS Native Edition — Version 1.3
cover: images/01_gameplay_hires.png
cover_alt: Snapper 2027 Hi-Res Edition
palette: 040B26 1E6BFF FCE820
---
**Snapper** is a faithful native macOS edition of the beloved 1982 **Acornsoft** BBC Micro maze classic by **Jonathan Griffiths**. Navigate the neon corridor maze, gobble every emerald energy pearl, dodge the four pursuing ghosts, and turn the tables with pulsing corner power orbs.

This edition delivers both the full **2027 Hi-Res HDR** presentation — sculpted neon-beveled walls, glossy 3D characters, dynamic lighting, stereo synthwave music, and smooth 60 FPS motion — and an instant live toggle (**F12** or **G**) back to the authentic **1982 BBC Micro MODE 2** look and sound.

# Background

Originally released for the BBC Micro in 1982, *Snapper* became one of Acornsoft's defining arcade titles. Every tile of its 19 × 25 maze, all 40 character and fruit sprites, the 43-note **READY!** fanfare, the energizer countdown hum, and the four-ghost patrol and pursuit logic are faithfully recreated from the original BBC Micro release.

This native macOS edition pairs that exact 1982 gameplay engine with a ground-up 2027 Metal HDR renderer, dual-mode stereo audio (smooth synthwave soundtrack in Hi-Res, authentic square-wave chip sound in BBC mode), DualSense / Xbox controller support with haptic rumble, and Top Eight high scores.

# Gallery

| ![2027 Hi-Res title screen](images/00_title.png) | ![2027 Hi-Res gameplay](images/01_gameplay_hires.png) |
|---|---|
| ![Energized chase and fleeing eyes](images/02_energized_hires.png) | ![Authentic 1982 BBC Micro mode (F12)](images/03_bbc_micro.png) |

# How to Play

Steer Snapper around the maze to clear all **206 pellets** and all **4 corner power orbs** while avoiding the four ghosts (Green, Magenta, Cyan, and Red).

- **Power Orbs:** Eating a pulsing corner orb temporarily turns all normal ghosts blue so Snapper can chase and eat them for escalating bonus points: **200**, **400**, **800**, and **1600** (eating the fourth ghost ends the energized phase immediately). Eaten ghosts become pairs of eyes and race straight back to the central pen.
- **Bonus Fruit:** Periodically, a bonus fruit appears directly beneath the central pen: Cherry (**100**), Strawberry (**300**), Orange (**500**), Apple (**700**), Melon (**1000**), Galaxian (**2000**), Bell (**3000**), and Key (**5000**).
- **Side Tunnels:** Leaving the maze through the open left or right tunnel wraps you instantaneously to the opposite side — and ghosts slow down inside the tunnel approaches.
- **Lives & Progression:** You begin each game with **3 lives** (no bonus lives are awarded, matching the original 1982 release). Clearing a maze flashes the walls white and blue, speeds up gameplay, and shortens the energized window for the next level.

# The Screen & Function Keys

The game runs in a crisp **4:3 picture (1024 × 768)** above a strip of twelve red BBC function keys, inside an aspect-locked window that scales cleanly in full screen.

- **Top bar:** your **SCORE** (left), **HIGH** score and **LEVEL** (centre), remaining **spare lives** icons, and recent **bonus fruit** history (right).
- **Function-key strip:** press a function key or click it directly. Blue keys are active; dimmed keys are unavailable right now.

## Function Keys

| Key | What It Does |
|---|---|
| F1 | **PLAY** from the title screen; **RESUME** when paused |
| F2 | **PAUSE** and resume gameplay |
| F3 | **SOUND** effects on / off |
| F4 | **MUSIC** on / off (2027 Hi-Res mode, during play) |
| F5 | **HI-SCORES:** view the Top Eight score table |
| F6 | **CONTROLS:** view keyboard and controller bindings |
| F7 | **BRIEFING:** quick rules and scoring summary |
| F8 | **CONTROL:** switch between **KEYS** and **JOYSTICK** |
| F9 | Unused |
| F10 | **FULLSCRN:** toggle full screen |
| F11 | **END GAME / TITLE:** end the current run and return to the title screen |
| F12 | **HI-RES:** switch live between **2027 Hi-Res** and **1982 BBC Micro** modes |

# Controls & Game Controllers

The keyboard always works. When a DualSense or Xbox controller is connected, press **F8** (on the title screen or while paused) to switch to **JOYSTICK** mode with haptic rumble and light-bar feedback. Analog thumbstick control uses single-axis hysteresis, pre-turn buffering, and 1-unit late-turn forgiveness for smooth cornering without accidental side-turns. If a controller disconnects or its battery runs flat mid-game, the game **pauses automatically**. A non-blocking low-battery banner also appears when controller charge drops to **20% or below**.

| Action | Keyboard | DualSense / Xbox (F8 JOYSTICK) |
|---|---|---|
| Start / Resume | Space, Return, or F1 | Cross / A |
| Move Left / Right | Left / Right, A / D, or Z / X | D-pad or Left stick |
| Move Up / Down | Up / Down, W / S, or : / / | D-pad or Left stick |
| Pause / Resume | F2, Esc, or P | Menu / Options |
| Back / Close Page | Esc or same F-key | Circle / B |
| Sound / Music | F3 · F4 | — |
| Display / Full Screen | F12 or G · F10 | — |
| End Game | F11 | — |

# Display, Audio & Saves

- **Display Modes:** Press **F12** (or **G**) at any time to switch live between **2027 Hi-Res HDR** and the authentic **1982 BBC Micro MODE 2** display. Press **F10** to toggle full screen. The first time you play, the game starts in the BBC Micro picture; after that it starts in whichever you used last.
- **Audio:** Stereo sound effects (**F3**) and procedural synthwave music (**F4**) adapt automatically to the selected mode — smooth synth/bell tones in Hi-Res, authentic square-wave and LFSR chip audio in BBC mode.
- **Top Eight High Scores:** Saved automatically in `~/Library/Application Support/Snapper/highscores.json` (default table seeded to 1000 points, matching the 1982 original).

# Credits

- **Original game:** *Snapper* (1982) by **Jonathan Griffiths / Acornsoft**.
- **Reference:** Community annotated 6502 disassembly (`AcornSoftSnapperV1.asm`).
- **macOS Edition:** Native Swift, AppKit, Metal, AVFoundation, GameController, and CoreHaptics build with zero external runtime dependencies.
