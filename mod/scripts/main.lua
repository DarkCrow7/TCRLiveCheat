-- TCRLiveCheat Phase 2 (Zero-Lag Architecture) for Total Conflict: Resistance (UE 4.27.2)
-- All JSON encoding/decoding and disk I/O runs on LoopAsync's background thread.
-- GameThread only touches cached live UObjects with direct GUID field names (< 0.2ms).
-- IMPORTANT: Zero os.execute, zero F5/F9 keybinds.

local MOD_NAME = "TCRLiveCheat"
local IPC_DIR = nil
local LOG_FILE = nil

local function init_dirs()
    local local_app = os.getenv("LOCALAPPDATA")
    if local_app and #local_app > 0 then
        local base = local_app .. "\\TotalConflictResistance\\TCRLiveCheat"
        IPC_DIR = base .. "\\ipc"
        LOG_FILE = base .. "\\live.log"
    else
        IPC_DIR = "ue4ss\\Mods\\TCRLiveCheat\\ipc"
        LOG_FILE = "ue4ss\\Mods\\TCRLiveCheat\\live.log"
    end
end

init_dirs()

local function now_iso()
    local ok, s = pcall(os.date, "%Y-%m-%dT%H:%M:%S")
    return ok and s or ""
end

local pending_logs = {}
local pending_state_table = nil
local pending_diag_text = nil

