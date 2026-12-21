-- Offline export of the QuestieDB Forever data (raw base + Static Corrections) to JSON,
-- for build_addon_data.py. Runs under texlua (Lua 5.3).
-- The QuestieDB files are treated as data: every file runs in a sandbox with no io/os/load access.
--
-- Usage: texlua questie_export.lua <QuestieDB dir> <out.json>

local root, outPath = arg[1], arg[2]
local report = {}
local function note(msg) report[#report + 1] = msg io.stderr:write(msg, "\n") end

-- ---------------------------------------------------------------------------
-- Sandbox
-- ---------------------------------------------------------------------------
local function readFile(path)
    local f = assert(io.open(path, "rb"))
    local s = f:read("a")
    f:close()
    return s
end

-- A permissive "anything" value for modules we don't care about.
local function lenient(name)
    local t = {}
    return setmetatable(t, {
        __index = function(self, k)
            local v = lenient(name .. "." .. tostring(k))
            rawset(self, k, v)
            return v
        end,
        __call = function() return nil end,
    })
end

local modules = {}
local function module(name)
    local m = modules[name]
    if not m then
        m = lenient(name)
        modules[name] = m
    end
    return m
end

local QuestieLoader = {
    ImportModule = function(_, name) return module(name) end,
    CreateModule = function(_, name) return module(name) end,
}

local function sandbox()
    local env = {
        pairs = pairs, ipairs = ipairs, next = next, type = type, tostring = tostring, tonumber = tonumber,
        select = select, error = error, assert = assert, pcall = pcall, rawget = rawget, rawset = rawset,
        setmetatable = setmetatable, getmetatable = getmetatable, unpack = table.unpack,
        string = string, table = table, math = math,
        QuestieLoader = QuestieLoader,
        UnitFactionGroup = function() return "Alliance", "Alliance" end,
        UnitClassBase = function() return "PRIEST", 5 end,
        UnitRace = function() return "Gnome", "Gnome", 7 end,
        UnitClass = function() return "Priest", "PRIEST", 5 end,
        GetLocale = function() return "enUS" end,
        bit = { band = function(a, b) return a & b end, bor = function(a, b) return a | b end },
        Questie = lenient("Questie"),
        WOW_PROJECT_ID = 0, WOW_PROJECT_CLASSIC = 2, WOW_PROJECT_MAINLINE = 1,
    }
    env._G = env
    return env
end

local function runFile(path, ...)
    local src = readFile(path)
    local chunk, err = load(src, "@" .. path, "t", sandbox())
    if not chunk then error(err) end
    return chunk(...)
end

local function loadDataString(s)
    local chunk = assert(load(s, "=data", "t", {}))
    return chunk()
end

-- ---------------------------------------------------------------------------
-- Enums
-- ---------------------------------------------------------------------------
local ns = {}
for _, f in ipairs({ "constants", "items", "quests", "professions", "factions", "zones", "phases", "icons",
    "waypoints", "expansions" }) do
    local ok, err = pcall(runFile, root .. "/src/corrections/enum/" .. f .. ".lua", "QuestieDB", ns)
    if not ok then note("enum " .. f .. ": " .. tostring(err)) end
end
local Enum = ns.Enum or {}
local function zeroDefault(t)
    return setmetatable(t or {}, { __index = function() return 0 end })
end
local fe = Enum.byExpansion and Enum.byExpansion.Forever or {}
local ce = Enum.byExpansion and Enum.byExpansion.Classic or {}

local QuestieDB = module("QuestieDB")
QuestieDB.raceKeys = zeroDefault(fe.raceKeys or ce.raceKeys)
QuestieDB.classKeys = zeroDefault(ce.classKeys)
QuestieDB.sortKeys = zeroDefault(Enum.sortKeys)
QuestieDB.specialFlags = zeroDefault(Enum.specialFlags)
QuestieDB.questFlags = zeroDefault(Enum.questFlags)
QuestieDB.factionIDs = zeroDefault(Enum.factionIDs)
QuestieDB.npcFlags = zeroDefault(fe.npcFlags)
QuestieDB.itemClasses = zeroDefault(Enum.itemClasses)
QuestieDB.waypointPresets = zeroDefault(Enum.waypointPresets)
module("ZoneDB").zoneIDs = zeroDefault(Enum.zoneIDs)
module("QuestieProfessions").professionKeys = zeroDefault(Enum.professionKeys)
module("QuestieProfessions").specializationKeys = zeroDefault(Enum.specializationKeys)
module("QuestieProfessions").rankNames = zeroDefault(Enum.rankNames)

-- ---------------------------------------------------------------------------
-- Raw base
-- ---------------------------------------------------------------------------
local db = {}
for kind, file in pairs({ quest = "foreverQuestDB", npc = "foreverNpcDB", object = "foreverObjectDB", item = "foreverItemDB" }) do
    runFile(root .. "/data/Forever/" .. file .. ".lua")
    local field = kind .. "Data"
    db[kind] = loadDataString(QuestieDB[field])
    QuestieDB[field] = nil
end

-- Keys with _add / _remove aliases encoded as strings.
local function aliasKeys(keys)
    return setmetatable({}, { __index = function(_, k)
        if keys[k] then return keys[k] end
        local base, op = tostring(k):match("^(.-)_(add)$")
        if not base then base, op = tostring(k):match("^(.-)_(remove)$") end
        if base and keys[base] then return op .. ":" .. keys[base] end
        return nil
    end })
end
local rawKeys = {
    quest = QuestieDB.questKeys, npc = QuestieDB.npcKeys, object = QuestieDB.objectKeys, item = QuestieDB.itemKeys,
}
QuestieDB.questKeys = aliasKeys(rawKeys.quest)
QuestieDB.npcKeys = aliasKeys(rawKeys.npc)
QuestieDB.objectKeys = aliasKeys(rawKeys.object)
QuestieDB.itemKeys = aliasKeys(rawKeys.item)

-- ---------------------------------------------------------------------------
-- Corrections
-- ---------------------------------------------------------------------------
local function repr(v)
    if type(v) ~= "table" then return tostring(v) end
    local parts = {}
    for i = 1, #v do parts[#parts + 1] = repr(v[i]) end
    return "{" .. table.concat(parts, ",") .. "}"
end

local function appendUnique(dst, src)
    local seen = {}
    for _, v in ipairs(dst) do seen[repr(v)] = true end
    for _, v in ipairs(src) do
        local r = repr(v)
        if not seen[r] then dst[#dst + 1] = v seen[r] = true end
    end
    return dst
end

-- Group-shaped fields: questgivers, objectives, spawn lists ({[group or zone] = list}).
local GROUPED = {
    quest = { [2] = true, [3] = true, [10] = true },
    npc = { [7] = true, [8] = true },
    object = { [4] = true, [7] = true },
    item = {},
}

local function addInto(kind, idx, dst, src)
    if GROUPED[kind][idx] then
        for k, v in pairs(src) do
            if type(v) == "table" then dst[k] = appendUnique(type(dst[k]) == "table" and dst[k] or {}, v) end
        end
        return dst
    end
    return appendUnique(dst, src)
end

local function removeFrom(kind, idx, dst, src)
    if type(dst) ~= "table" then return dst end
    local function without(list, drop)
        local d = {}
        for _, v in ipairs(drop) do d[repr(v)] = true end
        local out = {}
        for _, v in ipairs(list) do if not d[repr(v)] then out[#out + 1] = v end end
        return out
    end
    if GROUPED[kind][idx] then
        for k, v in pairs(src) do
            if type(v) == "table" and type(dst[k]) == "table" then dst[k] = without(dst[k], v) end
        end
        return dst
    end
    return without(dst, src)
end

local applied = {}
local function apply(kind, name, tbl)
    if type(tbl) ~= "table" then return end
    local target = db[kind]
    local n = 0
    for id, row in pairs(tbl) do
        if type(id) == "number" and type(row) == "table" then
            local e = target[id]
            if not e then e = {} target[id] = e end
            for k, v in pairs(row) do
                if type(k) == "number" then
                    if type(v) == "table" and next(v) == nil then e[k] = nil else e[k] = v end
                elseif type(k) == "string" then
                    local op, idx = k:match("^(%a+):(%d+)$")
                    idx = tonumber(idx)
                    if op == "add" and type(v) == "table" then
                        e[idx] = addInto(kind, idx, type(e[idx]) == "table" and e[idx] or {}, v)
                    elseif op == "remove" and type(v) == "table" then
                        e[idx] = removeFrom(kind, idx, e[idx], v)
                    end
                end
            end
            n = n + 1
        end
    end
    applied[#applied + 1] = string.format("%s %s: %d rows", kind, name, n)
end

local function runCorrection(kind, rel, moduleName, fn)
    local path = root .. "/src/corrections/Forever/" .. rel
    local ok, err = pcall(runFile, path)
    if not ok then note("load " .. rel .. ": " .. tostring(err)) return end
    local m = modules[moduleName]
    local f = m and rawget(m, fn)
    if type(f) ~= "function" then note("no " .. moduleName .. ":" .. fn) return end
    local ok2, tbl = pcall(f, m)
    if not ok2 then note("run " .. rel .. " " .. fn .. ": " .. tostring(tbl)) return end
    apply(kind, rel .. ":" .. fn, tbl)
end

-- raw base -> inherited legacy -> generated delta-base -> traces -> authored Forever fixes
local plan = {
    { "quest", "legacy/classicQuestFixes.lua", "QuestieQuestFixes", "Load" },
    { "quest", "legacy/classicQuestFixes.lua", "QuestieQuestFixes", "LoadFactionFixes" },
    { "npc", "legacy/classicNPCFixes.lua", "QuestieNPCFixes", "Load" },
    { "npc", "legacy/classicNPCFixes.lua", "QuestieNPCFixes", "LoadFactionFixes" },
    { "object", "legacy/classicObjectFixes.lua", "QuestieObjectFixes", "Load" },
    { "object", "legacy/classicObjectFixes.lua", "QuestieObjectFixes", "LoadFactionFixes" },
    { "item", "legacy/classicItemFixes.lua", "QuestieItemFixes", "Load" },
    { "quest", "generated/foreverBaseQuest.lua", "ForeverBaseQuest", "Load" },
    { "npc", "generated/foreverBaseNpc.lua", "ForeverBaseNpc", "Load" },
    { "object", "generated/foreverBaseObject.lua", "ForeverBaseObject", "Load" },
    { "item", "generated/foreverBaseItem.lua", "ForeverBaseItem", "Load" },
    { "quest", "traces/foreverQuestTraces.lua", "ForeverQuestTraces", "Load" },
    { "npc", "traces/foreverNpcTraces.lua", "ForeverNpcTraces", "Load" },
    { "object", "traces/foreverObjectTraces.lua", "ForeverObjectTraces", "Load" },
    { "item", "traces/foreverItemTraces.lua", "ForeverItemTraces", "Load" },
    { "quest", "foreverQuestFixes.lua", "ForeverQuestFixes", "Load" },
    { "npc", "foreverNPCFixes.lua", "ForeverNpcFixes", "Load" },
    { "object", "foreverObjectFixes.lua", "ForeverObjectFixes", "Load" },
    { "item", "foreverItemFixes.lua", "ForeverItemFixes", "Load" },
}
for _, p in ipairs(plan) do runCorrection(p[1], p[2], p[3], p[4]) end

-- ---------------------------------------------------------------------------
-- Zones
-- ---------------------------------------------------------------------------
local ZoneDB = module("ZoneDB")
runFile(root .. "/support/Forever/Zones/areaIdToUiMapId.lua")
local areaToUi = loadDataString(rawget(ZoneDB.private, "areaIdToUiMapId"))
local override = rawget(ZoneDB.private, "areaIdToUiMapIdOverride")
if type(override) == "string" then
    for k, v in pairs(loadDataString(override)) do if areaToUi[k] == nil then areaToUi[k] = v end end
end

-- ---------------------------------------------------------------------------
-- JSON out (only the fields the addon build needs)
-- ---------------------------------------------------------------------------
local function enc(v)
    local t = type(v)
    if t == "nil" then return "null" end
    if t == "boolean" then return v and "true" or "false" end
    if t == "number" then
        if v ~= v or v == math.huge or v == -math.huge then return "null" end
        if math.type(v) == "integer" then return tostring(v) end
        return string.format("%.4f", v):gsub("0+$", ""):gsub("%.$", "")
    end
    if t == "string" then
        return '"' .. v:gsub('[%c"\\]', function(c)
            if c == '"' then return '\\"' elseif c == "\\" then return "\\\\" end
            return string.format("\\u%04x", c:byte())
        end) .. '"'
    end
    if t == "table" then
        local n = #v
        local isArr = n > 0
        if isArr then
            for k in pairs(v) do
                if type(k) ~= "number" or k < 1 or k > n or math.type(k) ~= "integer" then isArr = false break end
            end
        end
        local parts = {}
        if isArr then
            for i = 1, n do parts[i] = enc(v[i]) end
            return "[" .. table.concat(parts, ",") .. "]"
        end
        for k, x in pairs(v) do
            if x ~= nil and type(k) ~= "table" then parts[#parts + 1] = enc(tostring(k)) .. ":" .. enc(x) end
        end
        return "{" .. table.concat(parts, ",") .. "}"
    end
    return "null"
end

local function pick(row, keys)
    local o = {}
    for name, idx in pairs(keys) do o[name] = row[idx] end
    return o
end

local function spawnList(m)
    if type(m) ~= "table" then return nil end
    local out = {}
    for zone, pts in pairs(m) do
        if type(pts) == "table" then
            for _, p in ipairs(pts) do
                if type(p) == "table" and type(p[1]) == "number" and type(p[2]) == "number" and p[1] >= 0 then
                    out[#out + 1] = { zone, p[1], p[2] }
                end
            end
        end
    end
    return out
end

local qk, nk, ok_, ik = rawKeys.quest, rawKeys.npc, rawKeys.object, rawKeys.item
local out = { quests = {}, npcs = {}, objects = {}, items = {}, areaToUiMap = areaToUi, applied = applied, report = report }
for id, row in pairs(db.quest) do
    out.quests[tostring(id)] = pick(row, {
        name = qk.name, startedBy = qk.startedBy, finishedBy = qk.finishedBy, requiredLevel = qk.requiredLevel,
        questLevel = qk.questLevel, requiredRaces = qk.requiredRaces, requiredClasses = qk.requiredClasses,
        objectives = qk.objectives, triggerEnd = qk.triggerEnd, preQuestSingle = qk.preQuestSingle,
        preQuestGroup = qk.preQuestGroup, nextQuestInChain = qk.nextQuestInChain, zoneOrSort = qk.zoneOrSort,
        exclusiveTo = qk.exclusiveTo, sourceItemId = qk.sourceItemId, objectivesText = qk.objectivesText,
        breadcrumbForQuestId = qk.breadcrumbForQuestId, breadcrumbs = qk.breadcrumbs,
    })
end
for id, row in pairs(db.npc) do
    local o = pick(row, { name = nk.name, zoneID = nk.zoneID, subName = nk.subName })
    o.spawns = spawnList(row[nk.spawns])
    out.npcs[tostring(id)] = o
end
for id, row in pairs(db.object) do
    local o = pick(row, { name = ok_.name, zoneID = ok_.zoneID })
    o.spawns = spawnList(row[ok_.spawns])
    out.objects[tostring(id)] = o
end
for _, q in pairs(out.quests) do
    local te = q.triggerEnd
    if type(te) == "table" then q.triggerEnd = { te[1], spawnList(te[2]) } end
end
for id, row in pairs(db.item) do
    out.items[tostring(id)] = pick(row, { name = ik.name, npcDrops = ik.npcDrops, objectDrops = ik.objectDrops, startQuest = ik.startQuest })
end

local f = assert(io.open(outPath, "wb"))
f:write(enc(out))
f:close()
io.stderr:write(string.format("quests %d, applied %d correction sets, %d problems\n", (function() local c = 0 for _ in pairs(db.quest) do c = c + 1 end return c end)(), #applied, #report))
