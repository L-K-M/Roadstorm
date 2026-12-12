# Drivers

Every car is painted in the colours of the driver you pick, so there are
exactly as many liveries as there are drivers. On the car page, up or down
(or a click on the driver card) opens the driver list: the highlighted
driver is shown large on the left, every driver as a tile on the right.
The arrows move, Enter chooses and Esc goes back without changing the
driver.

Each driver has:

- a **name**, shown on the card, under the tile and as the rival's name;
- a **race number**, painted on the car in place of the number disc digits;
- a **livery**: four colours, body, stripe, number disc and digit;
- a **helmet** in those colours, in one of three patterns. The helmet is
  the livery in miniature: it appears on the driver card, beside the
  driver's name on the driver page, and on the driver in open cars;
- a **portrait**, if one has been made.

The seven rivals are the other drivers, in order, each in a different car.
With fewer than eight drivers the rivals past the last one keep the
factory colours of their cars. The cars keep those colours in the roster
strip and in Coast Run traffic, so the strip still shows every car as
itself.

## Adding a driver

Append an entry to `DRIVERS` in `src/core/driver_library.gd`:

```gdscript
{"id": "marta", "name": "Marta", "number": 12, "helmet": "split",
    "livery": [Color("d8262c"), Color("f4f1ea"), Color("f4f1ea"), Color("16161e")]},
```

| Field | Meaning |
| --- | --- |
| `id` | Key saved in the settings, and the file stem of the portrait. Lower case, no spaces. |
| `name` | Shown in the menus and as the rival's name in the race results. |
| `short` | Optional. A shorter name for the tiles and the race results, where a long `name` does not fit. |
| `number` | Race number on the car, 1 to 99. No two drivers share one. |
| `helmet` | `stripe` (over the crown), `split` (two halves) or `band` (around the shell). |
| `livery` | Body, stripe, number disc, digit. Keep the digit readable on the disc, and the disc different from the body. |

The order of the list is the order in the menus. `tests/drivers.gd` checks
ids and numbers for duplicates, the livery and helmet fields, and that
every car builds in every driver's colours within the triangle budget:

```sh
godot --headless --path . -- --test=drivers
```

## Portraits

A portrait is optional. Without one the menus draw the driver's helmet on
a plain ground.

The portrait is `assets/drivers/<id>.png`: one square image, 1024 pixels
is enough for the 240-pixel view, no transparency. It is drawn at 120
design pixels (the tiles and the car page card) and at 240 (the large
view on the driver page), in normal mode and in arcade pixels mode
alike. It is imported with mipmaps, so that the drawn size picks a
matching mip: smooth in normal mode, hard-edged in arcade pixels mode.
Set `mipmaps/generate=true` in the image's `.import` file and import
again. `tests/drivers.gd` checks that every portrait is square, at least
240 pixels and has mipmaps.

Portraits are illustrations made from photographs of the people they
show, in a cel-shaded anime style, each wearing their helmet in the
livery colours. The source photographs are not kept in the repository.
A portrait of a real person is a likeness of that person: ask them, or
their parent or guardian, before publishing a build that includes it,
and keep the photographs out of the repository and out of the game's
licence statement. The `licenses/` folder covers the code, the original
art and the audio, not anyone's likeness.
