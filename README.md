# Stance Cursor

A macOS menu bar app that replaces the mouse pointer with a tiny, low-angle 3D toy car that
drives after the pointer.

- **Left click** flashes the headlights onto the spot you clicked.
- **Right click** flashes amber light onto it.
- **Dragging to select** blinks the hazards.

Five cars come with it: Hot Hatch, Rotary Coupe (with pop-up headlights), Kei Truck, Wide GT and
Off-Roader, each in a few paints.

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
