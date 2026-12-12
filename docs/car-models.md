# Car models

Every car in the game is generated in code by `src/vehicle/car_model.gd`.
There are no model files: a car is a small Dictionary of numbers, so a new
car is a new entry in one of the catalog scripts.

| File | Cars |
| --- | --- |
| `src/vehicle/car_model.gd` | The builder and the four original cars and traffic |
| `src/vehicle/cars_wedge.gd` | Wedge and mid-engine supercars |
| `src/vehicle/cars_rally.gd` | Rally cars, Group B machines, hot hatches |
| `src/vehicle/cars_touring.gd` | Grand tourers, roadsters, fastbacks, muscle cars |
| `src/vehicle/cars_muscle.gd` | American muscle and pony cars |
| `src/vehicle/cars_japan.gd` | Japanese sports cars |
| `src/vehicle/cars_rally2.gd` | More rally cars and Group B machines |
| `src/vehicle/cars_touring2.gd` | More grand tourers and sporting saloons |
| `src/vehicle/cars_classic.gd` | Sports and racing cars of the 1950s and 1960s |
| `src/vehicle/cars_saloon.gd` | Roadsters, people's cars and saloons of the 1950s and 1960s |
| `src/vehicle/cars_jetage.gd` | American cars of the 1950s and 1960s |
| `src/vehicle/cars_funky.gd` | Oddities: a bug with its engine on show, a bubble car, a three-wheeler, an amphibious car and a city car with a V8 |
| `src/vehicle/cars_gp.gd` | Classic single-seat racing cars of the 1950s to the 1980s |
| `src/vehicle/cars_proto.gd` | Classic sports prototypes of the 1950s to the 1980s |
| `src/vehicle/car_library.gd` | Names, handling, liveries (`specs()` in each catalog) |

Each catalog script has `static func models() -> Dictionary` (model name to
model) and `static func specs() -> Array` (car definitions in menu order).

## Looking at a car

```sh
godot --path . --resolution 1280x720 -- --cars=id1,id2 --out=/some/dir
```

writes one contact sheet per car, six views each (front three-quarter, side,
rear three-quarter, front, rear, top), lit from the camera. `--cars` alone
renders every car; `--livery=N` picks another colour scheme. The ground is a
one-metre checker. `--overview` adds `side.png` and `rear.png`, the side and
rear three-quarter view of every car in one grid, in menu order.

## Frame and sizes

x is right, y is up, -z is forward. The origin is on the ground under the
middle of the car, so a 4.4 m car runs from about z = -2.2 to z = 2.2.
Wheels touch y = 0. Heights and widths are in metres.

The collision box and the shadow follow the model: `CarLibrary` takes the
length and width from `CarModel.dimensions()` unless a spec sets them. That
covers the body, bumpers, arches and wheels; mirrors and exhaust tips are
left out.

## The body: rings

The body is a loft through cross-section rings, one ring per station along
the car:

```
[z, low_w, low_y, mid_w, mid_y, belt_w, belt_y, top_w, top_y, crown_y]
```

Each pair is a half width and a height on one side (mirrored to the other):

| Point | Meaning |
| --- | --- |
| low | The sill, the bottom edge of the body side |
| mid | The widest point of the body side |
| belt | The shoulder: the top of the body side, the window sill in the cabin |
| top | The edge of the bonnet, boot lid or roof |
| crown | The centre line on top, at x = 0 |

The section between two rings has a kind, one per gap:

| Kind | Looks like |
| --- | --- |
| `nose`, `hood`, `deck`, `engine` | Body, with the stripe along the top |
| `windshield` | Glass on top and at the sides |
| `roof` | Glass at the sides, body and stripe on top |
| `rear_window` | Glass on top and at the sides (hatchbacks, glasshouses) |
| `fastback` | Glass on top, body at the sides (pillars and sail panels) |
| `cockpit` | An open cabin: dark interior on top |