local function enqueue_log(msg)
    pending_logs[#pending_logs + 1] = string.format("[%s] [%s] %s\n", now_iso(), MOD_NAME, tostring(msg))
end

local function flush_logs()
    if #pending_logs == 0 then return end
    local chunk = table.concat(pending_logs)
    pending_logs = {}
    if LOG_FILE then
        local f = io.open(LOG_FILE, "a")
        if f then f:write(chunk); f:close() end
    end
end

local function read_file(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local data = f:read("*a")
    f:close()
    return data
end

local function write_atomic(path, content)
    local tmp = path .. ".tmp"
    local f = io.open(tmp, "w")
    if not f then return false end
    f:write(content)
    f:close()
    pcall(os.remove, path)
    local ok = os.rename(tmp, path)
    if ok then return true end
    pcall(os.remove, tmp)
    local f2 = io.open(path, "w")
    if not f2 then return false end
    f2:write(content)
    f2:close()
    return true
end

-- ============================================================
-- Exact Verified Blueprint Struct Field Constants (v86)
-- ============================================================
local F_NAME        = "Name_19_89BDE9E8452D2212B57DCC97A0709E9A"
local F_COUNT       = "Count_20_D28F74204BB64E443F98DC8F050A7F4D"
local F_FACTIONS    = "Factions_11_61A480394765F499A91A3AB4547E8CEF"
local F_FACTIONNAME = "Factionname_3_B7F091B94D2855CB91D73A9FFCEEF89A"
local F_RES_CUR     = "ResearcheCurrent_35_2339AD63412180A13FE4CDA29660A84A"
local F_RES_TIME    = "ResearcheCurrentTime_36_43E4D6A24E5962D3433A3F819005479D"
local F_RESEARCHES_COMPLETE = "ResearchesComplete_16_84DAB8E446969EB168BA89A5B7ECB7F6"

local uds_candidates_by_logical = {
    ["name"] = {
        F_NAME,
        "Name_10_097F0B4640A8A3CD873A568FECC29E2C",
        "Name_8_B4DBBAE54D967256C15036AFC7BA65B6",
        "Name_9_F7DCC38C408DCE574795FF980F046F25",
    },
    ["count"] = {
        F_COUNT,
        "Count_4_7DC049A24D0E282B16613792D8813DDE",
        "Count_6_A401E62649BC9A5477486D8197292E16",
        "Count_4_AA60CD3DC65941E8BC2D2F5ABDB50FB9",
    },
    ["factions"] = { F_FACTIONS },
    ["cityall"] = { "CityAll_6_A5F25D894B5C8C8BA6C7959BB56CD7F6" },
    ["factionname"] = { F_FACTIONNAME },
    ["capitalmapname"] = { "CapitalMapName_40_63ED3DFB4A381D635D8A6DBFAD66747C" },
    ["researchecurrent"] = { F_RES_CUR },
    ["researchecurrenttime"] = { F_RES_TIME },
    ["researchescomplete"] = { F_RESEARCHES_COMPLETE },
    ["cargoitems"] = {
        "CargoItems_37_F3EABE6F457FD8612E0EAC991784669E",
        "CargoItems_26_C6ACA1DA4DD9BD73D1DD9EA3B1415BBA",
    },
}

-- ============================================================
-- Minimal Pure-Lua JSON Encoder & Decoder (called off GameThread)
-- ============================================================
local ARR_MT = { __is_array = true }
local function make_array(t)
    t = t or {}
    return setmetatable(t, ARR_MT)
end

local function json_escape(s)
    s = tostring(s)
    s = s:gsub("\\", "\\\\")
         :gsub('"', '\\"')
         :gsub("\b", "\\b")
         :gsub("\f", "\\f")
         :gsub("\n", "\\n")
         :gsub("\r", "\\r")
         :gsub("\t", "\\t")
    s = s:gsub("[%z\1-\31]", function(c)
        return string.format("\\u%04x", string.byte(c))
    end)
    return '"' .. s .. '"'
end

local function json_encode(v)
    local tv = type(v)
    if v == nil then return "null"
    elseif tv == "boolean" then return v and "true" or "false"
    elseif tv == "number" then
        if v ~= v or v == math.huge or v == -math.huge then return "0" end
        if math.floor(v) == v and math.abs(v) < 9e15 then return string.format("%.0f", v) end
        return string.format("%.2f", v)
    elseif tv == "string" then return json_escape(v)
    elseif tv == "table" then
        local is_arr = (getmetatable(v) == ARR_MT)
        if not is_arr and next(v) ~= nil then
            local n = #v
            if n > 0 then
                is_arr = true
                for k in pairs(v) do
                    if type(k) ~= "number" or k < 1 or k > n or math.floor(k) ~= k then
                        is_arr = false; break
                    end
                end
            end
        end
        local parts = {}
        if is_arr then
            for i = 1, #v do parts[i] = json_encode(v[i]) end
            return "[" .. table.concat(parts, ",") .. "]"
        else
            for k, val in pairs(v) do
                if type(k) == "string" then
                    parts[#parts + 1] = json_escape(k) .. ":" .. json_encode(val)
                end
            end
            return "{" .. table.concat(parts, ",") .. "}"
        end
    end
    return json_escape(tostring(v))
end

local function json_decode(str)
    if type(str) ~= "string" then return nil end
    local pos, len = 1, #str
    local function skip_ws()
        while pos <= len do
            local c = str:byte(pos)
            if c == 32 or c == 9 or c == 10 or c == 13 then pos = pos + 1 else break end
        end
    end
    local parse_value
    local function parse_string()
        pos = pos + 1
        local out = {}
        while pos <= len do
            local c = str:sub(pos, pos)
            if c == '"' then pos = pos + 1; return table.concat(out)
            elseif c == "\\" then
                pos = pos + 1
                local esc = str:sub(pos, pos)
                if esc == '"' then out[#out + 1] = '"'
                elseif esc == "\\" then out[#out + 1] = "\\"
                elseif esc == "/" then out[#out + 1] = "/"
                elseif esc == "b" then out[#out + 1] = "\b"
                elseif esc == "f" then out[#out + 1] = "\f"
                elseif esc == "n" then out[#out + 1] = "\n"
                elseif esc == "r" then out[#out + 1] = "\r"
                elseif esc == "t" then out[#out + 1] = "\t"
                elseif esc == "u" then
                    local code = tonumber(str:sub(pos + 1, pos + 4), 16)
                    if code and code >= 32 and code < 127 then out[#out + 1] = string.char(code) end
                    pos = pos + 4
                else out[#out + 1] = esc end
                pos = pos + 1
            else out[#out + 1] = c; pos = pos + 1 end
        end
        return nil
    end
    local function parse_number()
        local s = pos
        while pos <= len and str:sub(pos, pos):match("[%d%.eE%+%-]") do pos = pos + 1 end
        return tonumber(str:sub(s, pos - 1))
    end
    local function parse_array()
        pos = pos + 1; local arr = {}; skip_ws()
        if str:sub(pos, pos) == "]" then pos = pos + 1; return arr end
        while pos <= len do
            arr[#arr + 1] = parse_value(); skip_ws()
            local c = str:sub(pos, pos)
            if c == "]" then pos = pos + 1; return arr end
            if c ~= "," then return nil end
            pos = pos + 1
        end
        return nil
    end
    local function parse_object()
        pos = pos + 1; local obj = {}; skip_ws()
        if str:sub(pos, pos) == "}" then pos = pos + 1; return obj end
        while pos <= len do
            skip_ws()
            if str:sub(pos, pos) ~= '"' then return nil end
            local k = parse_string(); if not k then return nil end
            skip_ws()
            if str:sub(pos, pos) ~= ":" then return nil end
            pos = pos + 1
            obj[k] = parse_value(); skip_ws()
            local c = str:sub(pos, pos)
            if c == "}" then pos = pos + 1; return obj end
            if c ~= "," then return nil end
            pos = pos + 1
        end
        return nil
    end
    parse_value = function()
        skip_ws()
        if pos > len then return nil end
        local c = str:sub(pos, pos)
        if c == '"' then return parse_string()
        elseif c == "{" then return parse_object()
        elseif c == "[" then return parse_array()
        elseif c == "t" and str:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
        elseif c == "f" and str:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
        elseif c == "n" and str:sub(pos, pos + 3) == "null" then pos = pos + 4; return nil
        else return parse_number() end
    end
    local ok, res = pcall(parse_value)
    if ok then return res end
    return nil
end

-- ============================================================
-- Fast Safe UE4 Reflection Helpers
-- ============================================================
local function is_valid(obj)
    if obj == nil then return false end
    local ok, v = pcall(function() return obj:IsValid() end)
    return ok and v == true
end

local function safe_name(obj)
    if obj == nil then return "" end
    local ok, s = pcall(function() return obj:GetFName():ToString() end)
    if ok and s then return s end
    return ""
end

local function safe_fullname(obj)
    if obj == nil then return "" end
    local ok, s = pcall(function() return obj:GetFullName() end)
    return ok and s or ""
end

local function is_cdo(obj)
    local fn = safe_fullname(obj)
    return fn == "" or string.find(fn, "Default__", 1, true) ~= nil
        or string.find(fn, "REINST_", 1, true) ~= nil
        or string.find(fn, "SKEL_", 1, true) ~= nil
end

local function to_str(val)
    if val == nil then return "" end
    local tv = type(val)
    if tv == "string" then return val end
    if tv == "number" or tv == "boolean" then return tostring(val) end
    local ok, s = pcall(function() return val:ToString() end)
    if ok and type(s) == "string" then return s end
    return ""
end

local function to_num(val, fallback)
    if type(val) == "number" then return val end
    local ok, n = pcall(tonumber, val)
    if ok and type(n) == "number" then return n end
    return fallback
end

local function make_fname(s)
    if FName then
        local ok, fn = pcall(function() return FName(s) end)
        if ok and fn ~= nil then return fn end
    end
    return s
end

local function get_uprop(obj, name)
    if obj == nil then return nil end
    local ok, val = pcall(function() return obj[name] end)
    if ok then return val end
    return nil
end

local function set_uprop(obj, name, val)
    if obj == nil then return false end
    local ok = pcall(function() obj[name] = val end)
    return ok
end

-- Fast GUID-first struct getter/setter
local function get_sfield(s, logical)
    if s == nil then return nil end
    local cands = uds_candidates_by_logical[string.lower(logical)]
    if cands then
        for i = 1, #cands do
            local raw = cands[i]
            local ok, val = pcall(function() return s[raw] end)
            if ok and val ~= nil then return val end
        end
    end
    local ok, direct = pcall(function() return s[logical] end)
    if ok then return direct end
    return nil
end

local function set_sfield(s, logical, val)
    if s == nil then return false end
    local cands = uds_candidates_by_logical[string.lower(logical)]
    if cands then
        for i = 1, #cands do
            local raw = cands[i]
            local ok_probe, cur = pcall(function() return s[raw] end)
            if ok_probe and cur ~= nil then
                local okw = pcall(function() s[raw] = val end)
                if okw then return true end
            end
        end
    end
    local ok_d, dv = pcall(function() return s[logical] end)
    if ok_d and dv ~= nil then
        return pcall(function() s[logical] = val end)
    end
    return false
end

local function get_array_len(arr)
    if arr == nil then return 0 end
    local ok, n = pcall(function() return arr:GetArrayNum() end)
    if ok and type(n) == "number" then return n end
    local ok2, n2 = pcall(function() return #arr end)
    if ok2 and type(n2) == "number" then return n2 end
    return 0
end

local function array_foreach(arr, fn)
    if arr == nil then return false end
    return pcall(function()
        arr:ForEach(function(index, elem)
            return fn(index, elem)
        end)
    end)
end

local function elem_get(elem)
    if elem == nil then return nil end
    local ok, v = pcall(function() return elem:get() end)
    if ok then return v end
    return elem
end

local function elem_set(elem, val)
    if elem == nil then return false end
    return pcall(function() elem:set(val) end)
end

local function array_get(arr, idx)
    local ok, v = pcall(function() return arr[idx] end)
    if ok then return v end
    return nil
end

local function array_set_float(arr, idx, elem, val)
    local ok1 = elem_set(elem, val)
    local after1 = to_num(elem_get(elem), nil)
    if ok1 and after1 ~= nil and math.abs(after1 - val) < 0.05 then
        return true
    end
    local ok2 = pcall(function() arr[idx] = val end)
    local after2 = to_num(array_get(arr, idx), nil)
    if ok2 and after2 ~= nil and math.abs(after2 - val) < 0.05 then
        return true
    end
    return false
end

-- Fast single-pcall helpers for TCR_StructureNameAndCount rows
local function read_nc_row(row)
    local ok_n, n = pcall(function() return row[F_NAME] end)
    if not ok_n or n == nil then
        n = get_sfield(row, "name")
    end
    local ok_c, c = pcall(function() return row[F_COUNT] end)
    if not ok_c or c == nil then
        c = get_sfield(row, "count")
    end
    return to_str(n), to_num(c, 0)
end

local function write_nc_count(row, new_val)
    local ok_p, cur = pcall(function() return row[F_COUNT] end)
    if ok_p and cur ~= nil then
        local ok_w = pcall(function() row[F_COUNT] = new_val end)
        if ok_w then return true end
    end
    return set_sfield(row, "count", new_val)
end

local function write_nc_name(row, fname_val)
    local ok_p, cur = pcall(function() return row[F_NAME] end)
    if ok_p and cur ~= nil then
        local ok_w = pcall(function() row[F_NAME] = fname_val end)
        if ok_w then return true end
    end
    return set_sfield(row, "name", fname_val)
end

-- ============================================================
-- Persistent Runtime State & Cached Context
-- ============================================================
local toggles = {
    researchMode = "off",
    constructMode = "off",
    prodMode = "off",
    maxEfficiency = false,
    instantLaws = false,
    minPolitic = false,
    minStability = false,
    minAuthority = false,
    minCash = false,
    noFogOfWar = false,
    godPlayerDamage = false,
    noRecoil = false,
    boostSquadDamage = false,
    weakEnemies = false,
    unlockResearchYear = false,
    unlockWarLaws = false,
    fastReplenish = false,
}

local ui_state = { visible = false, tab = "repeatables", ts = 0 }
local prev_timers = {}
local completed_law_guard = {}
local baselines = {
    fogOfWar = nil,
    settingsDamageEnemy = nil,
    settingsDamagePlayer = nil,
    prodEffGlobal = nil,
    researchWidgetsUnlocked = false,
    lawWidgetsUnlocked = false,
}
local research_widget_baselines = {}
local law_widget_baselines = {}
local battalion_baselines = {}
local last_widget_unlock_sync = 0
local last_law_unlock_sync = 0
local last_garrison_replenish = 0
local last_cash_check = 0
local prev_ui_alive = false
local console_visible = false
local last_toggles_raw = ""
local last_ui_raw = ""
local last_cmd_id = ""
local last_cmd_msg = "Connected to UE4SS live engine."
local cached_catalog = nil
local last_city_cargo = {}   -- mapName -> { itemId = count (>0) }
local diagnostics_written = false
local diag_context_world = ""
local last_state_write = 0
local last_cargo_read = 0
local last_timer_tick = 0
local last_discover_try = 0
local last_city_refresh = 0
local tick_busy = false
local have_sent_first_cargo = false

local CORE_SUPPLIES = {
    "Food_Bread", "Food_Canned", "Resource_Fuel", "Resource_Oil",
    "Resource_Wood", "Resource_Stone", "Resource_Iron", "FirstAidKit_I"
}

local ALL_RESOURCES = {
    "Resource_Dollars", "Reservists", "Food_Bread", "Food_Canned", "Food_Fish",
    "Resource_Fuel", "Resource_Oil", "Resource_Wheat", "Resource_Meat",
    "Resource_Alcohol", "Resource_Cotton", "Resource_Cloth", "Resource_Wood",
    "Resource_Stone", "Resource_IronOre", "Resource_Iron", "Resource_AluminumOre",
    "Resource_Aluminum", "Resource_CopperOre", "Resource_Copper", "Resource_GoldOre",
    "Resource_Gold", "FirstAidKit_I"
}

local LEGACY_ITEMS = {
    tabacco = true, resource_tabacco = true, resource_woodboards = true, resource_coal = true
}

local FACTION_BLOC = {
    sambro = "west", malaga = "west", ["bud-rodach"] = "west", benevento = "west",
    holstebro = "west", tunderey = "west", arvik = "west",
    golubichi = "east", nozay = "east", baykadam = "east",
    belomorye = "east", rekvik = "east", bearish = "east",
    whalen = "islands", westanjou = "islands", eastanjou = "islands",
    velyland = "islands", akutan = "islands",
}

local BEST_WEST = {
    -- Top tanks, IFVs, artillery, air, helis, UCAV, navy (+500)
    { id = "ABRAMSX", qty = 500 }, { id = "BlackPanther", qty = 500 },
    { id = "Leopard_II", qty = 500 }, { id = "M10_BOOKER", qty = 500 },
    { id = "CV90120-T", qty = 500 }, { id = "STRF90", qty = 500 },
    { id = "STRYKER105", qty = 500 }, { id = "m2a2", qty = 500 },
    { id = "M142_HIMARS", qty = 500 }, { id = "M270", qty = 500 },
    { id = "m109", qty = 500 }, { id = "M113_Vulkan", qty = 500 },
    { id = "stryker", qty = 500 }, { id = "MRAP", qty = 500 },
    { id = "HUMVEE", qty = 500 }, { id = "m923", qty = 500 },
    { id = "West_Air_F15E", qty = 500 }, { id = "West_Air_F18C", qty = 500 },
    { id = "West_Air_TYPHOON", qty = 500 }, { id = "West_Air_A10", qty = 500 },
    { id = "West_Air_B2", qty = 500 }, { id = "West_Air_C130J", qty = 500 },
    { id = "West_Air_KC135", qty = 500 }, { id = "West_Hel_AH64D", qty = 500 },
    { id = "West_Hel_UH60A", qty = 500 }, { id = "West_UCAV_MQ9", qty = 500 },
    { id = "West_Ship_CVN76", qty = 500 }, { id = "West_Ship_DDG102", qty = 500 },
    { id = "West_LCAC_LCAC1", qty = 500 }, { id = "LCM-12", qty = 500 },
    -- Top uniform, weapons, optics, silencers (+10,000)
    { id = "Uniform_West_V", qty = 10000 }, { id = "Weapon_HK433", qty = 10000 },
    { id = "Weapon_SCAR", qty = 10000 }, { id = "Weapon_M416", qty = 10000 },
    { id = "Weapon_M249", qty = 10000 }, { id = "Weapon_MK14", qty = 10000 },
    { id = "Weapon_L96", qty = 10000 }, { id = "Weapon_RPG7_Mod", qty = 10000 },
    { id = "Weapon_GLOCK18C", qty = 10000 }, { id = "Scope_HoloSight", qty = 10000 },
    { id = "Scope_25x56_x", qty = 10000 }, { id = "Scope_Magnifier", qty = 10000 },
    { id = "Scope_Red_Dot", qty = 10000 }, { id = "DTK_MK18_Silencer", qty = 10000 },
    { id = "DTK_Susspessor5", qty = 10000 },
    -- Matching ammo, shells, combat supplies (+100,000)
    { id = "Ammo_120mm", qty = 100000 }, { id = "Ammo_105mm", qty = 100000 },
    { id = "Ammo_155mm", qty = 100000 }, { id = "Ammo_227mm_MLRS", qty = 100000 },
    { id = "Ammo_40mm", qty = 100000 }, { id = "Ammo_30mm_NATO", qty = 100000 },
    { id = "Ammo_25mm_NATO", qty = 100000 }, { id = "Ammo_20mm_NATO", qty = 100000 },
    { id = "Ammo_127x99", qty = 100000 }, { id = "Ammo_TOW", qty = 100000 },
    { id = "Shell_Heavy", qty = 100000 }, { id = "Shell_Heavy_MLRS", qty = 100000 },
    { id = "Shell_Medium", qty = 100000 }, { id = "Shell_Light", qty = 100000 },
    { id = "Shell_MLRS", qty = 100000 }, { id = "Ammo_556x45", qty = 100000 },
    { id = "Ammo_762x51", qty = 100000 }, { id = "Ammo_9x19", qty = 100000 },
    { id = "Ammo_RPG_TANDEM", qty = 100000 }, { id = "Ammo_PanzerFaust", qty = 100000 },
    { id = "Ammo_Rifle", qty = 100000 }, { id = "Ammo_Heavy", qty = 100000 },
    { id = "Ammo_Intermediate", qty = 100000 }, { id = "Ammo_Pistol", qty = 100000 },
    { id = "Food_Bread", qty = 100000 }, { id = "Food_Canned", qty = 100000 },
    { id = "Resource_Fuel", qty = 100000 }, { id = "FirstAidKit_I", qty = 100000 },
    { id = "AT_Mine", qty = 100000 },
}

local BEST_EAST = {
    -- Top tanks, IFVs, artillery, air, helis, UCAV, navy (+500)
    { id = "ARMATA", qty = 500 }, { id = "T90", qty = 500 },
    { id = "T84", qty = 500 }, { id = "TERMINATOR", qty = 500 },
    { id = "2S38_Derivation", qty = 500 }, { id = "bmp3", qty = 500 },
    { id = "btr82", qty = 500 }, { id = "SHILKA", qty = 500 },
    { id = "SMERCH", qty = 500 }, { id = "TOS_1A", qty = 500 },
    { id = "AKATSIA", qty = 500 }, { id = "2S23", qty = 500 },
    { id = "TYPHOON_VDV", qty = 500 }, { id = "Tiger", qty = 500 },
    { id = "Kamaz", qty = 500 }, { id = "East_Air_SU30", qty = 500 },
    { id = "East_Air_SU33", qty = 500 }, { id = "East_Air_SU25", qty = 500 },
    { id = "East_Air_SU24", qty = 500 }, { id = "East_Air_IL76", qty = 500 },
    { id = "East_Air_IL78", qty = 500 }, { id = "East_Hel_KA52", qty = 500 },
    { id = "East_Hel_MI8T", qty = 500 }, { id = "East_UCAV_ORION", qty = 500 },
    { id = "East_Ship_SOVREMENNY", qty = 500 }, { id = "East_LCAC_ZUBR", qty = 500 },
    { id = "LCM-12", qty = 500 },
    -- Top uniform, weapons, optics, silencers (+10,000)
    { id = "Uniform_East_V", qty = 10000 }, { id = "Weapon_AK12", qty = 10000 },
    { id = "Weapon_AK12B", qty = 10000 }, { id = "Weapon_AEK_971", qty = 10000 },
    { id = "Weapon_PECHENEG", qty = 10000 }, { id = "Weapon_VAL", qty = 10000 },
    { id = "Weapon_SVD", qty = 10000 }, { id = "Weapon_RPG7_Mod", qty = 10000 },
    { id = "Weapon_APS", qty = 10000 }, { id = "Scope_PGO7", qty = 10000 },
    { id = "Scope_PKS_07", qty = 10000 }, { id = "Scope_25x56_x", qty = 10000 },
    { id = "Scope_Red_Dot", qty = 10000 }, { id = "DTK_SuspessorA", qty = 10000 },
    { id = "DTK_Vektor_Sil", qty = 10000 },
    -- Matching ammo, shells, combat supplies (+100,000)
    { id = "Ammo_125mm", qty = 100000 }, { id = "Ammo_152mm", qty = 100000 },
    { id = "Ammo_120mm_MORTAR", qty = 100000 }, { id = "Ammo_122mm", qty = 100000 },
    { id = "Ammo_300mm_MLRS", qty = 100000 }, { id = "Ammo_220mm_MLRS", qty = 100000 },
    { id = "Ammo_122mm_MLRS", qty = 100000 }, { id = "Ammo_57mm", qty = 100000 },
    { id = "Ammo_30mm_USSR", qty = 100000 }, { id = "Ammo_23mm", qty = 100000 },
    { id = "Ammo_145x114", qty = 100000 }, { id = "Ammo_127x104", qty = 100000 },
    { id = "Shell_Heavy", qty = 100000 }, { id = "Shell_Heavy_MLRS", qty = 100000 },
    { id = "Shell_Medium", qty = 100000 }, { id = "Shell_Light", qty = 100000 },
    { id = "Shell_MLRS", qty = 100000 }, { id = "Ammo_545x39", qty = 100000 },
    { id = "Ammo_762x39", qty = 100000 }, { id = "Ammo_762x54", qty = 100000 },
    { id = "Ammo_9x39", qty = 100000 }, { id = "Ammo_9x18", qty = 100000 },
    { id = "Ammo_RPG_TANDEM", qty = 100000 }, { id = "Ammo_RPG", qty = 100000 },
    { id = "Ammo_Rifle", qty = 100000 }, { id = "Ammo_Heavy", qty = 100000 },
    { id = "Ammo_Intermediate", qty = 100000 }, { id = "Ammo_Pistol", qty = 100000 },
    { id = "Food_Bread", qty = 100000 }, { id = "Food_Canned", qty = 100000 },
    { id = "Resource_Fuel", qty = 100000 }, { id = "FirstAidKit_I", qty = 100000 },
    { id = "AT_Mine", qty = 100000 },
}

local cached_ctx = {
    gi = nil,
    pc = nil,
    gs = nil,
    ps = nil,
    hud = nil,
    world_name = "",
    in_global_map = false,
    player_side = 0,
    player_faction = "",
    cities = {},
    world_struct = nil,
    player_faction_struct = nil,
    player_faction_structs = {},
}

-- ============================================================
-- Cached Live Context Discovery (zero per-tick FindFirstOf spam)
-- ============================================================
local function find_live_first(cls_name)
    local ok, obj = pcall(FindFirstOf, cls_name)
    if ok and obj and is_valid(obj) and not is_cdo(obj) then
        return obj
    end
    local ok2, list = pcall(FindAllOf, cls_name)
    if ok2 and list then
        for _, item in ipairs(list) do
            if is_valid(item) and not is_cdo(item) then
                return item
            end
        end
    end
    return nil
end

local function refresh_cities_and_faction(ctx)
    local seen = {}
    local cities = {}
    local pc_cities = get_uprop(ctx.pc, "PlayerCities")
    if pc_cities then
        array_foreach(pc_cities, function(_, elem)
            local c = elem_get(elem)
            if c and is_valid(c) and not is_cdo(c) then
                local fn = safe_fullname(c)
                if not seen[fn] then
                    seen[fn] = true
                    cities[#cities + 1] = {
                        actor = c,
                        mapName = to_str(get_uprop(c, "MapName")),
                        displayName = to_str(get_uprop(c, "Display City Name")),
                        isCapital = (get_uprop(c, "isCapital") == true),
                    }
                end
            end
        end)
    end
    if #cities == 0 then
        local ok, all_cities = pcall(FindAllOf, "TCR_City_C")
        if ok and all_cities then
            for _, c in ipairs(all_cities) do
                if is_valid(c) and not is_cdo(c) then
                    local is_p = get_uprop(c, "isPlayerCity")
                    local c_side = to_num(get_uprop(c, "StateSide"), -1)
                    if is_p == true or (ctx.player_side > 0 and c_side == ctx.player_side) then
                        local fn = safe_fullname(c)
                        if not seen[fn] then
                            seen[fn] = true
                            cities[#cities + 1] = {
                                actor = c,
                                mapName = to_str(get_uprop(c, "MapName")),
                                displayName = to_str(get_uprop(c, "Display City Name")),
                                isCapital = (get_uprop(c, "isCapital") == true),
                            }
                        end
                    end
                end
            end
        end
    end
    for _, ci in ipairs(cities) do
        if ci.mapName == "" then ci.mapName = safe_name(ci.actor) end
        if ci.displayName == "" then
            local cn = to_str(get_uprop(ci.actor, "CityName"))
            ci.displayName = (cn ~= "" and cn or ci.mapName)
        end
    end
    ctx.cities = cities

    if ctx.player_faction == "" and #cities > 0 then
        local cf = to_str(get_uprop(cities[1].actor, "Faction"))
        if cf ~= "" and cf ~= "None" then ctx.player_faction = cf end
    end

    local ws_pc = ctx.pc and get_uprop(ctx.pc, "TCR Structure Global Map World") or nil
    local ws_gi = ctx.gi and get_uprop(ctx.gi, "SavedGlobalWorld") or nil
    ctx.world_struct = ws_pc or ws_gi
    ctx.player_faction_struct = nil
    ctx.player_faction_structs = {}

    local want_fac = string.lower(ctx.player_faction)

    local function collect_matching_factions(arr, source_tag)
        if not arr or want_fac == "" then return end
        array_foreach(arr, function(_, elem)
            local fs = elem_get(elem)
            if fs ~= nil and type(fs) ~= "string" and type(fs) ~= "number" and type(fs) ~= "boolean" then
                local ok_fn, fnv = pcall(function() return fs[F_FACTIONNAME] end)
                local fn = string.lower(to_str(ok_fn and fnv or get_sfield(fs, "factionname")))
                if fn == want_fac then
                    ctx.player_faction_structs[#ctx.player_faction_structs + 1] = { ref = fs, tag = source_tag }
                end
            end
        end)
    end

    if ctx.gi then
        local alive = get_uprop(ctx.gi, "AliveFactions")
        if alive then collect_matching_factions(alive, "GI.AliveFactions") end
    end
    if ws_gi ~= nil then
        local ok_f, fv = pcall(function() return ws_gi[F_FACTIONS] end)
        local facs = (ok_f and fv ~= nil) and fv or get_sfield(ws_gi, "factions")
        collect_matching_factions(facs, "GI.SavedGlobalWorld.Factions")
    end
    if ws_pc ~= nil then
        local ok_f, fv = pcall(function() return ws_pc[F_FACTIONS] end)
        local facs = (ok_f and fv ~= nil) and fv or get_sfield(ws_pc, "factions")
        collect_matching_factions(facs, "PC.GlobalMapWorld.Factions")
    end

    if #ctx.player_faction_structs > 0 then
        ctx.player_faction_struct = ctx.player_faction_structs[1].ref
    end
end

local function read_active_research(ctx)
    local list = ctx.player_faction_structs or {}
    for i = 1, #list do
        local fs = list[i].ref
        local topic = to_str(get_sfield(fs, "researchecurrent"))
        local hrs = to_num(get_sfield(fs, "researchecurrenttime"), 0)
        if topic ~= "" and topic ~= "None" and hrs > 0 then
            return topic, hrs
        end
    end
    if ctx.player_faction_struct then
        local topic = to_str(get_sfield(ctx.player_faction_struct, "researchecurrent"))
        local hrs = to_num(get_sfield(ctx.player_faction_struct, "researchecurrenttime"), 0)
        return topic, hrs
    end
    return "", 0
end

local function write_active_research_time(ctx, new_hrs)
    local wrote = false
    local list = ctx.player_faction_structs or {}
    for i = 1, #list do
        local fs = list[i].ref
        if set_sfield(fs, "researchecurrenttime", new_hrs) then
            local check = to_num(get_sfield(fs, "researchecurrenttime"), nil)
            if check ~= nil and math.abs(check - new_hrs) < 0.05 then
                wrote = true
            end
        end
    end
    return wrote
end

local function ensure_context(now)
    local ctx = cached_ctx
    local core_ok = is_valid(ctx.gi) and is_valid(ctx.pc) and is_valid(ctx.ps)
    if core_ok then
        -- Fast path: zero FindFirstOf calls
        if not is_valid(ctx.hud) then ctx.hud = find_live_first("TCR_GlobalMapHUD_C") end
        if #ctx.cities == 0 or (now - last_city_refresh) >= 30 then
            last_city_refresh = now
            refresh_cities_and_faction(ctx)
        end
        return ctx
    end

    -- Rate-limit full object discovery when outside GlobalMap (e.g. MainMenu)
    if (now - last_discover_try) < 2 and ctx.gi ~= nil then
        return ctx
    end
    last_discover_try = now

    ctx.gi = find_live_first("BP_PMM_GameInstance_C")
    ctx.pc = find_live_first("OW_PlayerController_C")
    ctx.gs = find_live_first("OW_GameState_C")
    ctx.ps = find_live_first("OW_PlayerState_C")
    ctx.hud = find_live_first("TCR_GlobalMapHUD_C")
    local w = find_live_first("World")
    ctx.world_name = w and safe_fullname(w) or ""
    ctx.in_global_map = (ctx.pc ~= nil and ctx.ps ~= nil)
    ctx.player_side = 0
    ctx.player_faction = ""
    ctx.cities = {}
    ctx.player_faction_struct = nil
    ctx.player_faction_structs = {}
    ctx.world_struct = nil

    if ctx.pc then
        local side = to_num(get_uprop(ctx.pc, "PlayerSide"), 0)
        if side and side > 0 then ctx.player_side = side end
        local fac = to_str(get_uprop(ctx.pc, "PlayerFaction"))
        if fac ~= "" and fac ~= "None" then ctx.player_faction = fac end
    end
    if ctx.player_side == 0 and ctx.gi then
        local side = to_num(get_uprop(ctx.gi, "InitPlayerSide"), 0)
        if side and side > 0 then ctx.player_side = side end
    end

    if ctx.in_global_map then
        last_city_refresh = now
        refresh_cities_and_faction(ctx)
        have_sent_first_cargo = false
    end

    return ctx
end

local function has_any_active_toggle()
    return toggles.researchMode ~= "off"
        or toggles.constructMode ~= "off"
        or toggles.prodMode ~= "off"
        or toggles.maxEfficiency
        or toggles.instantLaws
        or toggles.minPolitic
        or toggles.minStability
        or toggles.minAuthority
        or toggles.minCash
        or toggles.noFogOfWar
        or toggles.godPlayerDamage
        or toggles.boostSquadDamage
        or toggles.weakEnemies
        or toggles.unlockResearchYear
        or toggles.unlockWarLaws
        or toggles.fastReplenish
        or baselines.fogOfWar ~= nil
        or baselines.settingsDamageEnemy ~= nil
        or baselines.settingsDamagePlayer ~= nil
        or baselines.prodEffGlobal ~= nil
        or baselines.researchWidgetsUnlocked
        or baselines.lawWidgetsUnlocked
        or next(battalion_baselines) ~= nil
end

-- ============================================================
-- Cargo Helpers (direct fast-path on F_NAME / F_COUNT)
-- ============================================================
local function clamp_int(n, lo, hi)
    n = math.floor(n + 0.5)
    if n < lo then return lo end
    if n > hi then return hi end
    return n
end

local function city_get_cargo_count(city, item_id)
    local want = string.lower(item_id)
    local found = 0
    local cargo = get_uprop(city, "CityCargo")
    if cargo then
        array_foreach(cargo, function(_, elem)
            local row = elem_get(elem)
            if row then
                local nm, cnt = read_nc_row(row)
                if string.lower(nm) == want then
                    found = cnt
                    return true
                end
            end
        end)
    end
    return found
end

local function city_set_cargo_in_place(city, item_id, new_val)
    local want = string.lower(item_id)
    local updated = false
    local cargo = get_uprop(city, "CityCargo")
    if cargo then
        array_foreach(cargo, function(_, elem)
            local row = elem_get(elem)
            if row then
                local nm = read_nc_row(row)
                if string.lower(nm) == want then
                    if write_nc_count(row, new_val) then
                        updated = true
                    end
                    return true
                end
            end
        end)
    end
    return updated
end

local function city_add_new_cargo(ctx, city_info, item_id, amount)
    local qty = clamp_int(amount, 1, 9999999)
    if ctx.hud and is_valid(ctx.hud) then
        local before = city_get_cargo_count(city_info.actor, item_id)
        if city_info.mapName ~= "" then
            local ok = pcall(function()
                ctx.hud:AddItemToCity(make_fname(item_id), qty, make_fname(city_info.mapName))
            end)
            if ok and city_get_cargo_count(city_info.actor, item_id) > before then
                return true
            end
        end
        local cn = to_str(get_uprop(city_info.actor, "CityName"))
        if cn ~= "" and cn ~= city_info.mapName then
            local ok2 = pcall(function()
                ctx.hud:AddItemToCity(make_fname(item_id), qty, make_fname(cn))
            end)
            if ok2 and city_get_cargo_count(city_info.actor, item_id) > before then
                return true
            end
        end
    end
    return false
end

local function city_modify_cargo(ctx, city_info, item_id, new_val)
    new_val = clamp_int(new_val, 0, 9999999)
    if city_set_cargo_in_place(city_info.actor, item_id, new_val) then
        return true, "updated"
    end
    if new_val > 0 then
        if city_add_new_cargo(ctx, city_info, item_id, new_val) then
            return true, "added"
        end
        return false, "AddItemToCity did not change stock"
    end
    return true, "already zero"
end

-- Single-pass bulk add per city: touches CityCargo once regardless of item count!
local function city_bulk_add(ctx, city_info, want_map)
    local done = {}
    local updated = 0
    local cargo = get_uprop(city_info.actor, "CityCargo")
    if cargo then
        array_foreach(cargo, function(_, elem)
            local row = elem_get(elem)
            if row then
                local nm, cnt = read_nc_row(row)
                local key = string.lower(nm)
                local entry = want_map[key]
                if entry and not done[key] then
                    done[key] = true
                    local nv = clamp_int(cnt + entry.delta, 0, 9999999)
                    if write_nc_count(row, nv) then
                        updated = updated + 1
                    end
                end
            end
        end)
    end
    for key, entry in pairs(want_map) do
        if not done[key] and entry.delta > 0 then
            if city_add_new_cargo(ctx, city_info, entry.id, entry.delta) then
                updated = updated + 1
            end
        end
    end
    return updated
end

local function refresh_hud(ctx)
    if ctx.ps and is_valid(ctx.ps) then
        pcall(function() ctx.ps:UpdateRepublicCargo() end)
    end
end

-- ============================================================
-- Timer Mode Helper
-- ============================================================
local function apply_timer_mode(key, current, mode)
    if mode == "off" or not current or current <= 1.0 then
        prev_timers[key] = current
        return nil
    end
    local next_val = current
    if mode == "instant" then
        next_val = 1.0
    elseif mode == "cap6" then
        if current > 6.0 then next_val = 6.0 end
    elseif mode == "cap24" then
        if current > 24.0 then next_val = 24.0 end
    elseif mode == "x5" or mode == "x10" then
        local mult = (mode == "x10") and 10 or 5
        local prev = prev_timers[key]
        if prev and prev > current then
            local dt = prev - current
            if dt > 0 and dt < 100 then
                next_val = math.max(1.0, current - (mult - 1) * dt)
            end
        end
    end
    prev_timers[key] = next_val
    if math.abs(next_val - current) > 0.01 then return next_val end
    return nil
end

-- ============================================================
-- Continuous Toggle Enforcement
-- ============================================================
local function is_live_widget(w)
    if not is_valid(w) or is_cdo(w) then return false end
    return safe_fullname(w):find("Transient", 1, true) ~= nil
end

local last_gi_law_sync_ps_len = -1

local function apply_research_unlock_toggle(ctx, now)
    if toggles.unlockResearchYear then
        if baselines.researchWidgetsUnlocked and (now - last_widget_unlock_sync) < 30 then
            return
        end
        last_widget_unlock_sync = now

        local function unlock_research_widget(w, key)
            if research_widget_baselines[key] == nil then
                research_widget_baselines[key] = {
                    ref = w,
                    year = get_uprop(w, "Year"),
                    blocked = get_uprop(w, "Blocked"),
                    forceUnlocked = get_uprop(w, "bForceUnlocked"),
                }
            end
            local yr = to_num(get_uprop(w, "Year"), 0)
            local blk = get_uprop(w, "Blocked")
            local fu = get_uprop(w, "bForceUnlocked")
            if yr ~= 0 or blk == true or fu ~= true then
                set_uprop(w, "Year", 0)
                set_uprop(w, "Blocked", false)
                set_uprop(w, "bForceUnlocked", true)
                pcall(function() w:UpdateResearch() end)
            end
        end

        local used_cache = false
        if baselines.researchWidgetsUnlocked then
            local valid_count = 0
            for key, saved in pairs(research_widget_baselines) do
                local w = saved.ref
                if is_live_widget(w) then
                    valid_count = valid_count + 1
                    unlock_research_widget(w, key)
                end
            end
            if valid_count > 0 then
                used_cache = true
            else
                research_widget_baselines = {}
            end
        end

        if not used_cache then
            local ok, widgets = pcall(FindAllOf, "TCR_WidgetResearchElement_C")
            if ok and widgets then
                for _, w in ipairs(widgets) do
                    if is_live_widget(w) then
                        unlock_research_widget(w, safe_fullname(w))
                    end
                end
            end
        end
        baselines.researchWidgetsUnlocked = true
    elseif baselines.researchWidgetsUnlocked then
        for _, saved in pairs(research_widget_baselines) do
            local w = saved.ref
            if is_valid(w) and not is_cdo(w) then
                if saved.year ~= nil then set_uprop(w, "Year", saved.year) end
                if saved.blocked ~= nil then set_uprop(w, "Blocked", saved.blocked) end
                if saved.forceUnlocked ~= nil then set_uprop(w, "bForceUnlocked", saved.forceUnlocked) end
                pcall(function() w:UpdateResearch() end)
            end
        end
        research_widget_baselines = {}
        baselines.researchWidgetsUnlocked = false
    end
end

local function apply_law_unlock_toggle(ctx, now)
    if toggles.unlockWarLaws then
        if baselines.lawWidgetsUnlocked and (now - last_law_unlock_sync) < 30 then
            return
        end
        last_law_unlock_sync = now

        local function unlock_law_widget(w, key)
            if law_widget_baselines[key] == nil then
                law_widget_baselines[key] = {
                    ref = w,
                    isWarOnly = get_uprop(w, "Is War Only"),
                }
            end
            if get_uprop(w, "Is War Only") == true then
                set_uprop(w, "Is War Only", false)
                pcall(function() w["Check Disable Law"](w) end)
            end
        end

        local used_cache = false
        if baselines.lawWidgetsUnlocked then
            local valid_count = 0
            for key, saved in pairs(law_widget_baselines) do
                local w = saved.ref
                if is_live_widget(w) then
                    valid_count = valid_count + 1
                    unlock_law_widget(w, key)
                end
            end
            if valid_count > 0 then
                used_cache = true
            else
                law_widget_baselines = {}
            end
        end

        if not used_cache then
            local ok, widgets = pcall(FindAllOf, "TCR_Widget_Laws_C")
            if ok and widgets then
                for _, w in ipairs(widgets) do
                    if is_live_widget(w) then
                        unlock_law_widget(w, safe_fullname(w))
                    end
                end
            end
        end
        baselines.lawWidgetsUnlocked = true
    elseif baselines.lawWidgetsUnlocked then
        for _, saved in pairs(law_widget_baselines) do
            local w = saved.ref
            if is_valid(w) and not is_cdo(w) then
                if saved.isWarOnly ~= nil then set_uprop(w, "Is War Only", saved.isWarOnly) end
                pcall(function() w["Check Disable Law"](w) end)
            end
        end
        law_widget_baselines = {}
        baselines.lawWidgetsUnlocked = false
    end
end

local function player_has_law(ctx, law_name)
    local want = string.lower(tostring(law_name or ""))
    if want == "" or want == "none" then return false end
    local function check_arr(arr)
        if not arr then return false end
        local found = false
        array_foreach(arr, function(_, elem)
            if string.lower(to_str(elem_get(elem))) == want then
                found = true
                return true
            end
        end)
        return found
    end
    if ctx.ps and is_valid(ctx.ps) and check_arr(get_uprop(ctx.ps, "PlayerState_Laws")) then
        return true
    end
    if ctx.gi and is_valid(ctx.gi) and check_arr(get_uprop(ctx.gi, "PlayerState_Laws")) then
        return true
    end
    return false
end

local function sync_laws_to_gi(ctx)
    if not ctx.gi or not is_valid(ctx.gi) or not ctx.ps or not is_valid(ctx.ps) then
        return 0, 0
    end
    local gi_arr = get_uprop(ctx.gi, "PlayerState_Laws")
    local ps_arr = get_uprop(ctx.ps, "PlayerState_Laws")
    local ps_len = ps_arr and get_array_len(ps_arr) or 0
    local gi_len = gi_arr and get_array_len(gi_arr) or 0

    local seen = {}
    local merged = {}
    local function collect(arr)
        if not arr then return end
        array_foreach(arr, function(_, elem)
            local nm = to_str(elem_get(elem))
            local nl = string.lower(nm)
            if nm ~= "" and nl ~= "none" and not seen[nl] then
                seen[nl] = true
                merged[#merged + 1] = make_fname(nm)
            end
        end)
    end
    collect(gi_arr)
    collect(ps_arr)

    if gi_len < #merged then
        pcall(function() ctx.gi.PlayerState_Laws = merged end)
        gi_arr = get_uprop(ctx.gi, "PlayerState_Laws")
        gi_len = gi_arr and get_array_len(gi_arr) or 0
        if gi_len < #merged and ps_arr then
            pcall(function() ctx.gi.PlayerState_Laws = ps_arr end)
            gi_arr = get_uprop(ctx.gi, "PlayerState_Laws")
            gi_len = gi_arr and get_array_len(gi_arr) or 0
        end
    end
    return ps_len, gi_len
end

local function refresh_politic_hud()
    local ph_cnt = 0
    local ok_ph, phs = pcall(FindAllOf, "TCR_WidgetPoliticHUD_C")
    if ok_ph and phs then
        for _, ph in ipairs(phs) do
            if is_live_widget(ph) then
                if pcall(function() ph["Update All Laws"](ph) end) then
                    ph_cnt = ph_cnt + 1
                end
            end
        end
    end
    local refreshed_cache = false
    for _, saved in pairs(law_widget_baselines) do
        local w = saved.ref
        if is_live_widget(w) then
            refreshed_cache = true
            pcall(function() w["Check Disable Law"](w) end)
        end
    end
    if not refreshed_cache then
        local ok_lw, lws = pcall(FindAllOf, "TCR_Widget_Laws_C")
        if ok_lw and lws then
            for _, w in ipairs(lws) do
                if is_live_widget(w) then
                    pcall(function() w["Check Disable Law"](w) end)
                end
            end
        end
    end
    return ph_cnt
end

local function complete_active_law(ctx)
    if not ctx.gi or not is_valid(ctx.gi) or not ctx.ps or not is_valid(ctx.ps) then
        return false, "GameInstance/PlayerState unavailable."
    end
    local law = get_uprop(ctx.gi, "Current Player Law")
    if law == nil then
        return false, "No active law."
    end
    local lname, lcnt = read_nc_row(law)
    if lname == "" or lname == "None" then
        return false, "No active law."
    end

    local already = player_has_law(ctx, lname)
    local call_ok = false
    if not already and not completed_law_guard[lname] then
        completed_law_guard[lname] = true
        call_ok = pcall(function()
            ctx.ps["Add Player Law"](ctx.ps, make_fname(lname))
        end)
    end

    local ps_len, gi_len = sync_laws_to_gi(ctx)
    last_gi_law_sync_ps_len = ps_len

    law = get_uprop(ctx.gi, "Current Player Law")
    if law ~= nil then
        local after_n = read_nc_row(law)
        if after_n ~= "" and after_n ~= "None" then
            write_nc_name(law, make_fname("None"))
            write_nc_count(law, 0)
        end
    end

    local ph_cnt = refresh_politic_hud()
    refresh_hud(ctx)
    local an, ac = "", 0
    law = get_uprop(ctx.gi, "Current Player Law")
    if law ~= nil then an, ac = read_nc_row(law) end
    enqueue_log(string.format("Law complete [%s]: prev_h=%s call_ok=%s psLaws=%d giLaws=%d phRefreshed=%d cur=%s/%s",
        lname, tostring(lcnt), tostring(call_ok), ps_len, gi_len, ph_cnt, tostring(an), tostring(ac)))
    return true, "Completed law: " .. lname
end

local function sum_battalion_soldiers(ctx)
    local cur_total, max_total, batt_count, need_count = 0, 0, 0, 0
    if not ctx.pc or not is_valid(ctx.pc) then return 0, 0, 0, 0 end
    local batts = get_uprop(ctx.pc, "PlayerBattalions")
    if not batts then return 0, 0, 0, 0 end
    array_foreach(batts, function(_, elem)
        local batt = elem_get(elem)
        if batt and is_valid(batt) and not is_cdo(batt) then
            batt_count = batt_count + 1
            local cur = to_num(get_uprop(batt, "SoldiersCurrentCount"), 0)
            local mx = to_num(get_uprop(batt, "SoldiersMaxCount"), 0)
            cur_total = cur_total + cur
            max_total = max_total + mx
            if cur < mx then need_count = need_count + 1 end
        end
    end)
    return cur_total, max_total, batt_count, need_count
end

local function replenish_player_forces(ctx, max_passes, include_garrisons)
    local before_cur, before_max, batt_count = sum_battalion_soldiers(ctx)
    local passes = max_passes or 1
    local after_cur, after_max = before_cur, before_max

    for _ = 1, passes do
        for _, ci in ipairs(ctx.cities) do
            local c = ci.actor
            if is_valid(c) then
                pcall(function() c["Reinforcements Army"](c) end)
                if include_garrisons then
                    pcall(function() c["Reinforcements Garrison"](c) end)
                    pcall(function() c["Reinforcements Wound Garrison"](c) end)
                end
            end
        end

        if ctx.pc and is_valid(ctx.pc) then
            local batts = get_uprop(ctx.pc, "PlayerBattalions")
            if batts then
                array_foreach(batts, function(_, elem)
                    local batt = elem_get(elem)
                    if batt and is_valid(batt) and not is_cdo(batt) then
                        local cur = to_num(get_uprop(batt, "SoldiersCurrentCount"), 0)
                        local mx = to_num(get_uprop(batt, "SoldiersMaxCount"), 0)
                        if cur < mx then
                            pcall(function() batt["Update Field Reinforcements"](batt) end)
                            pcall(function() batt["Update Wounds"](batt) end)
                        end
                        pcall(function() batt:UpdateWidget() end)
                    end
                end)
            end
        end

        local cur_now, max_now, _, need_now = sum_battalion_soldiers(ctx)
        after_cur, after_max = cur_now, max_now
        if need_now == 0 then break end
    end

    refresh_hud(ctx)
    return before_cur, after_cur, after_max, batt_count
end

local function apply_fast_replenish_toggle(ctx, now)
    if toggles.fastReplenish then
        local needs_field = false
        if ctx.pc and is_valid(ctx.pc) then
            local batts = get_uprop(ctx.pc, "PlayerBattalions")
            if batts then
                array_foreach(batts, function(_, elem)
                    local batt = elem_get(elem)
                    if batt and is_valid(batt) and not is_cdo(batt) then
                        local key = safe_fullname(batt)
                        local entry = battalion_baselines[key]
                        if entry == nil then
                            local base_rTime = to_num(get_uprop(batt, "ReinforcementsTimeLogistic"), 0.045)
                            local base_wTime = to_num(get_uprop(batt, "WoundsTimeFortitude"), 0.045)
                            local rs_out, ws_out = {}, {}
                            local ok_rs = pcall(function() batt["Get Reinforcements Scale"](batt, rs_out) end)
                            local ok_ws = pcall(function() batt["Get Wounds Scale"](batt, ws_out) end)
                            local base_rScale = ok_rs and to_num(rs_out.Scale, 1.0) or 1.0
                            local base_wScale = ok_ws and to_num(ws_out.Scale, 1.0) or 1.0
                            local r_level = 1
                            if base_rTime > 0.0001 and base_rScale < 0.999 then
                                r_level = math.max(1, math.min(20, math.floor(((1.0 - base_rScale) / math.max(base_rTime, 0.001)) + 0.5)))
                            end
                            local w_level = 1
                            if base_wTime > 0.0001 and base_wScale < 0.999 then
                                w_level = math.max(1, math.min(20, math.floor(((1.0 - base_wScale) / math.max(base_wTime, 0.001)) + 0.5)))
                            end
                            entry = {
                                ref = batt,
                                reinforceTime = base_rTime,
                                woundsTime = base_wTime,
                                convoyDelay = get_uprop(batt, "SupplyConvoyDelay"),
                                targetRTime = 0.95 / r_level,
                                targetWTime = 0.95 / w_level,
                            }
                            battalion_baselines[key] = entry
                        end
                        local rt = to_num(get_uprop(batt, "ReinforcementsTimeLogistic"), nil)
                        if rt ~= nil and math.abs(rt - entry.targetRTime) > 0.005 then
                            set_uprop(batt, "ReinforcementsTimeLogistic", entry.targetRTime)
                        end
                        local wt = to_num(get_uprop(batt, "WoundsTimeFortitude"), nil)
                        if wt ~= nil and math.abs(wt - entry.targetWTime) > 0.005 then
                            set_uprop(batt, "WoundsTimeFortitude", entry.targetWTime)
                        end
                        local cd = to_num(get_uprop(batt, "SupplyConvoyDelay"), nil)
                        if cd ~= nil and math.abs(cd - 5.0) > 0.1 then
                            set_uprop(batt, "SupplyConvoyDelay", 5.0)
                        end
                        local nc = to_num(get_uprop(batt, "NextSupplyConvoyTime"), nil)
                        if nc ~= nil and nc > 0.1 then
                            set_uprop(batt, "NextSupplyConvoyTime", 0.0)
                        end
                        if to_num(get_uprop(batt, "SoldiersCurrentCount"), 0) < to_num(get_uprop(batt, "SoldiersMaxCount"), 0) then
                            needs_field = true
                        end
                    end
                end)
            end
        end
        local do_garrisons = (now - last_garrison_replenish) >= 10
        if needs_field or do_garrisons then
            if do_garrisons then last_garrison_replenish = now end
            replenish_player_forces(ctx, needs_field and 3 or 1, do_garrisons)
        end
    elseif next(battalion_baselines) ~= nil then
        for _, saved in pairs(battalion_baselines) do
            local batt = saved.ref
            if is_valid(batt) and not is_cdo(batt) then
                if saved.reinforceTime ~= nil then set_uprop(batt, "ReinforcementsTimeLogistic", saved.reinforceTime) end
                if saved.woundsTime ~= nil then set_uprop(batt, "WoundsTimeFortitude", saved.woundsTime) end
                if saved.convoyDelay ~= nil then set_uprop(batt, "SupplyConvoyDelay", saved.convoyDelay) end
            end
        end
        battalion_baselines = {}
    end
end

local function apply_toggles(ctx, now)
    if not ctx.gi or not is_valid(ctx.gi) then return end

    if toggles.godPlayerDamage or toggles.weakEnemies then
        if baselines.settingsDamageEnemy == nil then
            baselines.settingsDamageEnemy = get_uprop(ctx.gi, "Settings_DamageEnemy")
        end
        set_uprop(ctx.gi, "Settings_DamageEnemy", toggles.godPlayerDamage and 0 or 15)
    elseif baselines.settingsDamageEnemy ~= nil then
        set_uprop(ctx.gi, "Settings_DamageEnemy", baselines.settingsDamageEnemy)
        baselines.settingsDamageEnemy = nil
    end

    if toggles.boostSquadDamage then
        if baselines.settingsDamagePlayer == nil then
            baselines.settingsDamagePlayer = get_uprop(ctx.gi, "Settings_DamagePlayer")
        end
        set_uprop(ctx.gi, "Settings_DamagePlayer", 500)
    elseif baselines.settingsDamagePlayer ~= nil then
        set_uprop(ctx.gi, "Settings_DamagePlayer", baselines.settingsDamagePlayer)
        baselines.settingsDamagePlayer = nil
    end

    if toggles.noFogOfWar then
        if baselines.fogOfWar == nil then
            baselines.fogOfWar = get_uprop(ctx.gi, "bGame_FogOfWar")
        end
        set_uprop(ctx.gi, "bGame_FogOfWar", false)
    elseif baselines.fogOfWar ~= nil then
        set_uprop(ctx.gi, "bGame_FogOfWar", baselines.fogOfWar)
        baselines.fogOfWar = nil
    end

    if not ctx.in_global_map then
        research_widget_baselines = {}
        law_widget_baselines = {}
        battalion_baselines = {}
        completed_law_guard = {}
        last_gi_law_sync_ps_len = -1
        baselines.researchWidgetsUnlocked = false
        baselines.lawWidgetsUnlocked = false
        return
    end

    apply_research_unlock_toggle(ctx, now or os.time())
    apply_law_unlock_toggle(ctx, now or os.time())
    apply_fast_replenish_toggle(ctx, now or os.time())

    if ctx.ps and is_valid(ctx.ps) then
        if toggles.minPolitic then
            local cur = to_num(get_uprop(ctx.ps, "PlayerState_PoliticPoints"), 0)
            if cur < 500 then
                local diff = 500 - cur
                local ok = pcall(function() ctx.ps["Add Politic Points"](ctx.ps, diff) end)
                if not ok then
                    set_uprop(ctx.ps, "PlayerState_PoliticPoints", 500)
                    set_uprop(ctx.gi, "PlayerState_PoliticPoints", 500)
                end
            end
        end
        if toggles.minStability then
            local cur = to_num(get_uprop(ctx.ps, "PlayerState_StabilityPoints"), 0)
            if cur < 100 then
                local diff = 100 - cur
                local ok = pcall(function() ctx.ps["Add Stability Points"](ctx.ps, diff) end)
                if not ok then
                    set_uprop(ctx.ps, "PlayerState_StabilityPoints", 100)
                    set_uprop(ctx.gi, "PlayerState_StabilityPoints", 100)
                end
            end
        end
        if toggles.minAuthority then
            local cur = to_num(get_uprop(ctx.ps, "PlayerState_AuthorityPoints"), 0)
            if cur < 100 then
                local diff = 100 - cur
                local ok = pcall(function() ctx.ps["Add Authority Points"](ctx.ps, diff) end)
                if not ok then
                    set_uprop(ctx.ps, "PlayerState_AuthorityPoints", 100)
                    set_uprop(ctx.gi, "PlayerState_AuthorityPoints", 100)
                end
            end
        end
    end

    if toggles.minCash and #ctx.cities > 0 and (now - last_cash_check) >= 10 then
        last_cash_check = now
        local total_cash = 0
        for _, ci in ipairs(ctx.cities) do
            if is_valid(ci.actor) then
                total_cash = total_cash + city_get_cargo_count(ci.actor, "Resource_Dollars")
                if total_cash >= 50000 then break end
            end
        end
        if total_cash < 50000 then
            local diff = 50000 - total_cash
            local target = ctx.cities[1]
            for _, ci in ipairs(ctx.cities) do
                if ci.isCapital and is_valid(ci.actor) then target = ci; break end
            end
            if is_valid(target.actor) then
                local cur = city_get_cargo_count(target.actor, "Resource_Dollars")
                if city_modify_cargo(ctx, target, "Resource_Dollars", cur + diff) then
                    refresh_hud(ctx)
                end
            end
        end
    end

    if toggles.researchMode ~= "off" then
        local topic, hrs = read_active_research(ctx)
        if topic ~= "" and topic ~= "None" and hrs > 0 then
            local nv = apply_timer_mode("research:" .. topic, hrs, toggles.researchMode)
            if nv then write_active_research_time(ctx, nv) end
        end
    end

    if toggles.instantLaws then
        local law = get_uprop(ctx.gi, "Current Player Law")
        if law ~= nil then
            local lname = read_nc_row(law)
            if lname ~= "" and lname ~= "None" then
                complete_active_law(ctx)
            end
        end
        if ctx.ps and is_valid(ctx.ps) then
            local ps_arr = get_uprop(ctx.ps, "PlayerState_Laws")
            local gi_arr = get_uprop(ctx.gi, "PlayerState_Laws")
            local ps_len = ps_arr and get_array_len(ps_arr) or 0
            local gi_len = gi_arr and get_array_len(gi_arr) or 0
            if ps_len > gi_len and ps_len ~= last_gi_law_sync_ps_len then
                last_gi_law_sync_ps_len = ps_len
                local new_ps, new_gi = sync_laws_to_gi(ctx)
                local ph_cnt = refresh_politic_hud()
                enqueue_log(string.format("Law sync: psLaws=%d giLaws=%d phRefreshed=%d", new_ps, new_gi, ph_cnt))
            end
        end
    end

    if toggles.constructMode ~= "off" or toggles.prodMode ~= "off" or toggles.maxEfficiency then
        for _, ci in ipairs(ctx.cities) do
            local c = ci.actor
            if is_valid(c) then
                if toggles.constructMode ~= "off" then
                    local cnames = get_uprop(c, "Constructions")
                    local ctimes = get_uprop(c, "ConstructionsTime")
                    if cnames and ctimes then
                        array_foreach(ctimes, function(idx, elem)
                            local pname = to_str(elem_get(array_get(cnames, idx)))
                            if pname ~= "" and pname ~= "None" then
                                local hrs = to_num(elem_get(elem), 0)
                                if hrs > 0 then
                                    local nv = apply_timer_mode("build:" .. ci.mapName .. "#" .. tostring(idx) .. ":" .. pname, hrs, toggles.constructMode)
                                    if nv then array_set_float(ctimes, idx, elem, nv) end
                                end
                            end
                        end)
                    end
                end
                if toggles.prodMode ~= "off" or toggles.maxEfficiency then
                    local pnames = get_uprop(c, "ProductionInProgress")
                    if pnames then
                        if toggles.prodMode ~= "off" then
                            local ptimes = get_uprop(c, "ProductionsTime")
                            if ptimes then
                                array_foreach(ptimes, function(idx, elem)
                                    local pname = to_str(elem_get(array_get(pnames, idx)))
                                    if pname ~= "" and pname ~= "None" then
                                        local hrs = to_num(elem_get(elem), 0)
                                        if hrs > 0 then
                                            local nv = apply_timer_mode("prod:" .. ci.mapName .. "#" .. tostring(idx) .. ":" .. pname, hrs, toggles.prodMode)
                                            if nv then array_set_float(ptimes, idx, elem, nv) end
                                        end
                                    end
                                end)
                            end
                        end
                        if toggles.maxEfficiency then
                            local peff = get_uprop(c, "ProductionEffectivity")
                            if peff then
                                array_foreach(peff, function(idx, elem)
                                    local pname = to_str(elem_get(array_get(pnames, idx)))
                                    if pname ~= "" and pname ~= "None" then
                                        local ev = to_num(elem_get(elem), nil)
                                        if ev ~= nil and ev < 100.0 then array_set_float(peff, idx, elem, 100.0) end
                                    end
                                end)
                            end
                        end
                    end
                end
            end
        end
    end

    if toggles.maxEfficiency then
        local ge = to_num(get_uprop(ctx.gi, "Game_PlayerProductionsEffectivity"), nil)
        if ge ~= nil then
            if baselines.prodEffGlobal == nil then baselines.prodEffGlobal = ge end
            if baselines.prodEffGlobal <= 5.0 then
                if ge < 2.0 then set_uprop(ctx.gi, "Game_PlayerProductionsEffectivity", 2.0) end
            elseif ge < 100.0 then
                set_uprop(ctx.gi, "Game_PlayerProductionsEffectivity", 100.0)
            end
        end
    elseif baselines.prodEffGlobal ~= nil then
        set_uprop(ctx.gi, "Game_PlayerProductionsEffectivity", baselines.prodEffGlobal)
        baselines.prodEffGlobal = nil
    end
end

-- ============================================================
-- One-Shot Command Execution
-- ============================================================
local function find_city_info(ctx, map_name)
    local want = string.lower(map_name or "")
    for _, ci in ipairs(ctx.cities) do
        if string.lower(ci.mapName) == want and is_valid(ci.actor) then
            return ci
        end
    end
    return nil
end

local function finish_all_active(ctx, kind_filter)
    local count = 0
    local already_capped = 0
    if not kind_filter or kind_filter == "research" then
        local topic, hrs = read_active_research(ctx)
        if topic ~= "" and topic ~= "None" and hrs > 0 then
            if hrs > 1.0 then
                if write_active_research_time(ctx, 1.0) then count = count + 1 end
            else
                already_capped = already_capped + 1
            end
        end
    end
    if (not kind_filter or kind_filter == "law") and ctx.gi then
        local ok_law = complete_active_law(ctx)
        if ok_law then count = count + 1 end
    end
    for _, ci in ipairs(ctx.cities) do
        local c = ci.actor
        if is_valid(c) then
            if not kind_filter or kind_filter == "construction" then
                local cnames = get_uprop(c, "Constructions")
                local ctimes = get_uprop(c, "ConstructionsTime")
                if cnames and ctimes then
                    array_foreach(ctimes, function(idx, elem)
                        local pname = to_str(elem_get(array_get(cnames, idx)))
                        local hrs = to_num(elem_get(elem), 0)
                        if pname ~= "" and pname ~= "None" and hrs > 0 then
                            if hrs > 1.0 then
                                if array_set_float(ctimes, idx, elem, 1.0) then count = count + 1 end
                            else
                                already_capped = already_capped + 1
                            end
                        end
                    end)
                end
            end
            if not kind_filter or kind_filter == "production" then
                local pnames = get_uprop(c, "ProductionInProgress")
                local ptimes = get_uprop(c, "ProductionsTime")
                if pnames and ptimes then
                    array_foreach(ptimes, function(idx, elem)
                        local pname = to_str(elem_get(array_get(pnames, idx)))
                        local hrs = to_num(elem_get(elem), 0)
                        if pname ~= "" and pname ~= "None" and hrs > 0 then
                            if hrs > 1.0 then
                                if array_set_float(ptimes, idx, elem, 1.0) then count = count + 1 end
                            else
                                already_capped = already_capped + 1
                            end
                        end
                    end)
                end
            end
        end
    end
    return count, already_capped
end

local function build_diagnostics_text(ctx)
    local out = {
        "TCRLiveCheat Phase 2 Diagnostics - " .. now_iso(),
        "World: " .. tostring(ctx.world_name),
        "PlayerSide: " .. tostring(ctx.player_side) .. "  PlayerFaction: " .. tostring(ctx.player_faction),
        "Owned Cities: " .. tostring(#ctx.cities),
    }

    local function arr_len_safe(arr)
        return arr and get_array_len(arr) or -1
    end

    local alive = ctx.gi and get_uprop(ctx.gi, "AliveFactions") or nil
    local ws_gi = ctx.gi and get_uprop(ctx.gi, "SavedGlobalWorld") or nil
    local ws_pc = ctx.pc and get_uprop(ctx.pc, "TCR Structure Global Map World") or nil
    local facs_gi = ws_gi and (get_sfield(ws_gi, "factions")) or nil
    local facs_pc = ws_pc and (get_sfield(ws_pc, "factions")) or nil

    out[#out + 1] = string.format("Factions lens -> AliveFactions=%d SavedGlobalWorld=%d PC.GlobalMapWorld=%d",
        arr_len_safe(alive), arr_len_safe(facs_gi), arr_len_safe(facs_pc))
    out[#out + 1] = "Matched player_faction_structs: " .. tostring(#(ctx.player_faction_structs or {}))

    if #(ctx.player_faction_structs or {}) > 0 then
        for i, entry in ipairs(ctx.player_faction_structs) do
            local fs = entry.ref
            out[#out + 1] = string.format("  Match[%d] (%s): Faction=%s Res=%s Time=%s",
                i, entry.tag,
                to_str(get_sfield(fs, "factionname")),
                to_str(get_sfield(fs, "researchecurrent")),
                to_str(get_sfield(fs, "researchecurrenttime")))
        end
    elseif alive and get_array_len(alive) > 0 then
        local sample = {}
        array_foreach(alive, function(i, elem)
            if i > 3 then return true end
            local fs = elem_get(elem)
            local tv = type(fs)
            if tv == "string" or tv == "number" or tv == "boolean" then
                sample[#sample + 1] = tostring(fs) .. "(" .. tv .. ")"
            else
                sample[#sample + 1] = to_str(get_sfield(fs, "factionname")) .. "(" .. tv .. ":" .. to_str(fs) .. ")"
            end
        end)
        out[#out + 1] = "  AliveFactions sample: " .. table.concat(sample, ", ")
    end

    if ctx.gi then
        local law = get_uprop(ctx.gi, "Current Player Law")
        if law then
            local ln, lc = read_nc_row(law)
            out[#out + 1] = "Law: " .. ln .. " = " .. tostring(lc)
        end
        out[#out + 1] = "Settings_DamagePlayer = " .. to_str(get_uprop(ctx.gi, "Settings_DamagePlayer"))
        out[#out + 1] = "Settings_DamageEnemy  = " .. to_str(get_uprop(ctx.gi, "Settings_DamageEnemy"))
        out[#out + 1] = "GI.GetCurrentResearch = " .. (ctx.gi.GetCurrentResearch ~= nil and "present" or "missing")
    end
    if ctx.gs and is_valid(ctx.gs) then
        out[#out + 1] = "GS.PlayerResearchBonus  = " .. to_str(get_uprop(ctx.gs, "PlayerResearchBonus"))
        out[#out + 1] = "GS.PlayerConstructBonus = " .. to_str(get_uprop(ctx.gs, "PlayerConstructBonus"))
    end
    if ctx.pc and is_valid(ctx.pc) then
        local gst = get_uprop(ctx.pc, "GameSpeedTimes")
        out[#out + 1] = "PC.GameSpeedTimes = " .. (gst ~= nil and (type(gst) .. ":" .. to_str(gst)) or "nil")
    end

    out[#out + 1] = "## City Timers"
    for _, ci in ipairs(ctx.cities) do
        local c = ci.actor
        if is_valid(c) then
            local cn = get_uprop(c, "Constructions")
            local ct = get_uprop(c, "ConstructionsTime")
            local pn = get_uprop(c, "ProductionInProgress")
            local pt = get_uprop(c, "ProductionsTime")
            local ct_vals, pt_vals = {}, {}
            if ct then
                array_foreach(ct, function(i, elem)
                    if i > 3 then return true end
                    ct_vals[#ct_vals + 1] = to_str(elem_get(elem))
                end)
            end
            if pt then
                array_foreach(pt, function(i, elem)
                    if i > 3 then return true end
                    pt_vals[#pt_vals + 1] = to_str(elem_get(elem))
                end)
            end
            out[#out + 1] = string.format("  %s: builds=%d/%d [%s] prods=%d/%d [%s]",
                ci.displayName,
                arr_len_safe(cn), arr_len_safe(ct), table.concat(ct_vals, ","),
                arr_len_safe(pn), arr_len_safe(pt), table.concat(pt_vals, ","))
        end
    end

    out[#out + 1] = "## Research & Speed Internals"
    local function dump_fn_props(obj, fn_name)
        if not obj or not is_valid(obj) then return end
        local ok_cls, cls = pcall(function() return obj:GetClass() end)
        if not ok_cls or not cls or not is_valid(cls) then return end
        local found = nil
        local cur, d = cls, 0
        while cur and d < 8 and not found do
            pcall(function()
                cur:ForEachFunction(function(fn)
                    if safe_name(fn) == fn_name then found = fn; return true end
                end)
            end)
            local okn, nxt = pcall(function() return cur:GetSuperStruct() end)
            if not okn or not nxt or not is_valid(nxt) then break end
            cur = nxt; d = d + 1
        end
        if not found then out[#out + 1] = "  FN " .. fn_name .. ": (not found)"; return end
        local ps = {}
        pcall(function()
            found:ForEachProperty(function(p)
                local pn = safe_name(p)
                if not pn:match("^CallFunc_") and not pn:match("^Temp_") and not pn:match("^K2Node_") then
                    local pt = ""
                    pcall(function() pt = safe_name(p:GetClass()) end)
                    ps[#ps + 1] = pn .. ":" .. pt
                end
            end)
        end)
        out[#out + 1] = "  FN " .. fn_name .. "(" .. table.concat(ps, ", ") .. ")"
    end

    if ctx.gi and is_valid(ctx.gi) then
        dump_fn_props(ctx.gi, "GetCurrentResearch")
        dump_fn_props(ctx.gi, "GetPlayerResearchComplete")
        dump_fn_props(ctx.gi, "SaveGameGlobalMap")
        dump_fn_props(ctx.gi, "GenerateFactionsOnStart")
        out[#out + 1] = "  GI Props (Faction/Research/World/Speed):"
        pcall(function()
            ctx.gi:GetClass():ForEachProperty(function(p)
                local pn = safe_name(p)
                local pl = string.lower(pn)
                if pl:find("faction", 1, true) or pl:find("research", 1, true) or pl:find("world", 1, true) or pl:find("speed", 1, true) then
                    local pt = ""
                    pcall(function() pt = safe_name(p:GetClass()) end)
                    local val = get_uprop(ctx.gi, pn)
                    local vs = ""
                    if pt == "ArrayProperty" then
                        vs = "len=" .. tostring(arr_len_safe(val))
                    elseif pt == "IntProperty" or pt == "FloatProperty" or pt == "BoolProperty" or pt == "NameProperty" or pt == "StrProperty" then
                        vs = to_str(val)
                    else
                        vs = pt
                    end
                    out[#out + 1] = "    " .. pn .. " [" .. pt .. "] = " .. vs
                end
            end)
        end)
    end
    if ctx.gs and is_valid(ctx.gs) then
        dump_fn_props(ctx.gs, "UpdateTime")
        dump_fn_props(ctx.gs, "AddWorldTimeHour")
        dump_fn_props(ctx.gs, "Check City Bonuses")
    end
    if #ctx.cities > 0 and is_valid(ctx.cities[1].actor) then
        dump_fn_props(ctx.cities[1].actor, "Update Production")
    end
    if ctx.pc and is_valid(ctx.pc) then
        local gst = get_uprop(ctx.pc, "GameSpeedTimes")
        if gst then
            local alen = arr_len_safe(gst)
            if alen > 0 then
                local vals = {}
                array_foreach(gst, function(i, elem)
                    if i > 10 then return true end
                    vals[#vals + 1] = to_str(elem_get(elem))
                end)
                out[#out + 1] = "  PC.GameSpeedTimes Array(" .. tostring(alen) .. "): " .. table.concat(vals, ", ")
            else
                local coeffs = {}
                for _, cname in ipairs({ "ProductionCoefficient", "ResearchCoefficient", "ConstructionCoefficient", "LawsCoefficient", "DiplomacyCoefficient" }) do
                    local cv = get_uprop(gst, cname)
                    if cv ~= nil then coeffs[#coeffs + 1] = cname .. "=" .. to_str(cv) end
                end
                out[#out + 1] = "  PC.GameSpeedTimes coeffs: " .. (#coeffs > 0 and table.concat(coeffs, ", ") or "(none directly readable)")
            end
        end
    end
    out[#out + 1] = "## Law Internals"
    local function scan_law_members(label, obj)
        if not obj or not is_valid(obj) then
            out[#out + 1] = "  [" .. label .. "] nil/invalid"
            return
        end
        local ok_cls, cls = pcall(function() return obj:GetClass() end)
        if not ok_cls or not cls or not is_valid(cls) then return end
        local props_found, funcs_found = {}, {}
        local seen_p, seen_f = {}, {}
        local cur, d = cls, 0
        while cur and d < 4 do
            pcall(function()
                cur:ForEachProperty(function(p)
                    local pn = safe_name(p)
                    local pl = string.lower(pn)
                    if (pl:find("law", 1, true) or pl:find("politic", 1, true)) and not seen_p[pn] then
                        seen_p[pn] = true
                        local pt = ""
                        pcall(function() pt = safe_name(p:GetClass()) end)
                        props_found[#props_found + 1] = pn .. " [" .. pt .. "]"
                    end
                end)
            end)
            pcall(function()
                cur:ForEachFunction(function(fn)
                    local fnn = safe_name(fn)
                    local fl = string.lower(fnn)
                    if (fl:find("law", 1, true) or fl:find("politic", 1, true)) and not seen_f[fnn] then
                        seen_f[fnn] = true
                        funcs_found[#funcs_found + 1] = fnn
                    end
                end)
            end)
            local okn, nxt = pcall(function() return cur:GetSuperStruct() end)
            if not okn or not nxt or not is_valid(nxt) then break end
            cur = nxt; d = d + 1
        end
        out[#out + 1] = "  [" .. label .. "] props: " .. (#props_found > 0 and table.concat(props_found, ", ") or "(none)")
        for _, fnn in ipairs(funcs_found) do
            dump_fn_props(obj, fnn)
        end
    end

    if ctx.gi and is_valid(ctx.gi) then
        local law = get_uprop(ctx.gi, "Current Player Law")
        if law ~= nil then
            local ln, lc = read_nc_row(law)
            out[#out + 1] = "  GI.Current Player Law: " .. ln .. " = " .. tostring(lc)
        else
            out[#out + 1] = "  GI.Current Player Law: nil"
        end
        local glaws = get_uprop(ctx.gi, "PlayerState_Laws")
        local gvals = {}
        if glaws then
            array_foreach(glaws, function(i, elem)
                if i > 40 then return true end
                gvals[#gvals + 1] = to_str(elem_get(elem))
            end)
        end
        local ok_ga, ga = pcall(function() return glaws and glaws.Add or nil end)
        local ok_gp, gp = pcall(function() return glaws and glaws.Push or nil end)
        out[#out + 1] = "  GI.PlayerState_Laws(" .. tostring(arr_len_safe(glaws)) .. ") Add=" .. type(ok_ga and ga or nil) .. " Push=" .. type(ok_gp and gp or nil) .. ": " .. table.concat(gvals, ", ")
    end
    if ctx.ps and is_valid(ctx.ps) then
        local plaws = get_uprop(ctx.ps, "PlayerState_Laws")
        local pvals = {}
        if plaws then
            array_foreach(plaws, function(i, elem)
                if i > 40 then return true end
                pvals[#pvals + 1] = to_str(elem_get(elem))
            end)
        end
        out[#out + 1] = "  PS.PlayerState_Laws(" .. tostring(arr_len_safe(plaws)) .. "): " .. table.concat(pvals, ", ")
    else
        out[#out + 1] = "  PS: nil/invalid"
    end

    scan_law_members("GI", ctx.gi)
    scan_law_members("GS", ctx.gs)
    scan_law_members("PS", ctx.ps)
    scan_law_members("PC", ctx.pc)
    scan_law_members("HUD", ctx.hud)
    scan_law_members("PoliticHUD", find_live_first("TCR_WidgetPoliticHUD_C"))
    scan_law_members("ConsoleMgr", find_live_first("AC_ConsoleCommandManager_C"))

    local ok_lw, lws = pcall(FindAllOf, "TCR_Widget_Laws_C")
    if ok_lw and lws and #lws > 0 then
        out[#out + 1] = "  TCR_Widget_Laws_C count=" .. tostring(#lws)
        local shown = 0
        for _, w in ipairs(lws) do
            if is_valid(w) and not is_cdo(w) then
                local ln = to_str(get_uprop(w, "Law Name"))
                local needs = get_uprop(w, "Needs Laws")
                local nvals = {}
                local match_need = false
                if needs then
                    array_foreach(needs, function(_, elem)
                        local nv = to_str(elem_get(elem))
                        nvals[#nvals + 1] = nv
                        local nl = string.lower(nv)
                        if nl == "workers_law_01" or nl == "strategyarmylaw_01" then
                            match_need = true
                        end
                    end)
                end
                local ll = string.lower(ln)
                if (ll == "workers_law_01" or ll == "strategyarmylaw_01" or match_need) and shown < 8 then
                    shown = shown + 1
                    local war = to_str(get_uprop(w, "Is War Only"))
                    local img_c = get_uprop(w, "Image_Complete")
                    local img_d = get_uprop(w, "Image_Disabled")
                    local btn = get_uprop(w, "ButtonResearch")
                    local vc, vd, ben = "nil", "nil", "nil"
                    if img_c and is_valid(img_c) then
                        local okv, v = pcall(function() return img_c:GetVisibility() end)
                        if okv then vc = to_str(v) end
                    end
                    if img_d and is_valid(img_d) then
                        local okv, v = pcall(function() return img_d:GetVisibility() end)
                        if okv then vd = to_str(v) end
                    end
                    if btn and is_valid(btn) then
                        local okb, b = pcall(function() return btn:GetIsEnabled() end)
                        if okb then ben = to_str(b) end
                    end
                    out[#out + 1] = string.format("    W[%s] war=%s needs=[%s] imgCompleteVis=%s imgDisabledVis=%s btnEnabled=%s outer=%s",
                        ln, war, table.concat(nvals, ","), vc, vd, ben, safe_fullname(w))
                end
            end
        end
        dump_fn_props(lws[1], "Check Disable Law")
        dump_fn_props(lws[1], "Set Law")
    else
        out[#out + 1] = "  TCR_Widget_Laws_C: none found"
    end

    out[#out + 1] = "## Research & Troop Replenishment Internals"
    out[#out + 1] = "  -- Research Unlock --"
    if ctx.gs and is_valid(ctx.gs) then dump_fn_props(ctx.gs, "AddResearch") end
    if ctx.hud and is_valid(ctx.hud) then
        dump_fn_props(ctx.hud, "UnlockResearches")
        dump_fn_props(ctx.hud, "ReceiveReserches")
        dump_fn_props(ctx.hud, "ResearchCompletedFromQueue")
    end
    if ctx.gi and is_valid(ctx.gi) then dump_fn_props(ctx.gi, "AddResearcheData") end

    local rhud = nil
    local ok_rh, rhs = pcall(FindAllOf, "TCR_WidgetResearchHUD_C")
    if ok_rh and rhs then
        for _, r in ipairs(rhs) do
            if is_live_widget(r) then rhud = r; break end
        end
    end
    if not rhud then rhud = find_live_first("TCR_WidgetResearchHUD_C") end
    if rhud and is_valid(rhud) then
        out[#out + 1] = "  ResearchHUD: " .. safe_fullname(rhud)
        local seen_rf = {}
        local ok_cls, cls = pcall(function() return rhud:GetClass() end)
        if ok_cls and cls and is_valid(cls) then
            local cur, d = cls, 0
            while cur and d < 3 do
                pcall(function()
                    cur:ForEachFunction(function(fn)
                        local fnn = safe_name(fn)
                        local fl = string.lower(fnn)
                        if (fl:find("research", 1, true) or fl:find("update", 1, true) or fl:find("unlock", 1, true)) and not seen_rf[fnn] then
                            seen_rf[fnn] = true
                            dump_fn_props(rhud, fnn)
                        end
                    end)
                end)
                local okn, nxt = pcall(function() return cur:GetSuperStruct() end)
                if not okn or not nxt or not is_valid(nxt) then break end
                cur = nxt; d = d + 1
            end
        end
    else
        out[#out + 1] = "  ResearchHUD: not found"
    end

    local fstructs = ctx.player_faction_structs or {}
    out[#out + 1] = "  player_faction_structs count=" .. tostring(#fstructs)
    for i, entry in ipairs(fstructs) do
        local rc = get_sfield(entry.ref, "researchescomplete")
        local rlen = rc and get_array_len(rc) or -1
        local sample = {}
        if rc then
            array_foreach(rc, function(idx, elem)
                if idx > 8 then return true end
                sample[#sample + 1] = to_str(elem_get(elem))
            end)
        end
        out[#out + 1] = string.format("    [%d] %s ResearchesComplete(%d): %s", i, tostring(entry.tag), rlen, table.concat(sample, ", "))
    end

    local ok_rw, rws = pcall(FindAllOf, "TCR_WidgetResearchElement_C")
    if ok_rw and rws then
        for _, w in ipairs(rws) do
            if is_live_widget(w) then
                local rprops = {}
                local ok_cls, cls = pcall(function() return w:GetClass() end)
                if ok_cls and cls and is_valid(cls) then
                    pcall(function()
                        cls:ForEachProperty(function(p)
                            local pn = safe_name(p)
                            local pl = string.lower(pn)
                            if pl:find("research", 1, true) or pl:find("lock", 1, true) or pl:find("year", 1, true)
                                or pl:find("complete", 1, true) or pl:find("enable", 1, true) or pl:find("block", 1, true) or pl:find("force", 1, true) then
                                local pt = ""
                                pcall(function() pt = safe_name(p:GetClass()) end)
                                local pv = get_uprop(w, pn)
                                rprops[#rprops + 1] = pn .. "[" .. pt .. "]=" .. to_str(pv)
                            end
                        end)
                    end)
                end
                out[#out + 1] = "  LiveResearchElem(" .. safe_name(w) .. "): " .. table.concat(rprops, ", ")
                dump_fn_props(w, "UpdateResearch")
                break
            end
        end
    end

    out[#out + 1] = "  -- Troop Replenishment --"
    if #ctx.cities > 0 and is_valid(ctx.cities[1].actor) then
        local c0 = ctx.cities[1].actor
        dump_fn_props(c0, "Reinforcements Army")
        dump_fn_props(c0, "Reinforcements Garrison")
        dump_fn_props(c0, "Reinforcements Wound Garrison")
        dump_fn_props(c0, "Get Army Reinforcements Scale")
        dump_fn_props(c0, "Get Reinforce Unit")
    end
    if ctx.pc and is_valid(ctx.pc) then
        dump_fn_props(ctx.pc, "Supply Player Army")
        dump_fn_props(ctx.pc, "Get Wound Bonus")
        local batts = get_uprop(ctx.pc, "PlayerBattalions")
        local b0 = nil
        if batts then
            array_foreach(batts, function(_, elem)
                local b = elem_get(elem)
                if b and is_valid(b) and not is_cdo(b) then b0 = b; return true end
            end)
        end
        if b0 then
            local bcls_ok, bcls = pcall(function() return b0:GetClass() end)
            out[#out + 1] = "  Battalion[1] class=" .. (bcls_ok and safe_name(bcls) or "?") .. " name=" .. safe_name(b0)
            local bprops, bfuncs = {}, {}
            local seen_bp, seen_bf = {}, {}
            local cur, d = (bcls_ok and bcls or nil), 0
            while cur and d < 3 do
                pcall(function()
                    cur:ForEachProperty(function(p)
                        local pn = safe_name(p)
                        local pl = string.lower(pn)
                        if not seen_bp[pn] and (pl:find("reinforce", 1, true) or pl:find("heal", 1, true) or pl:find("wound", 1, true)
                            or pl:find("soldier", 1, true) or pl:find("squad", 1, true) or pl:find("supply", 1, true)
                            or pl:find("time", 1, true) or pl:find("reserve", 1, true) or pl:find("replenish", 1, true)
                            or pl:find("scale", 1, true) or pl:find("army", 1, true) or pl:find("batt", 1, true)
                            or pl:find("hp", 1, true) or pl:find("man", 1, true)) then
                            seen_bp[pn] = true
                            local pt = ""
                            pcall(function() pt = safe_name(p:GetClass()) end)
                            local val = get_uprop(b0, pn)
                            local vs = pt
                            if pt == "ArrayProperty" then
                                vs = "len=" .. tostring(arr_len_safe(val))
                            elseif pt == "IntProperty" or pt == "FloatProperty" or pt == "BoolProperty" or pt == "NameProperty" or pt == "StrProperty" then
                                vs = to_str(val)
                            end
                            bprops[#bprops + 1] = pn .. "[" .. pt .. "]=" .. vs
                        end
                    end)
                end)
                pcall(function()
                    cur:ForEachFunction(function(fn)
                        local fnn = safe_name(fn)
                        local fl = string.lower(fnn)
                        if not seen_bf[fnn] and (fl:find("reinforce", 1, true) or fl:find("heal", 1, true) or fl:find("wound", 1, true)
                            or fl:find("supply", 1, true) or fl:find("restore", 1, true) or fl:find("replenish", 1, true)
                            or fl:find("soldier", 1, true) or fl:find("squad", 1, true) or fl:find("add", 1, true)) then
                            seen_bf[fnn] = true
                            bfuncs[#bfuncs + 1] = fnn
                        end
                    end)
                end)
                local okn, nxt = pcall(function() return cur:GetSuperStruct() end)
                if not okn or not nxt or not is_valid(nxt) then break end
                cur = nxt; d = d + 1
            end
            out[#out + 1] = "  Battalion[1] props: " .. (#bprops > 0 and table.concat(bprops, ", ") or "(none)")
            for _, fnn in ipairs(bfuncs) do dump_fn_props(b0, fnn) end

            -- Own Blueprint properties & functions (depth 0 only)
            if bcls_ok and bcls and is_valid(bcls) then
                local own_p, own_f = {}, {}
                pcall(function()
                    bcls:ForEachProperty(function(p)
                        local pn = safe_name(p)
                        if pn ~= "UberGraphFrame" and pn ~= "DefaultSceneRoot" then
                            local pt = ""
                            pcall(function() pt = safe_name(p:GetClass()) end)
                            local val = get_uprop(b0, pn)
                            local vs = pt
                            if pt == "ArrayProperty" then vs = "len=" .. tostring(arr_len_safe(val))
                            elseif pt == "IntProperty" or pt == "FloatProperty" or pt == "BoolProperty" or pt == "NameProperty" or pt == "StrProperty" then vs = to_str(val) end
                            own_p[#own_p + 1] = pn .. "[" .. pt .. "]=" .. vs
                        end
                    end)
                end)
                pcall(function()
                    bcls:ForEachFunction(function(fn)
                        local fnn = safe_name(fn)
                        if not fnn:match("^ExecuteUbergraph_") and not fnn:match("^Receive") and not fnn:match("^K2_")
                            and not fnn:match("^OnRep_") and not fnn:match("__DelegateSignature$") then
                            own_f[#own_f + 1] = fnn
                        end
                    end)
                end)
                out[#out + 1] = "  Battalion[1] OWN props(" .. tostring(#own_p) .. "): " .. table.concat(own_p, ", ")
                out[#out + 1] = "  Battalion[1] OWN funcs(" .. tostring(#own_f) .. "): " .. table.concat(own_f, ", ")
            end

            -- Summary across up to 6 player battalions
            out[#out + 1] = "  -- PlayerBattalions Snapshot --"
            local b_idx = 0
            array_foreach(batts, function(_, elem)
                local b = elem_get(elem)
                if b and is_valid(b) and not is_cdo(b) and b_idx < 6 then
                    b_idx = b_idx + 1
                    local rs_out, ws_out = {}, {}
                    local ok_rs = pcall(function() b["Get Reinforcements Scale"](b, rs_out) end)
                    local ok_ws = pcall(function() b["Get Wounds Scale"](b, ws_out) end)
                    local rs_s = ok_rs and to_str(rs_out.Scale) or "err"
                    local ws_s = ok_ws and to_str(ws_out.Scale) or "err"
                    out[#out + 1] = string.format("    B[%d] %s soldiers=%s/%s rTime=%s wTime=%s convoyDelay=%s nextConvoy=%s unitH=%s timerInt=%s rScale=%s wScale=%s",
                        b_idx, safe_name(b),
                        to_str(get_uprop(b, "SoldiersCurrentCount")),
                        to_str(get_uprop(b, "SoldiersMaxCount")),
                        to_str(get_uprop(b, "ReinforcementsTimeLogistic")),
                        to_str(get_uprop(b, "WoundsTimeFortitude")),
                        to_str(get_uprop(b, "SupplyConvoyDelay")),
                        to_str(get_uprop(b, "NextSupplyConvoyTime")),
                        to_str(get_uprop(b, "UnitTimeInHours")),
                        to_str(get_uprop(b, "TimerInt")),
                        rs_s, ws_s)
                end
            end)
        else
            out[#out + 1] = "  Battalion[1]: none found"
        end
    end

    out[#out + 1] = "  -- City Reinforce Links --"
    for i = 1, math.min(#ctx.cities, 6) do
        local ci = ctx.cities[i]
        if is_valid(ci.actor) then
            local cu = get_uprop(ci.actor, "CityUnit")
            local ru = get_uprop(ci.actor, "ReinforceUnit")
            local fu = get_uprop(ci.actor, "FieldUnits")
            out[#out + 1] = string.format("    C[%d] %s reservists=%s CityUnit=%s ReinforceUnit=%s FieldUnits=%d",
                i, ci.displayName,
                to_str(get_uprop(ci.actor, "ReservistsCount")),
                (cu and is_valid(cu)) and safe_name(cu) or "nil",
                (ru and is_valid(ru)) and safe_name(ru) or "nil",
                arr_len_safe(fu))
        end
    end

    -- Keep diagnostics clean without listing 227 UI element widgets
    return table.concat(out, "\n") .. "\n"
end

local build_catalog

local function execute_command(ctx, cmd)
    local action = cmd.action or ""
    if action == "" then return "Empty command." end

    if action == "refresh_diagnostics" then
        pending_diag_text = build_diagnostics_text(ctx)
        return "Diagnostics refreshed (ipc/diagnostics.txt)."
    end

    if action == "toggle_console" then
        if ctx.hud and is_valid(ctx.hud) then
            console_visible = not console_visible
            local ok = pcall(function() ctx.hud:ShowConsole(console_visible) end)
            return ok and (console_visible and "Dev console opened." or "Dev console hidden.") or "ShowConsole failed."
        end
        return "No active TCR_GlobalMapHUD_C found."
    end

    if action == "run_console_cmd" then
        local text = cmd.text or ""
        if text == "" then return "Enter a console command first." end
        local mgr = find_live_first("AC_ConsoleCommandManager_C")
        if mgr then
            local ok = pcall(function() mgr:ExecuteCommand(text) end)
            return ok and ("Executed: " .. text) or "ExecuteCommand failed."
        end
        return "AC_ConsoleCommandManager_C not found."
    end

    if not ctx.in_global_map then return "Load into the Global Campaign map first." end

    if action == "unlock_all_research_player" then
        if not ctx.gs or not is_valid(ctx.gs) then return "GameState unavailable." end
        if ctx.player_faction == "" then return "Player faction not detected." end
        local ok, widgets = pcall(FindAllOf, "TCR_WidgetResearchElement_C")
        if not ok or not widgets then return "Research tree widgets not found (open Research screen once first)." end

        local live_widgets = {}
        local seen_tech = {}
        local ordered_techs = {}
        local function add_tech(name)
            local nm = tostring(name or "")
            local nl = string.lower(nm)
            if nm ~= "" and nl ~= "none" and not seen_tech[nl] then
                seen_tech[nl] = true
                ordered_techs[#ordered_techs + 1] = nm
            end
        end

        local fstructs = ctx.player_faction_structs or {}
        local existing_set = {}
        for _, entry in ipairs(fstructs) do
            local rc = get_sfield(entry.ref, "researchescomplete")
            if rc then
                array_foreach(rc, function(_, elem)
                    local nm = to_str(elem_get(elem))
                    local nl = string.lower(nm)
                    if nm ~= "" and nl ~= "none" then
                        existing_set[nl] = true
                        add_tech(nm)
                    end
                end)
            end
        end

        local added_from_ui = 0
        for _, w in ipairs(widgets) do
            if is_live_widget(w) then
                live_widgets[#live_widgets + 1] = w
                local rname = to_str(get_uprop(w, "Research Name"))
                if rname ~= "" and string.lower(rname) ~= "none" and not seen_tech[string.lower(rname)] then
                    added_from_ui = added_from_ui + 1
                    add_tech(rname)
                end
            end
        end

        local merged_fnames = {}
        for _, nm in ipairs(ordered_techs) do
            merged_fnames[#merged_fnames + 1] = make_fname(nm)
        end

        local direct_ok = #fstructs > 0
        for _, entry in ipairs(fstructs) do
            local ok_w = pcall(function() entry.ref[F_RESEARCHES_COMPLETE] = merged_fnames end)
            if not ok_w then
                set_sfield(entry.ref, "researchescomplete", merged_fnames)
            end
            local rc = get_sfield(entry.ref, "researchescomplete")
            if not rc or get_array_len(rc) < #merged_fnames then
                direct_ok = false
            end
        end

        local fac_fn = make_fname(ctx.player_faction)
        for _, nm in ipairs(ordered_techs) do
            if not existing_set[string.lower(nm)] then
                local fn_r = make_fname(nm)
                if not direct_ok then
                    pcall(function() ctx.gs:AddResearch(fac_fn, fn_r) end)
                end
                if ctx.gi and is_valid(ctx.gi) then
                    pcall(function() ctx.gi:AddResearcheData(fn_r) end)
                end
            end
        end

        for _, w in ipairs(live_widgets) do
            pcall(function() w:UpdateResearch() end)
            if toggles.unlockResearchYear then
                set_uprop(w, "Year", 0)
                set_uprop(w, "Blocked", false)
                set_uprop(w, "bForceUnlocked", true)
            end
        end

        local counts = {}
        for _, entry in ipairs(fstructs) do
            local rc = get_sfield(entry.ref, "researchescomplete")
            counts[#counts + 1] = tostring(entry.tag) .. "=" .. tostring(rc and get_array_len(rc) or -1)
        end
        local msg = string.format("Unlocked +%d tech(s) for %s (ResearchesComplete: %s; AI unaffected).",
            added_from_ui, ctx.player_faction, (#counts > 0 and table.concat(counts, ", ") or "none"))
        enqueue_log(msg)
        return msg
    end

    if action == "finish_all_timers" then
        local filter = cmd.kind
        if filter == "" then filter = nil end
        local n, already = finish_all_active(ctx, filter)
        if n == 0 and already > 0 then
            return string.format("%d active timer(s) already at <= 1h (unpause 1 in-game hour).", already)
        end
        if n == 0 then
            pending_diag_text = build_diagnostics_text(ctx)
            return "No active timers found (diagnostics refreshed)."
        end
        if already > 0 then
            return string.format("Set %d timer(s) to 1h / 1d (law) (%d already capped).", n, already)
        end
        return string.format("Set %d active timer(s) to 1h / 1d (law).", n)
    end

    if action == "finish_job" then
        local kind = cmd.kind or ""
        local idx = to_num(cmd.index, 0)
        if kind == "research" then
            write_active_research_time(ctx, 1.0)
            return "Active research set to 1 hour."
        elseif kind == "law" and ctx.gi then
            local _, msg = complete_active_law(ctx)
            return msg
        elseif kind == "construction" then
            local ci = find_city_info(ctx, cmd.cityMap)
            if ci and idx > 0 then
                local ctimes = get_uprop(ci.actor, "ConstructionsTime")
                local ok = false
                if ctimes then
                    array_foreach(ctimes, function(i, elem)
                        if i == idx then ok = array_set_float(ctimes, i, elem, 1.0); return true end
                    end)
                end
                return ok and "Construction set to 1 hour." or "Construction not found."
            end
        elseif kind == "production" then
            local ci = find_city_info(ctx, cmd.cityMap)
            if ci and idx > 0 then
                local ptimes = get_uprop(ci.actor, "ProductionsTime")
                local ok = false
                if ptimes then
                    array_foreach(ptimes, function(i, elem)
                        if i == idx then ok = array_set_float(ptimes, i, elem, 1.0); return true end
                    end)
                end
                return ok and "Production batch set to 1 hour." or "Production line not found."
            end
        end
        return "Job not found."
    end

    if action == "add_points" then
        local stat = cmd.stat or "politic"
        local delta = clamp_int(to_num(cmd.amount, 0), -100000, 1000000)
        if not ctx.ps then return "PlayerState unavailable." end
        local prop_map = {
            politic = "PlayerState_PoliticPoints",
            stability = "PlayerState_StabilityPoints",
            authority = "PlayerState_AuthorityPoints",
            dictatorship = "PlayerState_DictatorShip",
        }
        local fn_map = {
            politic = "Add Politic Points",
            stability = "Add Stability Points",
            authority = "Add Authority Points",
        }
        local prop = prop_map[stat]
        if not prop then return "Unknown stat: " .. tostring(stat) end
        local cur = to_num(get_uprop(ctx.ps, prop), 0)
        local fn_name = fn_map[stat]
        if fn_name then
            pcall(function() ctx.ps[fn_name](ctx.ps, delta + 0.0) end)
            local after_fn = to_num(get_uprop(ctx.ps, prop), cur)
            if after_fn ~= cur then
                if ctx.gi then set_uprop(ctx.gi, prop, after_fn) end
                return string.format("%s: %d -> %d", stat, cur, after_fn)
            end
        end
        local nv = cur + delta
        set_uprop(ctx.ps, prop, nv)
        if ctx.gi then set_uprop(ctx.gi, prop, nv) end
        return string.format("%s: %d -> %d", stat, cur, nv)
    end

    if action == "modify_cargo" then
        local item_id = cmd.itemId or ""
        local amount = to_num(cmd.amount, 0)
        local mode = cmd.mode or "add_national"
        if item_id == "" or #ctx.cities == 0 then return "No item or owned cities found." end
        local ok_cnt, fail_cnt = 0, 0
        local last_err = ""
        if mode == "set_city" or mode == "add_city" then
            local ci = find_city_info(ctx, cmd.cityMap)
            if not ci then return "City not found." end
            local cur = city_get_cargo_count(ci.actor, item_id)
            local target = (mode == "set_city") and amount or (cur + amount)
            local ok, why = city_modify_cargo(ctx, ci, item_id, target)
            if ok then ok_cnt = ok_cnt + 1 else fail_cnt = fail_cnt + 1; last_err = why end
        elseif mode == "add_each" or mode == "set_each" then
            for _, ci in ipairs(ctx.cities) do
                if is_valid(ci.actor) then
                    local cur = city_get_cargo_count(ci.actor, item_id)
                    local target = (mode == "set_each") and amount or (cur + amount)
                    local ok, why = city_modify_cargo(ctx, ci, item_id, target)
                    if ok then ok_cnt = ok_cnt + 1 else fail_cnt = fail_cnt + 1; last_err = why end
                end
            end
        else
            local n = #ctx.cities
            local per = math.floor(amount / n)
            local rem = amount - per * n
            for i, ci in ipairs(ctx.cities) do
                local share = per + ((i <= rem) and 1 or 0)
                if share ~= 0 and is_valid(ci.actor) then
                    local cur = city_get_cargo_count(ci.actor, item_id)
                    local ok, why = city_modify_cargo(ctx, ci, item_id, cur + share)
                    if ok then ok_cnt = ok_cnt + 1 else fail_cnt = fail_cnt + 1; last_err = why end
                end
            end
        end
        refresh_hud(ctx)
        if fail_cnt > 0 then return string.format("%s: %d ok, %d skipped (%s)", item_id, ok_cnt, fail_cnt, last_err) end
        return string.format("Updated %s across %d city/cities.", item_id, ok_cnt)
    end

    if action == "grant_pack" then
        local req = string.lower(cmd.pack or "auto")
        local chosen = req
        if req == "auto" then
            local bloc = FACTION_BLOC[string.lower(ctx.player_faction)]
            if bloc == "west" then chosen = "west"
            elseif bloc == "east" then chosen = "east"
            else chosen = "combined" end
        end

        local merged = {}
        local item_count = 0
        local function add_list(lst)
            for i = 1, #lst do
                local e = lst[i]
                local key = string.lower(e.id)
                if not merged[key] then
                    merged[key] = { id = e.id, qty = e.qty }
                    item_count = item_count + 1
                elseif e.qty > merged[key].qty then
                    merged[key].qty = e.qty
                end
            end
        end
        if chosen == "west" then
            add_list(BEST_WEST)
        elseif chosen == "east" then
            add_list(BEST_EAST)
        else
            chosen = "combined"
            add_list(BEST_WEST)
            add_list(BEST_EAST)
            add_list({ { id = "Uniform_Rebels_V", qty = 10000 } })
        end

        local mode = cmd.mode or "add_capital"
        local targets = {}
        if mode == "add_capital" then
            local cap = nil
            for _, ci in ipairs(ctx.cities) do
                if ci.isCapital and is_valid(ci.actor) then cap = ci; break end
            end
            if not cap then
                for _, ci in ipairs(ctx.cities) do
                    if is_valid(ci.actor) then cap = ci; break end
                end
            end
            if cap then targets[1] = cap end
        elseif mode == "add_city" then
            local ci = find_city_info(ctx, cmd.cityMap)
            if ci then targets[1] = ci end
        else
            for _, ci in ipairs(ctx.cities) do
                if is_valid(ci.actor) then targets[#targets + 1] = ci end
            end
        end
        if #targets == 0 then return "No valid target cities found." end

        local total_updates = 0
        local n = #targets
        for i, ci in ipairs(targets) do
            local want = {}
            for key, e in pairs(merged) do
                local share = e.qty
                if mode == "add_national" and n > 1 then
                    local per = math.floor(e.qty / n)
                    local rem = e.qty - per * n
                    share = math.max(1, per + ((i <= rem) and 1 or 0))
                end
                want[key] = { id = e.id, delta = share }
            end
            total_updates = total_updates + city_bulk_add(ctx, ci, want)
        end
        refresh_hud(ctx)
        return string.format("Best of the Best (%s): spawned %d elite items to %d town(s) (%d updates).",
            string.upper(chosen), item_count, #targets, total_updates)
    end

    if action == "grant_bulk" then
        local amount = clamp_int(to_num(cmd.amount, 100000), -9999999, 9999999)
        local mode = cmd.mode or "add_each"
        local item_ids = {}
        if cmd.preset == "all_resources" then
            item_ids = ALL_RESOURCES
        elseif cmd.preset == "all_items" then
            local cat = build_catalog(ctx)
            for i = 1, #cat do
                local id = cat[i]
                if not LEGACY_ITEMS[string.lower(id)] then
                    item_ids[#item_ids + 1] = id
                end
            end
        elseif type(cmd.items) == "table" and #cmd.items > 0 then
            for i = 1, #cmd.items do
                local id = tostring(cmd.items[i] or "")
                if id ~= "" then item_ids[#item_ids + 1] = id end
            end
        end
        if #item_ids == 0 or #ctx.cities == 0 then
            return "No matching items or owned cities."
        end

        local targets = {}
        if mode == "add_city" then
            local ci = find_city_info(ctx, cmd.cityMap)
            if not ci then return "City not found." end
            targets[1] = ci
        else
            for _, ci in ipairs(ctx.cities) do
                if is_valid(ci.actor) then targets[#targets + 1] = ci end
            end
        end
        if #targets == 0 then return "No valid target cities." end

        local total_updates = 0
        local n = #targets
        for i, ci in ipairs(targets) do
            local share = amount
            if mode == "add_national" then
                local per = math.floor(amount / n)
                local rem = amount - per * n
                share = per + ((i <= rem) and 1 or 0)
            end
            if share ~= 0 then
                local want = {}
                for j = 1, #item_ids do
                    local id = item_ids[j]
                    want[string.lower(id)] = { id = id, delta = share }
                end
                total_updates = total_updates + city_bulk_add(ctx, ci, want)
            end
        end
        refresh_hud(ctx)
        return string.format("Granted %+d of %d item(s) across %d town(s) (%d updates).", amount, #item_ids, #targets, total_updates)
    end

    if action == "grant_core_supplies" then
        local amount = clamp_int(to_num(cmd.amount, 5000), 1, 1000000)
        local ok_cnt = 0
        local n = #ctx.cities
        if n == 0 then return "No owned cities." end
        for _, item_id in ipairs(CORE_SUPPLIES) do
            local per = math.floor(amount / n)
            local rem = amount - per * n
            for i, ci in ipairs(ctx.cities) do
                local share = per + ((i <= rem) and 1 or 0)
                if is_valid(ci.actor) then
                    local cur = city_get_cargo_count(ci.actor, item_id)
                    if city_modify_cargo(ctx, ci, item_id, cur + share) then ok_cnt = ok_cnt + 1 end
                end
            end
        end
        refresh_hud(ctx)
        return string.format("Granted +%d core supplies (%d updates).", amount, ok_cnt)
    end

    if action == "city_boost" then
        local boost = cmd.boost or ""
        local amount = clamp_int(to_num(cmd.amount, 500), 1, 999999)
        local targets = {}
        if cmd.cityMap and cmd.cityMap ~= "" then
            local ci = find_city_info(ctx, cmd.cityMap)
            if not ci then return "City not found." end
            targets[1] = ci
        else
            targets = ctx.cities
        end
        local touched = 0
        for _, ci in ipairs(targets) do
            local c = ci.actor
            if is_valid(c) then
                if boost == "zero_hunger" then
                    if set_uprop(c, "HungryLevel", 0) then touched = touched + 1 end
                elseif boost == "max_happiness" then
                    if set_uprop(c, "HappyPeople", 100) then touched = touched + 1 end
                elseif boost == "add_population" then
                    local cur = to_num(get_uprop(c, "PeoplesCount"), 0)
                    if set_uprop(c, "PeoplesCount", cur + amount) then touched = touched + 1 end
                elseif boost == "add_reservists" then
                    local rc = to_num(get_uprop(c, "ReservistsCount"), 0)
                    set_uprop(c, "ReservistsCount", rc + amount)
                    local cur = city_get_cargo_count(c, "Reservists")
                    city_modify_cargo(ctx, ci, "Reservists", cur + amount)
                    touched = touched + 1
                end
            end
        end
        if boost == "add_reservists" then refresh_hud(ctx) end
        return string.format("Applied '%s' to %d city/cities.", boost, touched)
    end

    if action == "replenish_armies" then
        if not ctx.pc or not is_valid(ctx.pc) then return "PlayerController not available." end
        local before_c, _, _, batt_cnt = replenish_player_forces(ctx, 25, true)
        local batts = get_uprop(ctx.pc, "PlayerBattalions")
        if batts then
            array_foreach(batts, function(_, elem)
                local batt = elem_get(elem)
                if batt and is_valid(batt) and not is_cdo(batt) then
                    pcall(function() ctx.pc["Supply Player Army"](ctx.pc, batt) end)
                    pcall(function() batt:UpdateWidget() end)
                end
            end)
        end
        local after_c, max_c = sum_battalion_soldiers(ctx)
        local msg = string.format("Replenished %d battalion(s): %d -> %d / %d soldiers (+%d).",
            batt_cnt, before_c, after_c, max_c, after_c - before_c)
        enqueue_log(msg)
        return msg
    end

    if action == "resupply_armies" then
        if not ctx.pc then return "PlayerController not available." end
        local batts = get_uprop(ctx.pc, "PlayerBattalions")
        if not batts then return "PlayerBattalions not found." end
        local ok_cnt, total_cnt = 0, 0
        array_foreach(batts, function(_, elem)
            local batt = elem_get(elem)
            if batt and is_valid(batt) and not is_cdo(batt) then
                total_cnt = total_cnt + 1
                if pcall(function() ctx.pc["Supply Player Army"](ctx.pc, batt) end) then
                    ok_cnt = ok_cnt + 1
                end
            end
        end)
        if total_cnt == 0 then return "No active player battalions found." end
        return string.format("Resupplied %d/%d player battalion(s).", ok_cnt, total_cnt)
    end

    return "Unknown command: " .. tostring(action)
end

-- ============================================================
-- Snapshot Builder (runs on GameThread; returns plain Lua table)
-- ============================================================
build_catalog = function(ctx)
    if cached_catalog and #cached_catalog > 0 then return cached_catalog end
    if not ctx.gi or not is_valid(ctx.gi) then return make_array({}) end
    local prices = get_uprop(ctx.gi, "WorldTradePrices")
    if not prices then return make_array({}) end
    local list = make_array({})
    local seen = {}
    array_foreach(prices, function(_, elem)
        local row = elem_get(elem)
        if row then
            local nm = read_nc_row(row)
            if nm ~= "" and nm ~= "None" and not seen[nm] then
                seen[nm] = true
                list[#list + 1] = nm
            end
        end
    end)
    if #list > 0 then cached_catalog = list end
    return list
end

local function collect_state_table(ctx, read_cargo)
    local st = {
        connected = true,
        inGlobalMap = ctx.in_global_map,
        timestamp = os.time(),
        worldName = ctx.world_name,
        playerFaction = ctx.player_faction,
        playerSide = ctx.player_side,
        daysPassed = (ctx.gi and is_valid(ctx.gi)) and to_num(get_uprop(ctx.gi, "Game_DaysPassed"), 0) or 0,
        politicPoints = (ctx.ps and is_valid(ctx.ps)) and to_num(get_uprop(ctx.ps, "PlayerState_PoliticPoints"), 0) or 0,
        stabilityPoints = (ctx.ps and is_valid(ctx.ps)) and to_num(get_uprop(ctx.ps, "PlayerState_StabilityPoints"), 0) or 0,
        authorityPoints = (ctx.ps and is_valid(ctx.ps)) and to_num(get_uprop(ctx.ps, "PlayerState_AuthorityPoints"), 0) or 0,
        dictatorship = (ctx.ps and is_valid(ctx.ps)) and to_num(get_uprop(ctx.ps, "PlayerState_DictatorShip"), 0) or 0,
        lastCmdId = last_cmd_id,
        lastCmdMsg = last_cmd_msg,
        cities = make_array({}),
        catalog = build_catalog(ctx),
        combat = {
            playerDamage = (ctx.gi and is_valid(ctx.gi)) and to_num(get_uprop(ctx.gi, "Settings_DamagePlayer"), 100) or 100,
            recoil = 0,
            squadDamage = (ctx.gi and is_valid(ctx.gi)) and to_num(get_uprop(ctx.gi, "Settings_DamagePlayer"), 100) or 100,
            enemyDamage = (ctx.gi and is_valid(ctx.gi)) and to_num(get_uprop(ctx.gi, "Settings_DamageEnemy"), 100) or 100,
            fogOfWar = (ctx.gi and is_valid(ctx.gi)) and (get_uprop(ctx.gi, "bGame_FogOfWar") == true) or false,
        },
    }

    if ctx.in_global_map then
        local rname, rtime = read_active_research(ctx)
        if rname ~= "" and rname ~= "None" and rtime > 0 then
            st.activeResearch = { name = rname, hours = rtime }
        end
        if ctx.gi and is_valid(ctx.gi) then
            local law = get_uprop(ctx.gi, "Current Player Law")
            if law ~= nil then
                local lname, lcnt = read_nc_row(law)
                if lname ~= "" and lname ~= "None" and lcnt > 0 then
                    st.activeLaw = { name = lname, hours = lcnt }
                end
            end
        end

        for _, ci in ipairs(ctx.cities) do
            local c = ci.actor
            if is_valid(c) then
                local cargo_map = last_city_cargo[ci.mapName]
                if read_cargo or cargo_map == nil then
                    cargo_map = {}
                    local cargo = get_uprop(c, "CityCargo")
                    if cargo then
                        array_foreach(cargo, function(_, elem)
                            local row = elem_get(elem)
                            if row then
                                local nm, cnt = read_nc_row(row)
                                if nm ~= "" and nm ~= "None" and cnt > 0 then
                                    cargo_map[nm] = cnt
                                end
                            end
                        end)
                    end
                    last_city_cargo[ci.mapName] = cargo_map
                end

                local constructions = make_array({})
                local cnames = get_uprop(c, "Constructions")
                local ctimes = get_uprop(c, "ConstructionsTime")
                if cnames and ctimes then
                    array_foreach(ctimes, function(idx, elem)
                        local nm = to_str(elem_get(array_get(cnames, idx)))
                        local hrs = to_num(elem_get(elem), 0)
                        if nm ~= "" and nm ~= "None" and hrs > 0 then
                            constructions[#constructions + 1] = { index = idx, name = nm, hours = hrs }
                        end
                    end)
                end

                local productions = make_array({})
                local pnames = get_uprop(c, "ProductionInProgress")
                local ptimes = get_uprop(c, "ProductionsTime")
                local peff = get_uprop(c, "ProductionEffectivity")
                local blds = get_uprop(c, "Buildings")
                if pnames and ptimes then
                    array_foreach(ptimes, function(idx, elem)
                        local nm = to_str(elem_get(array_get(pnames, idx)))
                        local hrs = to_num(elem_get(elem), 0)
                        if nm ~= "" and nm ~= "None" and hrs > 0 then
                            local fac = blds and to_str(elem_get(array_get(blds, idx))) or "Factory"
                            local eff = peff and to_num(elem_get(array_get(peff, idx)), 0) or 0
                            productions[#productions + 1] = { index = idx, facility = fac, item = nm, hours = hrs, efficiency = eff }
                        end
                    end)
                end

                st.cities[#st.cities + 1] = {
                    mapName = ci.mapName,
                    displayName = ci.displayName,
                    isCapital = ci.isCapital,
                    population = to_num(get_uprop(c, "PeoplesCount"), 0),
                    reservistsCount = to_num(get_uprop(c, "ReservistsCount"), 0),
                    happiness = to_num(get_uprop(c, "HappyPeople"), 0),
                    hunger = to_num(get_uprop(c, "HungryLevel"), 0),
                    cargo = cargo_map,
                    constructions = constructions,
                    productions = productions,
                }
            end
        end
    end
    return st
end

-- ============================================================
-- Background Async Loop (ALL disk I/O + JSON runs here!)
-- ============================================================
local function load_toggles_bg()
    local raw = read_file(IPC_DIR .. "\\toggles.json")
    if not raw or raw == "" or raw == last_toggles_raw then return end
    local parsed = json_decode(raw)
    if type(parsed) ~= "table" then return end
    last_toggles_raw = raw
    for k, v in pairs(parsed) do
        if toggles[k] ~= nil then toggles[k] = v end
    end
end

local function load_ui_bg()
    local raw = read_file(IPC_DIR .. "\\ui.json")
    if not raw or raw == "" or raw == last_ui_raw then return end
    local parsed = json_decode(raw)
    if type(parsed) ~= "table" then return end
    last_ui_raw = raw
    ui_state.visible = (parsed.visible == true)
    ui_state.tab = tostring(parsed.tab or "repeatables")
    ui_state.ts = to_num(parsed.ts, 0)
end

local function read_cmd_bg()
    local path = IPC_DIR .. "\\cmd.json"
    local raw = read_file(path)
    if not raw or raw == "" then return nil end
    pcall(os.remove, path)
    local cmd = json_decode(raw)
    if type(cmd) ~= "table" then return nil end
    local id = tostring(cmd.id or "")
    if id ~= "" and id == last_cmd_id then return nil end
    last_cmd_id = id
    return cmd
end

enqueue_log("TCRLiveCheat Zero-Lag loaded! IPC_DIR=" .. tostring(IPC_DIR))
flush_logs()

LoopAsync(400, function()
    -- 1. Flush any data collected on the previous GameThread tick (100% off GameThread!)
    if pending_state_table ~= nil then
        local st = pending_state_table
        pending_state_table = nil
        local ok, enc = pcall(json_encode, st)
        if ok and enc then
            write_atomic(IPC_DIR .. "\\state.json", enc)
        end
    end
    if pending_diag_text ~= nil then
        local txt = pending_diag_text
        pending_diag_text = nil
        write_atomic(IPC_DIR .. "\\diagnostics.txt", txt)
    end
    flush_logs()

    -- 2. Poll control files on background thread
    pcall(load_toggles_bg)
    pcall(load_ui_bg)
    local cmd = read_cmd_bg()
    local now = os.time()

    local ui_alive = ui_state.visible and (now - ui_state.ts) <= 6
    local ui_just_opened = ui_alive and not prev_ui_alive
    prev_ui_alive = ui_alive
    local need_toggles = has_any_active_toggle() and (now - last_timer_tick) >= 2.5
    local need_state = (cmd ~= nil)
        or ui_just_opened
        or (ui_alive and (now - last_state_write) >= 1.5)
        or ((now - last_state_write) >= 15)

    -- Zero GameThread overhead when idle!
    if cmd == nil and not need_toggles and not need_state then
        return false
    end

    if tick_busy then return false end
    tick_busy = true

    local need_cargo = (cmd ~= nil and (cmd.action == "modify_cargo" or cmd.action == "grant_bulk" or cmd.action == "grant_pack" or cmd.action == "grant_core_supplies" or cmd.action == "city_boost"))
        or (not have_sent_first_cargo)
        or (ui_alive and ui_state.tab == "resources" and (now - last_cargo_read) >= 3)

    if need_toggles then last_timer_tick = now end
    if need_state then last_state_write = now end
    if need_cargo then last_cargo_read = now end

    ExecuteInGameThread(function()
        local ok, err = pcall(function()
            local ctx = ensure_context(now)

            if ctx.in_global_map and (not diagnostics_written or diag_context_world ~= ctx.world_name) then
                diagnostics_written = true
                diag_context_world = ctx.world_name
                pending_diag_text = build_diagnostics_text(ctx)
            end

            if cmd ~= nil then
                local cok, cmsg = pcall(execute_command, ctx, cmd)
                last_cmd_msg = cok and tostring(cmsg) or ("Error: " .. tostring(cmsg))
                enqueue_log("CMD [" .. tostring(cmd.action) .. "] -> " .. last_cmd_msg)
            end

            if need_toggles then
                apply_toggles(ctx, now)
            end

            if need_state then
                pending_state_table = collect_state_table(ctx, need_cargo)
                if ctx.in_global_map and need_cargo then
                    have_sent_first_cargo = true
                end
            end
        end)
        if not ok then
            enqueue_log("Tick error: " .. tostring(err))
        end
        tick_busy = false
    end)

    return false
end)
