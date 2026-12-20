-- Phantom Fuel client: small fuel dial, burn reporting (fallback
-- tank only), real-tank gauge read, engine cut.
-- Created by BlckPhantom
-- Nothing secret lives here; the server owns every tank level and
-- decides what counts. This side only reports how fast the driver
-- is going and shows what the server sends back.

local state = nil        -- last state table from the server
local pending_burn = 0   -- percent burned since last report
local seconds_since_report = 0
local engine_cut = false
local panel_timer = nil
local gauge_shown = false
local gauge_surface = "hud"
local nui_shown = false
local last_nui_key = nil
-- Press-E station interaction (v1.3.0). Owner picks the mode in
-- config: "both" (default), "press_e" or "commands". The server
-- sends the mode, key, prices and station list; this side only
-- shows the prompt/menu and forwards choices. The server checks
-- driver, distance and station kind for every action.
local client_cfg = nil
local stations_list = {}
local prompt_station = nil
local prompt_nui_shown = false
local prompt_text_shown = false
local last_prompt_key = nil
local menu_open = false
local menu_station = nil
local menu_nui_shown = false
local text_menu = false
local text_options = {}
local last_menu_key = nil

----------------------------------------------------------------------
-- Phantom HUD: small smoked-glass pill top right (web page),
-- teal arc gauge that turns amber low and red critical/empty.
-- If the page can't run on this build, it falls back to the
-- text dial automatically so the gauge never just vanishes.
-- Config ui_style = "dial" forces the text dial, "compact" is
-- the same row plain on the left, "panel" the old two-row block.
----------------------------------------------------------------------

local function bar(fuel, blocks)
    local filled = math.floor(fuel / (100 / blocks) + 0.5)
    if filled < 0 then filled = 0 end
    if filled > blocks then filled = blocks end
    return string.rep("█", filled)
        .. string.rep("░", blocks - filled)
end

local function dial_color(fuel)
    if fuel <= (state.critical_percent or 5) then return "red" end
    if fuel <= (state.low_percent or 15) then return "warn" end
    return "good"
end

local function gauge_rows(fuel)
    local style = state and state.ui_style or "phantom"
    if style == "phantom" then style = "dial" end
    if style == "panel" then
        local label = "FUEL  " .. math.floor(fuel) .. "%"
        if fuel <= 0 then
            label = "FUEL  EMPTY"
        elseif state.low then
            label = label .. "  LOW"
        end
        return {
            { spans = { { 0, label } } },
            { spans = { { 0, bar(fuel, 20) } } },
        }
    end
    if style == "compact" then
        local text = "Fuel " .. bar(fuel, 10) .. " "
            .. math.floor(fuel) .. "%"
        if fuel <= 0 then
            text = "Fuel " .. bar(fuel, 10) .. " EMPTY"
        end
        return { { spans = { { 0, text } } } }
    end
    -- dial (default): label dim, bar + percent colored by level
    local color = dial_color(fuel)
    local value = math.floor(fuel) .. "%"
    if fuel <= 0 then value = "EMPTY" end
    return { { spans = {
        { 0, "Fuel", "dim" },
        { 5, bar(fuel, 10), color },
        { 16, value, color },
    } } }
end

local function nui_ready()
    if type(SendNUIMessage) ~= "function" then return false end
    if type(IsNuiReady) == "function" then
        local ok, ready = pcall(IsNuiReady)
        if not ok or not ready then return false end
    end
    return true
end

-- One web page carries gauge pill, press-E prompt and station
-- menu, stacked top right. The page rect grows with the biggest
-- thing showing; visibility is on while any of them show.
local function update_page()
    if type(SetNuiRect) == "function" then
        if menu_nui_shown then
            pcall(SetNuiRect, 0.60, 0.02, 0.38, 0.74, true)
        elseif prompt_nui_shown then
            pcall(SetNuiRect, 0.70, 0.02, 0.28, 0.24, true)
        elseif nui_shown then
            pcall(SetNuiRect, 0.845, 0.025, 0.14, 0.075, true)
        end
    end
    if type(SetNuiVisible) == "function" then
        pcall(SetNuiVisible,
            nui_shown or prompt_nui_shown or menu_nui_shown)
    end
end

local function hide_nui()
    if nui_shown then
        if type(SendNUIMessage) == "function" then
            pcall(SendNUIMessage, { action = "fuel", visible = false })
        end
        nui_shown = false
        last_nui_key = nil
        update_page()
    end
end