Rings must run from nose to tail (z increasing). The side profile is set by
where the rings sit and by `top_y` and `crown_y`: a long bonnet is a long gap
before the `windshield`. `crown_y` below `top_y` makes a valley between raised
fenders; above it makes a crowned bonnet or roof.

## Model keys

| Key | Meaning |
| --- | --- |
| `rings`, `sections` | As above |
| `wheels` | `[[z, half track], ...]` per axle. A wheel is never placed further in than just proud of the body side. A model may leave a wheel out and draw it in an `extra`, as the three-wheeler does with its rear wheel |
| `wheel_r`, `wheel_w` | Radius and width (defaults 0.34 and 0.27) |
| `wheel_style` | `steel`, `star`, `slot`, `turbine`, `wire`, `disc` or `steelie` |
| `wheel_color` | Colour of the wheel face (default silver) |
| `wheel_spokes` | Spoke count of `star`, `slot`, `turbine` and `wire` |
| `parts` | Detail parts, see below |
| `tail` | Tail lamp style: `rect`, `bar`, `round`, `quad`, `tall` |
| `lower` | Colour of the sills and lower body: a Color, `"stripe"`, or absent |
| `stripe_w` | Width of the top stripe (0.2 by default, 0 for none). The stripe colour stays the livery's for parts that ask for it |
| `number` | Where the top number goes: `roof`, `hood`, `deck` or `none` |
| `door_z` | How far behind the windscreen base the door numbers sit (0.55) |
| `plain` | No numbers or stripes (traffic) |
| `bare` | None of the default lamps, grille, tail panel or exhausts |
| `extra` | `Callable(mb, model, colours)` drawing details the parts do not cover |
| `cargo` | `[z0, z1, half width, y0, y1]` of a truck body |
| `overhang` | How far an `extra` draws beyond the tail (an engine, a propeller); it lengthens the collision box |

A model that has no `lamps`, `grille`, `rear_grille` or `exhaust` part gets
a plain one of each: two rectangular lamps and a grille slot on the nose, a
dark panel across the tail, two exhaust tips. `bare` turns all of them off.

## Parts

A part is a Dictionary with a `t` (type) and a few numbers. Every part is
placed on the body by the builder, which reads the rings: surfaces are
followed, so a stripe on the body side follows the sill and shoulder lines.

### Wheels and arches

| Type | Parameters | Draws |
| --- | --- | --- |
| `arches` | `style` (`round` or `box`), `lip` (0.05), `out` (0.015), `n` (6), `color` | A dark wheel well with a lip over every wheel. `box` is the flat-topped rally flare |
| `skirt` | `axle` (0 front, 1 rear), `y` (lower edge at the wheel centre), `round`, `top` (upper edge, above the arch), `z0`, `z1`, `n` (4), `color` | A body-coloured panel over the upper part of one axle's wheels, so they look half covered. It stands just proud of the tyres and returns to the body along its top edge; skirt the rear axle, since steered front wheels poke through |
| `arms` | `axles` (all by default), `y` (lower arm), `up` (upper arm above it), `spread`, `color` | Wishbones from the body to the hubs of wheels that stand clear of it. They are body geometry, so a steered wheel can touch them at full lock |

### Front

