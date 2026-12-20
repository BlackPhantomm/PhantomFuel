# Phantom Fuel — listing copy

## GitHub repo description (short)

Vehicle fuel for FasterMP: real server-kept tank on new builds (own-tank fallback on older), draining tanks, press-E station menu or commands (owner's choice), small Phantom glass HUD, all mapped gas stations plus marina boat fuel seeded out of the box, gas cans, placeable boat race fuel stations you can turn on/off. Free, MIT. Created by BlckPhantom.

## Fluxer tester post

```
Phantom Fuel - vehicle fuel for FasterMP, looking for testers
Created by BlckPhantom

Hey all. I built Phantom Fuel for FasterMP and I'm looking for a couple of server owners to test it before I make it public for free.

Every car and boat gets a tank that drains as you drive. Small smoked-glass fuel HUD on screen (teal arc gauge, amber when low, red when empty), one low fuel warning, and an empty tank cuts the engine until you refuel. All the mapped gas stations work out of the box, 43 of them, plus 24 boat stations at marinas and docks so boats can finally refuel. Gas cans too: buy them at a station, carry a few, pour one in when you're stranded. Pull into a station and press E for a menu (refuel, buy/use a gas can), or use commands - server owner picks in one config line: both, press-E only, or commands only. Boat race crews: admins can place extra boat-only race fuel stations at start lines and checkpoints and turn the whole set on/off for race day.

Commands: /fuel, /refuel, /gascan buy/use/count, /fuelstations. Admins: /fuelstation add/remove/reset, /racestation add/remove/list/reset/on/off for boat race fuel stations, /fuelset. Burn rate, refuel speed, prices shown, station ranges, all in config. Tanks and station changes save across restarts.

Install: drop the phantomfuel folder in resources/, refresh, start phantomfuel. Stations seed themselves on first run, nothing to place. Coordinates are from community maps so they are approximate; if a pump is off, tell me which one and admins can nudge it by removing and re-adding at the exact spot.

Honest status: v1.5.0, real tank (PR #1000) with own-tank fallback on older builds, tested against a simulated FasterMP API plus a mock of the real-tank API, loaded clean on a real private FasterMP build 196 server (fallback path) and on build 197, where it uses the real tank. I don't have a PC to live-test the in-game menu myself. If anything errors, screenshot the console or F9 and I'll fix all the errors fast.

Once it's proven live, it goes public free under MIT. Testers get it first and get credited in the README. Reply here or DM me.
```

Runner note: works with FasterMP no matter which runner players use (Vodka, LarpCity, etc.) — the script does not depend on the runner. Created by BlckPhantom.