local function show_nui(fuel)
    local key = math.floor(fuel) .. "/" .. (state.low_percent or 15)
        .. "/" .. (state.critical_percent or 5)
    if nui_shown and key == last_nui_key then return true end
    if type(SetNuiPersistent) == "function" then
        pcall(SetNuiPersistent, true)
    end
    local ok = pcall(SendNUIMessage, {
        action = "fuel", visible = true, fuel = fuel,
        low = state.low_percent or 15,
        critical = state.critical_percent or 5,
    })
    if ok then
        nui_shown = true
        last_nui_key = key
        update_page()
        if gauge_shown then ui.hide(gauge_surface) gauge_shown = false end
    end
    return ok
end

local function show_gauge()
    if not state or not state.in_vehicle then return end
    if state.show_gauge == false then return end
    local style = state.ui_style or "phantom"
    if style == "phantom" and nui_ready()
        and show_nui(state.fuel or 0) then
        return
    end
    hide_nui()
    local surface, columns = "hud", 21
    if style == "compact" then surface, columns = "left", 22 end
    if style == "panel" then surface, columns = "left", 26 end
    if gauge_shown and gauge_surface ~= surface then
        ui.hide(gauge_surface)
        gauge_shown = false
    end
    local ok = pcall(ui.show, surface, columns,
        gauge_rows(state.fuel or 0))
    gauge_shown = ok
    if ok then gauge_surface = surface end
end

local function hide_gauge()
    hide_nui()
    if gauge_shown then
        ui.hide(gauge_surface)
        gauge_shown = false
    end
end

----------------------------------------------------------------------
-- Press-E station prompt + menu. Prompt shows for the driver in
-- range of a station that serves their vehicle, or on foot in
-- range of any station (buy a can). Passengers get no prompt:
-- refueling is driver's seat, and one prompt per car is enough.
-- If the web page can't run, prompt and menu fall back to text
-- panels and number keys, so press-E still works.
----------------------------------------------------------------------

local function cfg_get(key, fallback)
    if state and state[key] ~= nil then return state[key] end
    if client_cfg and client_cfg[key] ~= nil then
        return client_cfg[key]
    end
    return fallback
end

local function interaction_enabled()
    return cfg_get("interaction_mode", "both") ~= "commands"
end

local function interact_key()
    local k = string.lower(tostring(cfg_get("interact_key", "e")))
    if k == "" then k = "e" end
    return k
end

local function own_pos()
    if type(me) ~= "function" or type(player) ~= "function" then
        return nil
    end
    local ok, self_rec = pcall(me)
    if not ok or not self_rec or not self_rec.id then return nil end
    local ok2, rec = pcall(player, self_rec.id)
    if not ok2 or not rec or type(rec.pos) ~= "table" then
        return nil
    end
    local x = rec.pos.x or rec.pos[1]
    local y = rec.pos.y or rec.pos[2]
    if type(x) ~= "number" or type(y) ~= "number" then return nil end
    return x, y
end

local function nearest_prompt_station()
    if not interaction_enabled() then return nil end
    if state and state.in_vehicle and not state.driver then
        return nil
    end
    local x, y = own_pos()
    if not x then return nil end
    local driving = state and state.in_vehicle and state.driver
    local kind = driving and (state.kind or "car") or nil
    local best, best_d = nil, nil
    for _, st in ipairs(stations_list) do
        local serves = (not kind) or st.kind == "both"
            or st.kind == kind
        if serves then
            local range
            if st.race then
                range = cfg_get("race_station_range", 40)
            elseif kind == "boat"
                or (not kind and st.kind == "boat") then
                range = cfg_get("station_range_boat", 40)
            else
                range = cfg_get("station_range_car", 30)
            end
            local dx, dy = x - st.x, y - st.y
            local d = math.sqrt(dx * dx + dy * dy)
            if d <= range and (not best_d or d < best_d) then
                best, best_d = st, d
            end
        end
    end
    return best
end

local function menu_data()
    local st = menu_station or prompt_station or {}
    local station_name = st.name or "Fuel station"
    if st.race then station_name = station_name .. " (race fuel)" end
    return {
        action = "menu", visible = true,
        station = station_name,
        station_kind = st.kind or "both",
        station_race = st.race == true,
        fuel = state and state.in_vehicle and state.fuel or nil,
        in_vehicle = state and state.in_vehicle or false,
        driver = state and state.driver or false,
        refueling = state and state.refueling or false,
        cans = cfg_get("cans", 0),
        cans_max = cfg_get("gascan_max", 3),
        gascan_percent = cfg_get("gascan_percent", 25),
        show_prices = cfg_get("show_prices", true),
        price_per_percent = cfg_get("price_per_percent", 1),
        gascan_price = cfg_get("gascan_price", 50),
        key = string.upper(interact_key()),
    }