| Type | Parameters | Draws |
| --- | --- | --- |
| `lamps` | `style` `rect`: `x`, `w`, `h`, `y`. `round` or `quad`: `x`, `y`, `r`, `depth`, `rim`. `popup`: `x`, `z`, `w`, `l`, `h`. `bar`: `w`, `h`, `y` | Headlamps. `popup` raises pods on the bonnet |
| `grille` | `style` `slot`, `slats` or `oval`; `w`, `y0`, `y1`, `slats`, `slat_color`, `surround`, `z` | The grille on the nose face |
| `bumper` | `end` (`front` or `rear`), `y`, `h`, `d`, `w`, `wrap`, `gap`, `color` | A bar with returns round the corners; `gap` splits it |
| `airdam` | `end`, `y0`, `y1`, `w`, `d`, `color` | A dark valance under the nose or tail |
| `rally_pod` | `n`, `r`, `y`, `z`, `gap`, `color` | A row of round lamps on a bar |
| `hood_scoop` | `z`, `l`, `w`, `h`, `opening`, `color` | A wedge on the bonnet with its mouth forward |
| `hood_vents` | `z0`, `z1`, `x`, `w`, `n` | Dark slats lying on the bonnet |
| `naca` | `z`, `x`, `w`, `l` | A dark triangular duct on the bonnet |
| `fender_tubes` | `x`, `w`, `h`, `z0`, `z1`, `r`, `rim` | Raised fender tops ending in round lamps |

### Sides

| Type | Parameters | Draws |
| --- | --- | --- |
| `side_intake` | `z0`, `z1`, `y0`, `y1`, `taper` | A dark intake on the body side |
| `strakes` | `z0`, `z1`, `y0`, `y1`, `n`, `d`, `color` | A dark recess with horizontal fins |
| `side_stripe` | `z0`, `z1`, `y0`, `y1`, `color` | A band along the body side |
| `mirrors` | `z`, `y`, `x`, `color` | Door mirrors |
| `side_pipes` | `z0`, `z1`, `y`, `r` | Chrome exhaust pipes along the sills |

### Top and rear

| Type | Parameters | Draws |
| --- | --- | --- |
| `wing` | `style` `gt`, `hoop`, `box`, `ducktail`, `whale`, `roof`; `z`, `y`, `half`, `chord`, `plate`, `l`, `h`, `color`, `post` (height of the `gt` struts), `strut_x` (half the spacing of the `gt` struts, 0.6 x `half` by default), `lip` (the whale tail's rubber) | Spoilers and wings |
| `louvers` | `z0`, `z1`, `n`, `inset`, `lift`, `color` | Shingled slats over the rear window or engine cover |
| `roof_scoop` | `z`, `l`, `w`, `h`, `opening`, `color` | A wedge on the roof |
| `exhaust` | `style` `dual`, `quad`, `center` (a pair either side of the centre line), `side` (at the tail's corners); `x`, `y`, `r` | Exhaust tips under the tail |
| `rear_grille` | `w`, `y0`, `y1`, `n`, `color`, `slat_color`, `z` | The panel across the tail |
| `cockpit` | `style` `race`, `touring` or `single` (one seat on the centre line, with a roll hoop); `screen`, `rake`, `seat_z`, `frame`, `seat` | Windscreen and seats of an open car |

## Liveries and specs

A livery is `[body, stripe, number disc, number digit]`. The stripe colours
the band along the bonnet, roof and boot; `lower: "stripe"` paints the sills
with it too.

A part colour (`color`, and also `rim`, `surround`, `slat_color`, `frame`,
`seat` and `lip` where a part has them) is a Color or the name of a shared
colour: `body`, `stripe`, `lower`, `glass`, `dark`, `interior`, `chrome` or
`lamp`. A wing or side stripe takes `stripe` by default, so on a car
without a top stripe (`stripe_w: 0`) give it `"color": "body"` to keep it
in the paint.

A spec in `specs()` is a car definition for `CarSpec`: `id`, `name`, `model`,
`blurb`, `liveries`, the menu stats (`stat_speed`, `stat_accel`,
`stat_grip`, `stat_drift`, 1 to 5), the handling numbers and `engine_kind`
(`v6`, `i4`, `v8` or `flat6`) with `engine_pitch`.

## Design rules

- The cars are original designs in the spirit of period shapes. They carry
  no real marque, model name, badge, logo or sponsor livery, and the in-game
  names are not real car names.
- Keep a car under about 1,800 triangles including its wheels.
- Faces are drawn two-sided, so two faces of different colours must never
  share a plane: details sit a centimetre or so off the surface they are on.
