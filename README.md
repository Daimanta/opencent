# OpenCent

OpenCent is an open source reimplementation of the DOS game "Centurion: Defender of Rome", originally released in 1990 by Bits of Magic. This project creates an executable that compiles natively to Windows and Linux but does not include the original data files. The programming language used is Zig (0.17)

# How to play
Copy the executable `opencent` into the `CENTURION` folder and execute it. F11 or Alt-Enter enters full screen. F12 changes the resolution compensation for 4:3 monitors.

# How to build
First install SDL2 on your system. This build was tested and compiled using MSYS2 on Windows. Afterwards use
```
zig build -Dsdl2=[MY_SDL2_DIR]
```
The resulting file should be opencent(.exe) in ./zig-out/bin

# Testing
The regression tests play scripted scenarios with the headless build and compare hashes of every frame and of the audio. They need the original game files and Python 3:
```
zig build headless
python tests/regress.py zig-out/bin/opencent-headless [GAME_DIR]
```
`--update` records new hashes, `--frames` ignores the audio, `--only NAME...` runs single scenarios. The game folder is never written to.

# Development

This project was made by Léon van der Kaap, mostly programmed by Claude Code. Requests are always welcome.