end

local function send_menu()
    if not menu_nui_shown then return end
    local d = menu_data()
    local key = table.concat({
        d.station, math.floor(d.fuel or -1), d.cans,
        tostring(d.refueling), tostring(d.driver),
        tostring(d.in_vehicle),
    }, "/")
    if key == last_menu_key then return end
    last_menu_key = key
    pcall(SendNUIMessage, d)
end

local function draw_text_menu()
    local d = menu_data()
    text_options = {}
    local rows = {
        { spans = { { 0, d.station } } },
        { spans = { { 0, string.rep("-", math.min(#d.station, 40)) } } },
    }
    local info = "Gas cans: " .. d.cans .. " / " .. d.cans_max
    if d.in_vehicle then
        info = "Fuel: " .. math.floor(d.fuel or 0) .. "%   " .. info
    end
    rows[#rows + 1] = { spans = { { 0, info, "dim" } } }
    local function option(action, label, enabled, why)
        text_options[#text_options + 1] =
            { action = action, enabled = enabled }
        local text = #text_options .. ". " .. label
        if not enabled and why then text = text .. " (" .. why .. ")" end
        rows[#rows + 1] = { spans = { { 0, text,
            enabled and "value" or "dim" } } }
    end
    if d.refueling then
        option("stop_refuel", "Stop refueling", true)
    else
        local why = nil
        if not d.driver then why = "driver's seat"
        elseif (d.fuel or 0) >= 100 then why = "tank full" end
        local label = "Refuel"
        if d.show_prices and d.driver and (d.fuel or 0) < 100 then
            label = label .. " (about $"
                .. math.floor((100 - (d.fuel or 0))
                    * d.price_per_percent + 0.5) .. ")"
        end
        option("refuel", label, why == nil, why)
    end
    local buy_label = "Buy gas can"
    if d.show_prices then
        buy_label = buy_label .. " ($" .. d.gascan_price .. ")"
    end
    option("buy_can", buy_label, d.cans < d.cans_max,
        d.cans >= d.cans_max and "can't carry more" or nil)
    local use_why = nil
    if not d.driver then use_why = "driver's seat"
    elseif d.cans <= 0 then use_why = "no cans"
    elseif (d.fuel or 0) >= 100 then use_why = "tank full" end
    option("use_can", "Use gas can (+" .. d.gascan_percent .. "%)",
        use_why == nil, use_why)
    option("close", "Close", true)
    rows[#rows + 1] = { spans = { { 0,
        "Number keys pick, Esc closes", "dim" } } }
    pcall(ui.show, "left", 44, rows)
end

local function hide_prompt()
    if prompt_nui_shown then
        prompt_nui_shown = false
        last_prompt_key = nil
        if type(SendNUIMessage) == "function" then
            pcall(SendNUIMessage, { action = "prompt", visible = false })
        end
        update_page()
    end
    if prompt_text_shown then
        prompt_text_shown = false
        ui.hide("left")
    end
end

local function show_prompt(st)
    local key = st.id .. "/" .. (st.race and "race" or "station")
        .. "/" .. interact_key()
    if nui_ready() then
        if prompt_text_shown then
            prompt_text_shown = false
            ui.hide("left")
        end
        if prompt_nui_shown and key == last_prompt_key then return end
        if type(SetNuiPersistent) == "function" then
            pcall(SetNuiPersistent, true)
        end
        local ok = pcall(SendNUIMessage, {
            action = "prompt", visible = true,
            station = st.name, key = string.upper(interact_key()),
        })
        if ok then
            prompt_nui_shown = true
            last_prompt_key = key
            update_page()
            return
        end
    end
    -- Text fallback prompt. Don't fight the help panel for "left".
    if prompt_nui_shown then hide_prompt() end
    if panel_timer then return end
    if prompt_text_shown and key == last_prompt_key then return end
    local ok = pcall(ui.show, "left", 44, {
        { spans = {
            { 0, "Press " .. string.upper(interact_key()), "value" },
            { 9, st.name },
        } },
    })
    if ok then
        prompt_text_shown = true
        last_prompt_key = key
    end
end

local close_menu -- forward declaration

local function open_menu(st)
    if menu_open or not st then return end
    menu_open = true
    menu_station = st
    last_menu_key = nil
    hide_prompt()
    if input and input.capture then pcall(input.capture, true) end
    if nui_ready() then
        menu_nui_shown = true
        if type(SetNuiPersistent) == "function" then
            pcall(SetNuiPersistent, true)
        end
        update_page()
        send_menu()
        if type(SetNuiFocusKeepInput) == "function" then
            pcall(SetNuiFocusKeepInput, false)
        end
        if type(SetNuiFocus) == "function" then
            pcall(SetNuiFocus, true, true)
        end
    else
        text_menu = true
        draw_text_menu()
    end
end

close_menu = function()
    if not menu_open then return end
    menu_open = false
    menu_station = nil
    last_menu_key = nil
    -- Always release claimed input and page focus, every path.
    if input and input.capture then pcall(input.capture, false) end
    if type(SetNuiFocus) == "function" then
        pcall(SetNuiFocus, false, false)
    end
    if menu_nui_shown then
        menu_nui_shown = false
        if type(SendNUIMessage) == "function" then
            pcall(SendNUIMessage, { action = "menu", visible = false })
        end
        update_page()
    end
    if text_menu then
        text_menu = false
        text_options = {}
        ui.hide("left")
    end
end

local function menu_action(action)
    if action == "close" then
        close_menu()
        return
    end
    if action ~= "refuel" and action ~= "stop_refuel"
        and action ~= "buy_can" and action ~= "use_can" then
        return
    end
    net.emit("phantomfuel:menu_action", action)
end

if type(RegisterNUICallback) == "function" then
    RegisterNUICallback("fuel_menu", function(data, cb)
        if type(data) == "table" and type(data.action) == "string" then
            menu_action(data.action)
        end
        cb({ ok = true })
    end)
end

local function update_prompt()
    local st = nearest_prompt_station()
    prompt_station = st
    if menu_open then
        if not st or not menu_station or st.id ~= menu_station.id
            or (st.race == true) ~= (menu_station.race == true) then
            close_menu()
        elseif menu_nui_shown then
            send_menu()
        elseif text_menu then
            draw_text_menu()
        end
        return
    end
    if st then
        show_prompt(st)
    else
        hide_prompt()
    end
end

set_interval(250, update_prompt)

on("tick", function()
    if not input then return end
    if menu_open then
        if text_menu then
            local ok, esc = pcall(input.pressed, "escape")
            if ok and esc then close_menu() return end
            for i, opt in ipairs(text_options) do
                local ok2, hit = pcall(input.pressed, tostring(i))
                if ok2 and hit then
                    if opt.enabled then menu_action(opt.action) end
                    return
                end
            end
        end
        return
    end
    if not prompt_station then return end
    if input.overlay_busy then
        local ok, busy = pcall(input.overlay_busy)
        if ok and busy then return end
    end
    local key = interact_key()
    if input.has_key then
        local ok, known = pcall(input.has_key, key)
        if ok and not known then key = "e" end
    end
    local ok, hit = pcall(input.pressed, key)
    if not (ok and hit) and input.pad_pressed then
        local ok2, pad = pcall(input.pad_pressed, "a")
        hit = ok2 and pad
    end
    if hit then open_menu(prompt_station) end
end)

on("nui_ready", function()
    last_nui_key = nil
    last_prompt_key = nil
    last_menu_key = nil
    show_gauge()
    if menu_open and text_menu then
        -- Page is back: swap the text menu for the Phantom menu.
        local st = menu_station
        close_menu()
        open_menu(st)
    else
        update_prompt()
    end
end)

on("resource_stopping", function()
    close_menu()
    hide_prompt()
    hide_gauge()
end)

----------------------------------------------------------------------
-- Engine cut / release (defensive: car.engine is in the repo
-- reference but not on the docs site yet, so never assume it)
----------------------------------------------------------------------

local function cut_engine()
    if engine_cut then return end
    engine_cut = true
    if car and car.engine then
        pcall(car.engine, false)
    end
end

local function release_engine()
    if not engine_cut then return end
    engine_cut = false
    if car and car.engine then
        pcall(car.engine)
    end
end

----------------------------------------------------------------------
-- Vehicle info for the server (boat check + model)
----------------------------------------------------------------------

local function send_vehicle_info()
    if not state or not state.car_id then return end
    local is_boat = false
    local model = nil
    if car and car.model then
        local ok, m = pcall(car.model)
        if ok then model = m end
    end
    -- FiveM-compat natives, if this build has them.
    if IsThisModelABoat and GetEntityModel and GetVehiclePedIsIn
        and PlayerPedId then
        local ok, result = pcall(function()
            local veh = GetVehiclePedIsIn(PlayerPedId(), false)
            if not veh or veh == 0 then return false end
            if IsThisModelABoat(GetEntityModel(veh)) then return true end
            if GetVehicleClass and GetVehicleClass(veh) == 14 then
                return true
            end
            return false
        end)
        if ok and result == true then is_boat = true end
    end
    net.emit("phantomfuel:vehicle", state.car_id, is_boat, model)
end

----------------------------------------------------------------------
-- Server state updates
----------------------------------------------------------------------

net.on("phantomfuel:state", function(new_state)
    local was_driver = state and state.driver
    local old_car = state and state.car_id
    state = new_state
    if not state or not state.in_vehicle then
        hide_gauge()
        release_engine()
        pending_burn = 0
        update_prompt()
        return
    end
    show_gauge()
    update_prompt()
    if state.driver and (not was_driver or old_car ~= state.car_id) then
        send_vehicle_info()
    end
    if state.driver and state.empty then
        cut_engine()
    elseif not state.empty then
        release_engine()
    end
end)

net.on("phantomfuel:config", function(cfg)
    client_cfg = cfg
    update_prompt()
end)

net.on("phantomfuel:stations", function(list)
    stations_list = list or {}
    update_prompt()
end)

net.on("phantomfuel:markers", function(marks)
    if map and map.marks then
        pcall(map.marks, marks)
    end
end)

-- Help / station list panels, same pattern as stafflog.
net.on("phantomfuel:panel", function(title, lines, seconds)
    local rows = {}
    rows[#rows + 1] = { spans = { { 0, title } } }
    rows[#rows + 1] = { spans = { { 0,
        string.rep("-", math.min(#title, 44)) } } }
    for _, line in ipairs(lines) do
        rows[#rows + 1] = { spans = { { 0, line } } }
        print("[phantomfuel] " .. line)
    end
    rows[#rows + 1] = { spans = { { 0,
        "(/fuelclose to hide, F9 to copy)" } } }
    local widest = #title
    for _, line in ipairs(lines) do
        if #line > widest then widest = #line end
    end
    local columns = math.max(24, math.min(72, widest + 2))
    local ok = pcall(ui.show, "left", columns, rows)
    if not ok then
        ui.notify(title .. " - see F9 console", 6000)
        return
    end
    if gauge_surface == "left" then gauge_shown = false end
    if panel_timer then clear_timer(panel_timer) end
    panel_timer = set_timeout((seconds or 25) * 1000, function()
        panel_timer = nil
        ui.hide("left")
        prompt_text_shown = false
        last_prompt_key = nil
        show_gauge()
        update_prompt()
    end)
end)

register_command("fuelclose", function()
    close_menu()
    hide_prompt()
    if panel_timer then
        clear_timer(panel_timer)
        panel_timer = nil
    end
    ui.hide("left")
    ui.hide("hud")
    gauge_shown = false
    hide_nui()
end, { help = "Hide the Phantom Fuel panel/HUD" })

----------------------------------------------------------------------
-- Burn loop: driver only, 1s ticks, report every few seconds.
-- Speed comes from the FiveM-compat native if present; without it
-- the tank still drains at the idle rate.
----------------------------------------------------------------------

local function current_speed()
    if GetEntitySpeed and PlayerPedId then
        local ok, speed = pcall(function()
            return GetEntitySpeed(PlayerPedId())
        end)
        if ok and type(speed) == "number" and speed >= 0 then
            return speed
        end
    end
    return 0
end

set_interval(1000, function()
    if not state or not state.in_vehicle or not state.driver then
        return
    end
    -- Real tank: the game drains it and car.fuel() reads the
    -- gauge (0-1, nil for no tank). Show that, cut/release the
    -- engine at empty, and never report script burn -- that
    -- would drain the tank twice. Server polls the same tank
    -- for warnings, so a nil read here (boat with no gauge)
    -- still leaves the HUD on server state.
    if state.real_tank then
        if car and car.fuel then
            local ok, share = pcall(car.fuel)
            if ok and type(share) == "number"
                and share >= 0 and share <= 1 then
                state.fuel = share * 100
                state.empty = state.fuel <= 0
                show_gauge()
                update_prompt()
            end
        end
        if (state.fuel or 0) <= 0 then cut_engine()
        else release_engine() end
        pending_burn = 0
        return
    end
    if (state.fuel or 0) <= 0 then
        cut_engine()
        return
    end
    local burn = (state.idle_burn or 0.01)
        + (current_speed() / 10) * (state.speed_burn or 0.02)
    pending_burn = pending_burn + burn
    seconds_since_report = seconds_since_report + 1
    if seconds_since_report >= (state.report_seconds or 3) then
        seconds_since_report = 0
        if pending_burn > 0 then
            net.emit("phantomfuel:burn", state.car_id, pending_burn)
            pending_burn = 0
        end
    end
end)
