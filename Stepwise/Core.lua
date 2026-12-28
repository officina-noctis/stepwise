-- Stepwise (Stepwise: Forever Leveling Guide): in-game companion for the WoW Forever leveling guide,
-- every race and class of both factions; one route per starting zone, picked from the race.
-- Core: data indexes, quest tracking, quest ID learning, logging, waypoints, events.

local ADDON, ns = ...
local FG = {}
ns.FG = FG
_G.Stepwise = FG

local Data = ns.Data
local floor, abs, format = math.floor, math.abs, string.format
local tinsert, tremove = table.insert, table.remove

FG.LOG_MAX = 3000
FG.HEARTH_SPELLS = { [8690] = true }

-- ---------------------------------------------------------------------------
-- Small helpers
-- ---------------------------------------------------------------------------

local function safe(v)
    if v == nil then return nil end
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

local function norm(s)
    if type(s) ~= "string" then return "" end
    return (s:lower():gsub("[^%w]", ""))
end
FG.norm = norm

-- Letter shown for a step kind: the guide writes Do steps as "C", the addon shows "D".
local KIND_LETTER = { C = "D" }
function FG.KindLetter(k)
    return KIND_LETTER[k] or k
end

function FG:Print(msg, ...)
    if select("#", ...) > 0 then msg = format(msg, ...) end
    print("|cff66ccffStepwise|r: " .. msg)
end

-- The same message again within a few seconds (a step clicked over and over) stays out of the chat.
FG.REPEAT_QUIET = 10
function FG:PrintOnce(msg, ...)
    if select("#", ...) > 0 then msg = format(msg, ...) end
    local t = GetTime and GetTime() or 0
    if self.lastPrinted == msg and t - (self.lastPrintedAt or 0) < self.REPEAT_QUIET then return end
    self.lastPrinted, self.lastPrintedAt = msg, t
    self:Print(msg)
end

local function npcIdFromGuid(guid)
    if type(guid) ~= "string" then return nil end
    local unitType, _, _, _, _, id = strsplit("-", guid)
    if unitType == "Creature" or unitType == "Vehicle" then return tonumber(id) end
    return nil
end

local function round1(v)
    return floor(v * 1000 + 0.5) / 10
end

local function playerPos()
    local ok, map, x, y = pcall(function()
        local m = C_Map.GetBestMapForUnit("player")
        if not m then return nil end
        local p = C_Map.GetPlayerMapPosition(m, "player")
        if not p then return m end
        local px, py = p:GetXY()
        return m, px, py
    end)
    if not ok or not map then return nil end
    if x and y and x > 0 and y > 0 then return map, round1(x), round1(y) end
    return map
end

-- ---------------------------------------------------------------------------
-- Saved variables
-- ---------------------------------------------------------------------------

local function applyDefaults(t, defaults)
    for k, v in pairs(defaults) do
        if type(v) == "table" and type(t[k]) == "table" then
            applyDefaults(t[k], v)   -- keys added by a newer version
        elseif t[k] == nil then
            if type(v) == "table" then
                local copy = {}
                applyDefaults(copy, v)
                t[k] = copy
            else
                t[k] = v
            end
        end
    end
    return t
end

local DB_DEFAULTS = {
    schema = 1,
    learned = {},  -- quest key -> { id, title, how, t }
    log = {},      -- accept / turn-in / unmatched entries, newest last
    maps = {},     -- English zone name -> uiMapID that worked
    ui = {         -- look of the addon, the same on every character (options window, /sw style)
        style = "classic",   -- "classic" or "modern"
        size = "medium",     -- guide window: "small", "medium", "large"
        locked = false,      -- guide window can't be dragged
        minimap = { hide = false, angle = 200 },
        talentTips = true,   -- chat message on level-up: where the new talent point goes
        readyXP = true,      -- line in the guide window: quests ready to turn in and their XP
        lang = nil,          -- guide language: one of FG.LANGS; nil follows the game client
        xpOpen = { ready = true },   -- XP recap: groups shown open (done, ready, todo)
        fontScale = 1,       -- text size of the addon's windows (0.9 to 1.3)
    },
}

local CDB_DEFAULTS = {
    done = {},      -- step id -> true (checked by hand or by an event) / false (forced unchecked)
    turned = {},    -- quest ID -> true, seen turned in on this character
    chapter = nil,
    wp = "auto",    -- "auto", "tomtom", "native", "off"
    shown = true,
    collapsed = false,
    rows = 8,
    pos = nil,
    prep = nil,     -- { id = prep chapter } while a dungeon prep guide is open
    prepDone = {},  -- prep chapter -> true once finished
    ovPage = nil,   -- Overview page open last
}

-- ---------------------------------------------------------------------------
-- Indexes built from Data.lua
-- ---------------------------------------------------------------------------

-- "11–16" -> 11, 16; "33" -> 33, 33; nothing -> 1, 60
function FG.LevelRange(s)
    s = s or ""
    local lo, hi = s:match("(%d+)%D+(%d+)")
    if lo then return tonumber(lo), tonumber(hi) end
    local one = tonumber(s:match("(%d+)") or "")
    if one then return one, one end
    return 1, 60
end

local function keySlug(key) return key and key:match(":(.+)$") end
local function keyPrefix(key) return key and key:match("^(%a+)%d") end
local function keyNum(key) return tonumber(key and key:match("^%a+(%d+)") or "") end

-- Learned IDs whose key no longer exists (the guide moved the quest to another step): move
-- them to the key with the same title slug that has no ID, the closest one in the same chapter
-- when the title repeats. Done once per old key; the old record stays, marked with movedTo.
function FG:MigrateLearned()
    local learned = self.DB.learned
    local taken = {}
    for key, rec in pairs(learned) do
        if Data.quests[key] then taken[key] = true end
        if rec.movedTo then taken[rec.movedTo] = true end
    end
    for key, rec in pairs(learned) do
        if not Data.quests[key] and rec.id and not (rec.movedTo and Data.quests[rec.movedTo]) then
            local slug, prefix, num = keySlug(key), keyPrefix(key), keyNum(key)
            local best, bestScore
            for k, q in pairs(Data.quests) do
                if keySlug(k) == slug and not q.id and not taken[k] then
                    local score = (keyPrefix(k) == prefix and 0 or 100000) + math.abs((keyNum(k) or 0) - (num or 0))
                    if not bestScore or score < bestScore then best, bestScore = k, score end
                end
            end
            if best then
                learned[best] = { id = rec.id, title = rec.title, how = rec.how, t = rec.t, from = key }
                rec.movedTo = best
                taken[best] = true
            end
        end
    end
end

-- Quests accepted or turned in before the guide had a step for them (or under a key that is
-- gone): their ID is in the log with the English title. Link the ones whose title names a
-- single quest of the guide that still has no ID.
function FG:RelinkFromLog()
    local changed = false
    for _, e in ipairs(self.DB.log or {}) do
        if e.id and e.title and not self.keyById[e.id] and (e.ev == "accept" or e.ev == "turnin") then
            local free = {}
            for _, k in ipairs(self.titleIndex[norm(e.title)] or {}) do
                if not self.idByKey[k] then free[#free + 1] = k end
            end
            if #free == 1 then
                local k = free[1]
                self.idByKey[k] = e.id
                self.keyById[e.id] = k
                self.srcByKey[k] = "log"
                self.DB.learned[k] = { id = e.id, title = e.title, how = "log", t = e.t }
                changed = true
            end
        end
    end
    return changed
end

-- Train steps with no written spot point to your class's trainer the build found for them.
function FG:PlaceTrainSteps()
    for _, ch in pairs(Data.chapters) do
        for _, st in ipairs(ch.steps) do
            if st.k == "TR" and st.tc and (not st.c or st.trainSpot) then
                local t = st.tc[self.classToken]
                st.c = t and { { t[1], t[2], t[3] } } or nil
                st.trainSpot = t and true or nil
            end
        end
    end
end

function FG:BuildIndexes()
    self.keySteps = nil    -- rebuilt from the route on the next quest log check
    self.idByKey, self.keyById = {}, {}
    self.titleIndex = {}   -- normalized English title -> { keys }
    self.titleByKey = {}
    self.keyPos = {}       -- key -> global index of the first step naming it
    self.stepById = {}
    self.order = {}        -- global list of steps across the route

    self.srcByKey = {}
    local byRace = {}      -- IDs taken from a race's own copy: they win over a plain key's
    for key, q in pairs(Data.quests) do
        self.titleByKey[key] = q.title
        local n = norm(q.title)
        self.titleIndex[n] = self.titleIndex[n] or {}
        tinsert(self.titleIndex[n], key)
        -- a step that stands for each race's own copy of a quest (The Tome of Valor: human
        -- 1793, dwarf 1794) carries the other races' IDs in q.r
        local raceId = q.r and q.r[self.raceToken or ""]
        local id = raceId or q.id
        if id then
            self.idByKey[key] = id
            if raceId or not byRace[id] then self.keyById[id] = key end
            if raceId then byRace[id] = true end
            self.srcByKey[key] = q.src or "data"
        end
    end
    -- A quest the guide moved to another step gets a new key ("rg032:stuff-em-and-stick-em" ->
    -- "rg123:stuff-em-and-stick-em"): the ID learned under the old key follows it.
    self:MigrateLearned()
    -- IDs learned in game: fill the gaps, and "fix" entries override the database
    for key, rec in pairs(self.DB.learned) do
        if Data.quests[key] and rec.id and (rec.how == "fix" or not self.idByKey[key]) then
            local old = self.idByKey[key]
            if old and self.keyById[old] == key then self.keyById[old] = nil end
            local other = self.keyById[rec.id]
            if other and other ~= key then self.idByKey[other] = nil end
            self.idByKey[key] = rec.id
            self.keyById[rec.id] = key
            self.srcByKey[key] = rec.how
        end
    end
    self:RelinkFromLog()

    -- chapters of the other routes (another race's starting zone) are not part of this guide
    self.routeIndex = {}
    for cid, ch in pairs(Data.chapters) do
        ch.id = cid
        if not ch.prep then ch.index = nil end
    end
    for ci, cid in ipairs(Data.route) do
        local ch = Data.chapters[cid]
        ch.id = cid
        ch.index = ci
        self.routeIndex[cid] = ci
        ch.minLevel, ch.maxLevel = FG.LevelRange(ch.levels)
        for si, step in ipairs(ch.steps) do
            step.chapter = cid
            step.index = si
            tinsert(self.order, step)
            step.gi = #self.order
            self.stepById[step.id] = step
            if step.q then
                for _, key in ipairs(step.q) do
                    if not self.keyPos[key] then self.keyPos[key] = step.gi end
                end
            end
        end
    end
    -- dungeon prep guides: not in the route (self.order), numbered after it so a quest learned
    -- during a prep goes to the prep's key
    local gi = #self.order
    self.prepOrder = {}
    for pi, cid in ipairs(Data.prep or {}) do
        local ch = Data.chapters[cid]
        -- the other faction's prep guides are not part of this guide
        if ch and self:ForFaction(ch.faction) then
            ch.id = cid
            ch.index = pi
            ch.prep = true
            ch.minLevel, ch.maxLevel = FG.LevelRange(ch.levels)
            tinsert(self.prepOrder, cid)
            for si, step in ipairs(ch.steps) do
                step.chapter = cid
                step.index = si
                gi = gi + 1
                step.gi = gi
                self.stepById[step.id] = step
                if step.q then
                    for _, key in ipairs(step.q) do
                        if not self.keyPos[key] then self.keyPos[key] = step.gi end
                    end
                end
            end
        end
    end
end

-- ---------------------------------------------------------------------------
-- Player filters and step state
-- ---------------------------------------------------------------------------

function FG:GuideHasClass(token)
    for _, c in ipairs(Data.classes or {}) do
        if c == token then return true end
    end
    return false
end

-- Races the guide's steps for a class are written for (route.yaml races: Gnome Priest,
-- Dwarf Warrior). nil when the data lists none (every race).
function FG:GuideRaces(token)
    local r = Data.races and Data.races[token]
    if not r or #r == 0 then return nil end
    return r
end

-- The race token as route.yaml writes it: "NightElf" -> "nightelf", "Scourge" -> "undead", and
-- every spelling of the Skyborne -> "skyborne" (Alliance, High Order) or "windshaper" (Horde).
function FG.NormRace(token, faction)
    token = (token or ""):lower():gsub("[^a-z]", "")
    if token:find("windshaper", 1, true) then return "windshaper" end
    if token:find("skyborne", 1, true) then
        return (faction or ""):lower() == "horde" and "windshaper" or "skyborne"
    end
    if token == "scourge" then return "undead" end
    return token
end

-- The character's faction, "alliance" or "horde": the game's, else the race's in the data.
function FG:Faction()
    local rf = Data.raceFaction
    return self.factionToken or rf and rf[self.raceToken or ""] or "alliance"
end

-- A chapter or race of this faction (nil: both, or a guide that has only the Alliance).
function FG:ForFaction(faction)
    return faction == nil or faction == self:Faction()
end

-- A route of this faction: one that a race of the faction follows (every route, without the Horde).
function FG:IsFactionRoute(name)
    local rf = Data.raceFaction
    if not rf then return true end
    for race, r in pairs(Data.raceRoute or {}) do
        if r == name and self:ForFaction(rf[race]) then return true end
    end
    return false
end

-- The route the character follows (each starts in its race's zone: Dun Morogh, Teldrassil,
-- Zephras Isle): set by hand with /sw route, else the race's, else the one of the race the
-- guide pairs with the class, else the main one. Returns the route and why.
function FG:RouteName()
    local routes = Data.routes
    if not routes then return nil end
    local set = self.CDB and self.CDB.route
    if set and routes[set] and self:IsFactionRoute(set) then return set, "set" end
    local rr = Data.raceRoute or {}
    local r = rr[self.raceToken or ""]
    if r and routes[r] then return r, "race" end
    local rf = Data.raceFaction or {}
    for _, race in ipairs((Data.races or {})[self.classToken or ""] or {}) do
        if rr[race] and routes[rr[race]] and self:ForFaction(rf[race]) then return rr[race], "class" end
    end
    local main = Data.mainRoutes and Data.mainRoutes[self:Faction()] or Data.mainRoute
    if main and routes[main] then return main, "default" end
    return next(routes), "default"
