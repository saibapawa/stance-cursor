# Stance Cursor

A macOS menu bar app that replaces the mouse pointer with a tiny, low-angle 3D toy car that
drives after the pointer.

- **Left click** flashes the headlights onto the spot you clicked.
- **Right click** flashes amber light onto it.
- **Dragging to select** blinks the hazards.

Five cars come with it: Hot Hatch, Rotary Coupe (with pop-up headlights), Kei Truck, Wide GT and
Off-Roader, each in a few paints.

![The five cars](docs/media/images/lineup.png)

## See it

| | | |
|:---:|:---:|:---:|
| ![Left click](docs/media/gifs/left-click-headlights.gif)<br>**Left click:** headlights | ![Right click](docs/media/gifs/right-click-amber.gif)<br>**Right click:** amber | ![Drag to select](docs/media/gifs/drag-select-hazards.gif)<br>**Drag to select:** hazards |
| ![Pop-up lights](docs/media/gifs/pop-up-headlights.gif)<br>**Pop-up headlights** | ![Scroll](docs/media/gifs/scroll-wheelspin.gif)<br>**Scroll:** wheelspin | ![Shake](docs/media/gifs/shake-spin-out.gif)<br>**Shake the mouse:** spin out |
| ![Suspension](docs/media/gifs/suspension-and-steering.gif)<br>**Suspension and steering** | ![App launch](docs/media/gifs/rev-on-app-launch.gif)<br>**An app opens:** rev | ![Volume](docs/media/gifs/volume-horn.gif)<br>**Volume change:** horn |

The GIFs are silent. The clips with sound are in [docs/media/features](docs/media/features), and a
full tour of each car is in [docs/media/videos](docs/media/videos):
[Hot Hatch](docs/media/videos/hot_hatch-tour.mp4) ·
[Rotary Coupe](docs/media/videos/rotary_coupe-tour.mp4) ·
[Kei Truck](docs/media/videos/kei_truck-tour.mp4) ·
[Wide GT](docs/media/videos/wide_gt-tour.mp4) ·
[Off-Roader](docs/media/videos/off_roader-tour.mp4).

**Paints**

![Every car in every paint](docs/media/images/all-paints.png)

**Sizes:** Small, Medium and Large.

![Sizes](docs/media/images/sizes.png)

## Install

Requires macOS 14 or later and Xcode (the build makes one app for both Apple silicon and Intel
Macs, which needs full Xcode).

```bash
./build.sh
```

This builds the app, runs its self-test, and installs it to `~/Applications/Stance Cursor.app`.
It does not start it: open Stance Cursor from `~/Applications` afterwards.
`./build.sh --no-install` only builds, into `build/`.

## Using it

Click the car icon in the menu bar:

- **On**: turns the car on or off.
- **Car** and **Paint**: pick a car and its paint.
- **Size**: Small, Medium or Large.
- **Sounds**: small sounds for the rev, tire squeal, hazard tick, pop-up lights and horn.
- **Smooth Motion (60 fps)**: on, the car moves at 60 frames a second. Off, it moves at 30 while
  driving, which uses less CPU. At rest it always drops to 15. With it off, the click dot also
  updates at 30 frames a second.
- **Preview Cars…**: every car in a window, with buttons to try each effect.
- **Quit Stance Cursor**.

## Turning it off

Use **On** in the menu, or press **Control-Option-Command-V** anywhere to switch the car off and
on. Turning it off, quitting, or the app stopping for any reason always brings the normal arrow
back.

## Uninstalling

1. Quit Stance Cursor from its menu.
2. Delete `~/Applications/Stance Cursor.app`.
3. If you want your settings and own cars gone too, delete
   `~/Library/Application Support/Stance Cursor`.

## Adding a car

Put a car folder in `~/Library/Application Support/Stance Cursor/Cars/`. The app picks it up
straight away. How to make one in Blender is in [docs/MAKING-A-CAR.md](docs/MAKING-A-CAR.md).

## For developers

- `swift test` runs the unit tests.
- `--selftest [folder]` drives every car through a scripted mouse path offscreen and prints
  PASS/FAIL lines. `build.sh` runs it on every build.
- `--check-cars [folder]` loads every car and says which are broken.
- `--preview` opens the Preview window at launch.
- `--car <folder> --demo drive|still` drives one car on a scripted pointer, leaving your arrow
  alone; add `--fps 30` to try the Smooth Motion off rate.
- `--demo tour` runs every reaction in turn on a 24 s loop, for recording showcase clips. Add
  `--sounds Sounds`, `--paint <n>`, `--size small|medium|large`, and `--tour-at x,y`
  (global points, y up) with `--tour-radius <points>` to place the loop.
- `scripts/record-showcase.swift` records part of the main display showing only the wallpaper
  and the car, with the car's sound: no desktop icons, widgets, other windows or pointer. Build
  it with `swiftc -O scripts/record-showcase.swift -o build/record-showcase`; it needs the
  Screen Recording permission.
