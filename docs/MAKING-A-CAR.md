# Making a Car for Stance Cursor

## 1) What a car is

A car is a folder containing `car.json` and `body.usdz`.

- **App folder:** `Cars/<id>/` — e.g. `Cars/hot_hatch/`, `Cars/rotary_coupe/`.
- **User folder:** `~/Library/Application Support/Stance Cursor/Cars/`.
- A user car with the same `id` as an app car replaces the app's car.

## 2) Modelling rules

- Z-up, front of the car points +Y, metres, origin at the middle of the wheelbase on the ground.
- The app draws wheels itself at x = ±(trackWidth/2 + wheelPoke), y = ±wheelbase/2, z = wheelDiameter/2 — cut wheel arches there.
- Triangle count: 300 to 1500.
- Flat-shaded low-poly.
- The lowest point of the body must be between -0.05 m and 0.1 m from the ground. Tall cars need mud flaps or a bumper reaching down.
- Only objects named `body`, `popup_L`, `popup_R` and `softtop`.

## 3) Materials

Only these role names are accepted: `paint`, `accent`, `glass`, `trim`, `light_head`, `light_tail`, `light_amber`.
- Headlight faces must point toward +Y (the front).

## 4) Pop-up lights

Objects `popup_L` and `popup_R` must have their origin at the hinge.
- The app raises them 0.9 rad about the X axis.
- Set `"popups": true` in `car.json`.

## 4b) A soft top

An object named `softtop` is a roof that folds away. Its origin must be on the fold hinge, at the
back of the cockpit.
- A double middle click (or its key) swings it back 2.6 rad about the X axis while it shrinks to
  about a fifth of its size, and again raises it.
- It may use any role materials, `glass` included for a rear window.
- Model the cockpit under it (seats, roll hoops), as it shows with the top down.

## 5) car.json fields

| Field | Range |
|---|---|
| `id` | unique string |
| `name` | free text |
| `category` | free text |
| `paints` | list of `{name, paint hex, accent hex}` |
| `wheelDiameter` | 0.4–1.0 |
| `tireWidth` | 0.15–0.40 |
| `rimStyle` | one of: `sixSpoke`, `fiveSpoke`, `steelie`, `mesh`, `dish` |
| `trackWidth` | 1.0–2.0 |
| `wheelbase` | 1.6–3.5 |
| `wheelPoke` | -0.05–0.10 |
| `camberFront` | -15 to 5 (degrees) |
| `camberRear` | -15 to 5 (degrees) |
| `rideHeight` | 0.05–0.45 (scales suspension travel only) |
| `stiffness` | 0–1 |
| `damping` | 0–1 |
| `hornPitch` | 200–1200 Hz |
| `popups` | true / false |

## 6) Using the Blender kit

The `blender/` folder holds the kit (`carkit.py` for shapes and role materials, `export.py` for the
checks and the export) and one script per car (`hot_hatch.py`, `rotary_coupe.py`, ...). Copy the
closest car's script as a start. Wheels are not part of the body, so add throwaway discs named
`preview_wheel` to judge proportions, and delete them before exporting.

In Blender's Python console:

```python
import sys, importlib
sys.path.append("/path/to/StanceCursor/blender")
import carkit, export, my_car
importlib.reload(my_car)          # after each edit of the script
my_car.build()
export.problems()                 # (list of problems, triangle count); the list must be empty
export.export_car("my_car")       # writes Cars/my_car/body.usdz and blender/my_car.blend
```

Then write `Cars/my_car/car.json` by hand. Each paint is `{"name": ..., "paint": "RRGGBB",
"accent": "RRGGBB"}`; the first paint is the default.

## 7) Checking

- `"Stance Cursor.app/Contents/MacOS/StanceCursor" --check-cars Cars` prints one line per car
  and exits 0 only when every car in that folder loads. Without a folder it checks the app's and
  your own car folders.
- The Preview window (menu bar car, Preview Cars...) shows every car and reloads it as soon as
  `car.json` or `body.usdz` changes, so you can keep it open while you work.
- `--car Cars/my_car --demo still` draws the car at real cursor size without hiding your pointer.

Use original names only: no real makers, models or factory paint names.
