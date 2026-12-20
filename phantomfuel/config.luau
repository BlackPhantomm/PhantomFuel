-- Phantom Fuel configuration. Edit, then `restart phantomfuel` in
-- the server console.
-- Created by BlckPhantom
Config = {
    -- Which tank: "auto" (default) uses FasterMP's real
    -- server-kept tank (car_fuel / car_set_fuel) when the build
    -- has it -- the game drains it, refuels fill it, every
    -- driver sees the same level. Older builds without that API
    -- fall back to this script's own tank automatically.
    -- "own" forces the script tank even on new builds.
    tank_mode = "auto",

    -- Fuel burn (fallback tank only; the real tank drains at
    -- the game's own rate). Percent of tank per second while the engine is on
    -- and the vehicle is sitting still.
    idle_burn_per_second = 0.01,

    -- Extra burn per second for every 10 m/s of speed (about
    -- 22 mph / 36 km/h). At 30 m/s the extra burn is 3x this.
    -- Default: full tank lasts roughly 25 min of mixed driving.
    speed_burn_per_10ms = 0.02,

    -- How often the driver's client reports fuel burn, seconds.
    report_seconds = 3,

    -- Anti-cheat clamp: the most burn the server accepts in one
    -- report, in percent. Reports above this are cut down to it.
    max_burn_per_report = 2,

    -- Warn the driver once when fuel drops to this percent.
    -- One short notice line, nothing bigger.
    low_fuel_percent = 15,
    low_fuel_notice = true,

    -- At or below this percent the dial turns red (between
    -- here and low_fuel_percent it shows the warn color).
    critical_fuel_percent = 5,

    -- Show the fuel HUD while in a vehicle.
    show_gauge = true,

    -- "phantom" = small smoked-glass pill top right with a
    -- teal arc gauge (default). Turns amber when low, red
    -- when critical or empty. Falls back to the text dial
    -- automatically if the web page can't run on a build.
    -- "dial" = small colored text dial, top right.
    -- "compact" = same one row, plain, on the left.
    -- "panel" = the old two-row block, if you prefer it.
    ui_style = "phantom",

    -- How players refuel and buy/use gas cans at stations.
    -- Owner's choice, one simple change:
    -- "both"      = press-E prompt/menu at stations AND the
    --               /refuel and /gascan commands (default).
    -- "press_e"   = press-E menu only. /refuel and
    --               /gascan buy|use answer with a short
    --               "press E" notice instead. /fuel,
    --               /gascan count, /fuelstations and all
    --               admin commands still work.
    -- "commands"  = commands only, no prompt or menu.
    interaction_mode = "both",

    -- Key that opens the station menu (and picks an option
    -- while it is open). Any key name FasterMP recognises,
    -- e.g. "e", "f", "g". Controller players use the accept
    -- action / A button either way.
    interact_key = "e",

    -- Refueling at a station. Fills step_percent every
    -- step_seconds until full. Set instant_refuel = true to fill
    -- all at once instead.
    instant_refuel = false,
    refuel_step_percent = 5,
    refuel_step_seconds = 1,

    -- How close (meters, flat map distance, height ignored) to a
    -- station you must be to refuel or buy a gas can. The seeded
    -- station coordinates below are community-map approximations,
    -- so these ranges are generous on purpose. Tighten them if
    -- your admins re-place stations at exact pumps.
    station_range_car = 30,
    station_range_boat = 40,

    -- Boat race fuel stations: extra boat-only stations admins
    -- place for races (start lines, checkpoints, pits), kept
    -- separate from the seeded marinas. Turn the whole set
    -- on/off here, or live in game with /racestation on|off
    -- (admin; the live choice is saved and wins over this
    -- until changed again). Other resources can flip it too:
    -- call("phantomfuel", "set_race_fuel_enabled", true).
    -- When off, race stations give no prompt, no markers and
    -- no refuel; placed stations stay saved for next race.
    race_fuel_stations = true,

    -- Show race stations as map markers while they are on.
    -- Set false for hidden pit stops players must know about;
    -- the press-E prompt and refuel still work in range.
    race_station_markers = true,

    -- How close (meters, flat) a boat must be to a race
    -- station to refuel.
    race_station_range = 40,

    -- How often each player's nearest-station map markers
    -- refresh, seconds. Only the nearest 20 show (map limit).
    marker_refresh_seconds = 10,

    -- Seed the stations below on first run so every mapped gas
    -- station and marina works out of the box. Seeding happens
    -- once, only when no stations are saved yet; admin adds and
    -- removals after that always stick. /fuelstation reset
    -- restores this list. Set false to start with no stations.
    use_default_stations = true,

    -- Display-only prices. There is no money system in FasterMP
    -- yet, so nothing is actually charged; the cost is just shown
    -- so RP servers can roleplay payment. Set show_prices = false
    -- to hide prices completely.
    show_prices = true,
    price_per_percent = 1,   -- shown cost per percent of tank
    gascan_price = 50,       -- shown cost per gas can

    -- Gas cans. Each can adds this much percent when used.
    gascan_percent = 25,
    gascan_max = 3,

    -- Optional: if your weapons resource has a gas can item and
    -- you know its exact name, set it here and buying a can will
    -- also give_weapon it, so players hold a visible can. Leave
    -- "" to keep cans as a script item only (the safe default;
    -- whether a can item exists is unconfirmed).
    gascan_weapon_name = "",

    -- Boat detection fallback: model hexes (as car.model() shows
    -- them) that count as boats, e.g. { "0x1234abcd" }. Only
    -- needed if the boat natives don't answer on your build.
    boat_models = {},

    -- Forget tanks for cars not seen in this many days, so
    -- store.json doesn't grow forever.
    prune_tank_days = 14,

    -- How long the /fuelhelp panel stays on screen.
    panel_seconds = 25,

    -- Default stations: 43 car gas stations + 24 boat
    -- stations (marinas/docks), coordinates from community
    -- maps (approximate). Boats cannot refuel anywhere in
    -- story mode; the boat stations are this script filling
    -- that gap. Edit freely; changes apply on first run or
    -- after /fuelstation reset.
    default_stations = {
        { name = "Ron Gas (Balsero)", kind = "car", x = -2058, y = 1136 },
        { name = "Globe Oil Gas (Crosstown)", kind = "car", x = -754, y = 674 },
        { name = "Vargo's Gas", kind = "car", x = -881, y = 885 },
        { name = "Arrow Gas (Decor District)", kind = "car", x = -25, y = 2228 },
        { name = "Ron Gas (Little Cuba)", kind = "car", x = -1057, y = 208 },
        { name = "Emilio's Auto Center Gas", kind = "car", x = -1100, y = 719 },
        { name = "Xero Gas (Rockridge)", kind = "car", x = -1306, y = 995 },
        { name = "Arrow Gas (Vice City Intl Airport)", kind = "car", x = -1597, y = -667 },
        { name = "Xero Gas (Salton)", kind = "car", x = -1570, y = -48 },
        { name = "Xero Gas (Southside)", kind = "car", x = -1679, y = -2190 },
        { name = "Xero Gas (La Perle)", kind = "car", x = -642, y = 1918 },
        { name = "Xero Gas (Tequesta)", kind = "car", x = -1081, y = -896 },
        { name = "Jackson's Tire Co. (Ambrosia)", kind = "car", x = -2813, y = 4484 },
        { name = "Vortex & Percy's General Store (Ambrosia)", kind = "car", x = -3267, y = 4246 },
        { name = "Xero Gas (Ambrosia)", kind = "car", x = -2669, y = 4153 },
        { name = "24/7 Gas (Emerald Springs)", kind = "car", x = -3353, y = 2802 },
        { name = "24/7 Gas (Belville)", kind = "car", x = -1827, y = 2713 },
        { name = "Alpha Gas (Belville)", kind = "car", x = -778, y = 2925 },
        { name = "Xero Gas (Belville)", kind = "car", x = -1432, y = 2497 },
        { name = "Arrow Gas (Hamlet)", kind = "car", x = -2349, y = -3483 },
        { name = "Globe Oil Gas (Hamlet)", kind = "car", x = -2810, y = -3423 },
        { name = "LTD Gas (Hamlet)", kind = "car", x = -2584, y = -3034 },
        { name = "Xero Gas (Hamlet)", kind = "car", x = -3256, y = -2954 },
        { name = "24/7 Gas (West Vice-Dale County)", kind = "car", x = -4484, y = 242 },
        { name = "Xero Gas (Buckskin Swamp)", kind = "car", x = -3636, y = 752 },
        { name = "Xero Gas (Buckskin Swamp 2)", kind = "car", x = -3555, y = 823 },
        { name = "Xero Gas (Capri)", kind = "car", x = -6536, y = -194 },
        { name = "Xero Gas (Grassrivers)", kind = "car", x = -6235, y = -757 },
        { name = "24/7 Gas (West Kalaga)", kind = "car", x = -4038, y = 7180 },
        { name = "Buck Creek Country Store", kind = "car", x = -3302, y = 8013 },
        { name = "Redshaw's Gasoline", kind = "car", x = -3137, y = 6999 },
        { name = "Arrow Gas (Port Gellhorn)", kind = "car", x = -6344, y = 3521 },
        { name = "Oyster Point Gas Stop", kind = "car", x = -6552, y = 3128 },
        { name = "Alpha Gas (Gellhorn)", kind = "car", x = -5297, y = 3571 },
        { name = "Xero Gas (Grassrivers/Mariana)", kind = "car", x = -4085, y = -2373 },
        { name = "24/7 Gas (Millport)", kind = "car", x = -1401, y = 6353 },
        { name = "LTD Gas (Ocean Beach)", kind = "car", x = 1631, y = 131 },
        { name = "Xero Gas (Waning Sands)", kind = "car", x = 156, y = 4026 },
        { name = "Emerald Springs Country Store Gas", kind = "car", x = -3995, y = 2129 },
        { name = "24/7 Gas (Key Lento)", kind = "car", x = -2017, y = -5342 },
        { name = "Ron Gas (Balsero West)", kind = "car", x = -2744, y = 917 },
        { name = "Xero Gas (Washington Beach)", kind = "car", x = 934, y = 2900 },
        { name = "Globe Oil Gas (Grayson)", kind = "car", x = -5773, y = 6627 },
        { name = "Brian's Boat Works & Marina (Key Lento)", kind = "boat", x = -2539, y = -5858 },
        { name = "Key Lento Marina", kind = "boat", x = -1895, y = -5426 },
        { name = "Key Lento Marina Club", kind = "boat", x = -2582, y = -5782 },
        { name = "Down the Hatch (Key Lento)", kind = "boat", x = -3321, y = -6640 },
        { name = "Goose Key Marina", kind = "boat", x = -6260, y = -6559 },
        { name = "Watson Bay Marina", kind = "boat", x = -5152, y = -3397 },
        { name = "Captain's Pier (Watson Bay)", kind = "boat", x = -5237, y = -3447 },
        { name = "Royal Bay Marina (Watson Bay)", kind = "boat", x = -4569, y = -3300 },
        { name = "Vice Beach Marina", kind = "boat", x = 1360, y = -108 },
        { name = "Vice Beach Marina (Penmarch)", kind = "boat", x = 960, y = 1734 },
        { name = "The Dock (Vice Beach)", kind = "boat", x = 1813, y = 1352 },
        { name = "Vice City Marina", kind = "boat", x = -132, y = 154 },
        { name = "Bayside Marina", kind = "boat", x = -196, y = 936 },
        { name = "Peacock Bay Marina", kind = "boat", x = -923, y = -2357 },
        { name = "Dalton Island Marina", kind = "boat", x = 1560, y = -1241 },
        { name = "Gloriana Key Marina", kind = "boat", x = 353, y = -1950 },
        { name = "Manatee Bay Marina", kind = "boat", x = 745, y = -1739 },
        { name = "Salty Seagull (Gloriana Key)", kind = "boat", x = 288, y = -1923 },
        { name = "Buckskin Marina", kind = "boat", x = -4185, y = 922 },
        { name = "Captain O'Malley Marina (Ambrosia)", kind = "boat", x = -2296, y = 3920 },
        { name = "Port Gellhorn Pier", kind = "boat", x = -6603, y = 3451 },
        { name = "Port Gellhorn Dry Dock", kind = "boat", x = -7751, y = 4659 },
        { name = "Flamingo Island Boat Ramp", kind = "boat", x = 1126, y = 3088 },
        { name = "Marina Store (Mariana County)", kind = "boat", x = -2635, y = -4647 },
    },
}
