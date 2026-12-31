<img src="docs/media/images/icon.png" width="128" alt="Stance Cursor icon">

# Stance Cursor

[![CI](https://github.com/saibapawa/stance-cursor/actions/workflows/ci.yml/badge.svg)](https://github.com/saibapawa/stance-cursor/actions/workflows/ci.yml)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/saibapawa/stance-cursor/badge)](https://scorecard.dev/viewer/?uri=github.com/saibapawa/stance-cursor)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A macOS menu bar app that replaces the mouse pointer with a tiny, low-angle 3D toy car that
drives after the pointer.

- **Left click** flashes the headlights onto the spot you clicked.
- **Right click** flashes amber light onto it.
- **Dragging to select** blinks the hazards.
- **Double-clicking the middle button** folds the Track Roadster's soft top away; do it again to
  put the top back up. It stays the way you left it.
- **Keypad Controls** (in the menu) fire the lights, hazards, wheelspin, spin-out, horn and soft top
  from keypad keys 1 to 7, in any app. Change the keys in Preview Cars.

Six cars come with it: Hot Hatch, Rotary Coupe (with pop-up headlights), Kei Truck, Wide GT,
Off-Roader and Track Roadster, each in a few paints.

![The six cars](docs/media/images/lineup.png)

## See it

| | | |
|:---:|:---:|:---:|
| ![Left click](docs/media/gifs/left-click-headlights.gif)<br>**Left click:** headlights | ![Right click](docs/media/gifs/right-click-amber.gif)<br>**Right click:** amber | ![Drag to select](docs/media/gifs/drag-select-hazards.gif)<br>**Drag to select:** hazards |
| ![Pop-up lights](docs/media/gifs/pop-up-headlights.gif)<br>**Pop-up headlights** | ![Scroll](docs/media/gifs/scroll-wheelspin.gif)<br>**Scroll:** wheelspin | ![Shake](docs/media/gifs/shake-spin-out.gif)<br>**Shake the mouse:** spin out |
| ![Suspension](docs/media/gifs/suspension-and-steering.gif)<br>**Suspension and steering** | ![App launch](docs/media/gifs/rev-on-app-launch.gif)<br>**An app opens:** rev | ![Volume](docs/media/gifs/volume-horn.gif)<br>**Volume change:** horn |
| ![Soft top](docs/media/gifs/soft-top-fold.gif)<br>**Double middle click:** soft top folds away | ![Track Roadster](docs/media/gifs/track_roadster-drive.gif)<br>**Track Roadster** | |

The GIFs are silent. The clips with sound are in [docs/media/features](docs/media/features), and a
full tour of each car is in [docs/media/videos](docs/media/videos):
[Hot Hatch](docs/media/videos/hot_hatch-tour.mp4) ·
[Rotary Coupe](docs/media/videos/rotary_coupe-tour.mp4) ·
[Kei Truck](docs/media/videos/kei_truck-tour.mp4) ·
[Wide GT](docs/media/videos/wide_gt-tour.mp4) ·
[Off-Roader](docs/media/videos/off_roader-tour.mp4) ·
[Track Roadster](docs/media/videos/track_roadster-tour.mp4).

**Keypad Controls**

Every reaction can also be fired from a key: keypad 1 to 7 to start with. Turn on **Keypad
Controls** in the menu and the keys work in any app. While it's on, the keypad doesn't type numbers.

![The reactions and their keys](docs/media/images/key-mapping.png)

To change a key, open **Preview Cars…** from the menu, click the key under a reaction, then press a
keypad or function key (F1 to F20). Esc keeps the old key, Delete removes it, and **Reset Keys** puts
them all back. Letter and number-row keys can't be used, so typing always keeps working.

![The Preview Cars window](docs/media/images/preview-keys.png)

**Paints**

![Every car in every paint](docs/media/images/all-paints.png)

**Sizes:** Small, Medium and Large.

![Sizes](docs/media/images/sizes.png)

## Install

You build Stance Cursor on your own Mac. It takes about 10 minutes the first time, most of it
waiting for Xcode to download. You only type one command.

**You need:** a Mac on macOS 14 (Sonoma) or later, and about 15 GB free for Xcode.

### 1. Get Xcode (one time)

1. Open the **App Store**, search for **Xcode**, and click **Get**. It is free and large, so it
   can take a while.
2. Open **Xcode** once when it finishes. Click **Agree** on the license and let it install its
   extra parts, then quit Xcode. You won't need to open it again.

### 2. Download Stance Cursor

1. At the top of this page, click the green **Code** button, then **Download ZIP**.
2. Open your **Downloads** folder and double-click the ZIP. You get a folder named
   `stance-cursor-main`.

### 3. Build and install it

1. Open **Terminal**: press **Command-Space**, type `Terminal`, press **Return**.
2. Type `cd` and a space (don't press Return yet). Then drag the `stance-cursor-main` folder
   from Finder into the Terminal window and press **Return**.
3. Copy this line, paste it into Terminal, and press **Return**:

   ```bash
   ./build.sh
   ```

4. Wait a few minutes. When it's done, the second-to-last line ends in `0 failed` and the last
   line starts with `Installed`. If it stops with an error instead, see **If something goes
   wrong** below.

### 4. Open it

1. In Finder, choose **Go → Home** from the menu bar, then open **Applications**. (This is your
   own Applications folder, inside your home folder.)
2. Double-click **Stance Cursor**. A small car icon appears in the menu bar at the top of the
   screen. Click it and choose **On**, and your pointer becomes a car.

Because you built it yourself, macOS opens it without the "unidentified developer" warning.
To have it start when you log in, add it in **System Settings → General → Login Items**.

### If something goes wrong

- **"xcrun: error" or "requires Xcode"**: Xcode isn't finished installing or hasn't been opened
  once. Do step 1 again, then run `./build.sh` again.
- **"You have not agreed to the Xcode license"**: run `sudo xcodebuild -license accept`, type
  your Mac password (nothing shows as you type), press **Return**, then run `./build.sh` again.
- **"permission denied: ./build.sh"**: run `chmod +x build.sh`, then `./build.sh` again.
- **"no such file or directory: ./build.sh"**: Terminal isn't in the right folder. Redo step 3.2.
- **Your arrow disappeared and won't come back**: press **Control-Option-Command-V**, or quit
  Stance Cursor from its menu. The arrow always returns when the app stops.

To update later, download the ZIP again and repeat steps 2 and 3. Your settings are kept.

For developers: `./build.sh --no-install` only builds, into `build/`.

### Or let an AI assistant install it

An AI assistant can do steps 2 to 4 for you. Which kind you have matters:

- **An assistant that can run Terminal commands on your Mac** can do the install itself. Examples
  are Claude Code, Codex CLI, Gemini CLI, or a local model in an agent app that can use Terminal.
- **A chat-only assistant** in a browser or chat app (Claude, ChatGPT or Gemini on the web or
  phone) can't touch your Mac. Paste the same prompt and it will walk you through each step,
  and you type the commands.

Either way, Xcode (step 1) is yours to install, because the App Store needs you to click Get.

**Steps:**

1. Install Xcode and open it once (step 1 above).
2. Start your assistant. For a Terminal assistant, open Terminal and start it (for example, type
   `claude`, `codex` or `gemini` and press **Return**).
3. Copy the whole prompt below, paste it in, and send it.
4. Answer its questions and approve the commands it asks to run. Read each one first; none of
   them should need your password.
5. When it says it's done, click the car icon in the menu bar and choose **On**.

**The prompt:**

```text
Please install Stance Cursor, a macOS menu bar app, on this Mac by building it from source.
If you can't run Terminal commands here, guide me through each step instead and wait for me
to tell you the result before moving on.

1. Check the macOS version with `sw_vers -productVersion`. It must be 14 or later; if not, stop
   and tell me.
2. Check that full Xcode is installed with `xcodebuild -version`. If that fails, stop and tell
   me to install Xcode from the App Store and open it once. Don't try to install it yourself.
   If it says the Xcode license hasn't been agreed to, stop and ask me to run
   `sudo xcodebuild -license accept` myself.
3. Download the app: `git clone https://github.com/saibapawa/stance-cursor.git ~/stance-cursor`
   (if that folder already exists, run `git -C ~/stance-cursor pull` instead).
4. Build and install it: `cd ~/stance-cursor && ./build.sh`. This takes a few minutes. It worked
   when a line ends in `0 failed` and the last line starts with `Installed`. If it fails, show
   me the error and explain it in plain words; don't change any files to make it pass.
5. Open it: `open ~/Applications/"Stance Cursor.app"`.
6. Tell me: click the car icon in the menu bar and choose On to turn the pointer into a car;
   press Control-Option-Command-V to turn it off and on; to remove it, quit it from its menu
   and delete ~/Applications/Stance Cursor.app.

Rules: don't use sudo, don't install other software, don't change system settings, and don't
ask for my password.
```

## Using it

Click the car icon in the menu bar:

- **On**: turns the car on or off.
- **Car** and **Paint**: pick a car and its paint.
- **Size**: Small, Medium or Large.
- **Sounds**: small sounds for the rev, tire squeal, hazard tick, pop-up lights and horn.
- **Smooth Motion (60 fps)**: on, the car moves at 60 frames a second. Off, it moves at 30 while
  driving, which uses less CPU. At rest it always drops to 15. With it off, the click dot also
  updates at 30 frames a second.
- **Keypad Controls**: fires each reaction from a key (keypad 1 to 7 to start with), in any app.
  While it's on, the keypad doesn't type numbers.
- **Preview Cars…**: every car in a window, with buttons to try each effect and the key that
  fires it. Click a key to change it.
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

Click **Add More Cars…** in Preview Cars, or put a car folder in
`~/Library/Application Support/Stance Cursor/Cars/` yourself. The app picks it up straight away. How to make one in Blender is in [docs/MAKING-A-CAR.md](docs/MAKING-A-CAR.md).

## For developers

- `swift test` runs the unit tests.
- `--selftest [folder]` drives every car through a scripted mouse path offscreen and prints
  PASS/FAIL lines. `build.sh` runs it on every build.
- `--check-cars [folder]` loads every car and says which are broken.
- `--preview` opens the Preview window at launch.
- `--support <folder>` keeps settings and your own cars in that folder instead of the real one,
  for trying things without touching your own setup.
- `--car <folder> --demo drive|still` drives one car on a scripted pointer, leaving your arrow
  alone; add `--fps 30` to try the Smooth Motion off rate.
- `--demo tour` runs every reaction in turn on a 24 s loop, for recording showcase clips. Add
  `--sounds Sounds`, `--paint <n>`, `--size small|medium|large`, and `--tour-at x,y`
  (global points, y up) with `--tour-radius <points>` to place the loop.
- `scripts/record-showcase.swift` records part of the main display showing only the wallpaper
  and the car, with the car's sound: no desktop icons, widgets, other windows or pointer. Build
  it with `swiftc -O scripts/record-showcase.swift -o build/record-showcase`; it needs the
  Screen Recording permission.

## Contributing

Bug reports, car ideas and fixes are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md). Report
security problems privately, as [SECURITY.md](SECURITY.md) explains. Everyone taking part
follows the [code of conduct](CODE_OF_CONDUCT.md).

Before each commit, `scripts/hooks/pre-commit` runs Gitleaks and `scripts/privacy-check.sh`,
which also looks inside binary and Blender files for home folder paths and email addresses.
Turn it on with `git config core.hooksPath scripts/hooks`. The same checks run on GitHub for
every push.

## License

[MIT](LICENSE). Use it, change it and share it; keep the copyright notice.