end

function FG:ApplyRoute()
    local name, why = self:RouteName()
    if name then
        self.routeName, self.routeWhy = name, why
        Data.route = Data.routes[name]
    end
    return name
end

function FG:InRoute(cid)
    return self.routeIndex ~= nil and self.routeIndex[cid] ~= nil
end

function FG:GuideHasRace(classToken, raceToken)
    local r = self:GuideRaces(classToken)
    if not r then return true end
    for _, x in ipairs(r) do
        if x == raceToken then return true end
    end
    return false
end

function FG:IsVisible(step)
    local f = step.f
    if not f then return true end
    if f.class and not (","..f.class..","):find(","..self.classToken..",", 1, true) then return false end
    if f.race and not (","..f.race..","):find(","..self.raceToken..",", 1, true) then return false end
    return true
end

local function isCheckable(step)
    return step.k ~= "N"
end

local function isBlocking(step)
    return step.k ~= "N" and step.k ~= "S"
end

-- 0 = not taken, 1 = in the quest log, 2 = objectives complete, 3 = turned in, nil = quest ID unknown
function FG:QuestState(key)
    local id = self.idByKey[key]
    if not id then return nil end
    if self.CDB.turned[id] or C_QuestLog.IsQuestFlaggedCompleted(id) then return 3 end
    if C_QuestLog.GetLogIndexForQuestID(id) then
        if (C_QuestLog.ReadyForTurnIn and C_QuestLog.ReadyForTurnIn(id)) or C_QuestLog.IsComplete(id) then
            return 2
        end
        return 1
    end
    return 0
end

local NEED = { A = 1, C = 2, T = 3 }

-- Bit n of a point's objective mask (objective 1 = 1, 2 = 2, 3 = 4, ...).
local function hasBit(mask, n)
    return type(mask) == "number" and floor(mask / 2 ^ (n - 1)) % 2 == 1
end
FG.hasBit = hasBit

local function localizedItemName(id)
    if not id or id == 0 then return nil end
    local name
    if C_Item and C_Item.GetItemNameByID then
        local ok, n = pcall(C_Item.GetItemNameByID, id)
        if ok then name = safe(n) end
    end
    if not name and GetItemInfo then
        local ok, n = pcall(GetItemInfo, id)
        if ok then name = safe(n) end
    end
    return name
end

