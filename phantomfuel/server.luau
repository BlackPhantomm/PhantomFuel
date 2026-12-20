-- Phantom Fuel server: fuel tanks, stations and gas cans.
-- Created by BlckPhantom
--
-- Real tank first: on builds with FasterMP's server-kept tank
-- (car_fuel / car_set_fuel, PR #1000) that tank is the truth --
-- the game drains it, refuels write it, and this script reads it
-- for the HUD, warnings and engine cut. On older builds without
-- that API it falls back to its own server tank (0-100, starts
-- full), burned down by the driver's client by speed, server
-- checking the reporter really is that car's driver and clamping
-- every report. Empty tank = the client cuts the engine with
-- car.engine(false) where available, real tank or fallback.
-- Player keys are used only to persist gas cans and are never sent
-- to clients or printed.

local cfg = Config or {}

local tanks = store.get("tanks") or {}       -- car id -> {level, seen}
local cans = store.get("cans") or {}         -- player key -> count
-- Stations seed from config on first run only (no saved stations
-- key at all). Once saved, admin adds/removals always stick and
-- seeding never runs over them. /fuelstation reset re-seeds.
local stations = store.get("stations")        -- list of {id,name,kind,x,y,z}
local next_station_id = store.get("next_station_id") or 1
-- Boat race fuel stations live apart from the seeded marinas:
-- admin-placed, boat-only, whole set toggled on/off for races.
local race_stations = store.get("race_stations") or {}
local next_race_station_id = store.get("next_race_station_id") or 1
local race_enabled_override = store.get("race_fuel_enabled")

local function seed_stations()
    stations = {}
    next_station_id = 1
    for _, st in ipairs(cfg.default_stations or {}) do
        stations[#stations + 1] = {
            id = next_station_id, name = st.name,
            kind = st.kind or "both",
            x = st.x, y = st.y, z = st.z or 0,
        }
        next_station_id = next_station_id + 1
    end
    pcall(store.set, "stations", stations)
    pcall(store.set, "next_station_id", next_station_id)
end

if stations == nil then
    if cfg.use_default_stations ~= false then
        seed_stations()
    else
        stations = {}
        pcall(store.set, "stations", stations)
        pcall(store.set, "next_station_id", next_station_id)
    end
end

local seated = {}    -- player id -> {car_id, driver}
local last_car = {}  -- player id -> car id last driven
local car_kind = {}  -- car id -> "boat" or "car" (client-reported)
local low_warned = {} -- car id -> true once low warning sent
local empty_warned = {} -- car id -> true once empty notice sent
local refueling = {} -- player id -> timer
local last_burn = {} -- player id -> now() of last accepted report
local real_cars = {} -- car id -> true real tank, false fallback
local last_level = {} -- car id -> last level pushed/polled

----------------------------------------------------------------------
-- Helpers
----------------------------------------------------------------------

local function epoch()
    if os and os.time then
        local ok, t = pcall(os.time)
        if ok and type(t) == "number" and t > 1000000000 then
            return math.floor(t)
        end
    end
    return nil
end

local function clamp_level(v)
    v = tonumber(v) or 0
    if v < 0 then return 0 end
    if v > 100 then return 100 end
    return v
end

local function reply(id, text)
    if id == 0 then
        print("[phantomfuel] " .. text)
    else
        notice(id, text)
    end
end

local function panel(id, title, lines)
    if id == 0 then
        print("[phantomfuel] " .. title)
        for _, line in ipairs(lines) do print("[phantomfuel] " .. line) end
    else
        net.emit(id, "phantomfuel:panel", title, lines,
            cfg.panel_seconds or 25)
    end
end

-- Position may be {x,y,z} or {x=,y=,z=}; accept both.
local function xyz(pos)
    if type(pos) ~= "table" then return nil end
    local x = pos.x or pos[1]
    local y = pos.y or pos[2]
    local z = pos.z or pos[3] or 0
    if type(x) ~= "number" or type(y) ~= "number" then return nil end
    return x, y, z
end

-- Flat map distance: height ignored on purpose. Seeded station
-- coordinates have no z, and pumps/docks sit at varying heights.
local function dist2d(ax, ay, bx, by)
    local dx, dy = ax - bx, ay - by
    return math.sqrt(dx * dx + dy * dy)
end

local function range_for(kind)
    if kind == "boat" then
        return cfg.station_range_boat or cfg.station_range or 40
    end
    return cfg.station_range_car or cfg.station_range or 30
end

local function race_range()
    return cfg.race_station_range or range_for("boat")
end

-- Config sets the default; /racestation on|off (or the export)
-- saves a live choice that wins until changed again.
local function race_enabled()
    if race_enabled_override ~= nil then
        return race_enabled_override == true
    end
    return cfg.race_fuel_stations ~= false
end

local function station_range(st, kind)
    if st and st.race then return race_range() end
    return range_for(kind or (st and st.kind))
end

-- store.set raises if the store would exceed 4 MiB; a failed save
-- must never take the resource down.
local function save_tanks() pcall(store.set, "tanks", tanks) end
local function save_stations()
    pcall(store.set, "stations", stations)
    pcall(store.set, "next_station_id", next_station_id)
end
local function save_cans() pcall(store.set, "cans", cans) end
local function save_race_stations()
    pcall(store.set, "race_stations", race_stations)
    pcall(store.set, "next_race_station_id", next_race_station_id)
end

-- Owner's interaction choice: "both" (default), "press_e" or
-- "commands". Anything else falls back to "both".
local function interaction_mode()
    local m = string.lower(tostring(cfg.interaction_mode or "both"))
    if m == "press_e" or m == "commands" then return m end
    return "both"
end

local function interact_key()
    local k = string.lower(tostring(cfg.interact_key or "e"))
    if k == "" then k = "e" end
    return k
end

local function press_e_notice(source)
    reply(source, "Press " .. string.upper(interact_key())
        .. " at a station to refuel or buy a gas can.")
end

local function cans_for(id)
    local p = player(id)
    if not p or not p.key then return 0 end
    return cans[p.key] or 0
end

-- Everything the client needs for the prompt/menu. No player
-- keys, just this player's own can count and public config.
local function push_client_config(id)
    if id == 0 then return end
    net.emit(id, "phantomfuel:config", {
        interaction_mode = interaction_mode(),
        interact_key = interact_key(),
        show_prices = cfg.show_prices ~= false,
        price_per_percent = cfg.price_per_percent or 1,
        gascan_price = cfg.gascan_price or 50,
        gascan_percent = cfg.gascan_percent or 25,
        gascan_max = cfg.gascan_max or 3,
        station_range_car = range_for("car"),
        station_range_boat = range_for("boat"),
        race_fuel_stations = race_enabled(),
        race_station_range = race_range(),
        cans = cans_for(id),
    })
end

local function push_stations(id)
    if id == 0 then return end
    local list = {}
    for _, st in ipairs(stations) do
        list[#list + 1] = { id = st.id, name = st.name,
            kind = st.kind, x = st.x, y = st.y, z = st.z or 0 }
    end
    if race_enabled() then
        for _, st in ipairs(race_stations) do
            list[#list + 1] = { id = st.id, name = st.name,
                kind = "boat", race = true,
                x = st.x, y = st.y, z = st.z or 0 }
        end
    end
    net.emit(id, "phantomfuel:stations", list)
end

local function push_all_stations()
    for _, p in ipairs(players() or {}) do push_stations(p.id) end
end

----------------------------------------------------------------------
-- Tanks
----------------------------------------------------------------------

local function tank(car_id)
    local t = tanks[car_id]
    if not t then
        t = { level = 100, seen = epoch() or 0 }
        tanks[car_id] = t
        save_tanks()
    end
    return t
end

-- Real tank (PR #1000): car_fuel(car) -> 0-1 share or nil,
-- car_set_fuel(car, share) -> true, or false and why. Feature
-- detected, never assumed: older builds simply don't have the
-- functions and every car uses the fallback tank above.
local real_api = cfg.tank_mode ~= "own"
    and type(car_fuel) == "function"
    and type(car_set_fuel) == "function"

local function real_id(car_id)
    return tonumber(car_id) or car_id
end

local function real_read(car_id)
    if not real_api or real_cars[car_id] == false then return nil end
    local ok, share = pcall(car_fuel, real_id(car_id))
    if ok and type(share) == "number"
        and share >= 0 and share <= 1 then
        real_cars[car_id] = true
        return share * 100
    end
    return nil
end

-- Write a level to the real tank. Returns true when it landed.
-- "no such car" is not a fallback verdict (the car may exist
-- later); any other refusal marks this car fallback-only, so
-- boats/wrecks with no usable tank keep working on our tank.
local function real_write(car_id, level)
    if not real_api or real_cars[car_id] == false then
        return false
    end
    local ok, done, why = pcall(car_set_fuel, real_id(car_id),
        clamp_level(level) / 100)
    if ok and done == true then
        real_cars[car_id] = true
        return true
    end
    if ok and done == false and why ~= "no such car" then
        real_cars[car_id] = false
    end
    return false
end

-- Make sure a seated car is on the real tank when the build has
-- one. A car nobody drove and no script filled reads nil; seed
-- it from our saved level (migration from v1.4 and older) or
-- full for a brand-new car, matching the old starts-full rule.
local function ensure_real(car_id)
    if not real_api or real_cars[car_id] == false then
        return false
    end
    if real_cars[car_id] == true then return true end
    if real_read(car_id) ~= nil then return true end
    return real_write(car_id, tank(car_id).level)
end

-- The level right now: real tank when it answers, else ours.
-- Keeps the saved copy in step so a later fallback (or an older
-- build) resumes from the real level, not a stale one.
local function current_level(car_id)
    local r = real_read(car_id)
    if r ~= nil then
        local t = tank(car_id)
        if math.abs(t.level - r) > 0.05 then
            t.level = r
            t.seen = epoch() or t.seen or 0
            save_tanks()
        end
        return r
    end
    return tank(car_id).level
end

local function prune_tanks()
    local now_epoch = epoch()
    if not now_epoch then return end
    local cutoff = now_epoch - (cfg.prune_tank_days or 14) * 86400
    local changed = false
    for car_id, t in pairs(tanks) do
        if (t.seen or 0) > 0 and t.seen < cutoff then
            tanks[car_id] = nil
            changed = true
        end
    end
    if changed then save_tanks() end
end

-- Push current fuel state to everyone seated in a car.
local function push_car(car_id)
    local level = current_level(car_id)
    last_level[car_id] = level
    for id, s in pairs(seated) do
        if s.car_id == car_id then
            net.emit(id, "phantomfuel:state", {
                in_vehicle = true,
                driver = s.driver,
                car_id = car_id,
                fuel = level,
                low = level <= (cfg.low_fuel_percent or 15),
                empty = level <= 0,
                show_gauge = cfg.show_gauge ~= false,
                ui_style = cfg.ui_style or cfg.gauge_style or "phantom",
                low_percent = cfg.low_fuel_percent or 15,
                critical_percent = cfg.critical_fuel_percent or 5,
                report_seconds = cfg.report_seconds or 3,
                idle_burn = cfg.idle_burn_per_second or 0.01,
                speed_burn = cfg.speed_burn_per_10ms or 0.02,
                kind = car_kind[car_id] or "car",
                refueling = refueling[id] ~= nil,
                cans = cans_for(id),
                interaction_mode = interaction_mode(),
                interact_key = interact_key(),
                show_prices = cfg.show_prices ~= false,
                price_per_percent = cfg.price_per_percent or 1,
                gascan_price = cfg.gascan_price or 50,
                gascan_percent = cfg.gascan_percent or 25,
                gascan_max = cfg.gascan_max or 3,
                station_range_car = range_for("car"),
                station_range_boat = range_for("boat"),
                race_fuel_stations = race_enabled(),
                race_station_range = race_range(),
                real_tank = real_cars[car_id] == true,
            })
        end
    end
end

local function set_level(car_id, level)
    local t = tank(car_id)
    t.level = clamp_level(level)
    -- Refuel/gas can/admin set: write the real tank too. If the
    -- write is refused this car falls back to our tank alone.
    real_write(car_id, t.level)
    t.seen = epoch() or t.seen or 0
    if t.level > (cfg.low_fuel_percent or 15) then
        low_warned[car_id] = nil
    end
    if t.level > 0 then empty_warned[car_id] = nil end
    save_tanks()
    push_car(car_id)
    return t.level
end

----------------------------------------------------------------------
-- Seat tracking: who is in which car, driver or passenger
----------------------------------------------------------------------

local function warn_level(car_id, driver_id, level)
    if level <= (cfg.low_fuel_percent or 15) and level > 0
        and not low_warned[car_id] then
        low_warned[car_id] = true
        if driver_id and cfg.low_fuel_notice ~= false then
            reply(driver_id, "Low fuel (" .. math.floor(level) .. "%).")
        end
    end
    if level <= 0 and not empty_warned[car_id] then
        empty_warned[car_id] = true
        if driver_id then reply(driver_id, "Out of fuel.") end
    end
    if level > (cfg.low_fuel_percent or 15) then
        low_warned[car_id] = nil
    end
    if level > 0 then empty_warned[car_id] = nil end
end

local function scan_seats()
    local seen = {}
    for _, p in ipairs(players() or {}) do
        seen[p.id] = true
        local car_id, driver = nil, false
        if type(p.car) == "table" and p.car.object ~= nil then
            car_id = tostring(p.car.object)
            driver = p.car.driver == true
        end
        local old = seated[p.id]
        if car_id then
            tank(car_id)
            ensure_real(car_id)
            if driver then last_car[p.id] = car_id end
            if not old or old.car_id ~= car_id or old.driver ~= driver then
                seated[p.id] = { car_id = car_id, driver = driver }
                push_car(car_id)
            end
        elseif old then
            seated[p.id] = nil
            if refueling[p.id] then
                clear_timer(refueling[p.id])
                refueling[p.id] = nil
            end
            net.emit(p.id, "phantomfuel:state", { in_vehicle = false })
        end
    end
    for id in pairs(seated) do
        if not seen[id] then seated[id] = nil end
    end
    -- Real tank: the game drains it, so poll seated cars and
    -- push HUD/warning/engine-cut state as it moves. Fallback
    -- cars are driven by burn reports instead.
    local polled = {}
    for id, s in pairs(seated) do
        if real_cars[s.car_id] == true and not polled[s.car_id] then
            polled[s.car_id] = true
            local level = current_level(s.car_id)
            local driver_id = nil
            for pid, ps in pairs(seated) do
                if ps.car_id == s.car_id and ps.driver then
                    driver_id = pid
                end
            end
            warn_level(s.car_id, driver_id, level)
            if last_level[s.car_id] == nil
                or math.abs(level - last_level[s.car_id]) >= 0.5
                or (level <= 0) ~= ((last_level[s.car_id] or 1) <= 0)
            then
                push_car(s.car_id)
            end
        end
    end
end

set_interval(1000, scan_seats)
prune_tanks()
set_interval(3600 * 1000, prune_tanks)

on("player_joined", function(p)
    scan_seats()
end)

on("player_left", function(p)
    seated[p.id] = nil
    last_car[p.id] = nil
    if refueling[p.id] then
        clear_timer(refueling[p.id])
        refueling[p.id] = nil
    end
end)

----------------------------------------------------------------------
-- Client reports: burn + vehicle kind
----------------------------------------------------------------------

if net.on then
    -- Driver reports fuel burned since last report. Only accepted
    -- from the actual driver of that car, clamped per report.
    net.on("phantomfuel:burn", function(source, car_id, amount)
        local s = seated[source]
        if not s or not s.driver then return end
        if tostring(car_id) ~= s.car_id then return end
        -- Real tank: the game already drained it. Never subtract
        -- again; just sync HUD/warnings from the real level.
        if ensure_real(s.car_id) then
            local level = current_level(s.car_id)
            warn_level(s.car_id, source, level)
            push_car(s.car_id)
            return
        end
        -- Rate limit: one accepted report per report interval, so
        -- spamming the event can't drain a tank faster than driving.
        local tnow = now()
        local min_gap = (cfg.report_seconds or 3) * 0.5
        if last_burn[source] and tnow - last_burn[source] < min_gap then
            return
        end
        last_burn[source] = tnow
        amount = tonumber(amount) or 0
        local max_burn = cfg.max_burn_per_report or 2
        if amount < 0 then amount = 0 end
        if amount > max_burn then amount = max_burn end
        if amount == 0 then return end
        local level = set_level(s.car_id, tank(s.car_id).level - amount)
        warn_level(s.car_id, source, level)
    end)

    -- Driver tells us what they're driving (boat check + model).
    net.on("phantomfuel:vehicle", function(source, car_id, is_boat, model)
        local s = seated[source]
        if not s or not s.driver then return end
        if tostring(car_id) ~= s.car_id then return end
        if is_boat == true then
            car_kind[s.car_id] = "boat"
        elseif model and cfg.boat_models then
            local kind = "car"
            for _, hex in ipairs(cfg.boat_models) do
                if string.lower(tostring(hex))
                    == string.lower(tostring(model)) then
                    kind = "boat"
                    break
                end
            end
            car_kind[s.car_id] = kind
        else
            car_kind[s.car_id] = "car"
        end
    end)
end

----------------------------------------------------------------------
-- Stations
----------------------------------------------------------------------

local function nearest_station(id, want_kind)
    local p = player(id)
    if not p then return nil end
    local x, y = xyz(p.pos)
    if not x then return nil end
    local best, best_d = nil, nil
    for _, st in ipairs(stations) do
        if not want_kind or st.kind == "both" or st.kind == want_kind then
            local d = dist2d(x, y, st.x, st.y)
            if not best_d or d < best_d then
                best, best_d = st, d
            end
        end
    end
    if race_enabled() and (not want_kind or want_kind == "boat") then
        for _, st in ipairs(race_stations) do
            local d = dist2d(x, y, st.x, st.y)
            if not best_d or d < best_d then
                best, best_d = st, d
            end
        end
    end
    return best, best_d
end

local function push_markers(id)
    local p = player(id)
    if not p then return end
    local x, y = xyz(p.pos)
    local list = {}
    for _, st in ipairs(stations) do
        local d = x and dist2d(x, y, st.x, st.y) or 0
        local label = st.name
        if st.kind == "boat" then label = label .. " (boat fuel)" end
        -- map.marks kinds are place/next/finish/etc, not car/boat;
        -- labels cap at 32 characters.
        list[#list + 1] = { x = st.x, y = st.y, z = st.z or 0,
            label = string.sub(label, 1, 32), kind = "place", d = d }
    end
    if race_enabled() and cfg.race_station_markers ~= false then
        for _, st in ipairs(race_stations) do
            local d = x and dist2d(x, y, st.x, st.y) or 0
            list[#list + 1] = { x = st.x, y = st.y, z = st.z or 0,
                label = string.sub(st.name .. " (race fuel)", 1, 32),
                kind = "place", d = d }
        end
    end
    table.sort(list, function(a, b) return a.d < b.d end)
    while #list > 20 do table.remove(list) end -- map.marks cap
    for _, m in ipairs(list) do m.d = nil end
    net.emit(id, "phantomfuel:markers", list)
end

local function push_all_markers()
    for _, p in ipairs(players() or {}) do push_markers(p.id) end
end

-- Live on/off for the whole race set. Saved, so it survives
-- restarts; config is only the starting default. Turning off
-- mid-refuel stops that refuel on its next step check.
local function set_race_enabled(enabled)
    race_enabled_override = enabled == true
    pcall(store.set, "race_fuel_enabled", race_enabled_override)
    for _, p in ipairs(players() or {}) do
        push_client_config(p.id)
    end
    push_all_stations()
    push_all_markers()
    return race_enabled_override
end

on("player_joined", function(p)
    push_markers(p.id)
    push_client_config(p.id)
    push_stations(p.id)
end)
set_interval((cfg.marker_refresh_seconds or 10) * 1000, push_all_markers)

-- Nearest-first station lines for panels, capped so the seeded
-- 67 stations don't overflow the panel. Ids included for remove.
local function station_lines(id)
    local p = player(id)
    local x, y
    if p then x, y = xyz(p.pos) end
    local sorted = {}
    for _, st in ipairs(stations) do
        sorted[#sorted + 1] = { st = st,
            d = x and dist2d(x, y, st.x, st.y) or 0 }
    end
    table.sort(sorted, function(a, b) return a.d < b.d end)
    local lines = {}
    for i, entry in ipairs(sorted) do
        if i > 15 then break end
        local line = "#" .. entry.st.id .. " " .. entry.st.name
            .. " (" .. entry.st.kind .. ")"
        if x then
            line = line .. " - " .. math.floor(entry.d) .. "m"
        end
        lines[#lines + 1] = line
    end
    if #sorted > 15 then
        lines[#lines + 1] = "...and " .. (#sorted - 15)
            .. " more (nearest shown)"
    end
    return lines
end

register_command("fuelstation", function(source, args)
    local sub = string.lower(args[1] or "")
    if sub == "add" then
        local kind = string.lower(args[2] or "both")
        if kind ~= "car" and kind ~= "boat" and kind ~= "both" then
            reply(source, "Usage: /fuelstation add [car|boat|both] [name]")
            return
        end
        local p = player(source)
        local x, y, z
        if p then x, y, z = xyz(p.pos) end
        if not x then
            reply(source, "Could not read your position.")
            return
        end
        local name_parts = {}
        for i = 3, #args do name_parts[#name_parts + 1] = args[i] end
        local name = #name_parts > 0 and table.concat(name_parts, " ")
            or ("Fuel station " .. next_station_id)
        stations[#stations + 1] = {
            id = next_station_id, name = name, kind = kind,
            x = x, y = y, z = z,
        }
        next_station_id = next_station_id + 1
        save_stations()
        push_all_markers()
        push_all_stations()
        reply(source, "Station added: #" .. (next_station_id - 1)
            .. " " .. name .. " (" .. kind .. ").")
    elseif sub == "remove" then
        local want = tonumber(args[2])
        for i, st in ipairs(stations) do
            if st.id == want then
                table.remove(stations, i)
                save_stations()
                push_all_markers()
        push_all_stations()
                reply(source, "Station #" .. want .. " removed.")
                return
            end
        end
        reply(source, "No station with id " .. tostring(args[2]) .. ".")
    elseif sub == "reset" then
        seed_stations()
        push_all_markers()
        push_all_stations()
        reply(source, "Stations reset to defaults: " .. #stations
            .. " stations seeded from config.")
    elseif sub == "list" then
        if #stations == 0 then
            reply(source, "No fuel stations yet. Admins add them with"
                .. " /fuelstation add at a pump.")
            return
        end
        panel(source, "Fuel stations (" .. #stations
            .. " total, nearest first)", station_lines(source))
    else
        reply(source, "Usage: /fuelstation add|remove|list|reset")
    end
end, {
    help = "Manage fuel stations (admin)",
    restricted = true,
    usage = "/fuelstation add [car|boat|both] [name] | remove <id>"
        .. " | list | reset",
})

register_command("fuelstations", function(source)
    if #stations == 0 then
        reply(source, "No fuel stations set up yet on this server.")
        return
    end
    panel(source, "Fuel stations (" .. #stations
        .. " total, nearest first)", station_lines(source))
end, { help = "List fuel stations (nearest first)" })

-- Boat race fuel stations: admin-placed, boat-only, separate
-- from the seeded marinas, whole set on/off for race day.
local function race_station_lines(id)
    local p = player(id)
    local x, y
    if p then x, y = xyz(p.pos) end
    local sorted = {}
    for _, st in ipairs(race_stations) do
        sorted[#sorted + 1] = { st = st,
            d = x and dist2d(x, y, st.x, st.y) or 0 }
    end
    table.sort(sorted, function(a, b) return a.d < b.d end)
    local lines = {}
    for i, entry in ipairs(sorted) do
        if i > 15 then break end
        local line = "#" .. entry.st.id .. " " .. entry.st.name
            .. " (race, boat)"
        if x then
            line = line .. " - " .. math.floor(entry.d) .. "m"
        end
        lines[#lines + 1] = line
    end
    if #sorted > 15 then
        lines[#lines + 1] = "...and " .. (#sorted - 15)
            .. " more (nearest shown)"
    end
    return lines
end

register_command("racestation", function(source, args)
    local sub = string.lower(args[1] or "")
    if sub == "add" then
        local p = player(source)
        local x, y, z
        if p then x, y, z = xyz(p.pos) end
        if not x then
            reply(source, "Could not read your position.")
            return
        end
        local name_parts = {}
        for i = 2, #args do name_parts[#name_parts + 1] = args[i] end
        local name = #name_parts > 0 and table.concat(name_parts, " ")
            or ("Race fuel " .. next_race_station_id)
        race_stations[#race_stations + 1] = {
            id = next_race_station_id, name = name,
            kind = "boat", race = true, x = x, y = y, z = z,
        }
        next_race_station_id = next_race_station_id + 1
        save_race_stations()
        push_all_markers()
        push_all_stations()
        reply(source, "Race fuel station added: #"
            .. (next_race_station_id - 1) .. " " .. name
            .. " (boat)." .. (race_enabled() and ""
                or " Race stations are OFF right now."))
    elseif sub == "remove" then
        local want = tonumber(args[2])
        for i, st in ipairs(race_stations) do
            if st.id == want then
                table.remove(race_stations, i)
                save_race_stations()
                push_all_markers()
                push_all_stations()
                reply(source, "Race fuel station #" .. want
                    .. " removed.")
                return
            end
        end
        reply(source, "No race fuel station with id "
            .. tostring(args[2]) .. ".")
    elseif sub == "reset" then
        race_stations = {}
        next_race_station_id = 1
        save_race_stations()
        push_all_markers()
        push_all_stations()
        reply(source, "Race fuel stations cleared. Seeded marinas"
            .. " untouched.")
    elseif sub == "list" then
        if #race_stations == 0 then
            reply(source, "No race fuel stations placed yet. Stand"
                .. " at the spot: /racestation add [name]. Race"
                .. " stations are " .. (race_enabled() and "ON."
                    or "OFF."))
            return
        end
        panel(source, "Race fuel stations (" .. #race_stations
            .. " total, " .. (race_enabled() and "ON" or "OFF")
            .. ", nearest first)", race_station_lines(source))
    elseif sub == "on" or sub == "off" then
        set_race_enabled(sub == "on")
        reply(source, "Boat race fuel stations "
            .. (sub == "on" and "ON" or "OFF") .. " ("
            .. #race_stations .. " placed).")
    elseif sub == "status" then
        reply(source, "Boat race fuel stations are "
            .. (race_enabled() and "ON" or "OFF") .. ", "
            .. #race_stations .. " placed.")
    else
        reply(source, "Usage: /racestation"
            .. " add|remove|list|reset|on|off|status")
    end
end, {
    help = "Boat race fuel stations (admin)",
    restricted = true,
    usage = "/racestation add [name] | remove <id> | list"
        .. " | reset | on | off | status",
})

----------------------------------------------------------------------
-- Player commands
----------------------------------------------------------------------

register_command("fuel", function(source)
    local s = seated[source]
    if s then
        reply(source, "Fuel: " .. math.floor(current_level(s.car_id)) .. "%")
    elseif last_car[source] then
        reply(source, "Your last vehicle: "
            .. math.floor(current_level(last_car[source]))
            .. "%. Get in a vehicle to see the dial.")
    else
        reply(source, "You're not in a vehicle.")
    end
end, { help = "Show your vehicle's fuel level" })

local function price_text(percent)
    if cfg.show_prices == false then return "" end
    local cost = math.floor(percent * (cfg.price_per_percent or 1) + 0.5)
    return " (cost $" .. cost .. ")"
end

-- One refuel path for the /refuel command and the press-E menu.
-- All validation lives here, server-side, either way.
local function do_refuel(source)
    local s = seated[source]
    if not s or not s.driver then
        reply(source, "You must be in the driver's seat to refuel.")
        return
    end
    if refueling[source] then
        reply(source, "Already refueling.")
        return
    end
    local kind = car_kind[s.car_id] or "car"
    local st, d = nearest_station(source, kind)
    if not st or d > station_range(st, kind) then
        local any_st, any_d = nearest_station(source, nil)
        if any_st and any_d <= station_range(any_st) then
            reply(source, "This station doesn't serve "
                .. (kind == "boat" and "boats" or "cars") .. ".")
        else
            reply(source, "No fuel station in range. Drive to a pump"
                .. " and try again.")
        end
        return
    end
    local start_level = current_level(s.car_id)
    if start_level >= 100 then
        reply(source, "Tank is already full.")
        return
    end
    if cfg.instant_refuel then
        set_level(s.car_id, 100)
        reply(source, "Refueled to 100% at " .. st.name
            .. price_text(100 - start_level) .. ".")
        return
    end
    reply(source, "Refueling at " .. st.name .. "... stay put.")
    local added = 0
    refueling[source] = set_interval(
        (cfg.refuel_step_seconds or 1) * 1000, function()
            local cur = seated[source]
            -- Recheck against the station this refuel started
            -- at, and that race stations are still on.
            local p = player(source)
            local px, py
            if p then px, py = xyz(p.pos) end
            local dd = px and dist2d(px, py, st.x, st.y) or nil
            if not cur or not cur.driver or cur.car_id ~= s.car_id
                or (st.race and not race_enabled())
                or not dd or dd > station_range(st, kind) then
                clear_timer(refueling[source])
                refueling[source] = nil
                reply(source, "Refueling stopped at "
                    .. math.floor(current_level(s.car_id)) .. "%"
                    .. price_text(added) .. ".")
                push_car(s.car_id)
                return
            end
            local step = cfg.refuel_step_percent or 5
            local level = set_level(s.car_id,
                current_level(s.car_id) + step)
            added = added + step
            if level >= 100 then
                clear_timer(refueling[source])
                refueling[source] = nil
                reply(source, "Tank full (100%)"
                    .. price_text(100 - start_level) .. ".")
                push_car(s.car_id)
            end
            -- No per-step notices: the dial shows it climbing.
        end)
    push_car(s.car_id)
end

local function stop_refuel(source)
    if not refueling[source] then return end
    clear_timer(refueling[source])
    refueling[source] = nil
    local s = seated[source]
    if s then
        reply(source, "Refueling stopped at "
            .. math.floor(current_level(s.car_id)) .. "%.")
        push_car(s.car_id)
    end
end

register_command("refuel", function(source)
    if interaction_mode() == "press_e" then
        press_e_notice(source)
        return
    end
    do_refuel(source)
end, { help = "Refuel at a station (driver's seat)" })

-- One gas-can path for the /gascan command and the press-E menu.
local function do_buy_can(source)
    local p = player(source)
    if not p or not p.key then
        reply(source, "Could not identify your character.")
        return
    end
    local have = cans[p.key] or 0
    if have >= (cfg.gascan_max or 3) then
        reply(source, "You can't carry more gas cans.")
        return
    end
    local st, d = nearest_station(source, nil)
    if not st or d > station_range(st) then
        reply(source, "You must be at a fuel station to buy a gas can.")
        return
    end
    cans[p.key] = have + 1
    save_cans()
    if cfg.gascan_weapon_name and cfg.gascan_weapon_name ~= ""
        and give_weapon then
        pcall(give_weapon, source, cfg.gascan_weapon_name)
    end
    local cost = ""
    if cfg.show_prices ~= false then
        cost = " (cost $" .. (cfg.gascan_price or 50) .. ")"
    end
    reply(source, "Gas can bought at " .. st.name .. cost
        .. ". You have " .. (have + 1) .. ".")
    push_client_config(source)
    local s = seated[source]
    if s then push_car(s.car_id) end
end

local function do_use_can(source)
    local p = player(source)
    if not p or not p.key then
        reply(source, "Could not identify your character.")
        return
    end
    local have = cans[p.key] or 0
    local s = seated[source]
    if not s or not s.driver then
        reply(source, "Get in the driver's seat to use a gas can.")
        return
    end
    if have <= 0 then
        reply(source, "You have no gas cans. Buy one at a station"
            .. " with /gascan buy.")
        return
    end
    if current_level(s.car_id) >= 100 then
        reply(source, "Tank is already full.")
        return
    end
    cans[p.key] = have - 1
    save_cans()
    local level = set_level(s.car_id,
        current_level(s.car_id) + (cfg.gascan_percent or 25))
    reply(source, "Gas can used. Fuel: " .. math.floor(level)
        .. "%. Cans left: " .. (have - 1) .. ".")
    push_client_config(source)
end

register_command("gascan", function(source, args)
    local sub = string.lower(args[1] or "count")
    if sub == "count" then
        reply(source, "Gas cans: " .. cans_for(source) .. " / "
            .. (cfg.gascan_max or 3)
            .. ". Buy at a station with /gascan buy.")
    elseif sub == "buy" or sub == "use" then
        if interaction_mode() == "press_e" then
            press_e_notice(source)
            return
        end
        if sub == "buy" then do_buy_can(source)
        else do_use_can(source) end
    else
        reply(source, "Usage: /gascan buy|use|count")
    end
end, {
    help = "Gas cans: buy at stations, use from the driver's seat",
    usage = "/gascan buy|use|count",
})

-- Press-E menu actions. Same server handlers as the commands,
-- so validation (driver, distance, station kind) is identical.
-- In commands mode the menu never opens and these are ignored.
if net.on then
    net.on("phantomfuel:menu_action", function(source, action)
        if interaction_mode() == "commands" then return end
        if action == "refuel" then do_refuel(source)
        elseif action == "stop_refuel" then stop_refuel(source)
        elseif action == "buy_can" then do_buy_can(source)
        elseif action == "use_can" then do_use_can(source)
        end
    end)
end

register_command("fuelset", function(source, args)
    local s = seated[source]
    if not s then
        reply(source, "Get in a vehicle first.")
        return
    end
    local level = set_level(s.car_id, clamp_level(args[1]))
    reply(source, "Fuel set to " .. math.floor(level) .. "%.")
end, {
    help = "Set your vehicle's fuel percent (admin)",
    restricted = true,
    usage = "/fuelset <0-100>",
})

register_command("fuelhelp", function(source)
    local lines = { "/fuel - your vehicle's fuel level" }
    if interaction_mode() ~= "commands" then
        lines[#lines + 1] = "Press " .. string.upper(interact_key())
            .. " at a station - refuel / gas can menu"
    end
    if interaction_mode() ~= "press_e" then
        lines[#lines + 1] = "/refuel - refuel at a station (driver's seat)"
        lines[#lines + 1] = "/gascan buy - buy a gas can at a station"
        lines[#lines + 1] = "/gascan use - pour a can in (driver's seat)"
    end
    lines[#lines + 1] = "/gascan count - cans you're carrying"
    lines[#lines + 1] = "/fuelstations - list stations"
    lines[#lines + 1] =
        "/fuelstation add|remove|list|reset - stations (admin)"
    lines[#lines + 1] = "/racestation add|remove|list|reset|on|off"
        .. " - boat race fuel (admin)"
    lines[#lines + 1] = "/fuelset <0-100> - set fuel (admin)"
    lines[#lines + 1] = "/fuelclose - hide the HUD/panel"
    lines[#lines + 1] = "Created by BlckPhantom"
    panel(source, "Phantom Fuel commands", lines)
end, { help = "Phantom Fuel command list" })

----------------------------------------------------------------------
-- Exports for other resources
----------------------------------------------------------------------

provide("fuel_level", function(car_object_id)
    if car_object_id == nil then return nil end
    local r = real_read(tostring(car_object_id))
    if r ~= nil then return r end
    local t = tanks[tostring(car_object_id)]
    if not t then return nil end
    return t.level
end)

provide("set_fuel", function(car_object_id, percent)
    if car_object_id == nil then return nil end
    return set_level(tostring(car_object_id), clamp_level(percent))
end)

-- For a boat race resource: read the race stations, and turn
-- the whole set on at race start / off at race end.
provide("race_stations", function()
    local list = {}
    for _, st in ipairs(race_stations) do
        list[#list + 1] = { id = st.id, name = st.name,
            kind = "boat", race = true,
            x = st.x, y = st.y, z = st.z or 0 }
    end
    return list
end)

provide("race_fuel_enabled", function()
    return race_enabled()
end)

provide("set_race_fuel_enabled", function(enabled)
    return set_race_enabled(enabled == true)
end)

local car_stations, boat_stations = 0, 0
for _, st in ipairs(stations) do
    if st.kind == "boat" then boat_stations = boat_stations + 1
    elseif st.kind == "car" then car_stations = car_stations + 1 end
end
print("Phantom Fuel v1.5.0 ready. Created by BlckPhantom. "
    .. #stations .. " station(s) set up (" .. car_stations
    .. " car, " .. boat_stations .. " boat), "
    .. #race_stations .. " race station(s) "
    .. (race_enabled() and "on" or "off")
    .. ", interaction: " .. interaction_mode()
    .. ", tank: " .. (real_api and "real (car_fuel)"
        or "own (no car_fuel on this build)"))
