# Phantom Fuel

**Vehicle fuel for FasterMP: tanks that drain, stations, gas
cans, and boats that can finally refuel.**
Created by BlckPhantom

Phantom Fuel runs on the car's real tank where the build has
one: FasterMP's server-kept tank (`car_fuel` / `car_set_fuel`,
PR #1000) is the same level the game's gauge shows, kept by the
server across drivers. The game drains it as you drive, the
small Phantom HUD shows it, low fuel warns you once, refuels
and gas cans fill the real tank, and an empty tank cuts the
engine until you refuel. On older builds without that API
(build 196 and earlier) it falls back to its own server tank
(0–100, starts full) burned down by speed, so the same download
works either way. Saved levels from older versions carry over
as the starting level when a car first meets the real tank. Every mapped gas station in Leonida
works out of the box, marinas sell boat fuel (boats can't refuel
anywhere in story mode — that's the gap this fills), or carry gas
cans for the drive home.

## Features

- Phantom HUD, top right, while you're in a vehicle: a small
  smoked-glass pill with a teal arc gauge and ghost mark.
  Amber when low, red when critical, pulsing red when empty.
  One short low-fuel notice and an empty-tank engine cut.
  No big panels while driving. `ui_style` in config switches
  to the text dial (`"dial"`), a plain one-row dial
  (`"compact"`), or the old two-row block (`"panel"`). If the
  HUD page can't run on a build, it falls back to the text
  dial automatically
- Real tank on new builds (`tank_mode = "auto"`): HUD reads
  `car.fuel()`, server polls `car_fuel`, refuel/gas can/admin
  set write `car_set_fuel`; no double drain. Fallback tank on
  older builds: burn rate from speed, tuned in config; server
  validates and clamps every burn report (only the actual
  driver counts). `tank_mode = "own"` forces the fallback
- 43 car gas stations and 24 boat stations (marinas/docks)
  seeded out of the box from community-map coordinates; nearest
  20 show as map markers and refresh as you move
- Admins can add, remove, or reset stations; changes persist and
  are never overwritten by re-seeding
- Boat race fuel stations: admins place extra boat-only stations
  for races (start lines, checkpoints, pits), kept separate from
  the seeded marinas, whole set turned on/off in config or live
  with `/racestation on|off`. Optional map markers
- Press-E station menu: pull in (or walk up) and a small
  Phantom prompt shows; press E for Refuel, Buy gas can,
  Use gas can, Close, with prices and your can count.
  Keyboard, controller, or mouse. Owner picks in config:
  `interaction_mode = "both"` (default, menu + commands),
  `"press_e"` (menu only; /refuel and /gascan buy|use point
  players to press E), or `"commands"` (no prompt/menu).
  If the menu page can't run on a build, it falls back to a
  text panel with number keys
- Refueling fills over time, gauge climbing as it fills (or
  instant, config),
  optional display-only prices for RP payment
- Gas cans: buy at stations, carry up to a limit, pour in from
  the driver's seat; counts persist per player
- Tank level stays with the car across drivers; fallback tanks
  persist per vehicle across restarts and prune themselves
- Exports so other resources can read/set fuel

## Install

1. Copy the `phantomfuel` folder into your server's `resources/`.
2. In the server console: `refresh`, then `start phantomfuel`.
3. Tune `phantomfuel/config.luau`, then `restart phantomfuel`.
4. Done. Stations seed themselves on first run (below).

## Stations

On first run the script seeds **43 car gas stations and 24 boat
stations** from `default_stations` in config, so fuel works
everywhere with zero setup. Seeding happens once, only when no
stations are saved yet. After that, admin adds and removals
persist and are never overwritten. `/fuelstation reset` restores
the default list. Set `use_default_stations = false` in config
before first run to start with none.

Coordinates come from community maps and are approximate, so
refuel range is generous and flat-map (height ignored):
`station_range_car` 30m, `station_range_boat` 40m, both tunable
in config. If a pump is a bit off, an admin can stand at the
exact pump, remove the seeded station, and add it back precisely:

```
/fuelstation add car Downtown Pump
/fuelstation add boat Marina Fuel
/fuelstation add both Dockside
/fuelstation list
/fuelstation remove 2
/fuelstation reset
```

`car` stations serve cars, `boat` stations serve boats, `both`
serves either. Players see their nearest 20 stations as map
markers (boat ones labeled "boat fuel"), refreshed every
`marker_refresh_seconds`. `/fuelstations` lists nearest first
with distances. Refueling is from the driver's seat.

### Boat race fuel stations

For boat races, admins place extra boat-only fuel stations
wherever the course needs them. They are stored separately from
the seeded marinas, so `/fuelstation reset` never touches them
and clearing them never touches the marinas:

```
/racestation add Start Line
/racestation add Checkpoint 3
/racestation list
/racestation remove 2
/racestation reset
/racestation on
/racestation off
/racestation status
```

Stand at the spot (in a boat or on foot) and add. Boats refuel
there with press E or `/refuel` exactly like a marina, same
server checks. Turn the whole set on/off three ways:
`race_fuel_stations` in config sets the starting default,
`/racestation on|off` flips it live and saves the choice, and a
race resource can call the export below at race start/end. When
off, race stations give no prompt, no markers, and no refuel —
placed stations stay saved for the next race, and turning off
mid-refuel stops that refuel. `race_station_markers = false`
hides them from the map (hidden pit stops; prompt and refuel
still work), and `race_station_range` sets how close a boat
must be (default 40m).

GTA 6 has 57 gas stations; 43 have published coordinates and are
seeded. These 14 are known stations without published coordinates
yet — add them standing at the pump and send the coordinates
back so they can ship in the next version: Xero Gas Crosstown,
Arrow Gas La Perle, Ron Gas Salton, Ron Gas Southside, Ron Gas
Bayside, Arrow Gas Belville, LTD Gas Capri, Eager Beaver Gas,
Xero Gas South Kelly County, Xero Gas Southwind, Xero Gas
Millport, Ron Gas Washington Beach, Arrow Gas Waning Sands,
Globe Oil Gas Watson Bay.

## Press E or commands — owner's choice

One config line decides how players refuel and handle gas cans:

```lua
interaction_mode = "both"     -- press-E menu + commands (default)
interaction_mode = "press_e"  -- press-E menu only
interaction_mode = "commands" -- commands only, no prompt/menu
interact_key = "e"            -- menu key, change it if you like
```

In press-E modes, drivers in range of a station that serves
their vehicle (and anyone on foot in range of a station) get a
small "Press E" prompt with the station name. The menu shows
fuel level, refuel price estimate, gas can price, and cans
carried; while refueling it shows the gauge climbing and the
option becomes Stop refueling. Driving or walking out of range
closes it. Passengers don't get a prompt — refueling is from
the driver's seat. In `"press_e"` mode `/refuel` and
`/gascan buy|use` answer with a short press-E notice; `/fuel`,
`/gascan count`, `/fuelstations`, and admin commands always
work. Server checks (driver, distance, station kind) are the
same whichever way players interact.

## Commands

| Command | What it does |
| --- | --- |
| `/fuel` | Your vehicle's fuel level |
| `/refuel` | Refuel at a station (driver's seat) |
| `/gascan buy` | Buy a gas can at a station |
| `/gascan use` | Pour a can in (driver's seat) |
| `/gascan count` | Cans you're carrying |
| `/fuelstations` | List stations, nearest first |
| `/fuelstation add\|remove\|list\|reset` | Manage stations (admin) |
| `/racestation add\|remove\|list\|reset\|on\|off\|status` | Boat race fuel stations (admin) |
| `/fuelset <0-100>` | Set your vehicle's fuel (admin) |
| `/fuelhelp` | Command list |
| `/fuelclose` | Hide the panel/HUD |

## Config

`phantomfuel/config.luau`: tank mode (`auto` real tank with
fallback, or `own`), idle and speed burn rates (fallback
only), report
interval, anti-cheat burn clamp, low-fuel warning percent and
notice on/off, HUD on/off and style (`phantom` glass pill by
default, `dial`/`compact` text rows, `panel` for the old
two-row block), interaction mode (`both`/`press_e`/
`commands`) and menu key, refuel speed or instant, car/boat station
ranges, boat race fuel stations on/off, their markers and range,
marker
refresh, default-station seeding and the station list itself,
display-only
prices (nothing is actually charged — FasterMP has no money
system yet; turn prices off if you don't want them shown), gas
can size/limit, an optional weapons-resource can item name if
your build has one, boat model fallback list, tank pruning.

Player keys are used only to remember gas can counts. They are
never sent to clients or printed.

## Exports for other resources

```lua
call("phantomfuel", "fuel_level", car_object_id)  --> 0-100 or nil
call("phantomfuel", "set_fuel", car_object_id, 50) --> new level
call("phantomfuel", "race_stations")               --> placed race stations
call("phantomfuel", "race_fuel_enabled")           --> true/false
call("phantomfuel", "set_race_fuel_enabled", true) --> turn race fuel on
```

## Honest status

v1.5.0. Syntax-checked; fallback tank tested against a
simulated FasterMP API (104 checks: tank creation, burn
validation and clamping, empty-tank state, station
seeding/reset/no-re-seed, seeded car and marina refuels,
boat/car station rules, gas cans, persistence,
interaction-mode gating, prompt/menu, text fallback, boat
race stations) and loaded clean on a real private FasterMP
build 196 server, where it correctly reports the fallback
tank because 196 has no `car_fuel` yet (banner, console
commands, restart, zero errors). Real-tank mode is tested
against a mock of the merged PR #1000 API (14 checks: gauge
read wins over the old saved level, burn reports don't
double-drain, poll syncs drain/low/empty, refuel/gas
can/`/fuelset`/exports write `car_set_fuel`, a boat with no
reading seeds full, unknown cars stay nil) — it has not run
on a build with the real tank yet, because that build isn't
out.

Build 197 (the first with the real tank) check, December 20,
2026: on a real private 197 server it reports `tank: real
(car_fuel)`, and every command, restart and saving work with
zero errors, including test bots sending fake and spammed
fuel events. Server and client were also run together in
FasterMP 197's own script engine against its real rules: the
tank is seeded, low and empty warnings fire, press E opens the
menu, a refuel fills the real tank step by step, the engine is
cut at empty and let go after a fill, and gas cans and
`/fuelset` write the real tank. Still not seen in a real game.
Boats use the same path in #1000 but are untested in
game there; if a boat's tank refuses, that boat falls back
to the script tank and marinas/race stations keep working.
Empty-tank engine cut stays in this script either way
(`car.engine(false)`). Seeded coordinates are community-map
approximations, not verified pump-by-pump, and the press-E
menu feel still needs a human tester in game — I don't have
a PC to test on myself. If anything errors, screenshot the
server console or F9 and I'll fix it fast.

Free under MIT. Created by BlckPhantom.

## Runner notes

Phantom Fuel runs on FasterMP, and FasterMP is what players join your server
with. The runner a player uses to run the game on PC (Vodka, LarpCity,
or another one) sits under the game, not under this script, so this
script does not depend on it and needs no runner-specific setup.
The fuel HUD is a web page overlay. If a player's setup can't show web pages, it falls back to the plain text dial on its own, so the gauge still shows. Game checks (speed, boat, engine) are all protected, so if one is missing on a setup the script keeps running instead of breaking.
If something looks off for players on one runner but fine on another,
tell me which runner and version and what they saw, and I will look
into it.

Created by BlckPhantom

## Changelog

- v1.5.0 — real tank: on builds with FasterMP's server-kept
  tank (PR #1000, `car_fuel` / `car_set_fuel` / `car.fuel()`)
  Phantom Fuel uses it as the truth — game drains it, HUD and
  warnings read it, refuels/gas cans write it, level stays
  across drivers, no double drain. Older builds (196 and
  earlier) fall back to the script's own tank automatically;
  `tank_mode = "own"` forces fallback. Saved levels migrate
  as a car's starting real level. Boats same path, fallback
  per-boat if refused. Engine cut stays in the script.

- v1.4.0 — boat race fuel stations: admin-placeable boat-only
  stations for races, stored separate from the seeded marinas,
  whole set on/off in config (`race_fuel_stations`), live with
  `/racestation on|off`, or from a race resource via the
  `set_race_fuel_enabled` export. Optional markers
  (`race_station_markers`), own range (`race_station_range`).
  Press-E and `/refuel` work there like a marina.
- v1.3.0 — press-E station prompt and menu (Refuel, Buy gas
  can, Use gas can, Close) in the Phantom glass style, with
  keyboard/controller/mouse and a text-panel fallback. Owner
  picks `interaction_mode = "both"` (default), `"press_e"`,
  or `"commands"` in config; `interact_key` is changeable.
- v1.2.0 — Phantom HUD: smoked-glass pill with teal arc gauge
  (`ui_style = "phantom"`, default), amber low / red critical
  / pulsing empty, automatic text-dial fallback if the HUD
  page can't run. Matching look with Phantom Postal.

- v1.1.0 — 43 car gas stations + 24 boat stations seeded out of
  the box from community-map coordinates; flat-map distance with
  separate car/boat ranges; nearest-20 markers refresh as you
  move; `/fuelstation reset`; station lists show nearest first.
  UI is a small colored fuel dial, top right
  (`gauge_style = "dial"`, default; bar/percent green,
  warn when low, red when critical/empty) with single
  short notices — no big low-fuel or refueling blocks;
  `"compact"` is the same row plain, `"panel"` restores
  the old two-row gauge.
- v1.0.0 — first release: tanks, gauge, burn, engine cut,
  admin-placed stations, gas cans.