-- Which objective of the game's quest log is objective n of Data.quests[key].on.
-- 1. its English name in the objective text ("Kobold Digger slain: 4/4"); when two names
--    fit ("Black Ravager" is inside "Young Black Ravager") the longest one wins;
-- 2. for items, the item's name in the client's language;
-- 3. of those no name matched, the k-th of the same type (monster / object / item), when the counts agree;
-- 4. of those no name matched, the k-th, when the number of objectives agrees.
function FG:GameObjective(key, n)
    local id = self.idByKey[key]
    local q = Data.quests[key]
    if not id or not q or not q.on or not C_QuestLog.GetQuestObjectives then return nil end
    local ok, objs = pcall(C_QuestLog.GetQuestObjectives, id)
    if not ok or type(objs) ~= "table" or #objs == 0 then return nil end
    local owner, taken = {}, {}
    local texts = {}
    for i, o in ipairs(objs) do texts[i] = norm(safe(o.text) or "") end
    -- 1 and 2: names
    for i = 1, #objs do
        local best, bestLen
        for m, name in ipairs(q.on) do
            local w = norm(name)
            if w ~= "" and texts[i]:find(w, 1, true) and (not bestLen or #w > bestLen) then best, bestLen = m, #w end
        end
        if not best and q.ot then
            for m = 1, #q.on do
                if q.ot[m] == "item" then
                    local w = norm(localizedItemName(q.oi and q.oi[m]) or "")
                    if w ~= "" and texts[i]:find(w, 1, true) and (not bestLen or #w > bestLen) then best, bestLen = m, #w end
                end
            end
        end
        if best and not taken[best] then owner[best], taken[best] = objs[i], true end
    end
    if owner[n] then return owner[n] end
    -- an objective matched by name can't stand for another one too
    local claimed = {}
    for _, o in pairs(owner) do claimed[o] = true end
    local function byOrder(t)
        local mine, theirs = {}, {}
        for m = 1, #q.on do
            if not owner[m] and (not t or q.ot[m] == t) then mine[#mine + 1] = m end
        end
        for _, o in ipairs(objs) do
            if not claimed[o] and (not t or safe(o.type) == t) then theirs[#theirs + 1] = o end
        end
        if #mine ~= #theirs then return nil end
        for k, m in ipairs(mine) do
            if m == n then return theirs[k] end
        end
    end
    return q.ot and q.ot[n] and byOrder(q.ot[n]) or byOrder()
end

-- Objective n done: true / false, nil when the game doesn't say.
function FG:ObjectiveDone(key, n)
    local o = self:GameObjective(key, n)
    if not o then return nil end
    if safe(o.finished) == true then return true end
    local have, need = tonumber(safe(o.numFulfilled)), tonumber(safe(o.numRequired))
    if have and need and need > 0 then return have >= need end
    if safe(o.finished) == false then return false end
    return nil
end

-- Objectives still open for a Do step (its own, step.obj, or all of the quest): a set, or nil
-- when the game says nothing about them.
function FG:OpenObjectives(step, key)
    local q = Data.quests[key]
    if not q or not q.on then return nil end
    local list = step.obj and step.obj[key]
    if not list then
        list = {}
        for n = 1, #q.on do list[n] = n end
    end
    local open, known = {}, false
    for _, n in ipairs(list) do
        local d = self:ObjectiveDone(key, n)
        if d ~= nil then known = true end
        if d ~= true then open[n] = true end
    end
    if not known then return nil end
    return open
end

local function maskHits(mask, open)
    for n in pairs(open) do
        if hasBit(mask, n) then return true end
    end
    return false
end

-- A Do step about some of its quest's objectives (step.obj): done when those are.
local function objectivesDone(self, step, key)
    local list = step.obj and step.obj[key]
    if not list then return false end
    for _, n in ipairs(list) do
        if self:ObjectiveDone(key, n) ~= true then return false end
    end
    return true
end

-- A breadcrumb you never took (Tormus Deepforge, which only sends you to Ironband's Compound):
-- the game stops offering it once the quest it leads to is in your log or turned in.
function FG:BreadcrumbPassed(key)
    local q = Data.quests[key]
    local to = q and q.bc
    if not to then return false end
    if self.CDB.turned[to] or C_QuestLog.IsQuestFlaggedCompleted(to) then return true end
    return C_QuestLog.GetLogIndexForQuestID(to) ~= nil
end

function FG:AutoDone(step)
    local need = NEED[step.k]
    if not need or not step.q then return false end
    for _, key in ipairs(step.q) do
        local s = self:QuestState(key)
        if s == 0 and self:BreadcrumbPassed(key) then s = 3 end
        if not s or s < need then
            if not (step.k == "C" and s == 1 and objectivesDone(self, step, key)) then return false end
        end
    end
    return true
end

-- Catching up (addon installed mid-route): Go / Hearth / Train / plain Do steps count as done
-- when they come before a quest the game already shows as turned in, and the guide up to
-- that point is mostly done (3 quest steps out of 4), and the quest step right after them is
-- done too. Quests picked up or done ahead of the guide don't move it: an early Accept or a
-- few quests done out of order skip nothing.
FG.FRONTIER_RATIO = 0.75

function FG:Frontier(ch)
    self.frontierCache = self.frontierCache or {}
    local f = self.frontierCache[ch.id]
    if f == nil then
        f = 0
        local done, total = 0, 0
        for i, st in ipairs(ch.steps) do
            if st.q and NEED[st.k] and self:IsVisible(st) then
                total = total + 1
                local ok = self:AutoDone(st)
                if ok then done = done + 1 end
                if ok and st.k == "T" and done >= total * self.FRONTIER_RATIO then f = i end
            end
        end
        self.frontierCache[ch.id] = f
    end
    return f
end

-- "Set your hearthstone": only the real bind location counts.
function FG:BindLocation()
    local ok, loc = pcall(GetBindLocation)
    return ok and safe(loc) or nil
end

local function sameName(a, b)
    a, b = norm(a), norm(b)
    if a == "" or b == "" then return false end
    return a:sub(1, #b) == b or b:sub(1, #a) == a
end

-- Accepted names for this step's bind location: the village, the inn, and the name the game
-- showed when the player stood at the innkeeper (learned in game).
function FG:BindNames(step)
    local names = {}
    if type(step.bind) == "table" then
        for _, n in ipairs(step.bind) do names[#names + 1] = n end
    elseif type(step.bind) == "string" then
        names[1] = step.bind
    end
    local learned = self.DB.bindNames and self.DB.bindNames[step.id]
    if learned then names[#names + 1] = learned end
    return names
end

function FG:BindDone(step)
    local loc = self:BindLocation()
    if not loc then return false end
    for _, n in ipairs(self:BindNames(step)) do
        if sameName(loc, n) then return true end
    end
    -- otherwise: done once the bind location changes while this step is current
    local seen = self.CDB.bindAt and self.CDB.bindAt[step.id]
    return type(seen) == "string" and seen ~= loc
end

-- Standing at the innkeeper of the current "set" step: remember the subzone name
-- (the game uses it as the bind location, e.g. "Stoutlager Inn").
function FG:LearnBindName(step)
    if not step or not step.set or not step.c then return end
    local map, px, py = playerPos()
    local c = step.c[1]
    if not map or not px or map ~= self:MapIdFor(c[3]) then return end
    local dx, dy = px - c[1], py - c[2]
    if dx * dx + dy * dy > 4 then return end
    local sub = safe(GetSubZoneText())
    if sub and sub ~= "" then
        self.DB.bindNames = self.DB.bindNames or {}
        self.DB.bindNames[step.id] = sub
    end
end

function FG:IsDone(step)
    local manual = self.CDB.done[step.id]
    if manual ~= nil then return manual end
    return self:ImplicitDone(step)
end

-- Done without a check by hand: the quest state, the bind location, catching up, or a step
-- before the place the guide started from (the section of your level, CDB.startAt).
function FG:ImplicitDone(step)
    if self:AutoDone(step) then return true end
    if self:BeforeStart(step) then return true end
    if step.set then return self:BindDone(step) end
    -- catching up skips Go / Train / plain Do steps, but not a flight path: one you didn't learn
    -- would leave you stuck at the next "fly" step (it is checked when you learn it, or when a
    -- flight map lists it as known)
    if not step.q and step.chapter and not FG.IsFlightStep(step) then
        local ch = Data.chapters[step.chapter]
        if step.index < self:Frontier(ch) then
            -- "hearth to X" is a step in a sequence: it counts only once the step before it is
            -- done. Quests turned in at X after hearthing early don't check it on their own.
            if step.k == "H" then
                local prev = self:PrevStep(step)
                if prev and not self:IsDone(prev) then return false end
            end
            -- "fly to Ironforge" before "Report to Ironforge" is still ahead while that quest isn't
            -- turned in, whatever else is done further on
            local nxt = self:NextQuestStep(step)
            if nxt and not self:AutoDone(nxt) then return false end
            return true
        end
    end
    return false
end

-- The next quest step this character has to do, in the same chapter (nil at the end).
function FG:NextQuestStep(step)
    local ch = step.chapter and Data.chapters[step.chapter]
    if not ch then return nil end
    for i = step.index + 1, #ch.steps do
        local st = ch.steps[i]
        if st.q and NEED[st.k] and self:IsVisible(st) then return st end
    end
    return nil
end

-- The step before this one that the character has to do, in the same chapter (nil at the start).
function FG:PrevStep(step)
    local ch = step.chapter and Data.chapters[step.chapter]
    if not ch then return nil end
    for i = step.index - 1, 1, -1 do
        local st = ch.steps[i]
        if isBlocking(st) and self:IsVisible(st) then return st end
    end
    return nil
end

function FG:ToggleStep(step)
    if not isCheckable(step) then return end
    local want = not self:IsDone(step)
    if want == self:ImplicitDone(step) then
        self.CDB.done[step.id] = nil
    else
        self.CDB.done[step.id] = want
    end
    self:Refresh()
end

function FG:MarkDone(step)
    if step and not self:IsDone(step) then
        self.CDB.done[step.id] = true
        self:Refresh()
    end
end

-- The chapter the guide shows and follows: the dungeon prep guide while one is open, else the
-- route chapter.
function FG:Chapter()
    local p = self:PrepChapter()
    if p then return p end
    return self:MainChapter()
end

function FG:MainChapter()
    local cid = self.CDB.chapter
    if cid and self:InRoute(cid) then return Data.chapters[cid] end
    return Data.chapters[Data.route[1]]
end

function FG:PrepChapter()
    local p = self.CDB.prep
    local ch = p and Data.chapters[p.id]
    if ch and ch.prep then return ch end
    if p then self.CDB.prep = nil end   -- a guide that no longer exists
    return nil
end

function FG:InPrep()
    return self:PrepChapter() ~= nil
end

-- "deadmines", "dg-deadmines", "Dead", "zul" -> the prep guide's id
function FG:FindPrep(name)
    name = norm(name or ""):gsub("^dg", "")
    if name == "" then return nil end
    local best
    for _, cid in ipairs(self.prepOrder or {}) do
        local ch = Data.chapters[cid]
        local a, b = norm(cid):gsub("^dg", ""), norm(self:ChapterTitle(ch))
        if a == name or b == name then return cid end
        if not best and (a:sub(1, #name) == name or b:sub(1, #name) == name or b:find(name, 1, true)) then best = cid end
    end
    return best
end

-- Open a dungeon prep guide: a detour from the route. The route keeps its place; the guide
-- comes back to it when the prep is finished or left.
function FG:StartPrep(cid)
    local ch = Data.chapters[cid]
    if not ch or not ch.prep then return false end
    self.CDB.prep = { id = cid }
    self.lastCurrent, self.manualStep = nil, nil
    self.scroll = 0
    self:ClearWaypoint()
    self:Print("dungeon prep: |cffffd100%s|r. Click \"Back to route\" (or /sw prep stop) to go back to %s.",
        self:ChapterTitle(ch), self:ChapterTitle(self:MainChapter()))
    self:Refresh()
    return true
end

-- Leave the prep guide: "done" when its last step was just checked, otherwise "left" (its
-- checks stay, so it can be picked up again later).
function FG:EndPrep(how)
    local ch = self:PrepChapter()
    if not ch then return false end
    self.CDB.prep = nil
    if how == "done" then
        self.CDB.prepDone = self.CDB.prepDone or {}
        self.CDB.prepDone[ch.id] = true
        self:Print("dungeon prep done: |cffffd100%s|r. Back to %s.", self:ChapterTitle(ch), self:ChapterTitle(self:MainChapter()))
    else
        self:Print("left the dungeon prep (%s). Back to %s.", self:ChapterTitle(ch), self:ChapterTitle(self:MainChapter()))
    end
    -- the prep's quests (shared with the route) may have finished the route's chapter meanwhile
    local main = self:MainChapter()
    if not self:CurrentStep(main) and main.index < #Data.route then
        self.CDB.chapter = Data.route[main.index + 1]
        self:Print("%s done, next: %s", self:ChapterTitle(main), self:ChapterTitle(self:MainChapter()))
    end
    self.lastCurrent, self.manualStep = nil, nil
    self.scroll = 0
    self:ClearWaypoint()
    self:Refresh()
    return true
end

function FG:CurrentStep(ch)
    ch = ch or self:Chapter()
    for _, step in ipairs(ch.steps) do
        if isBlocking(step) and self:IsVisible(step) and not self:IsDone(step) then
            return step
        end
    end
    return nil
end

function FG:Progress(ch)
    ch = ch or self:Chapter()
    local done, total = 0, 0
    for _, step in ipairs(ch.steps) do
        if isBlocking(step) and self:IsVisible(step) then
            total = total + 1
            if self:IsDone(step) then done = done + 1 end
        end
    end
    return done, total
end

function FG:SetChapter(cid)
    local ch = Data.chapters[cid]
    if not ch then return false end
    if ch.prep then return self:StartPrep(cid) end
    if not self:InRoute(cid) then return false end   -- another race's starting zone
    self.CDB.prep = nil   -- choosing a route chapter leaves the prep guide
    self.CDB.chapter = cid
    self.lastCurrent = nil
    self:Refresh()
    return true
end

function FG:ShiftChapter(delta)
    local ch = self:MainChapter()
    local nid = Data.route[ch.index + delta]
    if nid then self:SetChapter(nid) end
end

-- A level range fits a level: from its first level up to (not with) its last one, so a level-10
-- character goes to "10–11", not "9–10"; a single level ("33") fits that level.
local function fitsLevel(level, lo, hi)
    if lo == hi then return level <= hi end
    return level < hi
end

function FG:PickStartChapter(level)
    level = level or UnitLevel("player") or 1
    for _, cid in ipairs(Data.route) do
        local ch = Data.chapters[cid]
        if fitsLevel(level, ch.minLevel or 1, ch.maxLevel or 60) then return cid end
    end
    return Data.route[#Data.route]
end

-- Levels of each section of a chapter, from the English titles: "3 · Kharanos (5–6)" -> 5, 6.
-- Sections with no levels ("Sources", "Rares and dangers") are left out.
function FG:SectionLevels(ch)
    local out = {}
    local titles = ch and ch.sections and (ch.sections.en or ch.sections) or {}
    for i, t in ipairs(titles) do
        local r = type(t) == "string" and t:match("%(([%d%s%-–]+)%)%s*$")
        if r and r:find("%d") then
            local lo, hi = FG.LevelRange(r)
            out[#out + 1] = { sec = i, lo = lo, hi = hi }
        end
    end
    return out
end

-- The first step of the chapter's section for your level (nil: the chapter's start). A character
-- that installs the addon mid-route starts there, not at the chapter's first step.
function FG:PickStartStep(cid, level)
    local ch = Data.chapters[cid]
    if not ch or ch.prep then return nil end
    level = level or UnitLevel("player") or 1
    local secs = self:SectionLevels(ch)
    if #secs == 0 then return nil end
    local pick
    for _, s in ipairs(secs) do
        if fitsLevel(level, s.lo, s.hi) then pick = s.sec break end
    end
    if not pick then
        -- past the last section's levels: the last one; under the first one: the start
        if level >= secs[#secs].lo then pick = secs[#secs].sec else return nil end
    end
    if ch.steps[1] and ch.steps[1].sec == pick then return nil end
    for _, step in ipairs(ch.steps) do
        if step.sec == pick and self:IsVisible(step) then return step end
    end
    return nil
end

-- Place the guide for this character's level: chapter, and the section in it. Steps before that
-- section count as done (CDB.startAt); a step checked or unchecked by hand keeps its check.
-- Returns the chapter and the start step (nil at the chapter's start).
function FG:PlaceForLevel(level)
    level = level or UnitLevel("player") or 1
    local cid = self:PickStartChapter(level)
    local step = self:PickStartStep(cid, level)
    if not step and cid ~= Data.route[1] then
        -- the start of a later chapter: the chapters before it count as done
        for _, st in ipairs(Data.chapters[cid].steps) do
            if self:IsVisible(st) then step = st break end
        end
    end
    self.CDB.chapter = cid
    self.CDB.startAt = step and step.id or nil
    return cid, step
end

-- Steps before the start point: in an earlier chapter of the route, or earlier in its chapter.
function FG:BeforeStart(step)
    local id = self.CDB.startAt
    if not id or not step.gi then return false end
    local s = self.stepById[id]
    if not s or not s.gi or not self:InRoute(s.chapter) then return false end
    local ch = step.chapter and Data.chapters[step.chapter]
    if not ch or ch.prep then return false end
    return step.gi < s.gi
end

function FG:SayStart(cid, step)
    local ch = Data.chapters[cid]
    if not ch then return end
    if step then
        local name = self:Sections(ch)[step.sec] or ""
        self:Print("level %d: the guide starts at |cffffd100%s|r, %s. The steps before it count as done (right-click a step to change it, /sw reset confirm to start over).",
            UnitLevel("player") or 1, self:ChapterTitle(ch), name)
    elseif (UnitLevel("player") or 1) > 1 then
        self:Print("level %d: the guide starts at |cffffd100%s|r.", UnitLevel("player") or 1, self:ChapterTitle(ch))
    end
end

-- The guide's language: the one set in the options, else the game client's when the guide
-- has it, else English.
FG.LANGS = { "en", "it", "de", "fr" }
FG.LANG_NAMES = { en = "English", it = "Italiano", de = "Deutsch", fr = "Français" }
local CLIENT_LANG = { itIT = "it", deDE = "de", frFR = "fr" }

function FG:IsLang(l)
    return l ~= nil and self.LANG_NAMES[l] ~= nil
end

function FG:Lang()
    local l = self.DB and self.DB.ui and self.DB.ui.lang
    if self:IsLang(l) then return l end
    return CLIENT_LANG[GetLocale()] or "en"
end

function FG:SetLang(l)
    if not self:IsLang(l) then l = nil end
    self.DB.ui.lang = l
    self.ovPages = nil
    if self.RefreshOptions then self:RefreshOptions() end
    if self.ready then self:Refresh() end
    return self:Lang()
end

function FG:StepText(step)
    return step[self:Lang()] or step.en or ""
end

function FG:ChapterTitle(ch)
    local t = ch and ch.title
    if type(t) ~= "table" then return t or "" end
    return t[self:Lang()] or t.en or ""
end

function FG:Sections(ch)
    local s = ch and ch.sections
    return s and (s[self:Lang()] or s.en) or {}
end

-- The step's notes this character sees: notes.f[i] is the filter of note i (false = none).
function FG:StepNotes(step)
    local notes = step and step.notes
    if not notes then return nil end
    local texts = notes[self:Lang()] or notes.en or {}
    if not notes.f then return #texts > 0 and texts or nil end
    local out = {}
    for i, t in ipairs(texts) do
        local f = notes.f[i]
        if not f or self:IsVisible({ f = f }) then out[#out + 1] = t end
    end
    return #out > 0 and out or nil
end

-- ---------------------------------------------------------------------------
-- Quest ID learning
-- ---------------------------------------------------------------------------

function FG:Learn(key, id, title, how)
    if not key or not id or self.keyById[id] then return false end
    local old = self.idByKey[key]
    if old and how ~= "fix" then return false end
    if old then self.keyById[old] = nil end
    self.idByKey[key] = id
    self.keyById[id] = key
    self.srcByKey[key] = how
    self.DB.learned[key] = { id = id, title = title, how = how, old = old, t = time() }
    if how == "guess" then
        self:Print("guessed |cffffd100%s|r = %d (check with /sw ids)", self.titleByKey[key] or key, id)
    elseif how == "fix" then
        self:Print("|cffffd100%s|r: quest ID %d instead of %d, fixed", self.titleByKey[key] or key, id, old)
    end
    return true
end

-- Match a quest by its English title to the closest unresolved quest key in the route.
-- Keys outside this character's guide (another faction's or race's chapters) never match.
function FG:MatchByTitle(id, title)
    local cands = self.titleIndex[norm(title)]
    if not cands then return nil end
    local cur = self:CurrentStep()
    local here = cur and cur.gi or 1
    local best, bestDist
    for _, key in ipairs(cands) do
        local pos = self.keyPos[key]
        if pos and not self.idByKey[key] then
            local d = abs(pos - here)
            if not bestDist or d < bestDist then best, bestDist = key, d end
        end
    end
    if best then
        self:Learn(best, id, title, "title")
        return best
    end
    -- every key with this title already has an ID: the database may be wrong for one of them.
    -- Rebind the closest one whose quest isn't taken yet.
    for _, key in ipairs(cands) do
        local pos = self.keyPos[key]
        local d = pos and abs(pos - here)
        if d and d <= 40 and self:QuestState(key) == 0 and (not bestDist or d < bestDist) then
            best, bestDist = key, d
        end
    end
    if best then self:Learn(best, id, title, "fix") end
    return best
end

-- Non-English clients: titles don't match, so take the first unresolved quest of the
-- next few Accept steps. Flagged as a guess in the export.
function FG:MatchByPosition(id, title)
    local loc = GetLocale()
    if loc == "enUS" or loc == "enGB" then return nil end
    local cur = self:CurrentStep()
    if not cur then return nil end
    local seen = 0
    local ch = Data.chapters[cur.chapter]
    for i = cur.index, #ch.steps do
        local step = ch.steps[i]
        if isBlocking(step) and self:IsVisible(step) then
            seen = seen + 1
            if step.k == "A" and step.q then
                for _, key in ipairs(step.q) do
                    if not self.idByKey[key] then
                        self:Learn(key, id, title, "guess")
                        return key
                    end
                end
            end
            if seen >= 4 then break end
        end
    end
    return nil
end

function FG:ResolveQuest(id, title, allowGuess)
    if not id then return nil end
    local key = self.keyById[id]
    if key then return key end
    if title then key = self:MatchByTitle(id, title) end
    if not key and allowGuess then key = self:MatchByPosition(id, title) end
    return key
end

function FG:ScanQuestLog()
    local n = C_QuestLog.GetNumQuestLogEntries() or 0
    for i = 1, n do
        local info = C_QuestLog.GetInfo(i)
        if info and not info.isHeader and info.questID and info.questID > 0 then
            self.titleCache[info.questID] = info.title
            self:ResolveQuest(info.questID, info.title, false)
        end
    end
end

-- ---------------------------------------------------------------------------
-- XP of the quests ready to turn in
-- ---------------------------------------------------------------------------

-- XP a quest gives at your level: QuestieDB's Forever table (quest level, full XP) with the
-- game's rule for quests below you: full up to 5 levels under, then 80%, 60%, 40%, 20%, 10%,
-- rounded like the game does. Nil when the table doesn't have the quest; 0 at the level cap.
function FG:QuestXP(id, level)
    local e = Data.questXP and Data.questXP[id]
    if not e then return nil end
    level = level or UnitLevel("player") or 1
    if level >= (self.MAX_LEVEL or 60) then return 0 end
    local qLevel, xp = e[1], e[2]
    if qLevel and qLevel > 0 then
        local factor = 2 * (qLevel - level) + 20
        if factor < 1 then factor = 1 elseif factor > 10 then factor = 10 end
        xp = xp * factor / 10
    end
    if xp <= 100 then return 5 * math.floor((xp + 2) / 5)
    elseif xp <= 500 then return 10 * math.floor((xp + 5) / 10)
    elseif xp <= 1000 then return 25 * math.floor((xp + 12) / 25)
    end
    return 50 * math.floor((xp + 25) / 50)
end

-- XP of a quest in the log: the game's own figure (GetQuestLogRewardXP, Forever 1.60.1), which
-- already counts your level and any XP bonus. QuestieDB's table when the game gives nothing yet
-- (quest data not loaded), the function isn't there, or the quest isn't in the log: the game
-- says 0 for those, which isn't their XP.
function FG:LogQuestXP(id)
    -- at the level cap no quest gives XP, known or not
    if (UnitLevel("player") or 1) >= (self.MAX_LEVEL or 60) then return 0, "data" end
    if GetQuestLogRewardXP and C_QuestLog.GetLogIndexForQuestID(id) then
        local ok, xp = pcall(GetQuestLogRewardXP, id)
        xp = ok and tonumber(xp)
        if xp and (xp > 0 or not (Data.questXP and Data.questXP[id])) then return xp, "game" end
    end
    local xp = self:QuestXP(id)
    return xp, xp and "data" or nil
end

-- Quests in the log with their objectives done: { {id, title, xp, src}, ... }, total XP, and
-- how many have no XP from the game or the table.
function FG:ReadyQuests()
    local list, total, unknown, seen = {}, 0, 0, {}
    local function add(id, title)
        if seen[id] then return end
        seen[id] = true
        local xp, src = self:LogQuestXP(id)
        list[#list + 1] = { id = id, title = title or self.titleCache[id] or ("#" .. id), xp = xp, src = src }
        if xp then total = total + xp else unknown = unknown + 1 end
    end
    -- the guide's quests by ID, like the steps: the log's rows skip quests under a collapsed header
    for id, key in pairs(self.keyById) do
        if C_QuestLog.GetLogIndexForQuestID(id) and self:QuestState(key) == 2 then
            add(id, self.titleCache[id] or C_QuestLog.GetTitleForQuestID(id) or self.titleByKey[key])
        end
    end
    local n = C_QuestLog.GetNumQuestLogEntries() or 0
    for i = 1, n do
        local info = C_QuestLog.GetInfo(i)
        local id = info and not info.isHeader and info.questID
        if id and id > 0 and ((C_QuestLog.ReadyForTurnIn and C_QuestLog.ReadyForTurnIn(id))
            or (C_QuestLog.IsComplete and C_QuestLog.IsComplete(id))) then
            add(id, info.title)
        end
    end
    table.sort(list, function(a, b) return (a.xp or -1) > (b.xp or -1) end)
    return list, total, unknown
end

-- Where the quests in the log are turned in, from the game: the quest markers it puts on
-- each zone map (C_QuestLog.GetQuestsOnMap; a complete quest's marker is its turn-in).
-- ids: set of quest IDs. Returns { [id] = { zone = "Dun Morogh", x = 22.6, y = 71.4,
-- here = true when it's your zone } }. A quest with no marker on any zone map gets the game's
-- next waypoint toward it (C_QuestLog.GetNextWaypoint and its text), if there is one.
function FG:TurnInPlaces(ids)
    local out, left = {}, 0
    for _ in pairs(ids) do left = left + 1 end
    if left == 0 then return out end
    local here = playerPos()
    local maps, seen = {}, {}
    local function add(m) if m and not seen[m] then seen[m] = true maps[#maps + 1] = m end end
    add(here)
    -- every zone of the world, then the guide's zones the world map may not list
    if not self.mapNames or not next(self.mapNames) then self:BuildMapNames() end
    for _, m in pairs(self.mapNames or {}) do add(m) end
    for _, m in pairs(Data.zoneMaps or {}) do add(m) end
    local function mapName(m)
        local ok, info = pcall(C_Map.GetMapInfo, m)
        return ok and info and info.name or nil
    end
    -- a map also lists the markers of other zones inside its frame, with x and y on its own frame:
    -- those are kept only when the marker's own zone gives nothing
    local spare = {}
    if C_QuestLog.GetQuestsOnMap then
        for _, m in ipairs(maps) do
            local ok, list = pcall(C_QuestLog.GetQuestsOnMap, m)
            if ok and type(list) == "table" then
                for _, e in ipairs(list) do
                    local id = e.questID
                    if ids[id] and not out[id] and e.x and e.y and e.x > 0 and e.y > 0 and e.x < 1 and e.y < 1 then
                        local p = { zone = mapName(m), x = round1(e.x), y = round1(e.y), here = m == here }
                        if not e.mapID or e.mapID <= 0 or e.mapID == m then
                            out[id], spare[id] = p, nil
                            left = left - 1
                        elseif not spare[id] then
                            spare[id] = p
                        end
                    end
                end
            end
            if left == 0 then return out end
        end
    end
    for id, p in pairs(spare) do out[id] = p end
    for id in pairs(ids) do
        if not out[id] and C_QuestLog.GetNextWaypoint then
            local ok, m, x, y = pcall(C_QuestLog.GetNextWaypoint, id)
            if ok and m and x and y and x > 0 and y > 0 then
                local okT, text = false, nil
                if C_QuestLog.GetNextWaypointText then okT, text = pcall(C_QuestLog.GetNextWaypointText, id) end
                out[id] = { zone = mapName(m), x = round1(x), y = round1(y), here = m == here,
                            via = okT and type(text) == "string" and text ~= "" and text or nil }
            end
        end
    end
    return out
end

-- What a dungeon prep guide still gives in quest XP at your level: the quests it turns in that
-- your character can do and hasn't turned in yet. The game's figure for quests in your log,
-- QuestieDB's table for the others. Returns XP, quests, quests with no XP known.
function FG:PrepXP(ch)
    local total, count, unknown, seen = 0, 0, 0, {}
    for _, step in ipairs(ch and ch.steps or {}) do
        if step.k == "T" and step.q and self:IsVisible(step) then
            for _, key in ipairs(step.q) do
                local id = self.idByKey[key]
                if id and not seen[id] and self:QuestState(key) ~= 3 then
                    seen[id] = true
                    count = count + 1
                    local xp = self:LogQuestXP(id)
                    if xp then total = total + xp else unknown = unknown + 1 end
                end
            end
        end
    end
    return total, count, unknown
end

-- XP a quest gave when it was turned in: the figure the game sent with the turn-in (kept in
-- the log), else its full value from QuestieDB's table.
function FG:TurnedInXP(id)
    for i = #self.DB.log, 1, -1 do
        local e = self.DB.log[i]
        if e.id == id and e.ev == "turnin" and tonumber(e.xp) then return tonumber(e.xp), "game" end
    end
    local d = Data.questXP and Data.questXP[id]
    if d then return self:QuestXP(id, math.max(1, d[1])), "data" end
    return nil
end

-- XP recap of the chapter shown: { done, ready, todo, other = group, chapter = "Dun Morogh" },
-- a group being { list = { {id, title, xp, src} }, total, unknown }. The first three count only
-- the quests turned in by the chapter's visible Turn in steps, like the step list:
--   done:  turned in
--   ready: in the log with its objectives complete
--   todo:  still to turn in, on a step not shown as done (a step checked by hand or skipped by
--          the start at your level is left out)
--   other: the quests of the log ready to turn in that the chapter doesn't turn in
function FG:XPRecap()
    local function group() return { list = {}, total = 0, unknown = 0 } end
    local function add(g, q)
        g.list[#g.list + 1] = q
        if q.xp then g.total = g.total + q.xp else g.unknown = g.unknown + 1 end
    end
    local r = { done = group(), ready = group(), todo = group(), other = group() }
    local readyById = {}
    for _, q in ipairs((self:ReadyQuests())) do readyById[q.id] = q end
    local ch = self:Chapter()
    local seen = {}
    if ch then
        r.chapter = self:ChapterTitle(ch)
        for _, step in ipairs(ch.steps) do
            if step.k == "T" and step.q and self:IsVisible(step) then
                for _, key in ipairs(step.q) do
                    local id = self.idByKey[key]
                    if id and not seen[id] then
                        seen[id] = true
                        local title = self.titleByKey[key] or ("#" .. id)
                        local state = self:QuestState(key)
                        if state == 3 then
                            local xp, src = self:TurnedInXP(id)
                            add(r.done, { id = id, title = title, xp = xp, src = src })
                        elseif state == 2 then
                            local q = readyById[id]
                            if not q then
                                local xp, src = self:LogQuestXP(id)
                                q = { id = id, title = title, xp = xp, src = src }
                            end
                            add(r.ready, q)
                        elseif not self:IsDone(step) then
                            local xp, src = self:LogQuestXP(id)
                            add(r.todo, { id = id, title = title, xp = xp, src = src })
                        end
                    end
                end
            end
        end
    end
    for id, q in pairs(readyById) do
        if not seen[id] then add(r.other, q) end
    end
    for _, g in pairs(r) do
        if type(g) == "table" and g.list then
            table.sort(g.list, function(a, b) return (a.xp or -1) > (b.xp or -1) end)
        end
    end
    return r
end

-- "12,450"
function FG.FormatNumber(n)
    local s = tostring(math.floor(n + 0.5))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

-- ---------------------------------------------------------------------------
-- Log
-- ---------------------------------------------------------------------------

function FG:Log(ev, id, title, extra)
    local map, x, y = playerPos()
    local cur = self:CurrentStep()
    local e = {
        ev = ev, id = id, title = title, t = time(),
        lvl = UnitLevel("player"),
        key = id and self.keyById[id] or nil,
        step = cur and cur.id or nil,
        map = map, x = x, y = y,
        zone = safe(GetZoneText()), sub = safe(GetSubZoneText()),
    }
    local npc = id and self.npcCache[id] or nil
    if npc then
        if ev == "accept" then e.npc, e.npcId = npc.giver, npc.giverId end
        if ev == "turnin" then e.npc, e.npcId = npc.ender, npc.enderId end
    end
    if extra then for k, v in pairs(extra) do e[k] = v end end
    local log = self.DB.log
    tinsert(log, e)
    while #log > self.LOG_MAX do tremove(log, 1) end
end

local function questNpc()
    local name = safe(UnitName("questnpc")) or safe(UnitName("npc"))
    local guid = safe(UnitGUID("questnpc")) or safe(UnitGUID("npc"))
    return name, npcIdFromGuid(guid)
end

-- ---------------------------------------------------------------------------
-- Maps and waypoints
-- ---------------------------------------------------------------------------

-- Retail and Classic uiMapIDs, tried only when the name lookup fails.
local ZONE_FALLBACK = {
    ["Dun Morogh"] = { 1426, 27 }, ["Ironforge"] = { 1455, 87 }, ["Loch Modan"] = { 1432, 48 },
    ["Westfall"] = { 1436, 52 }, ["Redridge Mountains"] = { 1433, 49 }, ["Wetlands"] = { 1437, 56 },
    ["Elwynn Forest"] = { 1429, 37 }, ["Stormwind City"] = { 1453, 84 }, ["Duskwood"] = { 1431, 47 },
    ["Ashenvale"] = { 1440, 63 }, ["Darkshore"] = { 1439, 62 }, ["The Barrens"] = { 1413, 10 },
    ["Stonetalon Mountains"] = { 1442, 65 }, ["Searing Gorge"] = { 1427, 32 }, ["Badlands"] = { 1418, 15 },
    ["Durotar"] = { 1411, 1 }, ["Orgrimmar"] = { 1454, 85 }, ["Mulgore"] = { 1412, 7 },
    ["Thunder Bluff"] = { 1456, 88 }, ["Tirisfal Glades"] = { 1420, 18 }, ["Undercity"] = { 1458, 90 },
    ["Silverpine Forest"] = { 1421, 21 }, ["Hillsbrad Foothills"] = { 1424, 25 },
}
ZONE_FALLBACK["Stormwind"] = ZONE_FALLBACK["Stormwind City"]

function FG:BuildMapNames()
    self.mapNames = {}
    local ok = pcall(function()
        local id = C_Map.GetBestMapForUnit("player") or (C_Map.GetFallbackWorldMapID and C_Map.GetFallbackWorldMapID())
        local root, guard = id, 0
        while id and guard < 10 do
            local info = C_Map.GetMapInfo(id)
            if not info then break end
            root = id
            if info.mapType == Enum.UIMapType.World then break end
            if not info.parentMapID or info.parentMapID == 0 then break end
            id = info.parentMapID
            guard = guard + 1
        end
        if not root then return end
        local kids = C_Map.GetMapChildrenInfo(root, nil, true) or {}
        for _, info in ipairs(kids) do
            if info.mapType == Enum.UIMapType.Zone then
                local n = norm(info.name)
                if n ~= "" and not self.mapNames[n] then self.mapNames[n] = info.mapID end
            end
        end
    end)
    if not ok then self.mapNames = {} end
end

function FG:MapIdFor(zone)
    if not zone or zone == "" then return nil end
    if Data.zoneMaps and Data.zoneMaps[zone] and C_Map.GetMapInfo(Data.zoneMaps[zone]) then
        return Data.zoneMaps[zone]
    end
    if self.DB.maps[zone] then return self.DB.maps[zone] end
    if not self.mapNames or not next(self.mapNames) then self:BuildMapNames() end
    local id = self.mapNames[norm(zone)]
    if not id and zone == "Stormwind" then id = self.mapNames[norm("Stormwind City")] end
    if not id then
        for _, mid in ipairs(ZONE_FALLBACK[zone] or {}) do
            if C_Map.GetMapInfo(mid) then id = mid break end
        end
    end
    if id then self.DB.maps[zone] = id end
    return id
end

-- A point is { x, y, uiMapID } with x, y in 0-100.

function FG:ClearWaypoint()
    if self.tomtomUids and TomTom and TomTom.RemoveWaypoint then
        for _, uid in ipairs(self.tomtomUids) do pcall(TomTom.RemoveWaypoint, TomTom, uid) end
    end
    self.tomtomUids = nil
    if self.nativeSet and C_Map.ClearUserWaypoint then
        pcall(C_Map.ClearUserWaypoint)
    end
    self.nativeSet = nil
    self.shownPoints, self.shownNearest, self.shownTarget, self.tomtomArrow = nil, nil, nil, nil
end

-- Points the client itself shows for a quest in the log: the map POI (objective area, or the
-- turn-in NPC once the quest is complete), looked up on the player's map, the chapter's zone and
-- the maps of the database points; then the next waypoint the game uses to route you to
-- another zone. Nil when the client gives nothing (no POI data on Forever, quest not in the log).
local function addMap(list, seen, m)
    if m and not seen[m] then seen[m] = true; list[#list + 1] = m end
end

function FG:GamePoints(step, key)
    local id = self.idByKey[key]
    if not id or not C_QuestLog.GetLogIndexForQuestID(id) then return nil end
    local maps, seen = {}, {}
    if C_QuestLog.GetQuestsOnMap then
        local here = playerPos()
        addMap(maps, seen, here)
        if here then
            local ok, info = pcall(C_Map.GetMapInfo, here)
            if ok and info and info.parentMapID and info.mapType and info.mapType > Enum.UIMapType.Zone then
                addMap(maps, seen, info.parentMapID)
            end
        end
        local ch = step.chapter and Data.chapters[step.chapter]
        if ch and ch.zone then addMap(maps, seen, self:MapIdFor(ch.zone)) end
        local q = Data.quests[key]
        for _, field in ipairs({ "o", "e" }) do
            for _, p in ipairs(q and q[field] or {}) do addMap(maps, seen, p[3]) end
        end
        for _, m in ipairs(maps) do
            local ok, list = pcall(C_QuestLog.GetQuestsOnMap, m)
            if ok and type(list) == "table" then
                local pts = {}
                for _, e in ipairs(list) do
                    if e.questID == id and e.x and e.y and e.x > 0 and e.y > 0 then
                        pts[#pts + 1] = { round1(e.x), round1(e.y), m }
                    end
                end
                if #pts > 0 then return pts end
            end
        end
    end
    if C_QuestLog.GetNextWaypoint then
        local ok, m, x, y = pcall(C_QuestLog.GetNextWaypoint, id)
        if ok and m and x and y and x > 0 and y > 0 then return { { round1(x), round1(y), m } } end
    end
    return nil
end

-- Points the step leads to, and where they come from:
--   "text"  coordinates written in the guide
--   "db"    QuestieDB (giver for Accept, every objective spawn for Do, turn-in NPC for Turn in)
--   "game"  only when QuestieDB has nothing: the client's own quest POI (Do with the quest in
--           the log, Turn in once it is complete)
function FG:StepPoints(step)
    if not step then return nil end
    if step.c then
        -- a Do step's written spot: kept while an objective with spawns around it is still open;
        -- once those are done, the spawns of what is left (below)
        local open = step.ck and step.k == "C" and self:QuestState(step.ck) == 1 and self:OpenObjectives(step, step.ck)
        local pts = {}
        for _, c in ipairs(step.c) do
            local m = self:MapIdFor(c[3])
            if m and (not open or not c[4] or c[4] == 0 or maskHits(c[4], open)) then
                pts[#pts + 1] = { c[1], c[2], m }
            end
        end
        if #pts > 0 then return pts, "text" end
    end
    if not step.q then return nil end
    local field = (step.k == "A" and "g") or (step.k == "C" and "o") or (step.k == "T" and "e") or nil
    local need = NEED[step.k]
    if not field then return nil end
    for _, key in ipairs(step.q) do
        local st = self:QuestState(key)
        if not st or st < need then
            local q = Data.quests[key]
            local pts = q and q[field]
            if field == "o" and pts then pts = self:OpenObjectivePoints(step, key, pts) end
            if pts and #pts > 0 then return pts, "db" end
            if (step.k == "C" and st == 1) or (step.k == "T" and st == 2) then
                pts = self:GamePoints(step, key)
                if pts then return pts, "game" end
            end
        end
    end
    return nil
end

-- Spawns of a Do step: only those of the objectives the step is about (step.obj), and of
-- those, only the objectives not done yet. All of them when the game can't tell.
function FG:OpenObjectivePoints(step, key, pts)
    local open = self:OpenObjectives(step, key)
    if not open then
        local list = step.obj and step.obj[key]
        if not list then return pts end
        open = {}
        for _, n in ipairs(list) do open[n] = true end
    end
    if not next(open) then return pts end
    local out = {}
    for _, p in ipairs(pts) do
        if not p[4] or maskHits(p[4], open) then out[#out + 1] = p end
    end
    return #out > 0 and out or pts
end

function FG:TargetPoints()
    local cur = self:CurrentStep()
    if not cur then return nil, nil end
    local pts = self:StepPoints(cur)
    if not pts and cur.k == "G" then
        local ch = Data.chapters[cur.chapter]
        for i = cur.index + 1, #ch.steps do
            local step = ch.steps[i]
            if self:IsVisible(step) and isBlocking(step) then
                return self:StepPoints(step), step
            end
        end
    end
    return pts, cur
end

local function distance2(map, px, py, p)
    if p[3] ~= map then return nil end
    local dx, dy = p[1] - px, p[2] - py
    return dx * dx + dy * dy
end

function FG:NearestPoint(pts)
    if not pts or #pts == 0 then return nil end
    local map, px, py = playerPos()
    local best, bestD
    if map and px then
        for i, p in ipairs(pts) do
            local d = distance2(map, px, py, p)
            if d and (not bestD or d < bestD) then best, bestD = i, d end
        end
    end
    return best or 1
end

local function pointsKey(pts)
    local parts = {}
    for i, p in ipairs(pts) do parts[i] = p[1] .. "," .. p[2] .. "," .. p[3] end
    return table.concat(parts, ";")
end

-- The waypoint we set is gone (the game clears its own waypoint when you reach it, or it was
-- removed by hand): set it again, the guide keeps pointing until the step moves on.
function FG:WaypointGone()
    if not self.shownTarget then return false end
    if self.tomtomArrow and TomTom and TomTom.IsValidWaypoint then
        local ok, valid = pcall(TomTom.IsValidWaypoint, TomTom, self.tomtomArrow)
        return ok and not valid
    end
    if self.nativeSet and C_Map.HasUserWaypoint then
        local ok, has = pcall(C_Map.HasUserWaypoint)
        return ok and not has
    end
    return false
end

-- Do steps: QuestieDB can have hundreds of spawns for one objective. The waypoint goes to the
-- nearest spawn you haven't cleared; a spawn counts as cleared when, near it, you loot something
-- (a corpse or an object) or the quest objectives move forward. Then the arrow goes to the next
-- nearest one. A spawn you stand at for 2.5 minutes with nothing to clear counts as empty.
FG.MAX_MARKERS = 1
FG.CLEAR_RADIUS = 1     -- map units (% of the zone map) around the player that count as "this spawn"
FG.CLEARED_FOR = 150    -- seconds a cleared spawn is skipped (about a respawn)
FG.EMPTY_AFTER = 150    -- seconds at a spawn with nothing cleared before moving on
FG.TOMTOM_RETRY = 5     -- seconds between two tries of TomTom when it refused the waypoint

local function pointId(p)
    return p[1] .. "," .. p[2] .. "," .. p[3]
end

local function now()
    return GetTime and GetTime() or time()
end

function FG:IsVisited(p)
    local t = self.visited and self.visited[pointId(p)]
    return t ~= nil and now() - t < self.CLEARED_FOR
end

-- Mark the spawn the player is at as cleared and move the arrow on.
function FG:ClearNearbySpawns()
    local cur = self:CurrentStep()
    if not cur or cur.k ~= "C" then return false end
    local pts = self:StepPoints(cur)
    if not pts or #pts < 2 then return false end
    local map, px, py = playerPos()
    if not map or not px then return false end
    -- looting and the objective count going up are the same kill: count it once
    if self.lastClearAt and now() - self.lastClearAt < 3 then return false end
    -- one kill or loot clears one spawn: the uncleared one closest to where you are
    local best, bestD
    for _, p in ipairs(pts) do
        local d = distance2(map, px, py, p)
        if d and d <= self.CLEAR_RADIUS * self.CLEAR_RADIUS and not self:IsVisited(p) and (not bestD or d < bestD) then
            best, bestD = p, d
        end
    end
    local any = best ~= nil
    if any then
        self.visited = self.visited or {}
        self.visited[pointId(best)] = now()
        self.lastClearAt = now()
        self.atTargetSince = nil
        if not self.manualStep then self:UpdateWaypoint() end
    end
    return any
end

-- Sum of fulfilled objectives of the current Do step's quests: when it grows, you cleared something.
function FG:ObjectiveProgress()
    local cur = self:CurrentStep()
    if not cur or cur.k ~= "C" or not cur.q or not C_QuestLog.GetQuestObjectives then return nil end
    local total = 0
    for _, key in ipairs(cur.q) do
        local id = self.idByKey[key]
        local ok, objs = pcall(C_QuestLog.GetQuestObjectives, id)
        if ok and type(objs) == "table" then
            for _, o in ipairs(objs) do total = total + (tonumber(safe(o.numFulfilled)) or 0) end
        end
    end
    return cur.id .. ":" .. total, total, cur.id
end

function FG:CheckObjectiveProgress()
    local _, total, stepId = self:ObjectiveProgress()
    if not total then return end
    local last = self.lastProgress
    self.lastProgress = { step = stepId, total = total }
    if last and last.step == stepId and total > last.total then self:ClearNearbySpawns() end
end

function FG:NearestPoints(pts, n)
    local fresh = {}
    for _, p in ipairs(pts) do
        if not self:IsVisited(p) then fresh[#fresh + 1] = p end
    end
    if #fresh == 0 and #pts > 0 then
        -- every spawn cleared a moment ago: the one cleared longest ago respawns first
        local oldest, t
        for _, p in ipairs(pts) do
            local v = self.visited[pointId(p)]
            if not t or v < t then oldest, t = p, v end
        end
        fresh = { oldest }
    end
    pts = fresh
    if #pts <= n then return pts end
    local map, px, py = playerPos()
    if not map or not px then
        local out = {}
        for i = 1, n do out[i] = pts[i] end
        return out
    end
    local here, other = {}, {}
    for _, p in ipairs(pts) do
        local d = distance2(map, px, py, p)
        if d then here[#here + 1] = { d, p } else other[#other + 1] = p end
    end
    table.sort(here, function(a, b) return a[1] < b[1] end)
    local out = {}
    for i = 1, math.min(n, #here) do out[i] = here[i][2] end
    for i = 1, n - #out do out[#out + 1] = other[i] end
    return out
end

-- A Do step stays in the area where you started it: while a spawn around there isn't cleared, the
-- arrow doesn't go to a nearer one outside. Moving well away from it starts a new area.
FG.AREA_RADIUS = 8      -- map units around the first spawn you reach
FG.AREA_LEAVE = 16      -- map units from it that count as gone elsewhere
function FG:AreaPoints(step, pts)
    if not step or step.k ~= "C" or #pts < 2 then return pts end
    local map, px, py = playerPos()
    if not map or not px then return pts end
    local function around(a)
        local out, fresh = {}, false
        for _, p in ipairs(pts) do
            local d = distance2(a[3], a[1], a[2], p)
            if d and d <= self.AREA_RADIUS * self.AREA_RADIUS then
                out[#out + 1] = p
                fresh = fresh or not self:IsVisited(p)
            end
        end
        return fresh and out or nil
    end
    local a = self.area
    if a and a.step == step.id then
        local d = distance2(map, px, py, a)
        local near = d and d <= self.AREA_LEAVE * self.AREA_LEAVE and around(a)
        if near then return near end
    end
    self.area = nil
    local best, bestD
    for _, p in ipairs(pts) do
        local d = distance2(map, px, py, p)
        if d and d <= self.CLEAR_RADIUS * self.CLEAR_RADIUS and (not bestD or d < bestD) then best, bestD = p, d end
    end
    local near = best and around(best)
    if not near then return pts end
    self.area = { best[1], best[2], best[3], step = step.id }
    return near
end

-- force: set it again even when it's the spot already shown (a click on a step, after a loading
-- screen).
function FG:ShowPoints(pts, title, quiet, force)
    local mode = self.CDB.wp
    if mode == "off" or not pts or #pts == 0 then self:ClearWaypoint() return false end
    pts = self:NearestPoints(pts, self.MAX_MARKERS)
    local nearest = self:NearestPoint(pts)
    local key = pointsKey(pts)
    local useTomTom = TomTom and TomTom.AddWaypoint and (mode == "auto" or mode == "tomtom")
    -- same spot as before (the next step is at the same NPC): keep it, unless the waypoint is gone,
    -- or it's the game's own waypoint while TomTom is wanted (TomTom refused it, e.g. during the
    -- login: try it again, every few seconds at most)
    local retryTomTom = useTomTom and not self.tomtomArrow
        and (not self.tomtomFailedAt or now() - self.tomtomFailedAt >= self.TOMTOM_RETRY)
    if not force and key == self.shownPoints and nearest == self.shownNearest and not self:WaypointGone()
        and not retryTomTom then
        return true
    end
    self:ClearWaypoint()
    local ok = false
    if useTomTom then
        self.tomtomUids = {}
        for i, p in ipairs(pts) do
            local okAdd, uid = pcall(TomTom.AddWaypoint, TomTom, p[3], p[1] / 100, p[2] / 100, {
                title = title, from = "Stepwise", persistent = false, minimap = true, world = true,
                crazy = (i == nearest), silent = true,
                cleardistance = 0,   -- don't drop it on arrival: the guide moves it once the spawn is cleared
            })
            if okAdd and uid then
                self.tomtomUids[#self.tomtomUids + 1] = uid
                if i == nearest then ok, self.tomtomArrow = true, uid end
            end
        end
        self.tomtomFailedAt = (not ok) and now() or nil
    end
    if not ok and mode ~= "tomtom" then
        local p = pts[nearest]
        ok = pcall(function()
            if C_Map.CanSetUserWaypointOnMap and not C_Map.CanSetUserWaypointOnMap(p[3]) then error("map") end
            C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(p[3], p[1] / 100, p[2] / 100))
            if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
                C_SuperTrack.SetSuperTrackedUserWaypoint(true)
            end
        end)
        if ok then self.nativeSet = true end
        if not ok and not quiet then self:PrintOnce("couldn't set a waypoint on map %d", p[3]) end
    end
    if ok then self.shownPoints, self.shownNearest, self.shownTarget = key, nearest, pointId(pts[nearest]) end
    return ok
end

local function stepTitle(self, step)
    local key = step and step.q and step.q[1]
    return (key and self.titleByKey[key]) or (step and Data.chapters[step.chapter].zone) or "Stepwise"
end

-- Clicking a step: show that step's points, whatever the current step is.
function FG:SetWaypoint(step, _, quiet)
    local pts = self:StepPoints(step)
    if not pts then
        if not quiet then self:PrintOnce("no coordinates for this step") end
        return false
    end
    self.manualStep = step.id
    return self:ShowPoints(pts, stepTitle(self, step), quiet, true)
end

function FG:UpdateWaypoint(force)
    self.manualStep = nil
    local pts, step = self:TargetPoints()
    if pts then
        self:ShowPoints(self:AreaPoints(step, pts), stepTitle(self, step), true, force)
    else
        self:ClearWaypoint()
    end
end

-- Every few seconds: follow the nearest objective point as you move.
function FG:TickWaypoint()
    if not self.ready then return end
    local cur = self:CurrentStep()
    if cur and cur.set then
        self:LearnBindName(cur)
        if self:BindDone(cur) then self:Refresh() return end
    end
    if cur and cur.k == "G" and self:CheckGoStep() then return end
    if self.manualStep or self.CDB.wp == "off" then return end
    local pts, step = self:TargetPoints()
    if not pts then return end
    if self:WaypointGone() then
        self.tomtomUids, self.nativeSet = nil, nil   -- already removed
        self.shownPoints, self.shownNearest, self.shownTarget, self.tomtomArrow = nil, nil, nil, nil
    end
    -- standing at the target spawn for a while with nothing to clear: it's empty, move on
    if #pts > 1 and step and step.k == "C" and self.shownTarget then
        local map, px, py = playerPos()
        local tx, ty, tm = self.shownTarget:match("^([%d.]+),([%d.]+),(%d+)$")
        local d = map and px and distance2(map, px, py, { tonumber(tx), tonumber(ty), tonumber(tm) })
        if d and d <= self.CLEAR_RADIUS * self.CLEAR_RADIUS then
            self.atTargetSince = self.atTargetSince or now()
            if now() - self.atTargetSince >= self.EMPTY_AFTER then
                self.visited = self.visited or {}
                self.visited[self.shownTarget] = now()
                self.atTargetSince = nil
            end
        else
            self.atTargetSince = nil
        end
    end
    if #pts > 1 or not self.shownTarget then self:ShowPoints(self:AreaPoints(step, pts), stepTitle(self, step), true) end
end

-- ---------------------------------------------------------------------------
-- Non-quest step triggers
-- ---------------------------------------------------------------------------

local function prefixMatch(a, b)
    if a == "" or b == "" or #a < 4 or #b < 4 then return false end
    return a:sub(1, #b) == b or b:sub(1, #a) == a
end

-- a place name without its leading "The" ("The Crossroads" and "Crossroads" match)
local function placeNorm(s)
    if type(s) ~= "string" then return "" end
    return norm((s:gsub("^[Tt]he%s+", "")))
end

local function onTaxi()
    if not UnitOnTaxi then return false end
    local ok, v = pcall(UnitOnTaxi, "player")
    return ok and safe(v) == true
end

-- The names a step's destination goes by: the guide's English one, and the game's own name of
-- each area it stands for (step.da), in the client's language.
function FG:DestNames(step)
    local names = { placeNorm(step.dest) }
    if step.da and C_Map and C_Map.GetAreaInfo then
        for _, id in ipairs(step.da) do
            local ok, n = pcall(C_Map.GetAreaInfo, id)
            n = ok and safe(n)
            if type(n) == "string" and n ~= "" then names[#names + 1] = placeNorm(n) end
        end
    end
    return names
end

-- Go steps, and "hearth to X" steps: done on arrival at the destination.
local function isArrivalStep(step)
    return step and step.dest and (step.k == "G" or (step.k == "H" and not step.set))
end

local function inInstance()
    if not IsInInstance then return false end
    local ok, inside = pcall(IsInInstance)
    return ok and safe(inside) == true
end

FG.ARRIVE_RADIUS = 1.5   -- map units around a Go step's coordinates that count as "there"

-- Where a Go step without a place name leads: its own coordinates, otherwise the point of the
-- next step (the NPC you go to), as long as that is a single place and not a spread of spawns.
-- A travel step's coordinates are where you board (step.dep): it leads to the next step's place.
function FG:GoArrivalPoints(step)
    local pts = {}
    if step.c and not step.dep then
        for _, c in ipairs(step.c) do
            local m = self:MapIdFor(c[3])
            if m then pts[#pts + 1] = { c[1], c[2], m } end
        end
        return pts
    end
    local ch = Data.chapters[step.chapter]
    for i = step.index + 1, #ch.steps do
        local nxt = ch.steps[i]
        if self:IsVisible(nxt) and isBlocking(nxt) then
            local np = self:StepPoints(nxt)
            if np and #np <= 4 then return np end
            return pts
        end
    end
    return pts
end

-- Go steps without a place name, or with written coordinates: done when you get there
-- (the place name a guide gives isn't always a zone or subzone the game names).
function FG:AtStepCoords(step)
    local map, px, py = playerPos()
    if not map or not px then return false end
    for _, p in ipairs(self:GoArrivalPoints(step)) do
        local d = distance2(map, px, py, p)
        if d and d <= self.ARRIVE_RADIUS * self.ARRIVE_RADIUS then return true end
    end
    return false
end

-- Returns true when it checks the step off.
function FG:CheckGoStep()
    local cur = self:CurrentStep()
    if not cur then return false end
    -- Go to a dungeon: entering any instance completes it
    if cur.k == "G" and cur.inst and inInstance() then
        self:MarkDone(cur)
        return true
    end
    -- a flight, boat, zeppelin, tram or portal: done where it takes you, never where you board,
    -- and not while flying over the place
    if cur.dep and onTaxi() then return false end
    if cur.k == "G" and (not cur.dest or (cur.c and not cur.dep)) and self:AtStepCoords(cur) then
        self:MarkDone(cur)
        return true
    end
    if not isArrivalStep(cur) then return false end
    local zones = { safe(GetZoneText()), safe(GetSubZoneText()), safe(GetMinimapZoneText()) }
    for _, dest in ipairs(self:DestNames(cur)) do
        for _, z in ipairs(zones) do
            if prefixMatch(dest, placeNorm(z)) then
                self:MarkDone(cur)
                return true
            end
        end
    end
    return false
end

-- Do steps with no quest that name a boss ("defeat **Magmatus**"): done when it dies.
function FG:CheckKill(name)
    name = norm(safe(name))
    if name == "" then return false end
    local done = false
    for _, st in ipairs(self:Chapter().steps) do
        if st.kill and self:IsVisible(st) and not self:IsDone(st) then
            for _, k in ipairs(st.kill) do
                local n = norm(k)
                if n == name or (#n >= 5 and (name:sub(1, #n) == n or n:sub(1, #name) == name)) then
                    self.CDB.done[st.id] = true
                    done = true
                end
            end
        end
    end
    if done then self:Refresh() end
    return done
end

-- "D: learn the X flight path from NPC": done when you are at that flight master and the
-- game says you learned a path, or opens the flight map. Not only for the current step:
-- the step whose flight master you stand next to (coordinates or NPC name) is checked
-- wherever it is in the guide. When the flight map is open, every step whose place is
-- in the list of known nodes is checked too.
FG.FLIGHT_RADIUS = 3   -- map units around a flight-path step's coordinates

local function isFlightStep(st)
    return st.k == "C" and not st.q and (st.en or ""):lower():find("flight path") ~= nil
end
FG.IsFlightStep = isFlightStep

local function plain(s)
    return (s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
end

function FG:FlightPlace(st)
    local p = plain(st.en):match("[Ll]earn the (.-) flight path")
    if p and p ~= "" then return p end
    return st.c and st.c[1] and st.c[1][3] or nil
end

function FG:FlightNpc(st)
    local who = plain(st.en):match("%f[%a]from ([^%(@,%.]+)")
    who = who and who:gsub("%s+$", "")
    return who ~= "" and who or nil
end

-- Nodes of the open flight map: (known, listed). The map lists every node of the continent,
-- also the ones you haven't discovered (state Unreachable): only Current and Reachable ones
-- are known. Names are "Place, Zone". A node whose state the client doesn't give is neither.
function FG:KnownTaxiNodes()
    local known, listed = {}, {}
    local UNREACHABLE = Enum and Enum.FlightPathState and Enum.FlightPathState.Unreachable or 2
    local got = false
    if C_TaxiMap and C_TaxiMap.GetAllTaxiNodes and GetTaxiMapID then
        local ok, mapID = pcall(GetTaxiMapID)
        local ok2, nodes = pcall(C_TaxiMap.GetAllTaxiNodes, ok and mapID or nil)
        if ok2 and type(nodes) == "table" then
            for _, n in ipairs(nodes) do
                local name, state = type(n) == "table" and safe(n.name), type(n) == "table" and safe(n.state)
                if name and type(state) == "number" then
                    got = true
                    listed[#listed + 1] = name
                    if state ~= UNREACHABLE then known[#known + 1] = name end
                end
            end
        end
    end
    if not got and NumTaxiNodes and TaxiNodeName and TaxiNodeGetType then
        local ok, num = pcall(NumTaxiNodes)
        for i = 1, (ok and tonumber(num) or 0) do
            local okn, n = pcall(TaxiNodeName, i)
            local okt, t = pcall(TaxiNodeGetType, i)
            n, t = okn and safe(n), okt and safe(t)
            if n and type(t) == "string" then
                listed[#listed + 1] = n
                if t == "CURRENT" or t == "REACHABLE" then known[#known + 1] = n end
            end
        end
    end
    return known, listed
end

-- Up to 0.7.1 the flight map checked every node it listed, also the undiscovered ones: those
-- checks are kept in CDB.flightCheck until a flight map that lists the place says whether you
-- know it (then the check stays or goes).
function FG:MarkFlightChecksForReview()
    if self.CDB.flightReview then return end
    self.CDB.flightReview = 1
    self.CDB.flightCheck = self.CDB.flightCheck or {}
    for _, cid in ipairs(Data.route) do
        for _, st in ipairs(Data.chapters[cid].steps) do
            if isFlightStep(st) and self.CDB.done[st.id] == true then self.CDB.flightCheck[st.id] = true end
        end
    end
    for _, cid in ipairs(self.prepOrder or {}) do
        for _, st in ipairs(Data.chapters[cid].steps) do
            if isFlightStep(st) and self.CDB.done[st.id] == true then self.CDB.flightCheck[st.id] = true end
        end
    end
end

function FG:RecheckFlightSteps(known, listed)
    local pending = self.CDB.flightCheck
    if not pending or not next(pending) then return false end
    local changed = false
    for id in pairs(pending) do
        local st = self.stepById[id]
        local place = st and norm(self:FlightPlace(st) or "")
        if not st or self.CDB.done[id] ~= true then
            pending[id] = nil
        elseif place ~= "" and listed[place] then
            if not known[place] then
                self.CDB.done[id] = nil      -- quietly: the step shows unchecked again
                changed = true
            end
            pending[id] = nil
        end
    end
    return changed
end

-- how: "taxi" (flight map open) or "learned" (the game said "New flight path discovered")
function FG:CheckFlightPaths(how)
    local map, px, py = playerPos()
    local npc = norm(safe(UnitName("npc")) or "")
    local known, listed, rechecked = {}, {}, false
    if how == "taxi" then
        -- node names are "Place, Zone": compare the place
        local k, l = self:KnownTaxiNodes()
        for _, n in ipairs(k) do known[norm(n:match("^[^,]+") or n)] = true end
        for _, n in ipairs(l) do listed[norm(n:match("^[^,]+") or n)] = true end
        rechecked = self:RecheckFlightSteps(known, listed)
    end
    local changed = rechecked
    local all = {}
    for _, cid in ipairs(Data.route) do all[#all + 1] = cid end
    for _, cid in ipairs(self.prepOrder or {}) do all[#all + 1] = cid end
    for _, cid in ipairs(all) do
        for _, st in ipairs(Data.chapters[cid].steps) do
            if isFlightStep(st) and self.CDB.done[st.id] == nil and self:IsVisible(st) and not self:IsDone(st) then
                local hit = false
                local c = st.c and st.c[1]
                if c and map and px and map == self:MapIdFor(c[3]) then
                    local dx, dy = px - c[1], py - c[2]
                    hit = dx * dx + dy * dy <= self.FLIGHT_RADIUS * self.FLIGHT_RADIUS
                end
                local who = self:FlightNpc(st)
                if not hit and npc ~= "" and who then hit = norm(who) == npc end
                local place = norm(self:FlightPlace(st) or "")
                if not hit and place ~= "" and known[place] then hit = true end
                if hit then
                    self.CDB.done[st.id] = true
                    changed = true
                end
            end
        end
    end
    if changed then
        self:Refresh()
    elseif not (map and px) then
        -- no position (e.g. no map data): fall back to the current step
        self:CheckCurrentKind("C", "flight path")
    end
    return changed
end

function FG:OnSystemMessage(msg)
    msg = safe(msg)
    local learned = safe(ERR_NEWTAXIPATH)
    if msg and learned and msg == learned then self:CheckFlightPaths("learned") end
end

-- Your target is a dead boss of the guide (after the fight, or when you loot it).
function FG:CheckDeadTarget()
    local ok, dead = pcall(UnitIsDead, "target")
    if ok and safe(dead) == true then
        return self:CheckKill(safe(UnitName("target")))
    end
    return false
end

function FG:CheckCurrentKind(kind, pattern)
    local cur = self:CurrentStep()
    if not cur or cur.k ~= kind then return false end
    if pattern and not (cur.en or ""):lower():find(pattern) then return false end
    self:MarkDone(cur)
    return true
end

-- ---------------------------------------------------------------------------
-- Refresh
-- ---------------------------------------------------------------------------

function FG:Refresh()
    if not self.ready then return end
    if self.RenderOverviewWindow then self:RenderOverviewWindow() end
    self.frontierCache = nil
    local ch = self:Chapter()
    local cur = self:CurrentStep(ch)
    -- the last step of the chapter was just done: move on to the next chapter, or, at the end
    -- of a dungeon prep guide, back to the route
    local last = self.lastCurrent and self.stepById[self.lastCurrent]
    if not cur and last and last.chapter == ch.id and ch.prep then
        self:EndPrep("done")
        return
    end
    if not cur and last and last.chapter == ch.id and not ch.prep and ch.index < #Data.route then
        local nextId = Data.route[ch.index + 1]
        self.CDB.chapter = nextId
        self:Print("%s done, next: %s", self:ChapterTitle(ch), self:ChapterTitle(Data.chapters[nextId]))
        ch = self:Chapter()
        cur = self:CurrentStep(ch)
    end
    local curId = cur and cur.id or nil
    if cur and cur.set then
        self.CDB.bindAt = self.CDB.bindAt or {}
        if self.CDB.bindAt[cur.id] == nil then self.CDB.bindAt[cur.id] = self:BindLocation() or false end
        self:LearnBindName(cur)
    end
    if curId ~= self.lastCurrent then
        self.lastCurrent = curId
        self.visited, self.atTargetSince = nil, nil
        self:UpdateWaypoint()
        if cur and (isArrivalStep(cur) or cur.k == "G") then self:CheckGoStep() end
    elseif not self.manualStep then
        self:UpdateWaypoint()
    end
    if self.CheckLog then self:CheckLog() end
    if self.RenderUI then self:RenderUI() end
end

function FG:RequestRefresh(delay)
    if self.refreshPending then return end
    self.refreshPending = true
    C_Timer.After(delay or 0.2, function()
        self.refreshPending = nil
        self:Refresh()
    end)
end

-- ---------------------------------------------------------------------------
-- Exports
-- ---------------------------------------------------------------------------

function FG:ExportIds()
    local lines = { "# Stepwise quest IDs  " .. date("%Y-%m-%d %H:%M") .. "  locale " .. GetLocale(), "" }
    local keys = {}
    for key in pairs(self.idByKey) do tinsert(keys, key) end
    table.sort(keys, function(a, b) return (self.keyPos[a] or 0) < (self.keyPos[b] or 0) end)
    for _, key in ipairs(keys) do
        local how = self.srcByKey[key] or "data"
        tinsert(lines, format("%s = %d  -- %s  [%s]", key, self.idByKey[key], self.titleByKey[key] or "", how))
    end
    tinsert(lines, "")
    tinsert(lines, "# not matched to the guide")
    local seen = {}
    for _, e in ipairs(self.DB.log) do
        if e.id and not self.keyById[e.id] and not seen[e.id] then
            seen[e.id] = true
            tinsert(lines, format("? %d  %s  (%s %s, step %s, %s %s)", e.id, e.title or "?", e.ev or "",
                e.zone or "", e.step or "-", e.x or "", e.y or ""))
        end
    end
    return table.concat(lines, "\n")
end

function FG:ExportLog(limit)
    local log = self.DB.log
    local first = math.max(1, #log - (limit or 300) + 1)
    local lines = { "# Stepwise log, last " .. (#log - first + 1) .. " of " .. #log }
    for i = first, #log do
        local e = log[i]
        tinsert(lines, format("%s %s id=%s \"%s\" key=%s step=%s lvl=%s map=%s %s,%s %s/%s npc=%s(%s)",
            date("%m-%d %H:%M", e.t or 0), e.ev or "?", tostring(e.id), e.title or "",
            tostring(e.key), tostring(e.step), tostring(e.lvl), tostring(e.map), tostring(e.x), tostring(e.y),
            e.zone or "", e.sub or "", tostring(e.npc), tostring(e.npcId)))
    end
    return table.concat(lines, "\n")
end

-- ---------------------------------------------------------------------------
-- Overview (the guide's reading page: talents, training, gear, racials, tips)
-- ---------------------------------------------------------------------------

-- The pages for this character: its class's notes first (talents on top), racials, then the
-- guide's general pages. Lines for another class or race are left out. A page's group is the
-- Overview window's tab it goes in: class, race or guide.
function FG:OverviewPages()
    local lang = self:Lang()
    local forKey = (self.classToken or "") .. "/" .. (self.raceToken or "") .. "/" .. lang
    if self.ovPages and self.ovFor == forKey then
        return self.ovPages
    end
    local ov = Data.overview or {}
    local src = ov[lang] or ov.en or ov
    local pages = {}
    for _, p in ipairs(src) do
        if self:IsVisible(p) then
            local lines = {}
            for _, l in ipairs(p.lines) do
                if self:IsVisible(l) then lines[#lines + 1] = l end
            end
            if #lines > 0 then
                local group = p.help and "help" or (p.f and p.f.class) and "class" or (p.id == "racials" and "race" or "guide")
                pages[#pages + 1] = { id = p.id, title = p.title, lines = lines, group = group }
            end
        end
    end
    self.ovPages, self.ovFor = pages, forKey
    return pages
end

-- A page's text; the table rows for this level (talents, the route) are marked in green.
function FG:OverviewText(page, level)
    local out, blank = {}, true
    for _, l in ipairs(page.lines) do
        if l.en == "" then
            if not blank then out[#out + 1] = "" end
            blank = true
        else
            local t = l.en
            if level and l.lv and level >= l.lv[1] and level <= l.lv[2] then
                t = "|cff40ff40>|r " .. t:gsub("^|cffffd100", "|cff40ff40")
            end
            out[#out + 1] = t
            blank = false
        end
    end
    while out[#out] == "" do out[#out] = nil end
    return table.concat(out, "\n")
end

-- The page to open: the last one, or the class's talents.
function FG:OverviewIndex(id)
    local pages = self:OverviewPages()
    for i, p in ipairs(pages) do
        if p.id == id then return i end
    end
    return 1
end

-- Where the talent point of a level goes (Leveling talents of the class's notes).
function FG:TalentTip(level)
    local cls = self.classToken or ""
    local tr = Data.talentsLang and Data.talentsLang[self:Lang()]
    tr = tr and tr[cls]
    if tr and level and tr[level] then return tr[level] end
    local plan = Data.talents and Data.talents[cls]
    return plan and level and plan[level]
end

-- The last level the guide's talent plan for your class names.
function FG:TalentPlanEnd()
    local plan = Data.talents and Data.talents[self.classToken or ""]
    local last
    for lv in pairs(plan or {}) do if not last or lv > last then last = lv end end
    return last
end

function FG:SayTalent(level, force)
    if not force and not self.DB.ui.talentTips then return false end
    local tip = self:TalentTip(level)
    if not tip then
        local last = self:TalentPlanEnd()
        if level and level >= 10 and last and level > last then
            -- past the plan: say so, rather than nothing
            self:Print("level %d talent point: the guide's plan stops at %d, see the Overview (/sw overview)", level, last)
        elseif force then
            self:Print("no talent point written for level %d (Overview: /sw overview)", level or 0)
        end
        return false
    end
    self:Print("level %d talent point: |cffffd100%s|r%s", level, tip,
        self.saidTalentHint and "" or "  |cff888888(the build: /sw overview)|r")
    self.saidTalentHint = true
    return true
end

-- At login: talent points left to spend, with where they go.
function FG:SayUnspentTalents(level)
    if not self.DB.ui.talentTips or not UnitCharacterPoints then return end
    local ok, unspent = pcall(UnitCharacterPoints, "player")
    unspent = ok and tonumber(unspent) or 0
    if unspent <= 0 or not level then return end
    if unspent > 3 then
        self:Print("%d talent points to spend: the build is in the Overview (/sw overview)", unspent)
        return
    end
    for lv = level - unspent + 1, level do self:SayTalent(lv) end
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------

local events = CreateFrame("Frame")
FG.events = events
local handlers = {}

function handlers.ADDON_LOADED(name)
    if name ~= ADDON then return end
    StepwiseDB = applyDefaults(StepwiseDB or {}, DB_DEFAULTS)
    StepwiseCharDB = applyDefaults(StepwiseCharDB or {}, CDB_DEFAULTS)
    FG.DB, FG.CDB = StepwiseDB, StepwiseCharDB
    FG.titleCache, FG.npcCache = {}, {}
end

function handlers.PLAYER_LOGIN()
    FG.classToken = (select(2, UnitClass("player")) or ""):lower()
    FG.factionToken = (UnitFactionGroup and UnitFactionGroup("player") or "Alliance"):lower()
    FG.raceToken = FG.NormRace(select(2, UnitRace("player")), FG.factionToken)
    FG:PlaceTrainSteps()
    FG:ApplyRoute()
    FG:BuildIndexes()
    FG:MarkFlightChecksForReview()
    -- the guide follows the character's class on its own (class steps are filtered by it);
    -- a class the guide isn't written for only sees the steps common to every class
    if Data.classes and not FG:GuideHasClass(FG.classToken) then
        FG:Print("the guide has no steps written for your class yet (%s): you see only the common steps",
            table.concat(Data.classes, ", "))
    elseif not FG:GuideHasRace(FG.classToken, FG.raceToken) then
        local function cap(t) return (t:gsub("^%l", string.upper)) end
        local names = {}
        local rf = Data.raceFaction or {}
        for _, r in ipairs(FG:GuideRaces(FG.classToken)) do
            if FG:ForFaction(rf[r]) then names[#names + 1] = Data.raceNames and Data.raceNames[r] or cap(r) end
        end
        if #names > 0 then
            FG:Print("the %s steps are written for a %s %s: race-specific quests may not auto-check",
                FG.classToken, table.concat(names, "/"), cap(FG.classToken))
        else
            FG:Print("the guide has no %s steps for your faction yet: you see only the common steps", FG.classToken)
        end
    end
    -- first start on this character (or its chapter left the route): the chapter and the
    -- section of its level
    local placed, startStep
    if not FG.CDB.chapter or not FG:InRoute(FG.CDB.chapter) then
        placed, startStep = FG:PlaceForLevel()
    end
    if FG.CreateUI then FG:CreateUI() end
    if FG.CreateMinimapButton then FG:CreateMinimapButton() end
    FG.CDB.lastLevel = UnitLevel("player")   -- points from before the login: SayUnspentTalents
    FG.ready = true
    FG:ScanQuestLog()
    FG:Refresh()
    if placed then FG:SayStart(placed, startStep) end
    if C_Timer.NewTicker then C_Timer.NewTicker(4, function() FG:TickWaypoint() FG:TickScroll() end) end
    C_Timer.After(5, function() FG:SayUnspentTalents(UnitLevel("player")) end)
end

function handlers.QUEST_DETAIL()
    local id = GetQuestID and GetQuestID()
    if not id or id == 0 then return end
    local name, npcId = questNpc()
    local rec = FG.npcCache[id] or {}
    rec.giver, rec.giverId = name, npcId
    FG.npcCache[id] = rec
end

function handlers.QUEST_COMPLETE()
    local id = GetQuestID and GetQuestID()
    if not id or id == 0 then return end
    local name, npcId = questNpc()
    local rec = FG.npcCache[id] or {}
    rec.ender, rec.enderId = name, npcId
    FG.npcCache[id] = rec
end

function handlers.QUEST_ACCEPTED(a1, a2)
    -- Retail sends (questID); older clients sent (logIndex, questID).
    local id = a2 or a1
    if not FG.ready or not id then return end
    local title = C_QuestLog.GetTitleForQuestID(id)
    FG.titleCache[id] = title
    local key = FG:ResolveQuest(id, title, true)
    FG:Log("accept", id, title, (not key) and { unmatched = true } or nil)
    FG:RequestRefresh()
end

function handlers.QUEST_TURNED_IN(id, xp, money)
    if not FG.ready or not id then return end
    local title = FG.titleCache[id] or C_QuestLog.GetTitleForQuestID(id)
    FG:ResolveQuest(id, title, false)
    FG.CDB.turned[id] = true
    FG:Log("turnin", id, title, { xp = safe(xp), money = safe(money) })
    FG:RequestRefresh(0.5)
end

function handlers.QUEST_LOG_UPDATE()
    if not FG.ready then return end
    FG:CheckObjectiveProgress()
    if not FG.scanPending then
        FG.scanPending = true
        C_Timer.After(1, function()
            FG.scanPending = nil
            FG:ScanQuestLog()
            FG:Refresh()
        end)
    end
    FG:RequestRefresh(0.3)
end
handlers.QUEST_REMOVED = handlers.QUEST_LOG_UPDATE
-- New levels, whichever event tells first (PLAYER_LEVEL_UP, then the talent points or XP
-- updates): each level's talent point is said once.
function FG:CheckLevelUp(level)
    level = tonumber(level) or UnitLevel("player")
    if not level or level <= 0 then return end
    local last = self.CDB.lastLevel
    if not last or level < last then self.CDB.lastLevel = level return end
    if level == last then return end
    self.CDB.lastLevel = level
    for lv = last + 1, level do self:SayTalent(lv) end
end

handlers.PLAYER_LEVEL_UP = function(level)
    if FG.ready then FG:CheckLevelUp(level) end
    FG:RequestRefresh(0.5)
end

handlers.CHARACTER_POINTS_CHANGED = function()
    if FG.ready then FG:CheckLevelUp() end
end

handlers.PLAYER_XP_UPDATE = function()
    if FG.ready then FG:CheckLevelUp() end
end

local function zoneChanged()
    if not FG.ready then return end
    FG:CheckGoStep()
end
handlers.ZONE_CHANGED = zoneChanged
handlers.ZONE_CHANGED_INDOORS = zoneChanged
handlers.ZONE_CHANGED_NEW_AREA = zoneChanged

-- After a loading screen (the login too): the step's waypoint is set again, once TomTom and the
-- game's map data are ready (a waypoint set during the login can be lost), and the guide is
-- drawn again with what the game knows by then (completed quests, quest log, quest XP).
function FG:AfterLoadingScreen()
    if not self.ready then return end
    self:CheckGoStep()
    self.frontierCache = nil
    local manual = self.manualStep and self.stepById[self.manualStep]
    self:ClearWaypoint()
    if manual then
        self:SetWaypoint(manual, nil, true)    -- the step you clicked keeps its waypoint
    else
        self:UpdateWaypoint(true)
    end
    self:Refresh()
end

-- Entering the world or a dungeon (loading screen)
function handlers.PLAYER_ENTERING_WORLD()
    if not FG.ready then return end
    C_Timer.After(1, zoneChanged)
    C_Timer.After(3, function() FG:AfterLoadingScreen() end)
end

-- Boss kills: the encounter events, and the dead target once the fight is over
function handlers.ENCOUNTER_END(_, name, _, _, success)
    if FG.ready and success == 1 then FG:CheckKill(name) end
end
function handlers.BOSS_KILL(_, name)
    if FG.ready then FG:CheckKill(name) end
end
function handlers.PLAYER_REGEN_ENABLED()
    if FG.ready then FG:CheckDeadTarget() end
end

function handlers.HEARTHSTONE_BOUND()
    if FG.ready then FG:RequestRefresh(0.5) end
end

function handlers.UNIT_SPELLCAST_SUCCEEDED(unit, _, spellID)
    if not FG.ready or unit ~= "player" then return end
    local ok, isHearth = pcall(function() return FG.HEARTH_SPELLS[spellID] == true end)
    if ok and isHearth then
        -- only the current step (every step before it is done): a hearth used earlier, with
        -- steps still open before the "hearth to X" step, doesn't check it
        local cur = FG:CurrentStep()
        if cur and cur.k == "H" and not cur.set then
            local prev = FG:PrevStep(cur)
            if not prev or FG:IsDone(prev) then FG:MarkDone(cur) end
        end
    end
end

function handlers.QUEST_DATA_LOAD_RESULT(id, success)
    if FG.OnQuestDataLoaded then FG:OnQuestDataLoaded(id, success) end
end

-- Looting a corpse or an object: you cleared the spawn you're standing at.
function handlers.LOOT_OPENED()
    if not FG.ready then return end
    FG:CheckDeadTarget()
    FG:ClearNearbySpawns()
end

-- Train steps: done when you close your class trainer having learned something there, or with
-- nothing left to learn. A profession or riding trainer, or a look without training, isn't it.
local trainerVisit

local function trainerAvailable()
    if not GetNumTrainerServices or not GetTrainerServiceInfo then return nil end
    -- the "available" filter off: the list doesn't tell
    if GetTrainerServiceTypeFilter and not GetTrainerServiceTypeFilter("available") then return nil end
    local n = 0
    for i = 1, GetNumTrainerServices() or 0 do
        local _, _, kind = GetTrainerServiceInfo(i)
        if kind == "available" then n = n + 1 end
    end
    return n
end

-- true: a trainer of your class; false: another class's; nil: not one QuestieDB knows.
function FG:IsMyClassTrainer(npc, step)
    if not npc then return nil end
    local t = step and step.tc and step.tc[self.classToken]
    if t and t[4] == npc then return true end
    if not self.trainerClass then
        self.trainerClass = {}
        for cls, ids in pairs(Data.trainers or {}) do
            for _, id in ipairs(ids) do
                self.trainerClass[id] = self.trainerClass[id] or {}
                self.trainerClass[id][cls] = true
            end
        end
    end
    local c = self.trainerClass[npc]
    if not c then return nil end
    return c[self.classToken] == true
end

function FG:TrainVisitDone(v, step)
    if not v or v.trade then return false end
    local mine = self:IsMyClassTrainer(v.npc, step)
    if mine == false then return false end
    if v.learned then return true end
    return mine == true and v.avail == 0
end

function handlers.TRAINER_SHOW()
    trainerVisit = {
        npc = npcIdFromGuid(safe(UnitGUID("npc"))),
        trade = IsTradeskillTrainer and IsTradeskillTrainer() and true or false,
        avail = trainerAvailable(),
    }
end

function handlers.TRAINER_UPDATE()
    if not trainerVisit then return end
    local n = trainerAvailable()
    -- fewer spells to learn than before: one was just learned
    if n and trainerVisit.avail and n < trainerVisit.avail then trainerVisit.learned = true end
    trainerVisit.avail = n
end

function handlers.LEARNED_SPELL_IN_TAB()
    if trainerVisit then trainerVisit.learned = true end
end

function handlers.TRAINER_CLOSED()
    -- the game can send it twice: the second finds no visit
    local v = trainerVisit
    trainerVisit = nil
    if not FG.ready or not v then return end
    local cur = FG:CurrentStep()
    if cur and cur.k == "TR" and FG:TrainVisitDone(v, cur) then FG:MarkDone(cur) end
end

function handlers.TAXIMAP_OPENED()
    if not FG.ready then return end
    FG:CheckFlightPaths("taxi")
end

function handlers.UI_INFO_MESSAGE(a, b)
    -- (messageType, message) on current clients, (message) on old ones
    if FG.ready then FG:OnSystemMessage(type(b) == "string" and b or a) end
end

function handlers.CHAT_MSG_SYSTEM(msg)
    if FG.ready then FG:OnSystemMessage(msg) end
end

events:SetScript("OnEvent", function(_, event, ...)
    local h = handlers[event]
    if h then h(...) end
end)
for event in pairs(handlers) do
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        events:RegisterUnitEvent(event, "player")
    else
        pcall(events.RegisterEvent, events, event)
    end
end

-- ---------------------------------------------------------------------------
-- Slash commands
-- ---------------------------------------------------------------------------

local HELP = {
    "/sw  options (the Settings tab of the Overview window)",
    "/sw help  how the guide works (the ? button)",
    "/sw show  show or hide the guide window",
    "/sw style classic | modern  look of the addon (no name: switch)",
    "/sw size small | medium | large  size of the guide window",
    "/sw minimap  show or hide the minimap button",
    "/sw next | prev  change chapter (or click the chapter's title)",
    "/sw goto <chapter>  e.g. /sw goto loch-modan",
    "/sw route  the route you follow (from your race) · /sw route <name> | auto  to change it",
    "/sw overview [page]  talents, training, gear and tips for your character (the book button)",
    "/sw font 90 | 100 | 115 | 130  text size of the guide windows",
    "/sw lang en | it | de | fr | auto  language of the guide (auto: the game client's)",
    "/sw talent  where this level's talent point goes · /sw talent on | off  the message at each level-up",
    "/sw prep  dungeon prep guides · /sw prep <dungeon> to open one · /sw prep stop to go back to the route",
    "/sw wp auto | tomtom | native | off  waypoint mode",
    "/sw check  quest log against the route",
    "/sw verify  check the quest IDs of your route with the server (one per second, about 20 min)",
    "/sw ids  quest IDs learned so far (copyable)",
    "/sw log  recent quest log (copyable)",
    "/sw reset confirm  clear this character's checks, start again at your level's section",
}

-- /sw route: which route (starting zone) the guide follows; /sw route <name> sets it by hand,
-- /sw route auto goes back to the one of your race.
function FG:RouteCommand(arg)
    local a = (arg or ""):lower()
    local names = {}
    for name in pairs(Data.routes or {}) do
        if self:IsFactionRoute(name) then names[#names + 1] = name end
    end
    table.sort(names)
    if a ~= "" then
        if a == "auto" then
            self.CDB.route = nil
        elseif Data.routes and Data.routes[a] and self:IsFactionRoute(a) then
            self.CDB.route = a
        else
            self:Print("unknown route %s. Routes: %s", a, table.concat(names, ", "))
            return false
        end
        local old = self.routeName
        self:ApplyRoute()
        self:BuildIndexes()
        if not self:InRoute(self.CDB.chapter) then
            self:PlaceForLevel()
        end
        self.lastCurrent, self.manualStep = nil, nil
        self:ClearWaypoint()
        if self.ready then self:Refresh() end
        if old ~= self.routeName then self:Print("route changed: %s", self.routeName) end
    end
    local why = ({ set = "set by hand", race = "your race", class = "the race the guide pairs with your class",
                   default = "default" })[self.routeWhy or "default"]
    self:Print("route: |cffffd100%s|r (%s), starts in %s. Routes: %s", self.routeName or "?", why,
        self:ChapterTitle(Data.chapters[Data.route[1]]), table.concat(names, ", "))
    return true
end

SLASH_STEPWISE1 = "/sw"
SLASH_STEPWISE2 = "/stepwise"
SlashCmdList.STEPWISE = function(msg)
    local cmd, arg = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = (cmd or ""):lower()
    if cmd == "" or cmd == "options" or cmd == "config" then
        if FG.ToggleOptions then FG:ToggleOptions() end
    elseif cmd == "help" or cmd == "?" then
        if FG.ToggleHelp then FG:ToggleHelp() end
    elseif cmd == "show" or cmd == "hide" then
        -- /sw show shows or hides the guide window; /sw hide only hides it
        local shown = FG.frame and FG.frame:IsShown()
        if cmd == "show" or shown then
            if FG.ToggleUI then FG:ToggleUI() end
        end
    elseif cmd == "style" then
        if FG.SetStyle then FG:SetStyle(arg) end
    elseif cmd == "size" then
        if not (FG.SetWindowSize and FG:SetWindowSize((arg or ""):lower())) then
            FG:Print("sizes: small, medium, large")
        end
    elseif cmd == "minimap" then
        if FG.SetMinimapButton then
            local shown = FG:SetMinimapButton()
            if shown then FG:Print("minimap button: shown") end
        end
    elseif cmd == "next" then
        FG:ShiftChapter(1)
    elseif cmd == "prev" then
        FG:ShiftChapter(-1)
    elseif cmd == "goto" then
        if not FG:SetChapter(arg) then
            FG:Print("chapters: %s", table.concat(Data.route, ", "))
        end
    elseif cmd == "route" then
        FG:RouteCommand(arg)
    elseif cmd == "lang" or cmd == "language" then
        local a = (arg or ""):lower()
        if a == "auto" or FG:IsLang(a) then FG:SetLang(a) end
        FG:Print("language: %s%s  (/sw lang %s | auto)", FG.LANG_NAMES[FG:Lang()],
            FG.DB.ui.lang and "" or " (game client)", table.concat(FG.LANGS, " | "))
    elseif cmd == "font" or cmd == "text" then
        local pct = tonumber((arg or ""):match("(%d+)"))
        if pct and FG.SetFontScale then
            FG:SetFontScale(pct / 100)
        end
        FG:Print("text size: %d%%  (/sw font 90 | 100 | 115 | 130)", math.floor((FG.DB.ui.fontScale or 1) * 100 + 0.5))
    elseif cmd == "overview" or cmd == "info" then
        if FG.ToggleOverview then FG:ToggleOverview(arg ~= "" and arg or nil) end
    elseif cmd == "talent" or cmd == "talents" then
        local a = (arg or ""):lower()
        if a == "on" or a == "off" then
            FG.DB.ui.talentTips = (a == "on")
            FG:Print("talent point message at level-up: %s", a)
            if FG.RefreshOptions then FG:RefreshOptions() end
        else
            local level = UnitLevel("player") or 1
            if not FG:SayTalent(level, true) then return end
            local nextTip = FG:TalentTip(level + 1)
            if nextTip then FG:Print("level %d: |cffffd100%s|r", level + 1, nextTip) end
        end
    elseif cmd == "prep" then
        local a = (arg or ""):lower()
        if a == "" then
            if FG.TogglePrepMenu then FG:TogglePrepMenu() end
        elseif a == "stop" or a == "back" or a == "off" then
            if not FG:EndPrep("left") then FG:Print("no dungeon prep open") end
        else
            local cid = FG:FindPrep(arg)
            if cid then
                FG:StartPrep(cid)
            else
                local names = {}
                for _, id in ipairs(FG.prepOrder or {}) do names[#names + 1] = (id:gsub("^dg%-", "")) end
                FG:Print("dungeon prep guides: %s", table.concat(names, ", "))
            end
        end
    elseif cmd == "wp" then
        if arg == "auto" or arg == "tomtom" or arg == "native" or arg == "off" then
            FG.CDB.wp = arg
            FG:ClearWaypoint()
            FG.lastCurrent = nil
            FG:Refresh()
        end
        FG:Print("waypoints: %s%s", FG.CDB.wp, TomTom and " (TomTom found)" or "")
        if FG.RefreshOptions then FG:RefreshOptions() end
    elseif cmd == "verify" then
        if FG.StartVerify then FG:StartVerify() end
    elseif cmd == "check" then
        FG:CheckLog()
        if FG.ShowIssues then FG:ShowIssues() else FG:Print(FG:IssueReport()) end
    elseif cmd == "ids" then
        if FG.ShowExport then FG:ShowExport(FG:ExportIds()) end
    elseif cmd == "log" then
        if FG.ShowExport then FG:ShowExport(FG:ExportLog(tonumber(arg) or 300)) end
    elseif cmd == "reset" and arg == "confirm" then
        wipe(FG.CDB.done)
        local cid, step = FG:PlaceForLevel()
        FG.lastCurrent = nil
        FG:Refresh()
        FG:Print("checks cleared")
        FG:SayStart(cid, step)
    else
        for _, line in ipairs(HELP) do FG:Print(line) end
    end
end
