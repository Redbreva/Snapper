---
title: Snapper
subtitle: macOS Native Edition — Version 0.1
cover: images/gameplay.png
cover_alt: Snapper BBC Micro MODE 2 Edition
palette: 040B26 1E6BFF FCE820
---
**Snapper** is a faithful native macOS edition of the beloved 1982 **Acornsoft** BBC Micro maze classic by **Jonathan Griffiths**. Navigate the blue corridor maze, gobble every green pellet, dodge the four pursuing ghosts, and turn the tables with flashing corner power pellets.

Version **0.1** recreates the authentic **1982 BBC Micro MODE 2** look, sound, maze geometry, and gameplay pacing — complete with the classic BBC function-key strip, stereo sound effects, Top Eight high scores, and full keyboard or DualSense / Xbox game controller support.

# Background

Originally released for the BBC Micro in 1982, *Snapper* became one of Acornsoft's defining arcade titles. Every tile of its 19 × 25 maze, all 40 character and fruit sprites, the 43-note **READY!** fanfare, the energizer countdown hum, and the four-ghost patrol and pursuit logic are recreated directly from the original BBC Micro release.

This native macOS edition wraps the classic MODE 2 display inside the standard Redbreva arcade window with a clickable BBC function-key strip, crisp nearest-neighbor pixel scaling, automatic low-battery alerts, and controller haptic feedback.

# Gallery

| ![Title screen](images/title.png) | ![Classic BBC MODE 2 gameplay](images/gameplay.png) |
|---|---|
| ![Energized chase and fleeing eyes](images/frightened.png) | ![Top Eight High Scores](images/highscores.png) |

# How to Play

Steer Snapper around the maze to clear all **206 green pellets** and all **4 flashing corner power pellets** while avoiding the four ghosts (Green, Magenta, Cyan, and Red).

- **Power Pellets:** Eating a flashing corner pellet temporarily turns all normal ghosts blue so Snapper can chase and eat them for escalating bonus points: **200**, **400**, **800**, and **1600** (eating the fourth ghost ends the energized phase immediately). Eaten ghosts become pairs of eyes and race straight back to the central pen.
- **Bonus Fruit:** Periodically, a bonus fruit appears directly beneath the central pen: Cherry (**100**), Strawberry (**300**), Orange (**500**), Apple (**700**), Melon (**1000**), Galaxian (**2000**), Bell (**3000**), and Key (**5000**).
- **Side Tunnels:** Leaving the maze through the open left or right tunnel wraps you instantaneously to the opposite side — and ghosts slow down inside the tunnel approaches.
- **Lives & Progression:** You begin each game with **3 lives** (no bonus lives are awarded, matching the original 1982 release). Clearing a maze flashes the walls white and blue, speeds up gameplay, and shortens the energized window for the next level.

# The Screen & Function Keys

The game runs in a crisp **4:3 BBC Micro display** above a strip of twelve red BBC function keys, inside an aspect-locked window that scales cleanly in full screen.

- **Top bar:** your **SCORE** (left), remaining **spare lives** icons (centre), and recent **bonus fruit** history (right).
- **Function-key strip:** press a function key or click it directly. Blue keys are active; dimmed keys are unavailable right now.

## Function Keys

| Key | What It Does |
|---|---|
| F1 | **PLAY** from the title screen; **RESUME** when paused |
| F2 | **PAUSE** and resume gameplay |
| F3 | **SOUND** effects on / off |
| F4 | Unused in Version 0.1 |
| F5 | **HI-SCORES:** view the Top Eight score table |
| F6 | **CONTROLS:** view keyboard and controller bindings |
| F7 | **BRIEFING:** quick rules and scoring summary |
| F8 | **CONTROL:** switch between **KEYS** and **JOYSTICK** |
| F9 | Unused |
| F10 | **FULLSCRN:** toggle full screen |
| F11 | **END GAME / TITLE:** end the current run and return to the title screen |
| F12 | Unused in Version 0.1 (authentic BBC MODE 2 only) |

# Controls & Game Controllers

The keyboard always works. When a DualSense or Xbox controller is connected, press **F8** (on the title screen or while paused) to switch to **JOYSTICK** mode with haptic rumble and light-bar feedback. If a controller disconnects or its battery runs flat mid-game, the game **pauses automatically**. A non-blocking low-battery banner also appears when controller charge drops to **20% or below**. You can also pause or end the current game from the **Game** menu in the macOS menu bar.

| Action | Keyboard | DualSense / Xbox (F8 JOYSTICK) |
|---|---|---|
| Start / Resume | Space, Return, or F1 | Cross / A |
| Move Left / Right | Left / Right, A / D, or Z / X | D-pad or Left stick |
| Move Up / Down | Up / Down, W / S, or : / / | D-pad or Left stick |
| Pause / Resume | F2, Esc, or P | Menu / Options |
| Back / Close Page | Esc or same F-key | Circle / B |
| Sound On / Off | F3 | — |
| Input Mode | F8 | — |
| Full Screen | F10 | — |
| End Game | F11 | — |

# Display, Audio & Saves

- **Display Mode:** Version 0.1 renders the authentic **160 × 256 BBC Micro MODE 2** palette and sprite graphics with crisp nearest-neighbor scaling. Press **F10** to toggle full screen.
- **Audio:** Authentic BBC Micro square-wave and LFSR noise sound effects (**F3**) including the 43-note **READY!** tune, pellet crunch, rising energizer hum, fruit/ghost chimes, and 5-stage death sweep.
- **Top Eight High Scores:** Saved automatically in `~/Library/Application Support/Snapper/highscores.json` (default table seeded to 1000 points, matching the 1982 original).

# Credits

- **Original game:** *Snapper* (1982) by **Jonathan Griffiths / Acornsoft**.
- **Reference:** Community annotated 6502 disassembly (`AcornSoftSnapperV1.asm`).
- **macOS Edition:** Native Swift, AppKit, Metal, AVFoundation, GameController, and CoreHaptics build with zero external runtime dependencies.
