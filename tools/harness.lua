-- Minimal WoW API mock to exercise Stepwise outside the game (texlua / Lua 5.3).
local dir = arg[1]
local LOCALE = arg[2] or "enUS"

-- ---- generic frame mock --------------------------------------------------
local function newObj()
    local o = { _scripts = {}, _shown = true, _text = "" }
    o.Show = function(self) self._shown = true end
    o.Hide = function(self) self._shown = false end
    o.IsShown = function(self) return self._shown end
    return setmetatable(o, { __index = function(t, k)
        return function(self, ...)
            return nil
        end
    end })
end
local frames = {}
function CreateFrame(kind, name, parent, template)
    local f = newObj()
    f.SetScript = function(self, ev, fn) self._scripts[ev] = fn end
    f.GetScript = function(self, ev) return self._scripts[ev] end
    f.Show = function(self) self._shown = true end
    f.Hide = function(self)
        local was = self._shown
        self._shown = false
        if was and self._scripts.OnHide then self._scripts.OnHide(self) end
    end
    f.IsShown = function(self) return self._shown end
    f.SetText = function(self, t) self._text = t end
    f.GetText = function(self) return self._text end
    f.CreateFontString = function(self)
        local fs = newObj()
        fs.SetText = function(s, t) s._text = t end
        fs.GetText = function(s) return s._text end
        fs.GetStringHeight = function() return 12 end
        return fs
    end
    f.CreateTexture = function() return newObj() end
    f.GetPoint = function() return "CENTER", nil, "CENTER", 0, 0 end
    f.SetHeight = function(self, h) self._h = h end
    f.RegisterEvent = function(self, ev) local e = rawget(self, "_events") or {}; rawset(self, "_events", e); e[ev] = true end
    f.RegisterUnitEvent = f.RegisterEvent
    f.SetAttribute = function(self, k, v) local a = rawget(self, "_attr") or {}; rawset(self, "_attr", a); a[k] = v end
    f.GetAttribute = function(self, k) local a = rawget(self, "_attr") return a and a[k] end
    f.GetCenter = function() return 100, 200 end
    f.GetLeft = function() return 10 end
    f.GetTop = function() return 300 end
    f.GetEffectiveScale = function() return 1 end
    frames[#frames + 1] = f
    if name then _G[name] = f end
    return f
end
UIParent = newObj()
UIParent.GetEffectiveScale = function() return 1 end
local inCombat = false
function InCombatLockdown() return inCombat end
GameTooltip = newObj()
local tipLines = {}
GameTooltip.SetOwner = function() wipe(tipLines) end
GameTooltip.AddLine = function(_, t) tipLines[#tipLines + 1] = tostring(t) end
GameTooltip.AddDoubleLine = function(_, a, b) tipLines[#tipLines + 1] = tostring(a) .. " | " .. tostring(b) end
local function tipText() return table.concat(tipLines, "\n") end
GameFontNormalSmall, GameFontHighlightSmall, ChatFontNormal = {}, {}, {}
UISpecialFrames = {}
local uiErrors = {}
UIErrorsFrame = { AddMessage = function(_, m) uiErrors[#uiErrors + 1] = m end }
SlashCmdList = {}
Minimap = CreateFrame("Frame", "Minimap")
Minimap.GetWidth = function() return 140 end
Minimap.GetHeight = function() return 140 end

-- ---- globals ----------------------------------------------------------------
local printed = {}
local realprint = print
function print(...) local t = { ... } for i = 1, #t do t[i] = tostring(t[i]) end printed[#printed + 1] = table.concat(t, " ") realprint("  [chat] " .. printed[#printed]) end
function strsplit(sep, s)
    local out = {}
    for part in (s .. sep):gmatch("(.-)" .. sep:gsub("%-", "%%-")) do out[#out + 1] = part end
    return table.unpack(out)
end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
tinsert, tremove = table.insert, table.remove
time, date = os.time, os.date
function GetLocale() return LOCALE end
-- the clients the guide has a translation for
CLIENT_LANG = { itIT = "it", deDE = "de", frFR = "fr" }
function UnitClass() return "Priest", "PRIEST" end
function UnitRace() return "Gnome", "Gnome" end
local level = 1
function UnitLevel() return level end
local npcName, npcGuid = nil, nil
local targetName, targetDead, inInstanceNow = nil, false, false
function UnitName(u) if u == "npc" or u == "questnpc" then return npcName end if u == "target" then return targetName end return "Rob" end
function UnitIsDead(u) return u == "target" and targetDead end
function IsInInstance() return inInstanceNow, inInstanceNow and "party" or "none" end
function UnitGUID(u) if u == "npc" or u == "questnpc" then return npcGuid end end
local zone, subzone = "Dun Morogh", "Coldridge Valley"
function GetZoneText() return zone end
function GetSubZoneText() return subzone end
function GetMinimapZoneText() return subzone end
local bindLoc = "Coldridge Valley"
function GetBindLocation() return bindLoc end
local currentQuestFrameId
function GetQuestID() return currentQuestFrameId end

-- ---- quests ---------------------------------------------------------------
local qlog, qorder, qdone = {}, {}, {}
C_QuestLog = {}
local serverTitles, serverLoaded, serverAnswer = {}, {}, true
function C_QuestLog.GetTitleForQuestID(id) return (qlog[id] and qlog[id].title) or (serverLoaded[id] and serverTitles[id]) or nil end
function C_QuestLog.IsQuestFlaggedCompleted(id) return qdone[id] == true end
function C_QuestLog.GetLogIndexForQuestID(id)
    for i, q in ipairs(qorder) do if q == id then return i end end
end
function C_QuestLog.ReadyForTurnIn(id) return qlog[id] and qlog[id].complete or false end
function C_QuestLog.IsComplete(id) return qlog[id] and qlog[id].complete or false end
function C_QuestLog.GetNumQuestLogEntries() return #qorder, #qorder end
function C_QuestLog.GetMaxNumQuestsCanAccept() return 25 end
local questPOIs = {}   -- uiMapID -> { {questID, x, y} }
function C_QuestLog.GetQuestsOnMap(m) return questPOIs[m] or {} end
local nextWaypoint = {}
function C_QuestLog.GetNextWaypoint(id) local w = nextWaypoint[id] if w then return w[1], w[2], w[3] end end
function C_QuestLog.GetInfo(i) local id = qorder[i] return id and { questID = id, title = qlog[id].title, isHeader = false } end

-- ---- maps -------------------------------------------------------------------
Enum = { UIMapType = { Cosmic = 0, World = 1, Continent = 2, Zone = 3 } }
local maps = {
    [1414] = { name = "Kalimdor", mapType = 2, parentMapID = 947 },
    [1415] = { name = "Eastern Kingdoms", mapType = 2, parentMapID = 947 },
    [947] = { name = "Azeroth", mapType = 1, parentMapID = 946 },
    [1426] = { name = "Dun Morogh", mapType = 3, parentMapID = 1415 },
    [1455] = { name = "Ironforge", mapType = 3, parentMapID = 1415 },
    [1432] = { name = "Loch Modan", mapType = 3, parentMapID = 1415 },
    [1436] = { name = "Westfall", mapType = 3, parentMapID = 1415 },
    [2548] = { name = "Riverglades", mapType = 3, parentMapID = 1415 },
    [1452] = { name = "Winterspring", mapType = 3, parentMapID = 1414 },
    [1438] = { name = "Teldrassil", mapType = 3, parentMapID = 1414 },
    [2521] = { name = "Zephras Isle", mapType = 3, parentMapID = 947 },
}
C_Map = {}
function C_Map.GetBestMapForUnit() return 1426 end
function C_Map.GetPlayerMapPosition() return { GetXY = function() return 0.299, 0.712 end } end
function C_Map.GetMapInfo(id) local m = maps[id] if m then return { mapID = id, name = m.name, mapType = m.mapType, parentMapID = m.parentMapID } end end
function C_Map.GetMapChildrenInfo(root)
    local out = {}
    for id, m in pairs(maps) do if m.mapType == 3 then out[#out + 1] = { mapID = id, name = m.name, mapType = 3 } end end
    return out
end
function C_Map.CanSetUserWaypointOnMap() return true end
local lastWaypoint
function C_Map.SetUserWaypoint(p) lastWaypoint = p end
function C_Map.ClearUserWaypoint() lastWaypoint = nil end
UiMapPoint = { CreateFromCoordinates = function(m, x, y) return { m = m, x = x, y = y } end }
C_SuperTrack = { SetSuperTrackedUserWaypoint = function() end }

local timers = {}
C_Timer = { After = function(d, fn) timers[#timers + 1] = fn end }
local function flush() while #timers > 0 do local t = timers; timers = {}; for _, fn in ipairs(t) do fn() end end end

-- ---- load addon ---------------------------------------------------------------
local ns = {}
for _, file in ipairs({ "Data.lua", "Core.lua", "Check.lua", "Verify.lua", "UI.lua", "Overview.lua", "Target.lua" }) do
    local chunk = assert(loadfile(dir .. "/" .. file))
    chunk("Stepwise", ns)
end
local FG = ns.FG
local ev = FG.events
local function fire(e, ...) ev:GetScript("OnEvent")(ev, e, ...) flush() end
local clock = 0
function GetTime() clock = clock + 0.05 return clock end
local requestTimes = {}
function C_QuestLog.RequestLoadQuestByID(id)
    requestTimes[#requestTimes + 1] = clock
    if not serverAnswer then return end
    C_Timer.After(0.1, function()
        local ok = serverTitles[id] ~= nil
        serverLoaded[id] = ok
        ev:GetScript("OnEvent")(ev, "QUEST_DATA_LOAD_RESULT", id, ok)
    end)
end

local function check(cond, msg)
    if not cond then error("FAIL: " .. msg, 2) end
    realprint("ok   " .. msg)
end

fire("ADDON_LOADED", "Stepwise")
check(StepwiseDB.ui.style == "classic" and StepwiseDB.ui.size == "medium" and StepwiseCharDB.wp == "auto", "fresh install: default settings")
fire("PLAYER_LOGIN")
check(FG.CDB.chapter == "dun-morogh", "starts in Dun Morogh at level 1")
check(FG:CurrentStep().id == "dm001", "current step is dm001")
check(lastWaypoint and lastWaypoint.m == 1426 and math.abs(lastWaypoint.x - 0.299) < 1e-6, "native waypoint set for dm001 on map 1426")

local function accept(id, title, npc, npcId)
    npcName, npcGuid = npc, npcId and ("Creature-0-1-2-3-" .. npcId .. "-0") or nil
    currentQuestFrameId = id
    fire("QUEST_DETAIL")
    qlog[id] = { title = title, complete = false }
    qorder[#qorder + 1] = id
    fire("QUEST_ACCEPTED", id)
end
local function complete(id) qlog[id].complete = true fire("QUEST_LOG_UPDATE") end
local function turnin(id)
    currentQuestFrameId = id
    fire("QUEST_COMPLETE")
    for i, q in ipairs(qorder) do if q == id then table.remove(qorder, i) break end end
    qdone[id] = true
    fire("QUEST_TURNED_IN", id, 100, 0)
    qlog[id] = nil
end

local function idOf(key) return assert(ns.Data.quests[key].id, key) end
local DO, MAIL1, HALLOW, THREAT, BOAR, MAIL2 = idOf("dm001:dwarven-outfitters"), idOf("dm004:coldridge-valley-mail-delivery"),
    idOf("dm005:hallowed-memorandum"), idOf("dm006:a-new-threat"), idOf("dm008:the-boar-hunter"), idOf("dm008:coldridge-valley-mail-delivery")
check(DO == 179 and MAIL1 == 233 and MAIL2 == 234, "QuestieDB IDs baked into Data.lua")
check(lastWaypoint and lastWaypoint.m == 1426, "waypoint at start")
accept(DO, "Dwarven Outfitters", "Sten Stoutarm", 658)
check(FG:CurrentStep().id == "dm002", "dm001 auto-checked, current dm002")
check(FG.DB.log[#FG.DB.log].npcId == 658, "log keeps the quest giver NPC id")
FG:ToggleStep(FG:CurrentStep())
check(FG:CurrentStep().id == "dm003", "manual check of dm002")
complete(DO)
turnin(DO)
check(FG:CurrentStep().id == "dm004", "turn-in auto-checks dm003")

accept(MAIL1, "Coldridge Valley Mail Delivery")
accept(HALLOW, "Hallowed Memorandum")
accept(THREAT, "A New Threat")
check(FG:CurrentStep().id == "dm007", "dm004-dm006 checked, current dm007")
check(lastWaypoint and math.abs(lastWaypoint.x - 0.226) < 1e-6, "T step without coords in text... uses its own @() coords")
complete(MAIL1) turnin(MAIL1)
accept(BOAR, "The Boar Hunter")
-- database says 234 for the second Mail Delivery; the game hands out 9006: fix it
accept(9006, "Coldridge Valley Mail Delivery")
check(FG.idByKey["dm008:coldridge-valley-mail-delivery"] == 9006, "wrong database ID is fixed in game")
check(FG.srcByKey["dm008:coldridge-valley-mail-delivery"] == "fix", "flagged as fix")
check(FG:CurrentStep().id == "dm009", "dm008 needs both quests and is checked")
complete(THREAT)
check(FG:CurrentStep().id == "dm010", "C step checked when objectives are complete")

-- quest not in the guide
accept(9999, "Some Random Quest")
check(FG.DB.log[#FG.DB.log].unmatched == true, "unknown quest logged as unmatched")
-- same title as quests of the Horde's guide and far chapters of this one: no rebinding
accept(3785, "Morrowgrain Research")
check(FG.keyById[3785] == nil and FG.DB.log[#FG.DB.log].unmatched == true, "a title outside the character's reach is not fixed onto another faction's quest")

-- uncheck an auto step by hand, then re-check
local s9 = FG.stepById["dm009"]
FG:ToggleStep(s9)
check(FG:IsDone(s9) == false and FG.CDB.done["dm009"] == false, "auto step can be forced unchecked")
FG:ToggleStep(s9)
check(FG:IsDone(s9) == true and FG.CDB.done["dm009"] == nil, "re-checking clears the override")

-- Go step by zone change
FG:SetChapter("dun-morogh")
for _, st in ipairs(FG:Chapter().steps) do if st.index < FG.stepById["dm037"].index then FG.CDB.done[st.id] = true end end
FG:Refresh()
check(FG:CurrentStep().id == "dm037", "current is the Go step dm037 (to Kharanos)")
zone, subzone = "Dun Morogh", "Coldridge Pass"
fire("ZONE_CHANGED")
check(FG:CurrentStep().id == "dm037", "passing Coldridge Pass does not complete it")
subzone = "Kharanos"
fire("ZONE_CHANGED")
check(FG:CurrentStep().id == "dm038", "arriving in Kharanos completes it")

-- Hearth bind
for _, st in ipairs(FG:Chapter().steps) do if st.index < FG.stepById["dm044"].index then FG.CDB.done[st.id] = true end end
FG:Refresh()
check(FG:CurrentStep().id == "dm044", "current is H dm044")
check(not FG:IsDone(FG.stepById["dm044"]), "dm044 not done before binding")
bindLoc = "Kharanos"
fire("HEARTHSTONE_BOUND")
check(FG:CurrentStep().id == "dm045", "binding the hearthstone checks dm044")

-- chapter auto-advance on the last step
for _, st in ipairs(FG:Chapter().steps) do FG.CDB.done[st.id] = true end
FG.CDB.done["dm136"] = nil
FG:Refresh()
check(FG:CurrentStep().id == "dm136", "last step dm136")
FG:ToggleStep(FG:CurrentStep())
check(FG.CDB.chapter == "loch-modan", "auto-advance to Loch Modan")
FG:SetChapter("dun-morogh")
check(FG.CDB.chapter == "dun-morogh", "viewing a finished chapter does not bounce")

-- database points: an Accept step with no coordinates in the text goes to the quest giver
FG:SetChapter("dun-morogh")
wipe(FG.CDB.done)
for _, st in ipairs(FG:Chapter().steps) do if st.index < FG.stepById["dm039"].index then FG.CDB.done[st.id] = true end end
FG:Refresh()
check(FG:CurrentStep().id == "dm039", "current dm039 (A: Secure the Mountain, no coords)")
check(lastWaypoint and lastWaypoint.m == 1426 and math.abs(lastWaypoint.x - 0.467) < 0.01, "waypoint on Senir Whitebeard from QuestieDB")
-- Do step with objective spawns: nearest point to the player
for _, st in ipairs(FG:Chapter().steps) do if st.index < FG.stepById["dm062"].index then FG.CDB.done[st.id] = true end end
FG:Refresh()
local pts = FG:StepPoints(FG.stepById["dm062"])
check(pts and #pts > 1, "C step has several objective points")
-- TomTom: markers for every point, arrow on the nearest
local added = {}
TomTom = { AddWaypoint = function(_, m, x, y, o) added[#added + 1] = { m, x, y, o.crazy } return #added end,
           RemoveWaypoint = function() end }
FG:ClearWaypoint(); FG.lastCurrent = nil; FG:Refresh()
local crazy = 0
for _, a in ipairs(added) do if a[4] then crazy = crazy + 1 end end
check(#added == math.min(#pts, FG.MAX_MARKERS) and crazy == 1,
    string.format("TomTom gets the %d nearest of %d points and one arrow", #added, #pts))
TomTom = nil
FG:ClearWaypoint()

-- waypoint on another zone
FG:SetChapter("hall-of-thanes")
local ht013 = FG.stepById["ht013"]
FG.CDB.wp = "auto"
check(FG:SetWaypoint(ht013, 1, true) and lastWaypoint.m == 1455, "waypoint in Ironforge resolves to 1455")

-- exports
local ids = FG:ExportIds()
check(ids:find("dm008:coldridge%-valley%-mail%-delivery = 9006") ~= nil, "export lists learned IDs")
check(ids:find("%[fix%]") ~= nil and ids:find("%[db%]") ~= nil, "export marks sources")
check(ids:find("%? 9999") ~= nil, "export lists unmatched quests")
local log = FG:ExportLog(50)
check(log:find("Sten Stoutarm") ~= nil, "log export has NPC names")

-- slash commands
SlashCmdList.STEPWISE("goto westfall")
check(FG.CDB.chapter == "westfall", "/fg goto")
SlashCmdList.STEPWISE("wp off")
check(FG.CDB.wp == "off", "/fg wp off")
SlashCmdList.STEPWISE("ids")
check(StepwiseExport and StepwiseExport.box:GetText():find("9006"), "/fg ids opens the export")
SlashCmdList.STEPWISE("show")
check(not StepwiseFrame:IsShown(), "/fg show hides the window when it's shown")
SlashCmdList.STEPWISE("hide")
check(not StepwiseFrame:IsShown(), "/fg hide leaves it hidden")
SlashCmdList.STEPWISE("window")
check(not StepwiseFrame:IsShown(), "/fg window is gone (help only)")

-- every chapter renders
SlashCmdList.STEPWISE("show")
check(StepwiseFrame:IsShown(), "/fg show shows it again")
for _, cid in ipairs(ns.Data.route) do FG:SetChapter(cid) end
check(true, "all chapters render")
realprint("ALL OK (" .. LOCALE .. ")")
if LOCALE ~= "enUS" then
    FG:SetChapter("loch-modan")
    for _, st in ipairs(FG:Chapter().steps) do FG.CDB.done[st.id] = nil end
    FG:Refresh()
    realprint("current", FG:CurrentStep().id, FG:CurrentStep().k)
    local hs = ns.Data.quests["lm002:honor-students"].id
    accept(hs, "Ehrenschüler")
    check(FG.keyById[hs] == "lm002:honor-students", "non-English client: database ID matches with no title")
    local lm002 = FG.stepById["lm002"]
    local want = CLIENT_LANG[LOCALE]
    if want then
        check(FG:StepText(lm002) == lm002[want] and lm002[want] ~= lm002.en, "translated client: the guide in its language")
    else
        check(FG:StepText(lm002) == lm002.en, "other clients: the guide in English")
    end
    check(FG:StepText(lm002):find("Honor Students") ~= nil, "quest titles stay as the game names them in English")
    realprint("ALL OK non-English client extra")
end

-- catching up at level 12: quests already turned in before the addon was installed
do
    wipe(FG.CDB.done)
    local lm = ns.Data.chapters["loch-modan"]
    -- pretend every quest up to lm024 is done in the game
    local stop = FG.stepById["lm024"].index
    for i = 1, stop do
        local st = lm.steps[i]
        for _, key in ipairs(st.q or {}) do qdone[FG.idByKey[key]] = true end
    end
    FG:SetChapter("loch-modan")
    local cur = FG:CurrentStep()
    check(cur.id == "lm004", "catch-up does not skip a flight path you may not have learned (now " .. cur.id .. ")")
    FG.CDB.done["lm004"] = true
    FG:Refresh()
    cur = FG:CurrentStep()
    check(cur.id == "lm017", "catch-up stops on 'set your hearthstone' when bound elsewhere (now " .. cur.id .. ")")
    bindLoc = "Stoutlager Inn"
    FG:Refresh()
    cur = FG:CurrentStep()
    check(FG:IsDone(FG.stepById["lm017"]), "lm017 done when the game says Stoutlager Inn")
    bindLoc = "Thelsamar"
    check(FG:IsDone(FG.stepById["lm017"]), "lm017 done when the game says Thelsamar")
    bindLoc = "Some Unknown Inn"
    FG.DB.bindNames = { lm017 = "Some Unknown Inn" }
    check(FG:IsDone(FG.stepById["lm017"]), "lm017 done with a name learned at the innkeeper")
    check(cur.index > stop, "catch-up: Go/Train steps before the last done quest are skipped (now " .. cur.id .. ")")
    local g = FG.stepById["lm001"]
    check(FG:IsDone(g), "catch-up: lm001 (Go) counts as done")
    realprint("ALL OK catch-up")
end

-- an early Accept far ahead must not skip Go steps
do
    wipe(FG.CDB.done)
    for k in pairs(qdone) do qdone[k] = nil end
    wipe(FG.CDB.turned)
    local lm = ns.Data.chapters["loch-modan"]
    local stop = FG.stepById["lm043"].index
    for i = 1, stop do
        local st = lm.steps[i]
        for _, key in ipairs(st.q or {}) do
            local id = FG.idByKey[key]
            if st.k == "T" then
                qdone[id] = true
                for j, q in ipairs(qorder) do if q == id then table.remove(qorder, j) break end end
            elseif st.k == "A" and not qdone[id] and not qlog[id] then
                qlog[id] = { title = "x", complete = false }; qorder[#qorder + 1] = id
            end
        end
    end
    -- quests from section 4 already in the log
    local early = FG.idByKey[FG.stepById["lm058"].q[1]]
    qlog[early] = { title = "x", complete = false }; qorder[#qorder + 1] = early
    bindLoc = "Thelsamar"
    FG.CDB.done["lm004"] = true             -- Thelsamar flight path learned (not caught up any more)
    FG:SetChapter("loch-modan")
    check(not FG:IsDone(FG.stepById["lm044"]), "early Accept ahead does not skip 'fly to Ironforge' (lm044)")
    check(FG:CurrentStep().id == "lm044", "current is lm044 (now " .. FG:CurrentStep().id .. ")")
    check(FG:IsDone(FG.stepById["lm007"]), "lm007 (first flight) still counts as done")
    -- quests of the next sections turned in ahead: accepting Report to Ironforge brings catching up
    -- past lm044, but the quest step after it (lm045) isn't turned in, so the flight is still ahead
    for i = FG.stepById["lm049"].index, #lm.steps do
        local st = lm.steps[i]
        for _, key in ipairs(st.k == "T" and st.q or {}) do qdone[FG.idByKey[key]] = true end
    end
    FG.frontierCache = nil
    FG:Refresh()
    check(FG:Frontier(lm) > FG.stepById["lm044"].index, "catching up reaches past lm044")
    check(not FG:IsDone(FG.stepById["lm044"]), "quests done ahead don't skip 'fly to Ironforge' before Report to Ironforge is turned in")
    check(FG:CurrentStep().id == "lm044", "current is still lm044 (now " .. FG:CurrentStep().id .. ")")
    qdone[FG.idByKey[FG.stepById["lm045"].q[1]]] = true
    FG.frontierCache = nil
    check(FG:IsDone(FG.stepById["lm044"]), "lm044 caught up once Report to Ironforge is turned in")
    wipe(qdone)
    FG.frontierCache = nil
    realprint("ALL OK early-accept")
end

-- "hearth to X" when you are already in X (start of Wetlands II after Duskwood)
do
    wipe(FG.CDB.done)
    FG:SetChapter("wetlands-2")
    check(FG:CurrentStep().id == "wt001", "Wetlands II starts with wt001")
    zone, subzone = "Wetlands", "Menethil Harbor"
    FG.lastCurrent = nil
    FG:Refresh()
    check(FG:IsDone(FG.stepById["wt001"]), "wt001 done when already in Menethil Harbor")
    realprint("ALL OK hearth-arrival")
end

-- notes: no N rows any more; the step's tooltip shows them, a dot on its icon says it has some
do
    local hasN = false
    for _, cid in ipairs(ns.Data.route) do
        for _, st in ipairs(ns.Data.chapters[cid].steps) do if st.k == "N" then hasN = true end end
    end
    check(not hasN, "no N steps left in the data")
    local st = FG.stepById["lm040"]
    check(st.notes and st.notes.en[1]:find("Geomancers"), "lm040 carries its note")
    FG:SetChapter("loch-modan")
    for _, s2 in ipairs(ns.Data.chapters[st.chapter].steps) do if s2.index < st.index then FG.CDB.done[s2.id] = true end end
    FG:Refresh()
    if not FG.frame:IsShown() then FG:ToggleUI() end
    FG:RenderUI()
    FG.scroll = -4                      -- lm040 is a few steps above the current one
    FG:RenderUI()
    local row, plain
    for _, r in ipairs(FG.frame.rows) do
        if r:IsShown() and FG:StepNotes(r.step) and not row then row = r end
        if r:IsShown() and not FG:StepNotes(r.step) then plain = r end
    end
    check(row and row.dot:IsShown() and row.dotRing:IsShown(), "a step with notes: a dot on its icon")
    st = row.step
    check(plain and not plain.dot:IsShown(), "a step without notes: no dot")
    check(rawget(row, "note") == nil and row.clickW == row.textX + row.textW, "no i button: the text keeps the whole row")
    FG.RowOnEnter(row)
    local tip = tipText()
    check(tip:find(FG:StepNotes(st)[1]:sub(1, 20), 1, true), "the tooltip shows the note (in the guide's language)")
    check(not tip:find(st.id, 1, true) and not tip:find("/way", 1, true) and tip:find("Shift: details", 1, true),
        "the tooltip: no IDs or /way without Shift")
    IsShiftKeyDown = function() return true end
    FG.modifierWatch:GetScript("OnEvent")(FG.modifierWatch, "MODIFIER_STATE_CHANGED")
    tip = tipText()
    check(tip:find(st.id, 1, true) and not tip:find("Shift: details", 1, true), "Shift held: the details too")
    IsShiftKeyDown = nil
    FG.RowOnLeave()
    check(FG.hoverRow == nil, "leaving the step forgets it")
    wipe(FG.CDB.done)
    FG.scroll = 0
    realprint("ALL OK notes")
end

-- A turn-in still to do stays in view: a stray mouse wheel doesn't leave the list on the next step
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done)
    FG.frontierCache = nil
    local st = FG.stepById["rr041"]
    FG:SetChapter(st.chapter)
    for _, s2 in ipairs(ns.Data.chapters[st.chapter].steps) do if s2.index < st.index then FG.CDB.done[s2.id] = true end end
    FG:Refresh()
    local f, over = FG.frame, true
    local function shows(step)
        for _, r in ipairs(f.rows) do if r:IsShown() and r.step == step then return true end end
        return false
    end
    f.IsMouseOver = function() return over end
    check(FG:CurrentStep() == st and shows(st), "Gar'im's turn-in is current and in view")
    f:GetScript("OnMouseWheel")(f, -1) f:GetScript("OnMouseWheel")(f, -1)
    check(not shows(st), "the mouse wheel moves past it")
    for _ = 1, 400 do GetTime() end
    FG:TickScroll()
    check(not shows(st), "the list stays put while the mouse is on the window")
    over = false
    f:GetScript("OnMouseWheel")(f, -1)
    FG:TickScroll()
    check(not shows(st), "and for a few seconds after a scroll")
    for _ = 1, 400 do GetTime() end
    FG:TickScroll()
    check(FG.scroll == 0 and shows(st), "then it goes back to the current step")
    f.IsMouseOver = nil
    -- Blackrock Menace: the arrow stays on the camp of Blackrock Blockade, wherever you stand
    local c1, c2 = FG.stepById["rr035"].c[1], FG.stepById["rr036"].c[1]
    check(c1[1] == c2[1] and c1[2] == c2[2], "Blackrock Blockade and Blackrock Menace share the camp's spot")
    qlog[20] = { title = "Blackrock Menace", complete = false }; qorder[#qorder + 1] = 20
    maps[1433] = { name = "Redridge Mountains", mapType = 3, parentMapID = 1415 }
    local pts, src = FG:StepPoints(FG.stepById["rr036"])
    check(src == "text" and #pts == 1 and pts[1][1] == 71.1, "Blackrock Menace leads to the camp only")
    -- the same quest with no written spot: from the camp the arrow stays in the camp, kill after kill
    do
        local rr036, spot = FG.stepById["rr036"], FG.stepById["rr036"].c
        rr036.c = nil
        for _, s2 in ipairs(ns.Data.chapters[st.chapter].steps) do FG.CDB.done[s2.id] = s2.index < rr036.index or nil end
        FG:Refresh()
        local bestMap, position = C_Map.GetBestMapForUnit, C_Map.GetPlayerMapPosition
        local x, y, far = 71.1, 83.4, 0
        C_Map.GetBestMapForUnit = function() return 1433 end
        C_Map.GetPlayerMapPosition = function() return { GetXY = function() return x / 100, y / 100 end } end
        local wp = FG.CDB.wp
        FG.CDB.wp, FG.visited, FG.area, FG.lastClearAt = "auto", {}, nil, nil
        check(FG:CurrentStep() == rr036, "Blackrock Menace is current")
        FG:UpdateWaypoint(true)
        for _ = 1, 30 do      -- 30 kills, one every 20 seconds, each at the spot the arrow shows
            local tx, ty = FG.shownTarget:match("^([%d.]+),([%d.]+),")
            x, y = tonumber(tx), tonumber(ty)
            far = math.max(far, math.sqrt((x - 71.1) ^ 2 + (y - 83.4) ^ 2))
            for _ = 1, 400 do GetTime() end
            FG:TickWaypoint()
            FG:ClearNearbySpawns()
        end
        check(far <= 10, string.format("the arrow stays in the camp (went %.0f away)", far))
        x, y = 23.5, 15.4     -- you leave for the camp in the north-west: the arrow follows you there
        FG:TickWaypoint()
        local tx, ty = FG.shownTarget:match("^([%d.]+),([%d.]+),")
        check(math.abs(tx - x) < 8 and math.abs(ty - y) < 8, "gone elsewhere: the area is where you are now")
        C_Map.GetBestMapForUnit, C_Map.GetPlayerMapPosition = bestMap, position
        FG:ClearWaypoint()
        rr036.c, FG.CDB.wp, FG.visited, FG.area, FG.lastClearAt = spot, wp, {}, nil, nil
    end
    maps[1433] = nil
    wipe(qlog) wipe(qorder) wipe(FG.CDB.done)
    FG:SetChapter("loch-modan")
    realprint("ALL OK scroll back, shared camp")
end

-- quest log check against the route
do
    local function clearLog() wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done) end
    local function has(list, key) for _, e in ipairs(list) do if e.key == key then return true end end return false end
    clearLog()
    -- abandon: A Dark Threat Looms (l2010) is held through Loch Modan II, abandoned in Wetlands
    local threat = FG.idByKey["l2010:a-dark-threat-looms"]
    qlog[threat] = { title = "A Dark Threat Looms", complete = false }; qorder[#qorder + 1] = threat
    FG:SetChapter(FG.stepById["l2010"].chapter)
    check(#FG.issues.abandon == 0, "A Dark Threat Looms not flagged before Wetlands")
    FG:SetChapter("wetlands")
    check(has(FG.issues.abandon, "l2010:a-dark-threat-looms"), "A Dark Threat Looms flagged to abandon in Wetlands")
    check(FG:IssueSummary():find("1 to abandon"), "banner: " .. tostring(FG:IssueSummary()))
    check(StepwiseFrame.banner:IsShown(), "banner shown in the guide window")
    -- optional (Skip only) and off-route quests
    local stash = FG.idByKey["dm133:tundra-macgranns-stolen-stash"]
    qlog[stash] = { title = "Tundra MacGrann's Stolen Stash", complete = false }; qorder[#qorder + 1] = stash
    qlog[99999] = { title = "Some Other Quest", complete = false }; qorder[#qorder + 1] = 99999
    FG:Refresh()
    check(has(FG.issues.optional, "dm133:tundra-macgranns-stolen-stash"), "Skip-only quest listed as optional")
    check(#FG.issues.offroute == 1 and FG.issues.offroute[1].id == 99999, "unknown quest listed as off-route")
    check(#FG.issues.behind == 0, "optional and off-route quests are not 'left behind'")
    -- turn-in left behind: a Dun Morogh quest still in the log once in Wetlands
    clearLog()
    qlog[DO] = { title = "Dwarven Outfitters", complete = true }; qorder[#qorder + 1] = DO
    FG:SetChapter("wetlands")
    check(has(FG.issues.behind, "dm001:dwarven-outfitters"), "Dwarven Outfitters left behind")
    check(not FG:IssueSummary():find("abandon"), "nothing to abandon any more")
    FG:SetChapter("dun-morogh")
    check(not has(FG.issues.behind, "dm001:dwarven-outfitters"), "not behind while its Turn in is ahead")
    -- not picked up: Accept checked by hand, Turn in still ahead in the same chapter
    clearLog()
    local pick
    for _, st in ipairs(ns.Data.chapters["dun-morogh"].steps) do
        if st.k == "A" and st.q and FG:IsVisible(st) and not pick then
            local ks = FG.keySteps[st.q[1]]
            if ks.T[1] and ks.T[1].chapter == "dun-morogh" and ks.T[1].index > st.index + 2 then pick = st end
        end
    end
    for _, st in ipairs(ns.Data.chapters["dun-morogh"].steps) do
        if st.index <= pick.index then FG.CDB.done[st.id] = true end
    end
    FG:Refresh()
    check(has(FG.issues.notpicked, pick.q[1]), "Accept checked by hand but not taken: " .. pick.id)
    -- quest log nearly full
    clearLog()
    for i = 1, 23 do qlog[90000 + i] = { title = "q" .. i, complete = false }; qorder[#qorder + 1] = 90000 + i end
    FG:Refresh()
    check(FG.issues.full and FG:IssueSummary():find("log 23/25"), "quest log 23/25 flagged")
    clearLog()
    FG:Refresh()
    check(FG:IssueSummary() == nil and not StepwiseFrame.banner:IsShown(), "clean log: no banner")
    -- no departure reminder any more: flight map, hearth cast or arrival with steps still open
    -- print nothing in red, on screen or in the window
    local ch, fly = nil, nil
    for _, cid in ipairs(ns.Data.route) do
        for _, st in ipairs(ns.Data.chapters[cid].steps) do
            if not fly and st.k == "G" and st.en:lower():find("fly") and st.index > 4 then ch, fly = cid, st end
        end
    end
    FG:SetChapter(ch)
    for _, st in ipairs(ns.Data.chapters[ch].steps) do
        if st.index < fly.index - 3 then FG.CDB.done[st.id] = true end
    end
    FG:Refresh()
    local before, said = #uiErrors, #printed
    fire("TAXIMAP_OPENED")
    fire("UNIT_SPELLCAST_START", "player", "cast", 8690)
    zone, subzone = "Somewhere", "Else"
    fire("ZONE_CHANGED")
    zone, subzone = "Dun Morogh", "Coldridge Valley"
    local red = false
    for i = said + 1, #printed do if printed[i]:find("still open") then red = true end end
    check(#uiErrors == before and not red, "steps still open before a flight: no red reminder in chat or on screen")
    check(FG.WarnDeparture == nil and FG.OnTaxiOpened == nil and FG.OnHearthCast == nil and FG.OnArrival == nil, "departure check removed")
    check(not (FG:IssueSummary() or ""):find("open"), "no open-steps line in the window")
    wipe(FG.CDB.done)
    SlashCmdList.STEPWISE("check")
    check(StepwiseNote:IsShown() and StepwiseNote.title:GetText() == "Quest log check", "/fg check opens the report")
    wipe(FG.CDB.done)
    realprint("ALL OK quest-log-check")
end

-- QuestieDB first; the game's quest POI only where QuestieDB has nothing
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done)
    FG.CDB.wp = "auto"
    FG:SetChapter("dun-morogh")
    local st = FG.stepById["dm062"]          -- C step without coordinates in the text
    local key = st.q[1]
    local id = FG.idByKey[key]
    qlog[id] = { title = "x", complete = false }; qorder[#qorder + 1] = id
    questPOIs[1426] = { { questID = id, x = 0.412, y = 0.355 } }
    local p, src = FG:StepPoints(st)
    check(src == "db" and #p > FG.MAX_MARKERS, string.format("Do step: all %d QuestieDB spawns, even with a game POI", #p))
    -- nearest subset
    local near = FG:NearestPoints(p, FG.MAX_MARKERS)
    local function d(q) return (q[1] - 29.9) ^ 2 + (q[2] - 71.2) ^ 2 end
    local worstNear = 0
    for _, q in ipairs(near) do if q[3] == 1426 then worstNear = math.max(worstNear, d(q)) end end
    local closerLeft = 0
    local inNear = {}
    for _, q in ipairs(near) do inNear[q] = true end
    for _, q in ipairs(p) do if q[3] == 1426 and not inNear[q] and d(q) < worstNear then closerLeft = closerLeft + 1 end end
    check(#near == FG.MAX_MARKERS and closerLeft == 0, "the markers are the nearest spawns to the player")
    -- a quest without QuestieDB objective points: the game's POI fills the gap
    local saved = ns.Data.quests[key].o
    ns.Data.quests[key].o = nil
    p, src = FG:StepPoints(st)
    check(src == "game" and p[1][1] == 41.2 and p[1][3] == 1426, "no QuestieDB points: the game's POI")
    questPOIs[1426] = nil
    nextWaypoint[id] = { 1455, 0.3, 0.4 }
    p, src = FG:StepPoints(st)
    check(src == "game" and p[1][3] == 1455, "no QuestieDB points, objective in another zone: the game's next waypoint")
    nextWaypoint[id] = nil
    ns.Data.quests[key].o = saved
    -- one waypoint on the nearest spawn; it moves on only once that spawn is cleared
    questPOIs[1426] = nil
    for _, s2 in ipairs(FG:Chapter().steps) do if s2.index < st.index then FG.CDB.done[s2.id] = true end end
    local live, seq, added, opts = {}, 0, {}, nil
    TomTom = {
        AddWaypoint = function(_, m, x, y, o) seq = seq + 1; live[seq] = { m, x, y }; added[#added + 1] = { x, y }; opts = o return seq end,
        RemoveWaypoint = function(_, uid) live[uid] = nil end,
        IsValidWaypoint = function(_, uid) return live[uid] ~= nil end,
    }
    FG:ClearWaypoint(); FG.lastCurrent = nil; FG:Refresh()
    local n = 0
    for _ in pairs(live) do n = n + 1 end
    check(FG:CurrentStep() == st and n == 1, "a single TomTom waypoint")
    check(opts.cleardistance == 0, "TomTom doesn't drop it on arrival")
    local first = added[#added]
    local nearest = FG:NearestPoints(FG:StepPoints(st), 1)[1]
    check(math.abs(first[1] - nearest[1] / 100) < 1e-9 and math.abs(first[2] - nearest[2] / 100) < 1e-9,
        "on the nearest spawn")
    FG:TickWaypoint()
    check(#added == 1, "no churn while you walk towards it")
    -- walk to the spawn, kill and loot
    local px, py = nearest[1], nearest[2]
    C_Map.GetPlayerMapPosition = function() return { GetXY = function() return px / 100, py / 100 end } end
    FG:TickWaypoint()
    check(#added == 1, "arriving is not enough: the arrow stays until you clear the spawn")
    fire("LOOT_OPENED")
    local second = added[#added]
    check(#added == 2 and (second[1] ~= first[1] or second[2] ~= first[2]), "looted: the arrow goes to the next spawn")
    check(FG:IsVisited(nearest), "the cleared spawn is skipped")
    -- objective progress clears the spawn you're at
    local target = FG:NearestPoints(FG:StepPoints(st), 1)[1]
    px, py = target[1], target[2]
    local fulfilled = 0
    C_QuestLog.GetQuestObjectives = function(qid) if qid == id then return { { numFulfilled = fulfilled, numRequired = 10 } } end end
    fire("QUEST_LOG_UPDATE")
    for _ = 1, 100 do GetTime() end           -- a few seconds after the loot
    fulfilled = 1
    fire("QUEST_LOG_UPDATE")
    check(FG:IsVisited(target) and #added == 3, "objective +1 at a spawn: cleared, arrow to the next")
    -- loot and objective +1 from the same kill clear one spawn, not two
    target = FG:NearestPoints(FG:StepPoints(st), 1)[1]
    px, py = target[1], target[2]
    for _ = 1, 100 do GetTime() end
    local before = 0
    for _ in pairs(FG.visited) do before = before + 1 end
    fire("LOOT_OPENED")
    fulfilled = 2
    fire("QUEST_LOG_UPDATE")
    local after = 0
    for _ in pairs(FG.visited) do after = after + 1 end
    check(after == before + 1, "loot + objective from one kill: one spawn cleared")
    for _ = 1, 100 do GetTime() end
    -- an empty spawn: 2.5 minutes there with nothing to clear
    target = FG:NearestPoints(FG:StepPoints(st), 1)[1]
    px, py = target[1], target[2]
    for _ = 1, 4000 do FG:TickWaypoint() end   -- GetTime moves 0.05 s per call in the mock
    check(FG:IsVisited(target), "a spawn with nothing to clear is skipped after a while")
    -- TomTom waypoint removed by hand or by another addon: set again
    live = {}
    FG:TickWaypoint()
    n = 0
    for _ in pairs(live) do n = n + 1 end
    check(n == 1, "waypoint set again if it disappears")
    C_QuestLog.GetQuestObjectives = nil
    C_Map.GetPlayerMapPosition = function() return { GetXY = function() return 0.299, 0.712 end } end
    FG.lastCurrent = "x"; FG:Refresh()
    check(FG.visited == nil, "cleared spawns reset when the step changes")
    TomTom = nil
    FG:ClearWaypoint()
    wipe(qlog) wipe(qorder) wipe(FG.CDB.done)
    realprint("ALL OK points")
end

-- quest IDs checked with the server
do
    for key, id in pairs(FG.idByKey) do serverTitles[id] = FG.titleByKey[key] end
    local wrongKey, goneKey = "dm001:dwarven-outfitters", "dm005:hallowed-memorandum"
    serverTitles[FG.idByKey[wrongKey]] = "Something Else"
    serverTitles[FG.idByKey[goneKey]] = nil
    wipe(requestTimes)
    SlashCmdList.STEPWISE("verify")
    flush()
    local v = FG.verify
    local minGap = math.huge
    for i = 2, #requestTimes do minGap = math.min(minGap, requestTimes[i] - requestTimes[i - 1]) end
    check(#requestTimes == #v.list and minGap >= FG.VERIFY_DELAY - 1e-9,
        string.format("one request per ID, at least %.2f s apart (min %.2f)", FG.VERIFY_DELAY, minGap))
    check(v and not v.running and v.done == #v.list, string.format("verify finished: %d IDs", v and #v.list or 0))
    if LOCALE == "enUS" then
        check(v.count.mismatch == 1 and v.count.missing == 1 and v.count.ok == #v.list - 2,
            string.format("ok %d, wrong %d, missing %d", v.count.ok, v.count.mismatch, v.count.missing))
        local rep = StepwiseExport and StepwiseExport.box:GetText() or ""
        check(rep:find("Something Else") and rep:find("Hallowed Memorandum"), "report lists both problems")
    else
        check(v.count.missing == 1 and v.count.localized == #v.list - 1, "non-English client: only unknown IDs flagged")
    end
    check(#FG.DB.verify.problems == (LOCALE == "enUS" and 2 or 1), "result kept in SavedVariables")
    -- no answer from the server: timeout
    serverAnswer = false
    wipe(serverLoaded)
    SlashCmdList.STEPWISE("verify")
    flush()
    check(not FG.verify.running and FG.verify.count.missing == #FG.verify.list, "no answer: every ID times out as unknown")
    serverAnswer = true
    realprint("ALL OK verify")
end

-- Go to a dungeon, Go by coordinates, boss kills
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done)
    local function upTo(id)
        local st = FG.stepById[id]
        FG:SetChapter(st.chapter)
        for _, s2 in ipairs(ns.Data.chapters[st.chapter].steps) do if s2.index < st.index then FG.CDB.done[s2.id] = true end end
        FG:Refresh()
        return st
    end
    -- ht014: the Hall of Thanes entrance, done when you enter the instance
    local st = upTo("ht014")
    check(FG:CurrentStep() == st and st.inst, "current is ht014 (Go to the dungeon entrance)")
    zone, subzone = "Ironforge", "The Great Forge"
    fire("ZONE_CHANGED")
    check(not FG:IsDone(st), "not done in the Great Forge")
    inInstanceNow = true
    zone, subzone = "Hall of Thanes", ""
    fire("PLAYER_ENTERING_WORLD")
    check(FG:IsDone(st), "done on entering the instance")
    inInstanceNow = false
    -- a Go with no place name and no coordinates is done at the next step's place: lm018 without its own
    st = upTo("lm018")
    local ownC = st.c
    st.c = nil
    check(FG:CurrentStep() == st and not st.dest, "current is lm018 (Go with no place)")
    local c = FG.stepById["lm019"].c[1]
    local mapOf = FG:MapIdFor(c[3])
    C_Map.GetBestMapForUnit = function() return mapOf end
    C_Map.GetPlayerMapPosition = function() return { GetXY = function() return (c[1] + 5) / 100, c[2] / 100 end } end
    FG:TickWaypoint()
    check(not FG:IsDone(st), "not done 5 units away")
    C_Map.GetPlayerMapPosition = function() return { GetXY = function() return (c[1] + 0.5) / 100, c[2] / 100 end } end
    FG:TickWaypoint()
    check(FG:IsDone(st), "done at the next step's place")
    st.c = ownC
    -- a Go step with its own coordinates: ht014 is also done at the entrance
    st = upTo("ht014")
    c = st.c[1]
    mapOf = FG:MapIdFor(c[3])
    C_Map.GetPlayerMapPosition = function() return { GetXY = function() return c[1] / 100, c[2] / 100 end } end
    FG:TickWaypoint()
    check(FG:IsDone(st), "ht014 done at the entrance coordinates too")
    C_Map.GetBestMapForUnit = function() return 1426 end
    C_Map.GetPlayerMapPosition = function() return { GetXY = function() return 0.299, 0.712 end } end
    -- wf004: "... then west into Westfall": done on arrival in Westfall
    st = upTo("wf004")
    check(st.dest == "Westfall", "wf004 goes to Westfall")
    zone, subzone = "Westfall", ""
    fire("ZONE_CHANGED_NEW_AREA")
    check(FG:IsDone(st), "wf004 done in Westfall")
    -- bosses with no quest
    st = upTo("ht022")
    check(st.kill and st.kill[1] == "Magmatus", "ht022 knows its boss")
    fire("ENCOUNTER_END", 3001, "Dark Iron Overseer", 1, 5, 1)
    check(not FG:IsDone(st), "another boss doesn't check it")
    fire("ENCOUNTER_END", 3002, "Magmatus", 1, 5, 0)
    check(not FG:IsDone(st), "a wipe doesn't check it")
    fire("ENCOUNTER_END", 3002, "Magmatus", 1, 5, 1)
    check(FG:IsDone(st), "Magmatus killed: ht022 done")
    st = FG.stepById["ht023"]
    targetName, targetDead = "Plunder", false
    fire("PLAYER_REGEN_ENABLED")
    check(not FG:IsDone(st), "Plunder alive: not done")
    targetDead = true
    fire("PLAYER_REGEN_ENABLED")
    check(FG:IsDone(st), "Plunder dead in your target after the fight: ht023 done")
    targetName, targetDead = nil, false
    zone, subzone = "Dun Morogh", "Coldridge Valley"
    wipe(FG.CDB.done)
    realprint("ALL OK go-and-kill")
end

-- A breadcrumb you never took is passed once the quest it leads to is in the log or turned in
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done)
    FG.frontierCache = nil
    local a, t = FG.stepById["lm077"], FG.stepById["lm079"]
    check(ns.Data.quests[a.q[1]].bc == 1681, "Tormus Deepforge leads to Ironband's Compound")
    check(not FG:IsDone(a), "Tormus Deepforge: to accept")
    qlog[1681] = { title = "Ironband's Compound", complete = false }; qorder[#qorder + 1] = 1681
    check(FG:IsDone(a) and FG:IsDone(t), "Ironband's Compound in the log: Tormus Deepforge passed")
    wipe(qlog) wipe(qorder)
    qdone[1681], qdone[1682] = true, true
    check(FG:IsDone(a) and FG:IsDone(t), "Ironband's Compound turned in: Tormus Deepforge passed")
    wipe(qdone)
    qlog[1680] = { title = "Tormus Deepforge", complete = false }; qorder[#qorder + 1] = 1680
    qlog[1681] = { title = "Ironband's Compound", complete = false }; qorder[#qorder + 1] = 1681
    check(FG:IsDone(a) and not FG:IsDone(t), "Tormus Deepforge taken: still to turn in")
    wipe(qlog) wipe(qorder)
    realprint("ALL OK breadcrumb")
end

-- Travel steps: their coordinates are where you board, they are done where they take you
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done)
    FG.frontierCache = nil
    local function upTo(id)
        wipe(FG.CDB.done)
        local st = FG.stepById[id]
        FG:SetChapter(st.chapter)
        for _, s2 in ipairs(ns.Data.chapters[st.chapter].steps) do if s2.index < st.index then FG.CDB.done[s2.id] = true end end
        FG:Refresh()
        return st
    end
    local function standAt(c)
        local m = FG:MapIdFor(c[3])
        C_Map.GetBestMapForUnit = function() return m end
        C_Map.GetPlayerMapPosition = function() return { GetXY = function() return c[1] / 100, c[2] / 100 end } end
    end
    local flying = false
    UnitOnTaxi = function() return flying end
    local st = upTo("lm044")
    check(FG:CurrentStep() == st and st.dep and st.dest == "Ironforge", "lm044 boards in Thelsamar and goes to Ironforge")
    zone, subzone = "Loch Modan", "Thelsamar"
    standAt(st.c[1])
    FG:TickWaypoint()
    fire("ZONE_CHANGED")
    check(not FG:IsDone(st), "fly to Ironforge: not done at the flight master")
    flying = true
    zone, subzone = "Ironforge", "The Great Forge"
    fire("ZONE_CHANGED_NEW_AREA")
    check(not FG:IsDone(st), "not done while still on the gryphon")
    flying = false
    FG:TickWaypoint()
    check(FG:IsDone(st), "done on landing in Ironforge")
    -- a German client: the game's own name of the area
    st = upTo("lm044")
    zone, subzone = "Eisenschmiede", "Die Große Schmiede"
    C_Map.GetAreaInfo = function(id) if id == st.da[1] then return "Eisenschmiede" end end
    fire("ZONE_CHANGED_NEW_AREA")
    check(FG:IsDone(st), "done in Eisenschmiede on a German client")
    C_Map.GetAreaInfo = nil
    -- "take the boat back to the Forgotten Coast": the game says "The Forgotten Coast"
    st = upTo("fe020")
    check(FG:CurrentStep() == st and st.dep and st.dest == "Forgotten Coast", "fe020 boats to the Forgotten Coast")
    zone, subzone = "Feralas", "Sardor Isle"
    standAt(st.c[1])
    FG:TickWaypoint()
    check(not FG:IsDone(st), "fe020: not done at the island's dock")
    zone, subzone = "Feralas", "The Forgotten Coast"
    fire("ZONE_CHANGED")
    check(FG:IsDone(st), "fe020: done on the Forgotten Coast")
    -- a Go step that isn't travel keeps its coordinates as the place to reach
    st = upTo("hb067")
    check(not st.dep, "hb067 (ride to Norric's hut) is not a travel step")
    -- the Moonglade druid flight (a druid step): done in Rut'theran Village, not at Silva Fil'naveth
    local found = {}
    for _, ch in pairs(ns.Data.chapters) do
        for _, s2 in ipairs(ch.steps) do found[s2.id] = s2 end
    end
    check(found.te218.dep and found.te218.dest == "Rut'theran Village", "te218 flies to Rut'theran Village")
    check(found.hj064.dep and found.hj064.dest == "Moonglade", "hj064: boards at Bluebell, goes to Moonglade")
    check(found.zi201.dep and not found.zi201.dest, "zi201: the skycutter leads to the next step's place")
    UnitOnTaxi = nil
    zone, subzone = "Dun Morogh", "Coldridge Valley"
    C_Map.GetBestMapForUnit = function() return 1426 end
    C_Map.GetPlayerMapPosition = function() return { GetXY = function() return 0.299, 0.712 end } end
    wipe(FG.CDB.done)
    realprint("ALL OK travel")
end

-- Flight paths: learned at the flight master even when the step isn't the current one
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done)
    ERR_NEWTAXIPATH = "New flight path discovered!"
    local taxiNodes = {}
    function GetTaxiMapID() return 1415 end
    C_TaxiMap = { GetAllTaxiNodes = function() return taxiNodes end }
    local wf = FG.stepById["wf011"]
    check(FG:FlightPlace(wf) == "Sentinel Hill" and FG:FlightNpc(wf) == "Thor", "wf011: Sentinel Hill, Thor")
    check(FG:FlightPlace(FG.stepById["dm100"]) == "Ironforge", "dm100: place from its coordinates (Ironforge)")
    check(FG:FlightNpc(FG.stepById["wf061"]) == "Dungar Longdrink", "wf061: NPC name stops at the comma")
    -- current step is wf009 (two steps before): the old code checked only the current step
    FG:SetChapter(wf.chapter)
    for _, s2 in ipairs(ns.Data.chapters[wf.chapter].steps) do if s2.index < wf.index - 2 then FG.CDB.done[s2.id] = true end end
    FG:Refresh()
    check(FG:CurrentStep() ~= wf, "wf011 is not the current step")
    local c = wf.c[1]
    local mapOf = FG:MapIdFor(c[3])
    C_Map.GetBestMapForUnit = function() return mapOf end
    C_Map.GetPlayerMapPosition = function() return { GetXY = function() return (c[1] + 10) / 100, c[2] / 100 end } end
    fire("UI_INFO_MESSAGE", 0, "Quest accepted")
    check(not FG:IsDone(wf), "other messages: not done")
    fire("UI_INFO_MESSAGE", 0, ERR_NEWTAXIPATH)
    check(not FG:IsDone(wf), "learned a path 10 units away (another flight master): not done")
    C_Map.GetPlayerMapPosition = function() return { GetXY = function() return (c[1] + 1) / 100, (c[2] - 1) / 100 end } end
    fire("UI_INFO_MESSAGE", 0, ERR_NEWTAXIPATH)
    check(FG:IsDone(wf), "learned next to Thor: wf011 done")
    -- by NPC name when the position is off
    FG.CDB.done = {}
    FG:Refresh()
    C_Map.GetPlayerMapPosition = function() return { GetXY = function() return (c[1] + 10) / 100, c[2] / 100 end } end
    npcName = "Thor"
    fire("TAXIMAP_OPENED")
    check(FG:IsDone(wf), "flight map opened by Thor: wf011 done")
    npcName = nil
    -- a step behind you, fixed the next time you open any flight map
    FG.CDB.done = {}
    FG:Refresh()
    C_Map.GetBestMapForUnit = function() return 1426 end
    C_Map.GetPlayerMapPosition = function() return { GetXY = function() return 0.299, 0.712 end } end
    -- the flight map lists every node of the continent: state 0 current, 1 reachable, 2 not discovered
    taxiNodes = { { name = "Ironforge, Dun Morogh", state = 0 }, { name = "Sentinel Hill, Westfall", state = 1 },
                  { name = "Thelsamar, Loch Modan", state = 2 }, { name = "Aerie Peak, The Hinterlands", state = 2 } }
    fire("TAXIMAP_OPENED")
    check(FG:IsDone(wf) and FG:IsDone(FG.stepById["dm100"]), "known nodes in the flight map: wf011 and dm100 done")
    check(not FG:IsDone(FG.stepById["lm004"]), "Thelsamar listed but not discovered: lm004 still open")
    check(not FG:IsDone(FG.stepById["hi002"]), "Aerie Peak listed but not discovered: hi002 still open")
    -- a node without a state says nothing
    FG.CDB.done = {}
    taxiNodes = { { name = "Aerie Peak, The Hinterlands" } }
    fire("TAXIMAP_OPENED")
    check(not FG:IsDone(FG.stepById["hi002"]), "node without state: hi002 still open")
    -- checks saved by older versions are reviewed by the next flight map that lists the place
    FG.CDB.done = { hi002 = true, wf011 = true, lm004 = true, fw048 = true }
    FG.CDB.flightReview, FG.CDB.flightCheck = nil, nil
    FG:MarkFlightChecksForReview()
    check(FG.CDB.flightCheck.hi002 and FG.CDB.flightCheck.wf011, "old flight checks put up for review")
    taxiNodes = { { name = "Ironforge, Dun Morogh", state = 0 }, { name = "Sentinel Hill, Westfall", state = 1 },
                  { name = "Thelsamar, Loch Modan", state = 1 }, { name = "Aerie Peak, The Hinterlands", state = 2 } }
    printed = {}
    fire("TAXIMAP_OPENED")
    check(not FG:IsDone(FG.stepById["hi002"]) and FG.CDB.done.hi002 == nil, "Aerie Peak not discovered: old check removed")
    check(FG:IsDone(wf) and FG:IsDone(FG.stepById["lm004"]), "Sentinel Hill and Thelsamar known: kept")
    check(FG.CDB.done.fw048 == true and FG.CDB.flightCheck.fw048, "Everlook, not on this map (other continent): kept until a map lists it")
    local told = false
    for _, l in ipairs(printed) do if l:find("not learned") then told = true end end
    check(not told, "nothing said in chat: the step just shows unchecked")
    FG.CDB.flightReview, FG.CDB.flightCheck = nil, nil
    -- a step forced to 'not done' by hand stays so
    FG.CDB.done = { wf011 = false }
    fire("TAXIMAP_OPENED")
    check(not FG:IsDone(wf), "manual 'not done' wins")
    FG.CDB.done = {}
    taxiNodes = {}
    C_TaxiMap = nil
    GetTaxiMapID = nil
    realprint("ALL OK flight paths")
end

-- One quest, two Do steps: each checks off on its own objective (The State of the Mines)
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done)
    local key = "wf039:the-state-of-the-mines"
    local q = ns.Data.quests[key]
    local id = q.id
    local miners, diggers = FG.stepById["wf041"], FG.stepById["wf040"]
    check(q.on and q.on[1] == "Kobold Digger" and q.on[2] == "Riverpaw Miner", "objectives known, in the game's order: Kobold Digger, Riverpaw Miner")
    check(miners.obj[key][1] == 2 and diggers.obj[key][1] == 1, "wf041 = Riverpaw Miners, wf040 = Kobold Diggers")
    check(miners.index < diggers.index, "the guide now does the miners first")
    FG:SetChapter(miners.chapter)
    for _, s2 in ipairs(ns.Data.chapters[miners.chapter].steps) do if s2.index < miners.index then FG.CDB.done[s2.id] = true end end
    qlog[id] = { title = q.title, complete = false }; qorder[#qorder + 1] = id
    local dig, min = 0, 0
    local en = LOCALE == "enUS"
    C_QuestLog.GetQuestObjectives = function(qid)
        if qid ~= id then return nil end
        return {
            { type = "monster", text = (en and "Kobold Digger slain" or "Koboldbuddler getötet") .. ": " .. dig .. "/4", numFulfilled = dig, numRequired = 4, finished = dig >= 4 },
            { type = "monster", text = (en and "Riverpaw Miner slain" or "Bergmann der Flusspfoten getötet") .. ": " .. min .. "/6", numFulfilled = min, numRequired = 6, finished = min >= 6 },
        }
    end
    FG:Refresh()
    check(FG:CurrentStep() == miners, "current is wf041 (miners)")
    dig = 4
    fire("QUEST_LOG_UPDATE")
    check(FG:IsDone(diggers) and FG:CurrentStep() == miners, "4 diggers killed first: wf040 done, still on the miners")
    dig, min = 0, 6
    FG.CDB.done[diggers.id] = nil
    fire("QUEST_LOG_UPDATE")
    check(FG:IsDone(miners) and not FG:IsDone(diggers), "6 miners: wf041 done, wf040 still open")
    -- a name the game doesn't use, in another order: an objective matched by name isn't reused
    if en then
        local on = q.on
        q.on = { "Riverpaw Miner", "Defias Smuggler" }
        check(FG:ObjectiveDone(key, 1) == true and FG:ObjectiveDone(key, 2) == false, "unknown name: takes the objective left over, not the miners again")
        q.on = on
    end
    -- the whole-quest steps are unchanged
    check(not FG:IsDone(FG.stepById["wf046"]), "turn-in not done")
    -- points: a Do step about one objective only gets that objective's spawns
    local saved = diggers.c
    diggers.c = nil
    local pts = FG:StepPoints(diggers)
    local only1 = true
    for _, p in ipairs(pts) do if p[4] ~= 1 then only1 = false end end
    check(#pts > 0 and only1, string.format("wf040 without text coordinates: %d Jangolode spawns only", #pts))
    diggers.c = saved
    -- Redridge Goulash: rr025 covers snouts and spider meat; once the snouts are done only the spiders are left
    local gk = "rr014:redridge-goulash"
    local gq = ns.Data.quests[gk]
    local gs = FG.stepById["rr025"]
    local snout, condor, spider = 0, 0, 0
    qlog[gq.id] = { title = gq.title, complete = false }; qorder[#qorder + 1] = gq.id
    C_QuestLog.GetQuestObjectives = function(qid)
        if qid ~= gq.id then return nil end
        return {
            { text = "Great Goretusk Snout: " .. snout .. "/5", numFulfilled = snout, numRequired = 5, finished = snout >= 5 },
            { text = "Tough Condor Meat: " .. condor .. "/5", numFulfilled = condor, numRequired = 5, finished = condor >= 5 },
            { text = "Crisp Spider Meat: " .. spider .. "/5", numFulfilled = spider, numRequired = 5, finished = spider >= 5 },
        }
    end
    local saved2 = gs.c
    gs.c = nil
    local function kinds(p)
        local k = {}
        for _, x in ipairs(p) do k[x[4]] = true end
        return k
    end
    local k = kinds(FG:StepPoints(gs))
    check(k[1] and k[4] and not k[2], "rr025: snout and spider spawns, no condors (masks 1 and 4)")
    snout = 5
    k = kinds(FG:StepPoints(gs))
    check(k[4] and not k[1] and not k[2], "snouts done: only spider spawns")
    check(not FG:IsDone(gs), "rr025 not done with only the snouts")
    spider = 5
    check(FG:IsDone(gs) and not FG:IsDone(FG.stepById["rr034"]), "snouts and spiders: rr025 done, rr034 (condors) still open")
    gs.c = saved2
    C_QuestLog.GetQuestObjectives = nil
    wipe(qlog) wipe(qorder) wipe(FG.CDB.done)
    realprint("ALL OK split objectives")
end

-- Written coordinates of a Do step with several objectives: left once their objectives are done
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done)
    local st = FG.stepById["lm028"]          -- Thelsamar Blood Sausages @(27.7,25.3): boars and bears there
    local key = st.ck
    local q = ns.Data.quests[key]
    check(key == "lm016:thelsamar-blood-sausages" and st.c[1][4] == 3, "lm028: the written spot is for intestines and bear meat (mask 3)")
    check(q.ot[1] == "item" and q.oi[3] and q.oi[3] > 0, "objective types and item IDs in Data.lua")
    qlog[q.id] = { title = q.title, complete = false }; qorder[#qorder + 1] = q.id
    local have = { 0, 0, 0 }
    local en = LOCALE == "enUS"
    local names = en and { "Boar Intestines", "Bear Meat", "Spider Ichor" } or { "Eberdärme", "Bärenfleisch", "Spinnensekret" }
    C_QuestLog.GetQuestObjectives = function(qid)
        if qid ~= q.id then return nil end
        local out = {}
        for i = 1, 3 do out[i] = { text = names[i] .. ": " .. have[i] .. "/3", type = "item", numFulfilled = have[i], numRequired = 3, finished = have[i] >= 3 } end
        return out
    end
    local p, src = FG:StepPoints(st)
    check(src == "text" and p[1][1] == 27.7, "nothing done: the written spot")
    have[1] = 3
    p, src = FG:StepPoints(st)
    check(src == "text", "intestines done, bear meat still open: still the written spot")
    have[2] = 3
    p, src = FG:StepPoints(st)
    local allIchor = #p > 0
    for _, x in ipairs(p) do if not FG.hasBit(x[4], 3) then allIchor = false end end
    check(src == "db" and allIchor, string.format("intestines and meat done: %d Spider Ichor spawns, not the written spot", #p))
    -- non-English client, item objectives listed in another order: found by the item's name
    if not en then
        names = { "Spinnensekret", "Eberdärme", "Bärenfleisch" }
        local itemNames = { [q.oi[1]] = "Eberdärme", [q.oi[2]] = "Bärenfleisch", [q.oi[3]] = "Spinnensekret" }
        C_Item = { GetItemNameByID = function(id) return itemNames[id] end }
        have = { 0, 3, 3 }   -- game order: ichor 0, intestines 3, meat 3
        check(FG:ObjectiveDone(key, 1) == true and FG:ObjectiveDone(key, 3) == false, "localized item names: right objective whatever the order")
        C_Item = nil
    end
    -- the same mob drops two objectives (Crocolisk Meat and Skin): its spawns carry both bits
    local cq = ns.Data.quests["lm058:crocolisk-hunting"]
    check(cq.o[1][4] == 3, "Crocolisk spawns count for both objectives (mask 3)")
    -- "Black Ravager" vs "Young Black Ravager": the longest name wins
    local ik = "dw035:iras-dagger"
    local iq = ns.Data.quests[ik]
    qlog[iq.id] = { title = iq.title, complete = false }; qorder[#qorder + 1] = iq.id
    C_QuestLog.GetQuestObjectives = function(qid)
        if qid ~= iq.id then return nil end
        return { { text = "Young Black Ravager slain: 0/1", type = "monster", numFulfilled = 0, numRequired = 1 },
                 { text = "Black Ravager slain: 1/1", type = "monster", numFulfilled = 1, numRequired = 1 } }
    end
    if en then
        check(FG:ObjectiveDone(ik, 1) == false and FG:ObjectiveDone(ik, 2) == true, "Black Ravager is not Young Black Ravager")
    end
    C_QuestLog.GetQuestObjectives = nil
    wipe(qlog) wipe(qorder)
    realprint("ALL OK written spots")
end

-- Target button: the mobs a Do step still needs, in the client's language; in combat it waits
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done)
    local gk = "rr014:redridge-goulash"
    local gq = ns.Data.quests[gk]
    local gs = FG.stepById["rr025"]           -- snouts and spider meat; the condors are rr034
    FG:SetChapter(gs.chapter)
    for _, s2 in ipairs(ns.Data.chapters[gs.chapter].steps) do if s2.index < gs.index then FG.CDB.done[s2.id] = true end end
    local L = ({ deDE = "de", frFR = "fr" })[LOCALE]
    local function nm(id) return (L and ns.Data.npcNames[L][id]) or ns.Data.npcNames.en[id] end
    local BOAR, CONDOR, SPIDER = nm(547), nm(428), nm(442)
    check(FG:StepTargets(gs) == nil, "quest not in the log: no targets")
    qlog[gq.id] = { title = gq.title, complete = false }; qorder[#qorder + 1] = gq.id
    local have = { 0, 0, 0 }
    C_QuestLog.GetQuestObjectives = function(qid)
        if qid ~= gq.id then return nil end
        local out = {}
        for i = 1, 3 do out[i] = { text = "x: " .. have[i] .. "/5", type = "item", numFulfilled = have[i], numRequired = 5, finished = have[i] >= 5 } end
        return out
    end
    FG:Refresh()
    check(FG:CurrentStep() == gs, "current step is rr025")
    local function has(list, name) for _, n in ipairs(list or {}) do if n == name then return true end end return false end
    local names = FG:StepTargets(gs)
    check(names and names[1] == BOAR and has(names, SPIDER) and not has(names, CONDOR),
        "rr025 targets the boars first, then the spiders, not the condors (" .. LOCALE .. ": " .. tostring(BOAR) .. ")")
    local row
    for _, r in ipairs(FG.frame.rows) do if r.step == gs and r:IsShown() then row = r end end
    check(row and type(row.tgtNames) == "table", "the row of rr025 has mobs to target")
    -- other rows: on Do steps, targets only for a quest in the log (the condors, rr034, if it is shown);
    -- an Accept step targets its quest giver
    local stray = {}
    for _, r in ipairs(FG.frame.rows) do
        if r:IsShown() and r.step ~= gs and type(r.tgtNames) == "table" and r.step.k ~= "A"
            and not (r.step.k == "C" and r.step.q and r.step.q[1] == gk) then
            stray[#stray + 1] = r.step.id
        end
        if r:IsShown() and r.step == FG.stepById["rr027"] then
            check(type(r.tgtNames) == "table" and r.tgtNames[1] == nm(ns.Data.quests["rr027:delivering-daffodils"].gn[1]),
                "rr027 shown: its row targets the quest giver")
        end
        if r:IsShown() and r.step == FG.stepById["rr034"] then
            check(type(r.tgtNames) == "table" and r.tgtNames[1] == CONDOR, "rr034 shown: its row targets the condors")
        end
    end
    check(#stray == 0, "no targets on the other steps shown " .. table.concat(stray, ","))
    check(rawget(row, "tgt") == nil, "no target mark: the row itself is the button")
    local b = StepwiseTarget1
    local macro = b and b:GetAttribute("macrotext1") or ""
    check(b and b:IsShown() and b:GetAttribute("type1") == "macro" and macro:find("/targetexact " .. BOAR, 1, true)
        and macro:find("/targetexact [noexists][dead] " .. SPIDER, 1, true) and macro:find("^/cleartarget\n"),
        "a secure button over the row: its macro targets the boars, then the spiders")
    check(b.row == row and type(row.clickW) == "number" and row.clickW > row.textX, "the button covers the row up to the marks")
    -- its clicks are the row's: left, the waypoint too; right, done or not done; the press alone does nothing
    local realWay, wayStep = FG.SetWaypoint, nil
    FG.SetWaypoint = function(_, st) wayStep = st end
    b:GetScript("PostClick")(b, "LeftButton", true)
    check(wayStep == nil, "a press alone: nothing yet")
    b:GetScript("PostClick")(b, "LeftButton", false)
    check(wayStep == gs, "left click on the row: the waypoint of rr025")
    FG.SetWaypoint = realWay
    b:GetScript("PostClick")(b, "RightButton", false)
    check(FG:IsDone(gs), "right click on the row: rr025 done")
    check(not (b:IsShown() and b.step == gs), "rr025 done: no more targets, the button leaves its row")
    local doneRow
    for _, r in ipairs(FG.frame.rows) do if r:IsShown() and r.step == gs then doneRow = r end end
    check(doneRow and doneRow.isDone, "rr025 still shown, greyed out")
    doneRow:GetScript("OnClick")(doneRow, "RightButton")
    local back = false
    for _, pb in ipairs(FG.targetPool) do if pb:IsShown() and pb.step == gs then back = true end end
    check(not FG:IsDone(gs) and back, "right click on the row itself: rr025 to do, a button is back over it")
    for _, r in ipairs(FG.frame.rows) do if r:IsShown() and r.step == gs then row = r end end
    have[1] = 5
    fire("QUEST_LOG_UPDATE")
    check(not has(FG:StepTargets(gs), BOAR) and not b:GetAttribute("macrotext1"):find(BOAR, 1, true), "snouts done: the boars leave the macro")
    -- in combat the buttons can't change: they wait for the fight to end
    inCombat = true
    local before = b:GetAttribute("macrotext1")
    have[1] = 0
    fire("QUEST_LOG_UPDATE")
    check(b:GetAttribute("macrotext1") == before and FG.targetsDirty, "in combat: the macro waits")
    inCombat = false
    FG.targetEvents:GetScript("OnEvent")(FG.targetEvents, "PLAYER_REGEN_ENABLED")
    check(b:GetAttribute("macrotext1"):find(BOAR, 1, true) and not FG.targetsDirty, "after the fight: the macro is updated")
    -- a name learned from the mob in game wins (another client language, or a name the server changed)
    local realGUID, realName = UnitGUID, UnitName
    UnitGUID = function(u) if u == "mouseover" then return "Creature-0-1-2-3-547-0" end end
    UnitName = function(u) if u == "mouseover" then return "Cinghiale Zannagrossa" end return realName(u) end
    FG.targetEvents:GetScript("OnEvent")(FG.targetEvents, "UPDATE_MOUSEOVER_UNIT")
    UnitGUID, UnitName = realGUID, realName
    check(FG:StepTargets(gs)[1] == "Cinghiale Zannagrossa" and b:GetAttribute("macrotext1"):find("Cinghiale Zannagrossa", 1, true),
        "a name learned on mouseover goes in the macro")
    StepwiseDB.npcNames = nil
    FG:RenderUI()
    -- in combat the rows hold still, so each button stays over its step
    local function rowSteps()
        local t = {}
        for _, r in ipairs(FG.frame.rows) do if r:IsShown() then t[#t + 1] = r.step.id end end
        return table.concat(t, ",")
    end
    local beforeRows = rowSteps()
    inCombat = true
    have = { 5, 0, 5 }
    fire("QUEST_LOG_UPDATE")
    check(FG:IsDone(gs) and FG:TargetsLocked() and rowSteps() == beforeRows, "in combat, rr025 done: the rows hold still")
    check(row.step == gs and row.isDone == true, "in combat: rr025 still greys out")
    FG.frame:GetScript("OnMouseWheel")(FG.frame, -1)
    check(rowSteps() == beforeRows and (FG.scroll or 0) == 0, "in combat: the mouse wheel waits too")
    inCombat = false
    FG.targetEvents:GetScript("OnEvent")(FG.targetEvents, "PLAYER_REGEN_ENABLED")
    check(rowSteps() ~= beforeRows and not FG:TargetsLocked(), "after the fight: the list moves on")
    -- the quest complete: nothing left to target
    have = { 5, 5, 5 }
    complete(gq.id)
    local over = false
    for _, pb in ipairs(FG.targetPool) do if pb:IsShown() and pb.step == gs then over = true end end
    check(not over and FG:StepTargets(gs) == nil, "quest complete: no target button over rr025")
    C_QuestLog.GetQuestObjectives = nil
    wipe(qlog) wipe(qorder) wipe(FG.CDB.done)
    realprint("ALL OK target button")
end

-- NPC targets: the giver on an Accept step until the quest is taken, the NPC that takes it on a
-- Turn in step once it is in the log
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done)
    local L = ({ deDE = "de", frFR = "fr" })[LOCALE]
    local function nm(id) return (L and ns.Data.npcNames[L][id]) or ns.Data.npcNames.en[id] end
    local gk = "rr014:redridge-goulash"
    local gq = ns.Data.quests[gk]
    local acc, turn = FG.stepById["rr014"], FG.stepById["rr040"]
    check(gq.gn and gq.fn, "Redridge Goulash has its giver and the NPC that takes it")
    local giver, taker = nm(gq.gn[1]), nm(gq.fn[1])
    check(FG:StepTargets(acc)[1] == giver and FG:StepTargets(turn) == nil, "not taken: the Accept step targets the giver")
    qlog[gq.id] = { title = gq.title, complete = false }; qorder[#qorder + 1] = gq.id
    FG:Refresh()
    check(FG:StepTargets(acc) == nil and FG:StepTargets(turn)[1] == taker, "in the log: the Turn in step targets who takes it")
    complete(gq.id)
    check(FG:StepTargets(turn)[1] == taker, "complete: still the NPC that takes it")
    wipe(qlog) wipe(qorder)
    qdone[gq.id] = true
    check(FG:StepTargets(acc) == nil and FG:StepTargets(turn) == nil, "turned in: no targets")
    wipe(qdone)
    wipe(qlog) wipe(qorder) wipe(FG.CDB.done)
    FG:Refresh()
    realprint("ALL OK npc targets")
end

-- Quest items: a Do step whose quest item has a "Use:" effect shows it on the right, with a secure
-- button over it; only that row gives the item room
do
    wipe(qlog) wipe(qorder) wipe(FG.CDB.done)
    local st = FG.stepById["bs025"]
    local key = st.q[1]
    local q = ns.Data.quests[key]
    check(q.si == 12284, "Broodling Essence hands over the Draco-Incarcinatrix 900")
    FG:SetChapter(st.chapter)
    for _, s2 in ipairs(ns.Data.chapters[st.chapter].steps) do if s2.index < st.index then FG.CDB.done[s2.id] = true end end
    local bag, spell = {}, {}
    GetItemCount = function(id) return bag[id] or 0 end
    GetItemSpell = function(id) return spell[id] end
    GetItemIcon = function() return 134400 end
    qlog[q.id] = { title = q.title, complete = false }; qorder[#qorder + 1] = q.id
    FG:Refresh()
    check(FG:StepItem(st) == nil, "the item not in the bags: no button")
    bag[12284] = 1
    check(FG:StepItem(st) == nil, "an item with no Use: effect: no button")
    spell[12284] = "Draco-Incarcinatrix 900"
    FG.targetEvents:GetScript("OnEvent")(FG.targetEvents, "BAG_UPDATE_DELAYED")
    check(FG:StepItem(st) == 12284, "in the bags with a Use: effect: bs025 uses it")
    local row
    for _, r in ipairs(FG.frame.rows) do if r:IsShown() and r.step == st then row = r end end
    check(row and row.itemId == 12284 and row.item:IsShown(), "the row of bs025 shows the item")
    local b = StepwiseItem1
    check(b and b:IsShown() and b:GetAttribute("type1") == "item" and b:GetAttribute("item1") == "item:12284",
        "a secure button over the item uses it")
    check(row.clickW == row.textX + row.textW - 20, "the text of bs025 gives the item room")
    for _, r in ipairs(FG.frame.rows) do
        if r:IsShown() and r ~= row then
            check(not r.item:IsShown() and r.clickW == r.textX + r.textW, "no item and the full width on " .. r.step.id)
        end
    end
    inCombat = true
    check(FG:TargetsLocked(), "in combat with an item button out: the rows hold still")
    inCombat = false
    complete(q.id)
    check(not b:IsShown() and FG:StepItem(st) == nil, "quest complete: the item leaves the row")
    -- a quest with no item in the data (like Bark Bite's poultice): the quest log's own item,
    -- where the client has it, as in Questie
    local nk
    for key, q2 in pairs(ns.Data.quests) do if q2.id == 92819 then nk = key end end
    local ns2
    for _, cid in pairs(ns.Data.route) do
        for _, s2 in ipairs(ns.Data.chapters[cid].steps) do if s2.k == "C" and s2.q and s2.q[1] == nk then ns2 = s2 end end
    end
    check(nk and ns2, "Destruction in Deadmines has a Do step on the route")
    if nk and ns2 then
        local kq = ns.Data.quests[nk]
        FG.idByKey[nk] = FG.idByKey[nk] or kq.id
        qlog[kq.id] = { title = kq.title, complete = false }; qorder[#qorder + 1] = kq.id
        FG:Refresh()
        bag[33009] = 1; spell[33009] = "Feed"
        check(FG:StepItem(ns2) == nil, "no item in the data and no quest log API: no button")
        GetQuestLogSpecialItemInfo = function() return "|cffffffff|Hitem:33009::::::::|h[Detonator]|h|r" end
        check(FG:StepItem(ns2) == 33009, "the quest log's special item when the data has none")
        GetQuestLogSpecialItemInfo = nil
    end
    GetItemCount, GetItemSpell, GetItemIcon = nil, nil, nil
    wipe(qlog) wipe(qorder) wipe(FG.CDB.done)
    realprint("ALL OK quest item button")
end

-- a step clicked over and over: the same chat message once
do
    local n0 = #printed
    for _ = 1, 5 do FG:PrintOnce("no coordinates for this step") end
    check(#printed - n0 <= 1, "the same message, clicked five times: once in the chat")
    realprint("ALL OK quiet repeats")
end

-- Wetlands I: the flight path step is not skipped by quests turned in after it; the waypoint
-- comes back when the next step is at the same NPC and the old one was dropped
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done)
    local fp = FG.stepById["wl011"]
    check(FG:FlightNpc(fp) == "Shellei Brondir", "wl011 names its flight master")
    local ch = ns.Data.chapters[fp.chapter]
    for _, st in ipairs(ch.steps) do
        if st.index > fp.index and st.index < fp.index + 25 then
            for _, key in ipairs(st.q or {}) do qdone[FG.idByKey[key]] = true end
        end
    end
    FG:SetChapter(fp.chapter)
    check(not FG:IsDone(fp), "wl011 stays open after later turn-ins")
    check(FG:IsDone(FG.stepById["wl010"]) or FG.stepById["wl010"].q, "a Go step before it is still caught up")
    wipe(qdone)
    -- Daily Delivery: two Accept steps for the same quest share its state
    local a1, a2 = FG.stepById["wl058"], FG.stepById["wl061"]
    check(FG.idByKey[a1.q[1]] == 469 and FG.idByKey[a2.q[1]] == 469, "wl058 and wl061 are both Daily Delivery (469)")
    qlog[469] = { title = "Daily Delivery", complete = false }; qorder[#qorder + 1] = 469
    check(FG:IsDone(a1) and FG:IsDone(a2), "taken on the way in: the second chance is done too")
    wipe(qlog) wipe(qorder)
    -- same point for two steps in a row, TomTom dropped the waypoint: set again on the step change
    local live, seq = {}, 0
    TomTom = {
        AddWaypoint = function(_, m, x, y, o) seq = seq + 1; live[seq] = true return seq end,
        RemoveWaypoint = function(_, uid) live[uid] = nil end,
        IsValidWaypoint = function(_, uid) return live[uid] ~= nil end,
    }
    FG.CDB.wp = "auto"
    local tp = FG.stepById["wl049"]
    for _, st in ipairs(ch.steps) do if st.index < tp.index then FG.CDB.done[st.id] = true end end
    FG:ClearWaypoint(); FG.lastCurrent = nil; FG:Refresh()
    check(FG:CurrentStep() == tp and next(live) ~= nil, "waypoint on Rethiel for wl049")
    live = {}                                   -- TomTom cleared it on arrival
    FG.CDB.done[tp.id] = true
    FG:Refresh()
    check(FG:CurrentStep().id == "wl050" and next(live) ~= nil, "wl050 at the same spot: waypoint set again")
    TomTom = nil
    FG:ClearWaypoint()
    wipe(FG.CDB.done)
    realprint("ALL OK wetlands fixes")
end

-- Warrior support: the class comes from the character, steps and notes follow it
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done)
    local function login(name, token, race)
        UnitClass = function() return name, token end
        UnitRace = function() return race or "Gnome", race or "Gnome" end
        printed = {}
        fire("PLAYER_LOGIN")
    end
    local function said(pat)
        for _, l in ipairs(printed) do if l:find(pat) then return true end end
        return false
    end
    local function has(t, x) for _, v in ipairs(t or {}) do if v == x then return true end end return false end
    check(has(ns.Data.races.priest, "gnome") and has(ns.Data.races.warrior, "dwarf"), "data: Gnome Priest, Dwarf Warrior")
    login("Warrior", "WARRIOR", "Dwarf")
    check(FG.classToken == "warrior" and FG.raceToken == "dwarf", "class and race read from the character: dwarf warrior")
    check(not said("written for") and not said("no steps written"), "dwarf warrior: no warning at login")
    check(not FG:IsVisible(FG.stepById["dm005"]) and FG:IsVisible(FG.stepById["dm141"]), "warrior: Simple Rune, not Hallowed Memorandum")
    check(ns.Data.quests["dm141:simple-rune"].id == 3106 and ns.Data.quests["dm146:muren-stormpike"].id == 1679,
        "warrior quests matched to the dwarf warrior IDs (3106, 1679)")
    FG:SetChapter("dun-morogh")
    for _, st in ipairs(FG:Chapter().steps) do if st.index < FG.stepById["dm005"].index then FG.CDB.done[st.id] = true end end
    FG:Refresh()
    check(FG:CurrentStep().id == "dm141", "warrior: the current step skips the priest step (now " .. FG:CurrentStep().id .. ")")
    -- a step with a priest note and a warrior note: each class reads its own
    local both
    for _, cid in ipairs(ns.Data.route) do
        for _, st in ipairs(ns.Data.chapters[cid].steps) do
            local f = st.notes and st.notes.f
            if f and not st.f then
                local p, w = false, false
                for _, x in ipairs(f) do if x and x.class == "priest" then p = true end if x and x.class == "warrior" then w = true end end
                if p and w and not both then both = st end
            end
        end
    end
    check(both ~= nil, "a step with one note per class: " .. (both and both.id or "none"))
    local wn = table.concat(FG:StepNotes(both), " ")
    check(not wn:find("Priest") or wn:find("Warrior"), "warrior sees the warrior note")
    local wcount = #FG:StepNotes(both)
    -- the warrior-only note of Vejrek sits on a warrior step
    local vej = FG.stepById["dm150"]
    check(FG:StepNotes(vej) and FG:StepNotes(vej)[1]:find("Vejrek"), "dm150 carries the Vejrek note")
    -- back on the priest: same data, other steps and notes
    login("Priest", "PRIEST", "Gnome")
    check(not said("written for"), "gnome priest: no warning at login")
    check(FG.classToken == "priest" and FG:IsVisible(FG.stepById["dm005"]) and not FG:IsVisible(FG.stepById["dm141"]), "priest again: Hallowed Memorandum")
    check(not FG:IsVisible(FG.stepById["dm150"]), "priest doesn't see Vejrek")
    local pn = FG:StepNotes(both)
    check(pn and #pn == wcount and table.concat(pn, " ") ~= wn, "priest reads the priest note on the same step")
    -- a class the guide isn't written for: told at login
    login("Monk", "MONK")
    local told = false
    for _, l in ipairs(printed) do if l:find("no steps written for your class") then told = true end end
    check(told and not FG:IsVisible(FG.stepById["dm005"]) and not FG:IsVisible(FG.stepById["dm141"]), "monk: warned, no class steps")
    -- a gnome warrior is one of the guide's pairs now: no warning
    login("Warrior", "WARRIOR", "Gnome")
    check(not said("written for") and not FG:IsVisible(FG.stepById["dm141"]) and FG:IsVisible(FG.stepById["dm172"]), "gnome warrior: no warning, Simple Memorandum, not the dwarf's Simple Rune")
    -- a race the guide doesn't pair with the class: class steps still shown, told
    login("Paladin", "PALADIN", "Gnome")
    check(said("written for a Human/Dwarf Paladin"), "gnome paladin: warned (Human/Dwarf Paladin)")
    login("Priest", "PRIEST", "Gnome")
    wipe(FG.CDB.done)
    realprint("ALL OK warrior")
end

-- 2026-11-20 guide: chapters to 40, Go / hearth targets read from the text
do
    local D = ns.Data
    check(#D.route >= 19 and D.chapters["stranglethorn-3"] ~= nil, "route goes at least to Stranglethorn III")
    check(FG.stepById["dm044"].bind[1] == "Kharanos" and FG.stepById["dm151"].dest == "Kharanos", "\"Kharanos if your hearthstone is ready\" -> Kharanos")
    check(FG.stepById["dw001"].dest == "Darkshire" and FG.stepById["hb008"].dest == "Southshore", "Go: last place named (Darkshire), first sentence only (Southshore)")
    check(FG.stepById["ar028"].dest == "Refuge Pointe", "into Arathi Highlands and on to Refuge Pointe -> Refuge Pointe")
    check(FG.stepById["hb037"].inst and FG.stepById["s3015"].inst, "City of Dalaran and The Drowned City: done on entering the instance")
    check(FG.stepById["ar007"].c[1][3] == "Hillsbrad Foothills", "ar007: the Southshore inn is in Hillsbrad, not Arathi")
    local bb = FG.stepById["s1029"]
    bindLoc = "The Salty Sailor Tavern"
    check(FG:BindDone(bb), "Booty Bay hearth: the tavern's name counts")
    bindLoc = "Coldridge Valley"
    check(D.quests["s3048:an-acquaintance-in-southshore"].id == 95786 and D.quests["s1017:kurzens-mystery"].id == 207, "quests new in Forever: QuestieDB (Dec 9) has An Acquaintance in Southshore (95786)")
    -- 2026-11-20b: "G: go to Howin Kindfeather @(49.4,42.1)": an NPC, not a place: done at the coordinates
    local hw = FG.stepById["wt023"]
    check(hw.k == "G" and hw.dest == nil and hw.c and hw.c[1][1] == 49.4, "wt023: Go to an NPC has no place name, only its coordinates")
    check(#FG.stepById["wt005"].q == 2, "wt005: This Land Was Their Land no longer taken")
    realprint("ALL OK 2026-11-20 guide")
end

-- "hearth to X" counts only once the step before it is done (not caught up by later turn-ins,
-- not by a hearth used earlier)
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done)
    local hs, prev = FG.stepById["wt044"], FG.stepById["wt043"]
    check(hs.k == "H" and not hs.set and FG:PrevStep(hs) == prev and prev.k == "A", "wt044 hearth, wt043 Accept before it")
    local skip = {}
    for _, key in ipairs(prev.q) do skip[FG.idByKey[key]] = true end
    local ch = ns.Data.chapters[hs.chapter]
    for _, st in ipairs(ch.steps) do
        for _, key in ipairs(st.q or {}) do
            local id = FG.idByKey[key]
            if id and not skip[id] then qdone[id] = true end
        end
    end
    FG:SetChapter(hs.chapter)
    check(FG:Frontier(ch) > hs.index, "quests after the hearth turned in: the catch-up passes it")
    check(not FG:IsDone(prev) and not FG:IsDone(hs), "wt043 not taken: wt044 stays open")
    check(FG:CurrentStep() == prev, "current is wt043")
    fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 8690)
    check(not FG:IsDone(hs), "hearth used with wt043 still open: wt044 not checked")
    local id = FG.idByKey[prev.q[1]]
    qlog[id] = { title = "x", complete = false }; qorder[#qorder + 1] = id
    for i = 2, #prev.q do local j = FG.idByKey[prev.q[i]]; qlog[j] = { title = "x", complete = false }; qorder[#qorder + 1] = j end
    FG:Refresh()
    check(FG:IsDone(prev) and FG:IsDone(hs), "wt043 taken: wt044 caught up")
    -- the hearth as the current step: checked on the cast
    wipe(qdone) wipe(FG.CDB.done)
    for _, st in ipairs(ch.steps) do if st.index < hs.index then FG.CDB.done[st.id] = true end end
    zone, subzone = "Wetlands", "Dun Modr"
    FG:Refresh()
    check(FG:CurrentStep() == hs and not FG:IsDone(hs), "current is wt044")
    fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 8690)
    check(FG:IsDone(hs), "hearth cast on the current step: wt044 done")
    zone, subzone = "Dun Morogh", "Coldridge Valley"
    wipe(qlog) wipe(qorder) wipe(FG.CDB.done)
    realprint("ALL OK hearth order")
end

-- Step coordinates on the map of their quest: a coordinate that matches one of the quest's
-- QuestieDB points only on another map has the wrong zone (the chapter's, not the one it's in)
do
    local D = ns.Data
    local mapName = {}
    for n, m in pairs(D.zoneMaps) do mapName[m] = mapName[m] or n end
    local function near(a, b) return math.abs(a[1] - b[1]) <= 0.8 and math.abs(a[2] - b[2]) <= 0.8 end
    local wrong = {}
    for cid, ch in pairs(D.chapters) do
        for _, st in ipairs(ch.steps) do
            for _, c in ipairs(st.q and st.c or {}) do
                local m, same, other = D.zoneMaps[c[3]], false, nil
                for _, key in ipairs(st.q) do
                    local q = D.quests[key] or {}
                    for _, f in ipairs({ "g", "e", "o" }) do
                        for _, p in ipairs(q[f] or {}) do
                            if near(c, p) then
                                if p[3] == m then same = true else other = mapName[p[3]] or tostring(p[3]) end
                            end
                        end
                    end
                end
                if not same and other then wrong[#wrong + 1] = st.id .. " " .. tostring(c[3]) .. " -> " .. other end
            end
        end
    end
    table.sort(wrong)
    check(#wrong == 0, "step coordinates on their quest's map (" .. table.concat(wrong, ", ", 1, math.min(#wrong, 5)) .. ")")
    check(FG.stepById["ug007"].c[1][3] == "Tanaris" and FG.stepById["ws050"].c[1][3] == "Un'Goro Crater",
        "Gadgetzan in the Un'Goro chapter is in Tanaris, Torwa in the Winterspring chapter in Un'Goro")
    check(FG.stepById["ar024"].c[1][3] == "Hillsbrad Foothills", "the way to Thoradin's Wall in the Arathi chapter is in Hillsbrad")
    realprint("ALL OK coordinate zones")
end

-- 2026-11-30 guide: The Riverglades I and II (40-45), quests not in QuestieDB yet
do
    local D = ns.Data
    check(#D.route >= 21 and D.chapters["riverglades-2"] ~= nil, "route goes at least to The Riverglades II")
    check(FG:MapIdFor("The Riverglades") == 2548 or D.zoneMaps["The Riverglades"] == 2548, "The Riverglades -> uiMap 2548")
    local missing, withC = 0, 0
    for _, cid in ipairs({ "riverglades", "riverglades-2" }) do
        for _, st in ipairs(D.chapters[cid].steps) do
            if st.q then
                for _, key in ipairs(st.q) do if not D.quests[key].id then missing = missing + 1 end end
                if st.c then withC = withC + 1 end
            end
        end
    end
    check(missing == 0 and FG:StepPoints(FG.stepById["rg002"]) ~= nil, "Riverglades quests: every one has a QuestieDB ID now (Dec 9), rg002 has points")
    -- a quest without ID still points at the written coordinates
    local rk = FG.stepById["rg002"].q[1]
    local saved = D.quests[rk].id
    D.quests[rk].id = nil
    check(FG:StepPoints(FG.stepById["rg002"]) ~= nil, "a Riverglades quest without ID still points at the written coordinates")
    D.quests[rk].id = saved
    check(FG.stepById["rg037"].set and FG.stepById["rg037"].bind[1] == "Farholde Keep", "hearthstone at Farholde Keep")
    check(FG.stepById["rv092"].inst, "Krol'dok Stronghold: done on entering the instance")
    realprint("ALL OK riverglades")
end

-- 2026-12-02 guide: 45-60. Go steps with written coordinates are also done there; place
-- names trimmed; "hearth to the X"; Return to Chillwind Camp matched cauldron by cauldron
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done)
    local D = ns.Data
    check(D.chapters["silithus"] ~= nil and D.route[#D.route] == "silithus", "route ends in Silithus (60)")
    check(FG.stepById["sd001"].dest == "Auberdine" and FG.stepById["sd002"].dest == "Valley of Bones", "place names without the tail")
    check(FG.stepById["hk149"].dest == "Summit of Eternity" and FG.stepById["hk140"].bind[1] == "Summit of Eternity", "hearth to the Summit of Eternity")
    local ids = {}
    for _, k in ipairs({ "pl022", "pl059", "pl075", "pl106" }) do
        ids[#ids + 1] = D.quests[k .. ":return-to-chillwind-camp"].id
    end
    check(ids[1] == 5217 and ids[2] == 5220 and ids[3] == 5223 and ids[4] == 5226, "Return to Chillwind Camp: 5217, 5220, 5223, 5226")
    -- fw044: "Donova Snowden's camp" isn't a subzone name: done at its coordinates
    local st = FG.stepById["fw044"]
    FG:SetChapter(st.chapter)
    for _, s2 in ipairs(D.chapters[st.chapter].steps) do if s2.index < st.index then FG.CDB.done[s2.id] = true end end
    C_Map.GetBestMapForUnit = function() return 1452 end
    C_Map.GetPlayerMapPosition = function() return { GetXY = function() return 0.40, 0.45 end } end
    zone, subzone = "Winterspring", "Frostfire Hot Springs"
    FG:Refresh()
    check(FG:CurrentStep() == st and not FG:IsDone(st), "fw044 current, not there yet")
    C_Map.GetPlayerMapPosition = function() return { GetXY = function() return 0.313, 0.452 end } end
    FG:TickWaypoint()
    check(FG:IsDone(st), "fw044 done at Donova's coordinates")
    C_Map.GetBestMapForUnit = function() return 1426 end
    C_Map.GetPlayerMapPosition = function() return { GetXY = function() return 0.299, 0.712 end } end
    zone, subzone = "Dun Morogh", "Coldridge Valley"
    wipe(FG.CDB.done)
    realprint("ALL OK 45-60")
end

-- Dungeon prep guides: a detour from the route, back to it when done or left
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done)
    FG.CDB.prep, FG.CDB.prepDone = nil, {}
    local D = ns.Data
    check(#D.prep == 52 and D.chapters["dg-deadmines"].prep and not D.chapters["dg-index"], "52 prep guides, the how-it-works page left out")
    check(D.chapters["dg-ruins-of-lordaeron-horde"].faction == "horde" and D.chapters["dg-ruins-of-lordaeron"].faction == "alliance",
        "data: each faction has its own Ruins of Lordaeron guide")
    do
        local function turnin(cid, sid)
            for _, st in ipairs(D.chapters[cid].steps) do
                if st.id == sid then return D.quests[st.q[1]].id end
            end
        end
        check(turnin("winterspring", "ws007") == 3909 and turnin("winterspring-horde", "wh007") == 3909,
            "data: Donova takes her own The Videre Elixir (3909), not Gregan's, turned in before (4041)")
        check(turnin("dg-dire-maul", "xdi019") == 7877 and turnin("dg-dire-maul-horde", "ydi019") == 7877,
            "data: both factions turn in The Treasure of the Shen'dralar 7877, not its duplicate 7462")
        check(turnin("winterspring-2", "wn054") == 91952 and turnin("plaguelands", "pl158") == 92842
            and turnin("hyjal", "hj084") == 92842,
            "data: the Alliance takes The Source of the Corruption to Ketharas and A Cousin Abroad to Quintus Wainworth")
        check(turnin("dg-ruins-of-lordaeron-horde", "yrl009") == 97288 and turnin("dg-ruins-of-lordaeron-horde", "yrl025") == 97292
            and turnin("dg-ruins-of-lordaeron-horde", "yrl011") == 95204 and turnin("dg-ragefire-chasm", "yrf003") == 5728
            and turnin("dg-ragefire-chasm", "yrf014") == 5729 and turnin("dg-ragefire-chasm", "yrf008") == 5724
            and turnin("dg-wailing-caverns-horde", "ywc025") == 914 and turnin("dg-wailing-caverns-horde", "ywc020") == 3369
            and turnin("dg-blackfathom-deeps-horde", "ybf016") == 6561 and turnin("dg-blackfathom-deeps-horde", "ybf012") == 6565
            and turnin("dg-city-of-dalaran-horde", "ycd020") == 96984 and turnin("dg-razorfen-kraul-horde", "yrk017") == 1102 and turnin("dg-razorfen-kraul-horde", "yrk021") == 6521
            and turnin("dg-scarlet-monastery-horde", "ysm015") == 1160 and turnin("dg-scarlet-monastery-horde", "ysm017") == 6628
            and turnin("dg-drowned-city-horde", "ydc024") == 95775 and turnin("dg-razorfen-downs-horde", "yrd017") == 6521
            and turnin("dg-kroldok-stronghold-horde", "yks016") == 94968 and turnin("dg-uldaman-horde", "yul023") == 2280
            and turnin("dg-uldaman-horde", "yul030") == 2338 and turnin("dg-zulfarrak-horde", "yzf038") == 2936
            and turnin("dg-maraudon-horde", "ymr031") == 7064 and turnin("dg-alcaz-island-prison-horde", "yap029") == 96376
            and turnin("dg-sunken-temple-horde", "ytt029") == 1445 and turnin("dg-blackrock-depths-horde", "ybd047") == 4063
            and turnin("dg-blackrock-depths-horde", "ybd048") == 4001 and turnin("dg-dire-maul-horde", "ydi029") == 7489
            and turnin("dg-dire-maul-horde", "ydi030") == 7481 and turnin("dg-lower-blackrock-spire-horde", "ylb029") == 4983
            and turnin("dg-blackmaw-hold-horde", "ybh025") == 92346 and turnin("dg-blackmaw-hold-horde", "ybh045") == 97198
            and turnin("dg-shapers-terrace-horde", "ysh011") == 95928 and turnin("dg-scholomance-horde", "ysc001") == 964
            and turnin("dg-scholomance-horde", "ysc031") == 5341 and turnin("dg-gnomeregan-horde", "ygn016") == 2841
            and turnin("dg-stratholme-horde", "ysr053") == 6163 and turnin("dg-scarlet-monastery-horde", "ysm023") == 1051
            and turnin("dg-upper-blackrock-spire-horde", "yub047") == 4743 and turnin("dg-upper-blackrock-spire-horde", "yub063") == 6602
            and turnin("dg-upper-blackrock-spire", "xub051") == 6502 and turnin("dg-blackrock-depths", "xbd077") == 4322,
            "data: the Horde prep guides take the Horde's quests, and Ragefire's Hidden Enemies goes on from Durotar's")
    end
    for _, cid in ipairs(D.route) do check(not D.chapters[cid].prep, "route chapter " .. cid .. " is not a prep") end
    -- a quest the route also has: same key, same state
    local sa = FG.stepById["xdm001"]
    local key = sa.q[1]
    check(not key:find("^x") and FG.idByKey[key] == 2040, "xdm001 Underground Assault uses the route's key (2040)")
    check(FG:FindPrep("deadmines") == "dg-deadmines" and FG:FindPrep("zul") == "dg-zulfarrak" and FG:FindPrep("Gnome") == "dg-gnomeregan", "prep names: deadmines, zul, Gnome")
    -- route at Westfall I, then the detour
    FG:SetChapter("westfall")
    local mainCur = FG:CurrentStep()
    printed = {}
    check(FG:StartPrep("dg-deadmines"), "prep opened")
    check(FG:InPrep() and FG:Chapter().id == "dg-deadmines" and FG:MainChapter().id == "westfall", "showing the prep, the route stays at Westfall I")
    check(FG:CurrentStep() == sa, "current step is the prep's first: xdm001")
    check(StepwiseFrame.back:IsShown(), "window: Back to route line")
    StepwiseFrame.titleBtn:GetScript("OnClick")(StepwiseFrame.titleBtn)
    check(StepwisePrepMenu:IsShown() and not (StepwiseChapterMenu and StepwiseChapterMenu:IsShown()),
        "in a prep the title opens the list of preps")
    StepwisePrepMenu:Hide()
    -- taking the quest checks the prep step and the route's Accept of the same quest
    accept(2040, "Underground Assault")
    check(FG:IsDone(sa), "xdm001 done")
    local routeA
    for _, cid in ipairs(D.route) do
        for _, st in ipairs(D.chapters[cid].steps) do
            if not routeA and st.k == "A" and st.q then
                for _, k in ipairs(st.q) do if k == key then routeA = st end end
            end
        end
    end
    check(routeA and FG:IsDone(routeA), "the route's Accept of Underground Assault is done too (" .. (routeA and routeA.id or "?") .. ")")
    check(FG:CurrentStep().id == "xdm002", "prep moves on: xdm002")
    -- the quest log check still measures the route
    FG:CheckLog()
    check(FG:MainChapter().id == "westfall" and FG.issues ~= nil, "quest log check runs against the route during a prep")
    -- leave halfway: back to the route where it was, prep checks kept
    FG:ToggleStep(FG:CurrentStep())
    local prepAt = FG:CurrentStep().id
    check(FG:EndPrep("left"), "Back to route")
    check(not FG:InPrep() and FG:Chapter().id == "westfall", "the guide shows the route again")
    check(not StepwiseFrame.back:IsShown(), "window: route again")
    -- on the route the title opens the chapters, with their levels; a click goes there
    StepwiseFrame.titleBtn:GetScript("OnClick")(StepwiseFrame.titleBtn)
    local cm = StepwiseChapterMenu
    check(cm and cm:IsShown(), "the title opens the list of chapters")
    local curRow, nextRow
    for _, r in ipairs(cm.rows) do
        if r:IsShown() and r.cid == "westfall" then curRow = r end
        if r:IsShown() and r.cid == D.route[D.chapters.westfall.index + 1] then nextRow = r end
    end
    check(curRow and curRow.bg:IsShown() and curRow.lv:GetText() == D.chapters.westfall.levels, "Westfall I marked, with its levels")
    local shownRows = 0
    for _, r in ipairs(cm.rows) do if r:IsShown() then shownRows = shownRows + 1 end end
    check(shownRows == math.min(18, #D.route), "the list shows " .. shownRows .. " chapters at once")
    cm:GetScript("OnMouseWheel")(cm, -1)
    check(FG.chapterMenuTop > 1 or #D.route <= 18, "the mouse wheel scrolls the list")
    cm:GetScript("OnMouseWheel")(cm, 1)
    for _, r in ipairs(cm.rows) do if r:IsShown() and r.cid == D.route[D.chapters.westfall.index + 1] then nextRow = r end end
    nextRow:GetScript("OnClick")(nextRow)
    check(not cm:IsShown() and FG:MainChapter().id == nextRow.cid, "a click goes to " .. nextRow.cid)
    FG:SetChapter("westfall")
    StepwiseFrame.titleBtn:GetScript("OnClick")(StepwiseFrame.titleBtn)
    StepwiseFrame.titleBtn:GetScript("OnClick")(StepwiseFrame.titleBtn)
    check(not cm:IsShown(), "a second click closes it")
    check(not FG.CDB.prepDone["dg-deadmines"], "left, not done")
    FG:StartPrep("dg-deadmines")
    check(FG:CurrentStep().id == prepAt, "opened again: carries on at " .. prepAt)
    -- /fg goto a route chapter leaves the prep too
    SlashCmdList.STEPWISE("goto loch-modan")
    check(not FG:InPrep() and FG:Chapter().id == "loch-modan", "/fg goto leaves the prep")
    FG:SetChapter("westfall")
    -- finishing the prep: back to the route on its own
    SlashCmdList.STEPWISE("prep hall")
    local ht = D.chapters["dg-hall-of-thanes"]
    check(FG:Chapter() == ht, "/fg prep hall opens Hall of Thanes")
    local lastStep
    for _, st in ipairs(ht.steps) do if st.k ~= "N" and FG:IsVisible(st) then lastStep = st end end
    for _, st in ipairs(ht.steps) do if st ~= lastStep then FG.CDB.done[st.id] = true end end
    FG:Refresh()
    check(FG:CurrentStep() == lastStep, "last prep step current: " .. lastStep.id)
    printed = {}
    FG:ToggleStep(lastStep)
    local said = false
    for _, l in ipairs(printed) do if l:find("dungeon prep done") then said = true end end
    check(not FG:InPrep() and FG:Chapter().id == "westfall" and FG.CDB.prepDone["dg-hall-of-thanes"] and said,
        "prep finished: back to Westfall I, marked done, told in chat")
    -- a prep-only quest learned in game goes to the prep's key, not off-route (QuestieDB knows
    -- them all now: the first one is made ID-less for the test)
    local pk, pstep
    for _, cid in ipairs(D.prep) do
        for _, st in ipairs(D.chapters[cid].steps) do
            if not pk and st.k == "A" and st.q and st.q[1]:find("^x") and FG:IsVisible(st) then
                pk, pstep = st.q[1], st
            end
        end
    end
    check(pk ~= nil, "a prep-only quest: " .. tostring(pk))
    local savedP = D.quests[pk].id
    D.quests[pk].id = nil
    FG:BuildIndexes()
    FG:StartPrep(pstep.chapter)
    for _, st in ipairs(D.chapters[pstep.chapter].steps) do if st.index < pstep.index then FG.CDB.done[st.id] = true end end
    FG:Refresh()
    if LOCALE == "enUS" then
        accept(99001, D.quests[pk].title)
        check(FG.keyById[99001] == pk and FG:IsDone(pstep), "learned in the prep: " .. pk)
        FG:CheckLog()
        local off = false
        for _, e in ipairs(FG.issues.offroute) do if e.id == 99001 then off = true end end
        check(not off, "a prep quest in the log isn't off-route")
        FG.DB.learned[pk] = nil
        wipe(qlog) wipe(qorder)
    end
    D.quests[pk].id = savedP
    FG:BuildIndexes()
    -- the menu
    FG:EndPrep("left")
    SlashCmdList.STEPWISE("prep")
    local shown = 0
    for _, r in ipairs(StepwisePrepMenu.rows) do if r:IsShown() then shown = shown + 1 end end
    check(StepwisePrepMenu:IsShown() and shown == 27, "/fg prep opens the list of the 27 Alliance guides")
    StepwisePrepMenu.rows[4]:GetScript("OnClick")(StepwisePrepMenu.rows[4])
    check(FG:Chapter().id == D.prep[4] and not StepwisePrepMenu:IsShown(), "click: opens " .. D.prep[4])
    SlashCmdList.STEPWISE("prep stop")
    check(not FG:InPrep(), "/fg prep stop")
    -- the route's chapter finished during the prep (shared quests): back on the next one
    local hall = ns.Data.chapters["hall-of-thanes"]
    FG:SetChapter("hall-of-thanes")
    FG:StartPrep("dg-stockade")
    for _, st in ipairs(hall.steps) do FG.CDB.done[st.id] = true end
    FG:EndPrep("left")
    check(FG:Chapter().id == ns.Data.route[hall.index + 1], "route chapter done meanwhile: back on the next one (" .. FG:Chapter().id .. ")")
    for _, st in ipairs(hall.steps) do FG.CDB.done[st.id] = nil end
    FG:SetChapter("westfall")
    -- a saved prep that no longer exists falls back to the route
    FG.CDB.prep = { id = "dg-gone" }
    check(FG:Chapter().id == "westfall" and FG.CDB.prep == nil, "unknown saved prep: back to the route")
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.done) FG.CDB.prepDone = {}
    realprint("ALL OK dungeon prep")
end

-- An ID learned in game follows its quest when the guide moves it to another step
-- (Stuff 'Em and Stick 'Em: rg032 until 0.6.5, rg123 since 0.6.6), and IDs in the log link
-- quests that never had one
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done)
    local D = ns.Data
    local newKey = "rg123:stuff-em-and-stick-em"
    check(D.quests[newKey] and not D.quests["rg032:stuff-em-and-stick-em"], "Stuff 'Em has a new key")
    -- pretend it has no ID (QuestieDB may know it now): the learned one must follow the move
    local savedId = D.quests[newKey].id
    D.quests[newKey].id = nil
    FG.DB.learned["rg032:stuff-em-and-stick-em"] = { id = 99500, title = "Stuff 'Em and Stick 'Em", how = "title" }
    qdone[99500] = true
    FG:BuildIndexes()
    check(FG.idByKey[newKey] == 99500 and FG.DB.learned["rg032:stuff-em-and-stick-em"].movedTo == newKey, "the learned ID moved to " .. newKey)
    check(FG:IsDone(FG.stepById["rg123"]), "rg123 (A Stuff 'Em) done: turned in before")
    FG:BuildIndexes()
    check(FG.idByKey[newKey] == 99500, "stable on the next login")
    -- the log: a quest of the guide without ID, turned in once
    local fk = "rg032:foremans-plight"
    local savedF = D.quests[fk].id
    D.quests[fk].id = nil
    FG:BuildIndexes()
    check(not FG.idByKey[fk], "Foreman's Plight without an ID")
    local n0 = #FG.DB.log
    FG.DB.log[#FG.DB.log + 1] = { ev = "turnin", id = 99501, title = "Foreman's Plight", t = 1 }
    qdone[99501] = true
    FG:BuildIndexes()
    check(FG.idByKey[fk] == 99501 and FG.srcByKey[fk] == "log", "Foreman's Plight linked from the log")
    check(FG:IsDone(FG.stepById["rg032"]), "rg032 done")
    -- clean up
    while #FG.DB.log > n0 do table.remove(FG.DB.log) end
    for _, k in ipairs({ "rg032:stuff-em-and-stick-em", newKey, fk }) do FG.DB.learned[k] = nil end
    D.quests[newKey].id, D.quests[fk].id = savedId, savedF
    wipe(qdone)
    FG:BuildIndexes()
    check(FG.idByKey[newKey] == savedId and FG.idByKey[fk] == savedF, "cleaned up")
    realprint("ALL OK learned IDs follow moved quests")
end

-- 0.8.0: one route per starting zone (Dun Morogh, Teldrassil, Zephras Isle), from the race
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done)
    FG.CDB.prep = nil
    local D = ns.Data
    local function login(name, token, race, lvl)
        UnitClass = function() return name, token end
        UnitRace = function() return race, race end
        level = lvl or 1
        printed = {}
        fire("PLAYER_LOGIN")
    end
    local function said(pat)
        for _, l in ipairs(printed) do if l:find(pat) then return true end end
        return false
    end
    check(D.routes.ironforge[1] == "dun-morogh" and D.routes.teldrassil[1] == "teldrassil" and D.routes.zephras[1] == "zephras"
        and D.routes.elwynn[1] == "elwynn", "four routes, four starting zones")
    check(#D.routes.teldrassil == #D.routes.ironforge and D.routes.teldrassil[2] == "loch-modan" and D.routes.zephras[2] == "loch-modan",
        "after the starting zone every route goes on to Loch Modan")
    check(D.raceRoute.nightelf == "teldrassil" and D.raceRoute.skyborne == "zephras" and D.raceRoute.gnome == "ironforge",
        "races: Night Elf -> Teldrassil, Skyborne -> Zephras Isle")
    local function has(t, x) for _, v in ipairs(t or {}) do if v == x then return true end end return false end
    check(has(D.races.hunter, "nightelf") and has(D.races.rogue, "skyborne"), "data: Night Elf Hunter, High Order Skyborne Rogue")
    check(D.quests["te011:etched-sigil"].id == 3117 and D.quests["zi012:at-home-in-the-shadows"].id == 92483,
        "class quests matched for the new races (Etched Sigil 3117, At Home in the Shadows 92483)")

    -- Night Elf Hunter, with a Dun Morogh chapter saved from the gnome priest
    FG.CDB.chapter = "dun-morogh"
    login("Hunter", "HUNTER", "NightElf")
    check(FG.raceToken == "nightelf" and FG.routeName == "teldrassil" and FG.routeWhy == "race", "night elf: Teldrassil route")
    check(FG.CDB.chapter == "teldrassil" and FG:CurrentStep().id == "te001", "starts in Teldrassil at te001, not in the saved Dun Morogh")
    check(not said("written for") and not said("no steps written"), "night elf hunter: no warning at login")
    check(FG:IsVisible(FG.stepById["te011"]) and FG:IsVisible(FG.stepById["te027"]), "hunter sees Etched Sigil and the hunter trainer")
    check(FG.stepById["dm001"] == nil and not FG:SetChapter("dun-morogh") and FG.CDB.chapter == "teldrassil",
        "Dun Morogh is not in the night elf's guide (/fg goto refuses it)")
    check(not FG:IsVisible(FG.stepById["lm003"]) and not FG:IsVisible(FG.stepById["wf084"]),
        "Loch Modan: the gnome/dwarf steps hidden; Westfall: the Skyborne step hidden")
    accept(456, "The Balance of Nature")
    check(FG:IsDone(FG.stepById["te001"]) and FG:CurrentStep().id == "te002", "accepting The Balance of Nature checks te001")
    FG:ShiftChapter(1)
    check(FG.CDB.chapter == "loch-modan", "next chapter after Teldrassil: Loch Modan")
    FG:ShiftChapter(-1)
    check(FG.CDB.chapter == "teldrassil", "previous chapter from Loch Modan: Teldrassil")
    -- a level 13 night elf starts after Teldrassil
    FG.CDB.chapter = nil
    login("Hunter", "HUNTER", "NightElf", 13)
    check(FG.CDB.chapter == "loch-modan", "level 13 night elf: Loch Modan (now " .. tostring(FG.CDB.chapter) .. ")")
    wipe(qlog) wipe(qorder)

    -- High Order Skyborne Rogue (a new character: nothing saved): every spelling of the race token
    FG.CDB.chapter = nil
    for _, tok in ipairs({ "Skyborne", "HighOrderSkyborne", "High Order Skyborne", "SKYBORNE_ALLIANCE" }) do
        login("Rogue", "ROGUE", tok)
        check(FG.raceToken == "skyborne" and FG.routeName == "zephras", "race token " .. tok .. " -> skyborne, Zephras Isle")
    end
    check(not said("written for") and not said("no steps written"), "skyborne rogue: no warning at login")
    check(FG.CDB.chapter == "zephras" and FG:CurrentStep().id == "zi001", "starts in Zephras Isle at zi001")
    check(FG:IsVisible(FG.stepById["zi012"]) and FG:IsVisible(FG.stepById["zi018"]) and FG.stepById["te011"] == nil,
        "rogue sees its class steps")
    check(FG:IsVisible(FG.stepById["wf084"]), "Westfall: the skyborne turns in Journey to Sentinel Hill")
    -- a race the guide isn't written for: the route of the class's first race, with a warning
    login("Rogue", "ROGUE", "Draenei")
    check(FG.routeName == "elwynn" and FG.routeWhy == "class" and said("written for a Human/Dwarf/Gnome/Night Elf/High Order Skyborne Rogue"),
        "draenei rogue: Elwynn route of the Human Rogue, warned with the guide's race names")
    -- /fg route
    login("Rogue", "ROGUE", "Skyborne")
    printed = {}
    SlashCmdList.STEPWISE("route")
    check(said("route: |cffffd100zephras|r %(your race%)"), "/fg route says the route and why")
    SlashCmdList.STEPWISE("route ironforge")
    check(FG.routeName == "ironforge" and FG.CDB.route == "ironforge" and FG.CDB.chapter == "dun-morogh", "/fg route ironforge: Dun Morogh")
    login("Rogue", "ROGUE", "Skyborne")
    check(FG.routeName == "ironforge" and FG.routeWhy == "set", "the route set by hand stays after a login")
    SlashCmdList.STEPWISE("route auto")
    check(FG.routeName == "zephras" and FG.CDB.route == nil and FG.CDB.chapter == "zephras", "/fg route auto: back to Zephras Isle")
    printed = {}
    SlashCmdList.STEPWISE("route nowhere")
    check(said("unknown route") and FG.routeName == "zephras", "/fg route with an unknown name changes nothing")

    -- back to the gnome priest: unchanged
    login("Priest", "PRIEST", "Gnome")
    check(FG.routeName == "ironforge" and FG.CDB.chapter == "dun-morogh" and FG:CurrentStep().id == "dm001", "gnome priest: Dun Morogh as before")
    check(FG:IsVisible(FG.stepById["lm003"]) and not FG:IsVisible(FG.stepById["wf084"]) and FG.stepById["te001"] == nil,
        "gnome priest: gnome/dwarf steps shown, other starting zones left out")
    check(FG:IsVisible(FG.stepById["dm005"]), "gnome priest: Hallowed Memorandum")
    -- every chapter of every route renders
    for name, list in pairs(D.routes) do
        FG.CDB.route = name
        -- a route is followed by a character of its faction
        for race, r in pairs(D.raceRoute) do
            if r == name then FG.factionToken = (D.raceFaction or {})[race] or "alliance" end
        end
        FG:ApplyRoute() FG:BuildIndexes()
        local n = 0
        for _, cid in ipairs(list) do if FG:SetChapter(cid) then n = n + 1 end end
        check(n == #list, string.format("%s: all %d chapters render", name, #list))
    end
    FG.CDB.route = nil
    FG.factionToken = "alliance"
    login("Priest", "PRIEST", "Gnome")
    level = 1
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.done)
    realprint("ALL OK race routes")
end

-- Horde: the faction picks the routes, the race tokens and the prep guides (a test route on the data)
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done)
    FG.CDB.prep, FG.CDB.chapter, FG.CDB.route = nil, nil, nil
    local D = ns.Data
    local saved = { raceRoute = D.raceRoute, raceFaction = D.raceFaction, mainRoutes = D.mainRoutes, prep = D.prep, races = D.races }
    -- the Alliance races of the data, and a test route for three Horde races
    local rr, rf = {}, {}
    for k, v in pairs(D.raceRoute) do
        if (D.raceFaction or {})[k] ~= "horde" then rr[k], rf[k] = v, "alliance" end
    end
    rr.orc, rr.undead, rr.windshaper = "h-orc", "h-orc", "h-orc"
    rf.orc, rf.undead, rf.windshaper = "horde", "horde", "horde"
    D.raceRoute, D.raceFaction = rr, rf
    D.mainRoutes = { alliance = D.mainRoute, horde = "h-orc" }
    D.races = {}
    for c, list in pairs(saved.races) do
        D.races[c] = {}
        for _, r in ipairs(list) do if rf[r] == "alliance" then table.insert(D.races[c], r) end end
    end
    D.races.shaman = { "orc" }
    D.chapters["h-test"] = { title = { en = "Durotar", it = "Durotar" }, zone = "Durotar", levels = "1–10",
        sections = { en = { "1 · Valley of Trials (1–5)" }, it = { "1 · Valley of Trials (1–5)" } },
        steps = {
            { id = "hx001", k = "G", sec = 1, en = "go to the Den", it = "vai alla Den" },
            { id = "hx002", k = "G", sec = 1, f = { race = "orc,undead,windshaper" }, en = "the Horde only", it = "solo Orda" },
        } }
    D.chapters["dg-h-test"] = { title = { en = "Horde prep", it = "Horde prep" }, zone = "Durotar", levels = "13–18",
        prep = true, faction = "horde", sections = { en = { "1 · Prep (13–18)" }, it = { "1 · Prep (13–18)" } },
        steps = { { id = "xhx001", k = "G", sec = 1, loc = "out", en = "go", it = "vai" } } }
    D.routes["h-orc"] = { "h-test" }
    local prep = {}
    for _, cid in ipairs(saved.prep) do
        prep[#prep + 1] = cid
        D.chapters[cid].faction = D.chapters[cid].faction or "alliance"
    end
    prep[#prep + 1] = "dg-h-test"
    D.prep = prep
    local function login(name, token, race, faction)
        UnitClass = function() return name, token end
        UnitRace = function() return race, race end
        UnitFactionGroup = function() return faction, faction end
        level = 1
        printed = {}
        fire("PLAYER_LOGIN")
    end
    local function said(pat)
        for _, l in ipairs(printed) do if l:find(pat) then return true end end
        return false
    end
    local function hasPrep(cid) for _, x in ipairs(FG.prepOrder) do if x == cid then return true end end return false end

    login("Warrior", "WARRIOR", "Orc", "Horde")
    check(FG:Faction() == "horde" and FG.routeName == "h-orc" and FG.routeWhy == "race", "orc: the Horde route of its race")
    check(FG.CDB.chapter == "h-test" and FG:CurrentStep().id == "hx001", "orc: starts in the Horde starting zone")
    check(FG:IsVisible(FG.stepById["hx002"]) and FG.stepById["dm001"] == nil, "orc: Horde steps shown, Alliance chapters left out")
    check(hasPrep("dg-h-test") and not hasPrep(saved.prep[1]), "orc: only the Horde prep guides")
    login("Warrior", "WARRIOR", "Scourge", "Horde")
    check(FG.raceToken == "undead" and FG.routeName == "h-orc", "race token Scourge -> undead")
    for _, tok in ipairs({ "Skyborne", "HighOrderSkyborne", "SKYBORNE_HORDE" }) do
        login("Warrior", "WARRIOR", tok, "Horde")
        check(FG.raceToken == "windshaper" and FG.routeName == "h-orc", "Horde race token " .. tok .. " -> windshaper")
    end
    login("Warrior", "WARRIOR", "Windshaper", "Horde")
    check(FG.raceToken == "windshaper", "race token Windshaper -> windshaper")
    -- a Horde race the guide has no route for: the class's Horde race, else the Horde main route
    login("Shaman", "SHAMAN", "Tauren", "Horde")
    check(FG.routeName == "h-orc" and FG.routeWhy == "class", "tauren shaman: the route of the Orc Shaman")
    login("Paladin", "PALADIN", "Tauren", "Horde")
    check(FG.routeName == "h-orc" and FG.routeWhy == "default", "a Horde paladin: the Horde main route, not an Alliance one")
    check(said("no paladin steps for your faction") and not said("Human"), "a Horde paladin: told the Horde has no paladin steps, no Alliance race named")
    -- /sw route lists and takes only the routes of your faction
    login("Warrior", "WARRIOR", "Orc", "Horde")
    printed = {}
    SlashCmdList.STEPWISE("route ironforge")
    check(said("unknown route") and said("h%-orc") and not said("teldrassil") and FG.routeName == "h-orc",
        "/sw route: an Alliance route is refused for an orc")
    FG.CDB.route = "ironforge"
    login("Warrior", "WARRIOR", "Orc", "Horde")
    check(FG.routeName == "h-orc", "a saved Alliance route is ignored on a Horde character")
    FG.CDB.route = nil
    -- the Alliance is unchanged
    login("Priest", "PRIEST", "Gnome", "Alliance")
    check(FG.routeName == "ironforge" and FG.stepById["hx001"] == nil and not hasPrep("dg-h-test") and hasPrep(saved.prep[1]),
        "gnome priest: no Horde chapter or prep guide")
    login("Rogue", "ROGUE", "Skyborne", "Alliance")
    check(FG.raceToken == "skyborne" and FG.routeName == "zephras", "Alliance Skyborne: still Zephras Isle")

    for k, v in pairs(saved) do D[k] = v end
    D.chapters["h-test"], D.chapters["dg-h-test"], D.routes["h-orc"] = nil, nil, nil
    UnitFactionGroup = nil
    FG.CDB.chapter, FG.CDB.prep = nil, nil
    login("Priest", "PRIEST", "Gnome")
    level = 1
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.done)
    realprint("ALL OK Horde routes")
end

-- Durotar: the Orc and Troll starting zone
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done)
    FG.CDB.prep, FG.CDB.chapter, FG.CDB.route = nil, nil, nil
    local D = ns.Data
    local function login(name, token, race)
        UnitClass = function() return name, token end
        UnitRace = function() return race, race end
        UnitFactionGroup = function() return "Horde", "Horde" end
        level = 1
        printed = {}
        fire("PLAYER_LOGIN")
    end
    check(D.raceRoute.orc == "durotar" and D.raceRoute.troll == "durotar" and D.raceFaction.orc == "horde"
        and D.mainRoutes.horde == "durotar", "data: Orc and Troll start in Durotar")
    login("Warrior", "WARRIOR", "Orc")
    check(FG.routeName == "durotar" and FG.CDB.chapter == "durotar" and FG:CurrentStep().id == "du001", "orc warrior: Durotar at du001")
    check(FG:IsVisible(FG.stepById["du004"]) and not FG:IsVisible(FG.stepById["du005"]), "orc warrior: Simple Parchment, not the troll's Simple Tablet")
    check(FG:IsVisible(FG.stepById["du034"]) and not FG:IsVisible(FG.stepById["du024"]), "orc warrior: Zureetha's Vile Familiars, not the warlock's")
    local hordePrep = #FG.prepOrder > 0
    for _, cid in ipairs(FG.prepOrder) do hordePrep = hordePrep and D.chapters[cid].faction == "horde" end
    check(FG.stepById["dm001"] == nil and hordePrep, "orc warrior: no Alliance chapter, only the Horde's prep guides")
    local dgText = ""
    for _, p in ipairs(FG:OverviewPages()) do if p.id:find("^dungeons") then dgText = FG:OverviewText(p) end end
    check(dgText:find("Ragefire Chasm", 1, true) and not dgText:find("Hall of Thanes", 1, true),
        "orc warrior: the Overview's dungeon page lists the Horde's dungeons, not Hall of Thanes")
    local allText = ""
    for _, p in ipairs(FG:OverviewPages()) do allText = allText .. FG:OverviewText(p) .. "\n" end
    -- French puts a space before the colon
    check(allText:find("Durotar ?: Valley of Trials") and allText:find("Steamwheedle Port", 1, true)
        and allText:find("Orc|r ?: ") and not allText:find("Undead|r ?: ") and not allText:find("Gnome|r ?: ")
        and not allText:find("Loch Modan I ?:") and not allText:find("Stormwind Harbor", 1, true) and not allText:find("Learn Cooking in Kharanos", 1, true),
        "orc warrior: the Overview shows the Horde route, boat and racials, not the Alliance ones")
    login("Warlock", "WARLOCK", "Troll")
    check(FG:IsVisible(FG.stepById["du016"]) and FG:IsVisible(FG.stepById["du024"]) and not FG:IsVisible(FG.stepById["du034"])
        and not FG:IsVisible(FG.stepById["du186"]), "troll warlock: Tainted Tablet and Ruzan's quests, not the orc-only Creature of the Void")
    check(D.quests["du024:vile-familiars"].id == 1485 and D.quests["du043:vile-familiars"].id == 1499 and D.quests["du034:vile-familiars"].id == 792,
        "Vile Familiars: 1485 and 1499 for warlocks, 792 for the others")
    check(D.quests["du109:threat-from-below"].id == 99049 and D.quests["du134:threat-from-below"].id == 99051
        and D.quests["du189:hidden-enemies"].id == 5726 and D.quests["du195:hidden-enemies"].id == 5727,
        "same-title chains: Threat from Below 99049 then 99051, Hidden Enemies 5726 then 5727")
    accept(4641, "Your Place In The World")
    check(FG:IsDone(FG.stepById["du001"]) and FG:CurrentStep().id == "du002", "accepting Your Place In The World checks du001")
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.done)
    UnitFactionGroup = nil
    FG.factionToken, FG.CDB.chapter = nil, nil
    login("Priest", "PRIEST", "Gnome")
    UnitFactionGroup = nil
    realprint("ALL OK Durotar")
end

-- Mulgore: the Tauren starting zone
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done)
    FG.CDB.prep, FG.CDB.chapter, FG.CDB.route = nil, nil, nil
    local D = ns.Data
    local function login(name, token, race)
        UnitClass = function() return name, token end
        UnitRace = function() return race, race end
        UnitFactionGroup = function() return "Horde", "Horde" end
        level = 1
        printed = {}
        fire("PLAYER_LOGIN")
    end
    check(D.raceRoute.tauren == "mulgore" and D.raceFaction.tauren == "horde", "data: Tauren start in Mulgore")
    login("Warrior", "WARRIOR", "Tauren")
    check(FG.routeName == "mulgore" and FG.CDB.chapter == "mulgore" and FG:CurrentStep().id == "mu001", "tauren warrior: Mulgore at mu001")
    check(FG:IsVisible(FG.stepById["mu008"]) and not FG:IsVisible(FG.stepById["mu011"]) and FG.stepById["du001"] == nil,
        "tauren warrior: Simple Note, not the druid's Verdant Note, no Durotar")
    login("Druid", "DRUID", "Tauren")
    check(FG:IsVisible(FG.stepById["mu011"]) and FG:IsVisible(FG.stepById["mu127"]) and not FG:IsVisible(FG.stepById["mu126"]),
        "tauren druid: Verdant Note and Heeding the Call, not the hunter's Taming the Beast")
    login("Warrior", "WARRIOR", "Orc")
    check(FG.routeName == "durotar" and FG.stepById["mu001"] == nil, "orc warrior: no Mulgore")
    local function ids(keys)
        local t = {}
        for _, k in ipairs(keys) do t[#t + 1] = D.quests[k] and D.quests[k].id or 0 end
        return table.concat(t, ",")
    end
    check(ids({ "mu027:call-of-earth", "mu039:call-of-earth", "mu041:call-of-earth" }) == "1519,1520,1521"
        and ids({ "du049:call-of-earth", "du062:call-of-earth", "du065:call-of-earth" }) == "1516,1517,1518",
        "Call of Earth: 1519-1521 in Mulgore, 1516-1518 in Durotar, each chain on its own")
    check(ids({ "mu054:rite-of-vision", "mu062:rite-of-vision", "mu076:rite-of-vision" }) == "767,771,772"
        and ids({ "mu014:rites-of-the-earthmother", "mu037:rites-of-the-earthmother", "mu117:rites-of-the-earthmother" }) == "755,763,776"
        and ids({ "mu126:taming-the-beast", "mu133:taming-the-beast", "mu136:taming-the-beast" }) == "6061,6087,6088",
        "same-title chains: Rite of Vision, Rites of the Earthmother, Taming the Beast in order")
    accept(747, "The Hunt Begins")
    login("Warrior", "WARRIOR", "Tauren")
    check(FG:IsDone(FG.stepById["mu001"]) and FG:CurrentStep().id == "mu002", "accepting The Hunt Begins checks mu001")
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.done)
    UnitFactionGroup = nil
    FG.factionToken, FG.CDB.chapter = nil, nil
    login("Priest", "PRIEST", "Gnome")
    UnitFactionGroup = nil
    realprint("ALL OK Mulgore")
end

-- Tirisfal Glades: the Undead starting zone
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done)
    FG.CDB.prep, FG.CDB.chapter, FG.CDB.route = nil, nil, nil
    local D = ns.Data
    local function login(name, token, race)
        UnitClass = function() return name, token end
        UnitRace = function() return race, race end
        UnitFactionGroup = function() return "Horde", "Horde" end
        level = 1
        printed = {}
        fire("PLAYER_LOGIN")
    end
    check(D.raceRoute.undead == "tirisfal" and D.raceFaction.undead == "horde", "data: Undead start in Tirisfal Glades")
    login("Warrior", "WARRIOR", "Scourge")
    check(FG.routeName == "tirisfal" and FG.CDB.chapter == "tirisfal" and FG:CurrentStep().id == "tf001", "undead warrior: Tirisfal at tf001")
    check(FG:IsVisible(FG.stepById["tf008"]) and not FG:IsVisible(FG.stepById["tf009"]) and not FG:IsVisible(FG.stepById["tf127"])
        and FG.stepById["mu001"] == nil, "undead warrior: Simple Scroll, not the rogue's or the warlock's quests, no Mulgore")
    login("Paladin", "PALADIN", "Scourge")
    check(FG:IsVisible(FG.stepById["tf013"]) and not FG:IsVisible(FG.stepById["tf008"]) and not FG:IsVisible(FG.stepById["tf119"]),
        "undead paladin: A Difficult Path, not the warrior's quests")
    local function ids(keys)
        local t = {}
        for _, k in ipairs(keys) do t[#t + 1] = D.quests[k] and D.quests[k].id or 0 end
        return table.concat(t, ",")
    end
    check(ids({ "tf063:at-war-with-the-scarlet-crusade", "tf095:at-war-with-the-scarlet-crusade", "tf165:at-war-with-the-scarlet-crusade",
        "tf181:at-war-with-the-scarlet-crusade" }) == "427,370,371,372"
        and ids({ "tf078:a-new-plague", "tf099:a-new-plague", "tf111:a-new-plague", "tf178:a-new-plague" }) == "367,368,369,492"
        and ids({ "tf055:fields-of-grief", "tf099:fields-of-grief" }) == "365,407",
        "same-title chains: At War With The Scarlet Crusade, A New Plague, Fields of Grief in order")
    accept(363, "Rude Awakening")
    login("Warrior", "WARRIOR", "Scourge")
    check(FG:IsDone(FG.stepById["tf001"]) and FG:CurrentStep().id == "tf003",
        "accepting Rude Awakening checks tf001; the warlock's tf002 is skipped")
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.done)
    UnitFactionGroup = nil
    FG.factionToken, FG.CDB.chapter = nil, nil
    login("Priest", "PRIEST", "Gnome")
    UnitFactionGroup = nil
    realprint("ALL OK Tirisfal")
end

-- Zephras Isle for the Windshapers: the Horde Skyborne share the chapter, with steps of their own
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done)
    FG.CDB.prep, FG.CDB.chapter, FG.CDB.route = nil, nil, nil
    local D = ns.Data
    local function login(name, token, race, faction)
        UnitClass = function() return name, token end
        UnitRace = function() return race, race end
        UnitFactionGroup = function() return faction, faction end
        level = 1
        printed = {}
        fire("PLAYER_LOGIN")
    end
    check(D.raceRoute.windshaper == "zephras-horde" and D.routes["zephras-horde"][1] == "zephras" and D.raceFaction.windshaper == "horde",
        "data: the Windshapers start in Zephras Isle, on a Horde route")
    login("Shaman", "SHAMAN", "Skyborne", "Horde")
    check(FG.raceToken == "windshaper" and FG.routeName == "zephras-horde" and FG.CDB.chapter == "zephras" and FG:CurrentStep().id == "zi001",
        "windshaper shaman: Zephras Isle at zi001")
    local v = function(id) return FG:IsVisible(FG.stepById[id]) end
    check(v("zi276") and v("zi280") and not v("zi014") and not v("zi205") and v("zi345"),
        "windshaper shaman: Embracing the Elements and The Gift of Skysight, not Reading the Leylines or Stormwind")
    login("Druid", "DRUID", "Skyborne", "Horde")
    check(v("zi349") and not v("zi272") and not v("zi276"), "windshaper druid: Child of Nature in Mulgore, not the Alliance one")
    login("Druid", "DRUID", "Skyborne", "Alliance")
    check(FG.routeName == "zephras" and v("zi014") and v("zi272") and not v("zi280") and not v("zi349") and not v("zi345")
        and v("sd001") and v("sd002") and not v("sd040") and not v("sd041") and not v("sd042"),
        "skyborne druid: the Alliance steps only, in Zephras Isle and Shen'dralas")
    check(D.quests["zi300:to-valanaar"].id == 92579 and D.quests["zi300:to-valanaar"].r.skyborne == 92701
        and D.quests["zi141:in-service-of-zephras"].r.windshaper == 92871 and D.quests["zi352:moonglade"].id == 94913,
        "same-title quests of the two Skyborne: each faction checks its own ID")
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.done)
    UnitFactionGroup = nil
    FG.factionToken, FG.CDB.chapter = nil, nil
    login("Priest", "PRIEST", "Gnome", "Alliance")
    UnitFactionGroup = nil
    realprint("ALL OK Windshaper")
end

-- Silverpine Forest: the Undead go on from Tirisfal Glades
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done)
    FG.CDB.prep, FG.CDB.chapter, FG.CDB.route = nil, nil, nil
    local D = ns.Data
    local function login(name, token, race)
        UnitClass = function() return name, token end
        UnitRace = function() return race or "Scourge", race or "Scourge" end
        UnitFactionGroup = function() return "Horde", "Horde" end
        level = 1
        printed = {}
        fire("PLAYER_LOGIN")
    end
    check(D.routes.tirisfal[1] == "tirisfal" and D.routes.tirisfal[2] == "silverpine", "data: the Undead route goes on to Silverpine Forest")
    login("Rogue", "ROGUE")
    local v = function(id) return FG.stepById[id] ~= nil and FG:IsVisible(FG.stepById[id]) end
    check(v("sp001") and v("sp006") and v("sp065"), "undead rogue: Silverpine, with the Deathstalkers quests")
    login("Mage", "MAGE")
    check(v("sp001") and not v("sp006") and not v("sp065"), "undead mage: Silverpine, without the rogue's quests")
    local function ids(keys)
        local t = {}
        for _, k in ipairs(keys) do t[#t + 1] = D.quests[k] and D.quests[k].id or 0 end
        return table.concat(t, ",")
    end
    check(ids({ "sp020:arugals-folly", "sp029:arugals-folly", "sp046:arugals-folly" }) == "422,423,424"
        and ids({ "sp065:the-deathstalkers", "sp067:the-deathstalkers", "sp070:the-deathstalkers" }) == "1898,1899,1978",
        "same-title chains: Arugal's Folly and The Deathstalkers in order")
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.done)
    UnitFactionGroup = nil
    FG.factionToken, FG.CDB.chapter = nil, nil
    login("Priest", "PRIEST", "Gnome")
    UnitFactionGroup = nil
    realprint("ALL OK Silverpine")
end

-- The Barrens: every Horde route meets at the Crossroads
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done)
    FG.CDB.prep, FG.CDB.chapter, FG.CDB.route = nil, nil, nil
    local D = ns.Data
    local function login(name, token, race)
        UnitClass = function() return name, token end
        UnitRace = function() return race, race end
        UnitFactionGroup = function() return "Horde", "Horde" end
        level = 1
        printed = {}
        fire("PLAYER_LOGIN")
    end
    local joined = true
    for _, r in ipairs({ "durotar", "mulgore", "tirisfal", "zephras-horde" }) do
        local n = #D.routes[r]
        joined = joined and D.routes[r][n - 32] == "barrens-horde" and D.routes[r][n - 31] == "barrens-horde-2"
            and D.routes[r][n - 30] == "hillsbrad-horde" and D.routes[r][n - 29] == "barrens-horde-3"
            and D.routes[r][n - 28] == "stonetalon-horde" and D.routes[r][n - 27] == "ashenvale-horde"
            and D.routes[r][n - 26] == "needles-horde" and D.routes[r][n - 25] == "hillsbrad-horde-2"
            and D.routes[r][n - 24] == "stranglethorn-horde" and D.routes[r][n - 23] == "needles-horde-2"
            and D.routes[r][n - 22] == "desolace-horde" and D.routes[r][n - 21] == "stranglethorn-horde-2"
            and D.routes[r][n - 20] == "alterac-horde" and D.routes[r][n - 19] == "arathi-horde"
            and D.routes[r][n - 18] == "dustwallow-horde"
            and D.routes[r][n - 17] == "riverglades-horde"
            and D.routes[r][n - 16] == "riverglades-horde-2"
            and D.routes[r][n - 15] == "shendralas" and D.routes[r][n - 14] == "feralas-horde"
            and D.routes[r][n - 13] == "tanaris-horde"
            and D.routes[r][n - 12] == "hinterlands-horde"
            and D.routes[r][n - 11] == "stranglethorn-horde-3"
            and D.routes[r][n - 10] == "swamp-horde"
            and D.routes[r][n - 9] == "burning-steppes-horde"
            and D.routes[r][n - 8] == "ungoro-horde"
            and D.routes[r][n - 7] == "azshara-horde"
            and D.routes[r][n - 6] == "felwood-horde"
            and D.routes[r][n - 5] == "winterspring-horde"
            and D.routes[r][n - 4] == "winterspring-horde-2"
            and D.routes[r][n - 3] == "plaguelands-horde"
            and D.routes[r][n - 2] == "hyjal-horde"
            and D.routes[r][n - 1] == "hyjal-horde-2"
            and D.routes[r][n] == "silithus-horde"
    end
    check(joined, "data: every Horde route goes on through the Barrens, Stonetalon, Hillsbrad, the southern Barrens, Stonetalon again, Ashenvale, Thousand Needles, Hillsbrad again, Stranglethorn, the Shimmering Flats, Desolace, Stranglethorn again, Alterac, Arathi, Dustwallow, the Riverglades I and II, Shen'dralas, Feralas, Tanaris, the Hinterlands, Stranglethorn III, the Swamp of Sorrows, the Burning Steppes, Un'Goro, Azshara, Felwood, Winterspring, Felwood and Winterspring again, the Plaguelands, Mount Hyjal I and II and Silithus")
    local v = function(id) return FG.stepById[id] ~= nil and FG:IsVisible(FG.stepById[id]) end
    login("Shaman", "SHAMAN", "Orc")
    check(v("cx004") and v("cx024") and not v("cx025") and not v("cx001") and not v("cx050"),
        "orc shaman: Far Watch Post and Swart's Call of Fire, not the Undead's or the Windshapers' steps")
    check(v("st001") and not v("st041") and v("hh012") and not v("hh013"),
        "orc shaman: Zor Lonetree's Spirits of Stonetalon and Renferrel's letter, not Magatha's chain")
    check(v("sb007") and not v("sb001") and not v("sm015") and v("sm051"),
        "orc shaman: no Thunder Bluff trips or Zamah's sky port, level 26 training in Orgrimmar")
    check(v("ah001") and not v("ah002"), "orc shaman: flies from Orgrimmar to the Crossroads for Ashenvale")
    check(v("nd056") and not v("nd036") and not v("nd058"), "orc shaman: level 30 training in Orgrimmar, no Sacred Fire for Thunder Bluff")
    check(v("hn001") and not v("hn002") and v("hn006"), "orc shaman: from Orgrimmar to the zeppelin, learns the Undercity flight path")
    check(v("sv020") and not v("sv021") and not v("sv023"), "orc shaman: level 32 training in Orgrimmar")
    check(v("sf001") and not v("sf002"), "orc shaman: flies to Freewind Post from Orgrimmar")
    check(v("ha003") and not v("ha004") and not v("ha006"), "orc shaman: level 34 and 36 training in Orgrimmar")
    check(v("bw004") and v("bw007") and not v("bw005") and not v("bw008"), "orc shaman: level 38 training in Orgrimmar, flies to Camp Taurajo from there")
    check(v("rh001") and v("rh002") and v("rh003") and not v("rh004") and not v("rh005"), "orc shaman: level 40 training in Orgrimmar, then a flight to Thunder Bluff")
    check(v("rj135") and not v("rj136") and not v("rj137") and v("sd040") and not v("sd041") and v("sd042") and not v("sd001") and not v("sd002"),
        "orc shaman: level 42 and 44 training in Orgrimmar, then Shen'dralas from Shadowprey Village, not the Alliance boat")
    check(v("tz070") and v("tz071") and not v("tz072") and not v("tz073"), "orc shaman: Ripple Recovery and level 46 and 48 training in Orgrimmar")
    check(not v("hv001") and v("hv002"), "orc shaman: takes the zeppelin from Orgrimmar to the Undercity")
    check(v("bg055") and not v("bg056") and not v("bg057"), "orc shaman: level 50 and 52 training in Orgrimmar")
    check(v("uh001") and not v("uh002") and not v("bg058") and not v("uh037"), "orc shaman: flies to Ratchet from Orgrimmar, no Un'Goro Soil")
    check(v("zh053") and not v("zh054") and not v("zh056"), "orc shaman: level 54 training in Orgrimmar")
    login("Shaman", "SHAMAN", "Tauren")
    check(v("cx025") and not v("cx024") and not v("cx004") and v("cx015"), "tauren shaman: Narm's Call of Fire and Journey to the Crossroads")
    check(v("st041") and not v("st001") and v("hh013") and v("hh025") and not v("hh001"),
        "tauren shaman: Magatha's chain through Zamah to Tarren Mill, and the road to the zeppelin with no Orgrimmar flight")
    check(v("sb002") and v("sm015") and v("sm028") and v("sm054") and not v("sm051"),
        "tauren shaman: Zamah's sky port and Tah's pigments, turned in at Thunder Bluff")
    check(v("nd036") and v("nd059") and not v("nd056"), "tauren shaman: Sacred Fire to Magatha, training in Thunder Bluff")
    check(not v("hn001") and v("hn002") and v("hn003") and v("hn006"), "tauren shaman: flies from Thunder Bluff, walks to the zeppelin from the Crossroads, learns the Undercity flight path")
    check(not v("sv020") and v("sv021") and v("sv022") and v("sv023"), "tauren shaman: learns the Orgrimmar flight path, level 32 training in Thunder Bluff")
    check(not v("sf001") and v("sf002"), "tauren shaman: flies to Freewind Post from Thunder Bluff")
    check(not v("ha003") and v("ha004") and v("ha005") and v("ha006"), "tauren shaman: level 34 and 36 training in Thunder Bluff")
    check(not v("bw004") and v("bw005") and v("bw006") and v("bw008"), "tauren shaman: level 38 training in Thunder Bluff, flies to Camp Taurajo from there")
    check(not v("rh001") and not v("rh003") and v("rh004") and v("rh005") and v("rh006"), "tauren shaman: level 40 training in Thunder Bluff")
    check(not v("rj135") and v("rj136") and v("rj137") and not v("sd040") and v("sd041"), "tauren shaman: level 42 and 44 training in Thunder Bluff, flies to Shadowprey Village from there")
    check(not v("tz071") and v("tz072") and v("tz073"), "tauren shaman: level 46 and 48 training in Thunder Bluff")
    check(v("hv001") and v("hv002"), "tauren shaman: flies back to Orgrimmar for the zeppelin to the Undercity")
    check(not v("bg055") and v("bg056") and v("bg057"), "tauren shaman: level 50 and 52 training in Thunder Bluff")
    check(not v("uh001") and v("uh002") and v("bg058") and v("uh037"), "tauren shaman: flies to Ratchet from Thunder Bluff and gathers Un'Goro Soil")
    check(not v("zh053") and v("zh054") and v("zh055") and v("zh056") and v("zh058"), "tauren shaman: level 54 training and Un'Goro Soil in Thunder Bluff")
    login("Warrior", "WARRIOR", "Scourge")
    check(v("cx001") and not v("cx045") and not v("cx072"), "undead warrior: Orgrimmar first, no Path of Defense, no Meats to Orgrimmar")
    check(not v("hn006") and v("hn007"), "undead warrior: already knows the Undercity flight path")
    login("Shaman", "SHAMAN", "Skyborne")
    check(v("cx050") and not v("cx026"), "windshaper shaman: Thrall in Orgrimmar, not the Durotar Call of Fire")
    local function step_ids(ids)
        local t = {}
        for _, id in ipairs(ids) do
            local k = FG.stepById[id] and FG.stepById[id].q and FG.stepById[id].q[1]
            t[#t + 1] = k and D.quests[k] and D.quests[k].id or 0
        end
        return table.concat(t, ",")
    end
    check(step_ids({ "cx024", "cx025", "cx026", "cx060" }) == "2983,2984,1524,1527"
        and step_ids({ "cx015", "cx066" }) == "854,98024"
        and step_ids({ "st046", "st047", "st043", "st027" }) == "821,822,1094,1483"
        and step_ids({ "st068", "st069", "st070", "hh013" }) == "1064,1064,1065,1065"
        and step_ids({ "hh032", "hh033", "hh044", "hh045" }) == "501,502,496,499"
        and step_ids({ "st088", "sb040", "sb027", "sb028" }) == "868,868,846,849"
        and step_ids({ "ah005", "ah006", "ah027", "ah046", "ah057" }) == "6383,6383,6562,824,824"
        and step_ids({ "nd004", "nd009", "nd010", "nd038", "nd039", "nd055" }) == "5881,4542,4841,4881,4966,1153"
        and step_ids({ "hn019", "hn021", "hn030", "hn031", "hn034", "hn039" }) == "529,532,532,539,513,513"
        and step_ids({ "sv005", "sv007", "sv011", "sv015", "sv016" }) == "583,185,186,186,187"
        and step_ids({ "sf004", "sf008", "dh003", "dh005", "dh029", "dh036", "dh037" }) == "5361,1110,5361,1365,1480,1365,1366"
        and step_ids({ "gg018", "gg022", "gg025", "gg027", "gg030", "gg046", "gg047", "gg049" }) == "192,187,5762,188,188,568,569,569"
        and step_ids({ "ha013", "ha017", "ha018", "ha021", "ha022", "ha025", "ha023" }) == "533,533,503,503,506,506,95534"
        and step_ids({ "hf007", "hf021", "hf022", "hf045", "hf024", "hf025", "hf027", "hf029", "hf041", "hf043" }) == "677,677,678,678,672,674,675,701,702,847"
        and step_ids({ "bw012", "bw016", "bw018", "bw035", "bw037", "bw025", "bw026", "bw027", "bw040" }) == "1251,1321,1322,1323,1276,1218,1218,1206,1239"
        and step_ids({ "sb054", "sv025", "sv026", "dh052", "dh053", "dh055", "hf050", "hf051", "hf054", "hf056", "gg057", "hf047", "bw046", "bw047" }) == "79007,79007,79192,79192,79980,79974,79974,79975,79975,79976,95141,95143,1203,1203"
        and step_ids({ "rh006", "rh032", "rh044", "rh056", "rh059", "rh067", "rh076", "rh077", "rh086", "rh090" }) == "1276,94480,96109,95792,95792,94961,95417,95601,94963,95420"
        and step_ids({ "rh093", "rh094", "rj128", "rj129", "rj130", "rj131" }) == "95141,95143,96026,96026,95982,95982"
        and step_ids({ "rj138", "rj139", "rj140", "rj141", "rj142" }) == "232,232,238,238,243"
        and step_ids({ "fm004", "fm005", "fm006", "fm011", "fm017", "fm026", "fm035", "fm044", "fm046", "fm052", "fm053" }) == "95033,3121,2822,92878,2980,2974,2976,7730,3002,7732,3380"
        and step_ids({ "tz002", "tz003", "tz008", "tz019", "tz025", "tz042", "tz048", "tz053", "tz064", "tz066", "tz067", "tz068", "tz069", "tz070" }) == "243,379,97534,654,864,3380,1560,97530,3122,7732,2976,649,649,650"
        and step_ids({ "hv003", "hv010", "hv014", "hv019", "hv020", "hv022", "hv032", "hv039", "hv050" }) == "864,7828,98203,650,77,2742,81,2782,8273"
        and step_ids({ "sw003", "sw006", "sw011", "sw018", "sw021", "sw031", "sw034", "sw038", "sw042", "sw045", "sw051" }) == "1240,582,585,588,97386,592,595,597,604,608,592"
        and step_ids({ "ss002", "ss005", "ss012", "ss016", "ss020", "ss021", "ss027" }) == "2784,2621,2623,2801,2581,2601,8424"
        and step_ids({ "bg004", "bg005", "bg011", "bg014", "bg033", "bg038", "bg039", "bg043", "bg049", "bg054" }) == "4296,4726,7727,3441,4449,3821,4061,3822,4808,81"
        and step_ids({ "uh005", "uh008", "uh009", "uh021", "uh023", "uh025", "uh027", "uh032", "uh040", "uh043", "uh044", "uh053" }) == "2605,10,3444,110,113,32,4290,3844,4145,3908,4284,4494"
        and step_ids({ "zh002", "zh007", "zh008", "zh009", "zh010", "zh013", "zh018", "zh023", "zh027", "zh030", "zh037", "zh039", "zh041", "zh044", "zh057" }) == "91735,3517,3505,91488,91568,91608,86746,91497,91500,5534,3561,91531,91685,3565,3782"
        and step_ids({ "fh003", "fh010", "fh011", "fh016", "fh021", "fh022", "fh023", "fh026", "fh029", "fh034", "fh042", "fh047", "fh049", "fh052", "fh053" }) == "8460,86577,4102,5157,4505,6162,4521,4506,86612,8461,3909,4809,3122,4041,4041"
        and step_ids({ "wh001", "wh007", "wh019", "wh020", "wh021", "wh025", "wh026", "wh030", "wh036", "wh065", "wh101", "wh102", "wh111" }) == "6603,3909,4521,4741,86612,5158,91952,6162,4494,9052,4145,4147,4147"
        and step_ids({ "wo002", "wo003", "wo020", "wo033", "wo036", "wo040", "wo041", "wo042", "wo043" }) == "3942,5159,980,6605,4882,4741,4882,4883,6605"
        and step_ids({ "pz001", "pz005", "pz013", "pz014", "pz018", "pz027", "pz044", "pz055", "pz100", "pz103", "pz137", "pz140", "pz144", "pz151", "pz152" }) == "8276,97000,97319,5901,5023,5230,5232,4987,5236,6042,5902,6390,5023,1123,4987"
        and step_ids({ "hx003", "hx004", "hx006", "hx059", "hx074", "hx075" }) == "97319,96830,94479,94782,1123,1124"
        and step_ids({ "hy019", "hy020", "hy021", "hy022", "hy023", "hy035", "hy054", "hy086", "hy119" }) == "94782,95026,96830,96616,95769,90854,97000,96622,95248"
        and step_ids({ "sx001", "sx006", "sx011", "sx026" }) == "93406,1124,8276,8304"
        and step_ids({ "rj004", "rj014", "rj021", "rj024", "rj027", "rj030", "rj090", "rj093", "rj097", "rj110", "rj125" }) == "95424,94668,94670,94739,94962,94964,94965,95063,94745,95278,94974"
        and step_ids({ "sm012", "sm013", "sm020", "sm008" }) == "1090,1092,6421,1095",
        "same-title quests of different starting zones: each race turns in its own Call of Fire and Journey to the Crossroads")
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.done)
    UnitFactionGroup = nil
    FG.factionToken, FG.CDB.chapter = nil, nil
    login("Priest", "PRIEST", "Gnome")
    UnitFactionGroup = nil
    realprint("ALL OK Barrens")
end

-- 0.9.2: Human (Elwynn Forest) and five more classes, 28 race/class pairs
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done)
    FG.CDB.prep, FG.CDB.chapter, FG.CDB.route = nil, nil, nil
    local D = ns.Data
    local function login(name, token, race)
        UnitClass = function() return name, token end
        UnitRace = function() return race, race end
        local f = (D.raceFaction or {})[FG.NormRace(race)] == "horde" and "Horde" or "Alliance"
        UnitFactionGroup = function() return f, f end
        level = 1
        printed = {}
        fire("PLAYER_LOGIN")
    end
    local function said(pat)
        for _, l in ipairs(printed) do if l:find(pat) then return true end end
        return false
    end
    local pairs_n, horde_n = 0, 0
    for _, list in pairs(D.races) do
        for _, r in ipairs(list) do
            if (D.raceFaction or {})[r] == "horde" then horde_n = horde_n + 1 else pairs_n = pairs_n + 1 end
        end
    end
    check(#D.classes == 9 and pairs_n == 28, "9 classes, 28 Alliance race/class pairs (" .. pairs_n .. ")")
    check(horde_n == 28, "28 Horde race/class pairs: Orc, Troll, Tauren, Undead and Windshaper (" .. horde_n .. ")")
    -- every pair logs in on its race's route without a warning
    for cls, races in pairs(D.races) do
        for _, race in ipairs(races) do
            login(cls, cls:upper(), race)
            check(FG.routeName == D.raceRoute[race] and FG.routeWhy == "race" and not said("written for") and not said("no steps written"),
                race .. " " .. cls .. ": " .. tostring(FG.routeName) .. ", no warning")
        end
    end
    -- Human: Elwynn Forest
    FG.CDB.chapter = nil
    login("Warrior", "WARRIOR", "Human")
    check(FG.routeName == "elwynn" and FG.CDB.chapter == "elwynn" and FG:CurrentStep().id == "el001", "human warrior: Elwynn Forest at el001")
    check(D.routes.elwynn[2] == "loch-modan" and FG.stepById["dm001"] == nil, "Elwynn goes on to Loch Modan; Dun Morogh left out")
    -- class steps of the new classes
    login("Shaman", "SHAMAN", "Dwarf")
    check(FG:IsVisible(FG.stepById["dm152"]) and not FG:IsVisible(FG.stepById["dm141"]), "dwarf shaman: Archaic Rune, not the warrior's Simple Rune")
    login("Mage", "MAGE", "Gnome")
    check(FG:IsVisible(FG.stepById["dm200"]) and not FG:IsVisible(FG.stepById["dm210"]), "gnome mage: Glyphic Memorandum, not the warlock's")
    login("Warlock", "WARLOCK", "Human")
    check(FG:IsVisible(FG.stepById["el226"]) and D.quests["el226:the-binding"].id == 1689, "human warlock: The Binding (1689)")
    login("Warlock", "WARLOCK", "Gnome")
    check(D.quests["dm227:the-binding"].id == 1689, "gnome warlock: the same level-10 The Binding (1689), not the Felsteed one")
    -- druids: the Moonglade quest Zephras opens is turned in at Redridge, Teldrassil's at home
    login("Druid", "DRUID", "Skyborne")
    check(FG:IsVisible(FG.stepById["rr082"]) and FG.stepById["rr082"].q[1] == "zi274:moonglade", "skyborne druid: Moonglade from Zephras turned in at Redridge")
    login("Druid", "DRUID", "NightElf")
    check(FG:IsVisible(FG.stepById["te236"]) and not FG:IsVisible(FG.stepById["rr082"]), "night elf druid: Moonglade in Teldrassil, not at Redridge")
    check(FG.stepById["lm094"] and FG.stepById["lm094"].q[1] == "dm199:training-the-beast", "dwarf hunter: Training the Beast from Dun Morogh, not Elwynn's")
    -- class quests that differ by race: one key per race, or one ID per race on the shared step
    login("Paladin", "PALADIN", "Human")
    check(D.quests["lm112:tome-of-divinity"].id == 3681 and D.quests["lm099:tome-of-divinity"].id == 2999,
        "Tome of Divinity: human 3681, dwarf 2999")
    check(FG.stepById["wf096"].q[1] == "lm112:tome-of-divinity" and FG.stepById["lm100"].q[1] == "lm099:tome-of-divinity",
        "each race turns in its own Tome of Divinity")
    check(FG:IsVisible(FG.stepById["lm112"]) and not FG:IsVisible(FG.stepById["lm099"]), "human paladin: the human Tome of Divinity step")
    check(FG.stepById["l2054"].q[1] == "l2056:the-tome-of-valor" and FG.idByKey["l2056:the-tome-of-valor"] == 1793,
        "human paladin: The Tome of Valor turn-in checks 1793")
    login("Paladin", "PALADIN", "Dwarf")
    check(FG.idByKey["l2056:the-tome-of-valor"] == 1794 and FG.keyById[1794] == "l2056:the-tome-of-valor",
        "dwarf paladin: the same turn-in step checks 1794")
    qdone[1794] = true
    check(FG:IsDone(FG.stepById["l2054"]), "dwarf paladin: 1794 turned in -> l2054 done")
    qdone[1794] = nil
    login("Paladin", "PALADIN", "Gnome")
    check(said("written for a Human/Dwarf Paladin"), "gnome paladin: warned with the guide's pairs")
    -- back to the gnome priest
    FG.CDB.chapter = nil
    login("Priest", "PRIEST", "Gnome")
    check(FG.routeName == "ironforge" and FG.CDB.chapter == "dun-morogh", "gnome priest: Dun Morogh again")
    UnitFactionGroup = nil
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.done)
    realprint("ALL OK 0.9.2 races and classes")
end

-- 0.9.3: Overview mode in the guide window, talent point in chat at level-up
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.done)
    FG.CDB.prep, FG.CDB.chapter, FG.CDB.route, FG.CDB.ovPage = nil, nil, nil, nil
    local function login(name, token, race, lvl)
        UnitClass = function() return name, token end
        UnitRace = function() return race, race end
        level = lvl or 1
        printed = {}
        fire("PLAYER_LOGIN")
    end
    local function said(pat)
        for _, l in ipairs(printed) do if l:find(pat, 1, true) then return true end end
        return false
    end
    if not FG.frame:IsShown() then FG:ToggleUI() end
    login("Priest", "PRIEST", "Gnome", 12)
    local pages = FG:OverviewPages()
    local titles = {}
    for _, p in ipairs(pages) do titles[#titles + 1] = p.title end
    check(pages[1] and pages[1].id == "leveling-talents", "overview: the class's talents first (" .. table.concat(titles, ", ") .. ")")
    local training = 0
    for _, p in ipairs(pages) do if p.id == "training" then training = training + 1 end end
    check(training == 1, "overview: one Training page, the priest's")
    local racials
    for _, p in ipairs(pages) do if p.id == "racials" then racials = FG:OverviewText(p) end end
    check(racials and racials:find("Gnome", 1, true) and not racials:find("Stoneform", 1, true), "overview: racials of the gnome only")
    local tal = FG:OverviewText(pages[1], 12)
    check(tal:find("|cff40ff40>|r |cff40ff4012–16|r", 1, true) and not tal:find("[[", 1, true) and not tal:find("**", 1, true),
        "overview: level 12 marks the Spirit Tap row, no markdown left")
    -- the Overview window: its own, centred, with tabs under it
    SlashCmdList.STEPWISE("overview")
    local ow = StepwiseOverview
    check(ow and ow:IsShown() and FG.CDB.ovTab == "class" and FG.rowsShown > 0 and FG.frame.ovBtn.active,
        "overview: a window of its own on the class tab, the guide's steps stay")
    local classPages = FG:OverviewTabPages("class")
    check(FG.CDB.ovPage == "leveling-talents" and ow.chips[1]:IsShown() and ow.chips[1].selected
        and ow.chips[#classPages]:IsShown() and #classPages < #pages, "overview: a button per class page, talents first")
    check(ow.trows[1]:IsShown() and ow.trows[1].text:GetText():find("Wand Specialization", 1, true)
        and ow.trows[2].lv:GetText() == "12–16" and ow.trows[2].hl:IsShown() and not ow.trows[1].hl:IsShown()
        and ow.trows[1].text:GetText():find("|c", 1, true) == nil, "overview: the talents as a timeline, level 12 on Spirit Tap, the done rows plain")
    check(ow.text:IsShown() and ow.text:GetText():find("Shadow", 1, true) and not ow.text:GetText():find("Spirit Tap 5/5", 1, true),
        "overview: the page's other text beside the timeline")
    local chapter = FG.CDB.chapter
    ow.chips[2]:GetScript("OnClick")(ow.chips[2])
    check(FG.CDB.ovPage == classPages[2].id and FG.CDB.chapter == chapter, "overview: a page button opens that page, the chapter stays")
    ow.tabs.guide:GetScript("OnClick")(ow.tabs.guide)
    check(FG.CDB.ovTab == "guide" and FG.CDB.ovPage == FG:OverviewTabPages("guide")[1].id, "overview: the Guide tab opens on its first page")
    ow.tabs.race:GetScript("OnClick")(ow.tabs.race)
    check(FG.CDB.ovPage == "racials" and ow.tabs.race.label:GetText() == "Gnome" and ow.tabs.class.label:GetText() == "Priest",
        "overview: the class and race tabs are named after them, the race tab has the racials")
    ow.tabs.class:GetScript("OnClick")(ow.tabs.class)
    check(FG.CDB.ovPage == classPages[2].id, "overview: each tab keeps its page")
    FG.frame.ovBtn:GetScript("OnClick")(FG.frame.ovBtn)
    check(not ow:IsShown() and not FG.frame.ovBtn.active, "the book button again closes it")
    SlashCmdList.STEPWISE("overview route")
    check(ow:IsShown() and FG.CDB.ovTab == "guide" and FG.CDB.ovPage == "the-route", "/fg overview route opens The route, in the Guide tab")
    FG:ToggleOptions()
    check(ow:IsShown() and FG.CDB.ovTab == "settings" and StepwiseOptions:IsShown() and not ow.scroll:IsShown()
        and not FG.frame.ovBtn.active, "options: the Settings tab of the same window")
    FG.frame.ovBtn:GetScript("OnClick")(FG.frame.ovBtn)
    check(ow:IsShown() and FG.CDB.ovTab == "class" and not StepwiseOptions:IsShown(), "the book button from Settings: the class tab")
    FG:ToggleOverview()
    check(not ow:IsShown(), "/fg overview again closes it")
    -- the "?" of the guide window: the Help tab, beside Settings, in the guide's language
    FG.frame.helpBtn:GetScript("OnClick")(FG.frame.helpBtn)
    local helpPages = FG:OverviewTabPages("help")
    check(ow:IsShown() and FG.CDB.ovTab == "help" and #helpPages == 4 and FG.CDB.ovPage == helpPages[1].id
        and not FG.frame.ovBtn.active and ow.tabs.help:IsShown(), "the ? opens the Help tab on its first page, not the book")
    local want = ({ en = "Left-click", it = "Clic sinistro", de = "Linksklick", fr = "Clic gauche" })[FG:Lang()]
    check(ow.text:GetText():find(want, 1, true), "the help speaks the guide's language (" .. FG:Lang() .. ")")
    for _, pg in ipairs(FG:OverviewTabPages("guide")) do check(pg.group == "guide", "no help page in the Guide tab") end
    SlashCmdList.STEPWISE("help")
    check(not ow:IsShown(), "/sw help again closes it")
    SlashCmdList.STEPWISE("help")
    check(ow:IsShown() and FG.CDB.ovTab == "help", "/sw help opens it")
    FG:HideOverview()
    -- talent point in chat
    printed = {}
    level = 13
    fire("PLAYER_LEVEL_UP", 13)
    check(said("level 13 talent point: |cffffd100Spirit Tap 2/5 (Shadow)|r"), "level-up 13: Spirit Tap 2/5 in chat")
    printed = {}
    fire("PLAYER_LEVEL_UP", 9)
    check(#printed == 0, "level-up 9: no talent point, nothing said")
    SlashCmdList.STEPWISE("talent off")
    printed = {}
    fire("PLAYER_LEVEL_UP", 14)
    check(not said("talent point"), "/fg talent off: no message at level-up")
    SlashCmdList.STEPWISE("talent")
    check(said("level 13 talent point") and said("level 14: |cffffd100Spirit Tap 3/5"), "/fg talent: this level's point and the next")
    SlashCmdList.STEPWISE("talent on")
    check(FG.DB.ui.talentTips, "/fg talent on")
    -- 0.9.11: whichever event comes first, each level once
    level = 14
    FG.CDB.lastLevel = 14
    printed = {}
    level = 15
    fire("PLAYER_XP_UPDATE", "player")
    check(said("level 15 talent point: |cffffd100Spirit Tap 4/5"), "no PLAYER_LEVEL_UP: the XP update tells level 15")
    printed = {}
    fire("PLAYER_LEVEL_UP", 15)
    fire("CHARACTER_POINTS_CHANGED", 1)
    check(#printed == 0, "level 15 again from other events: said once only")
    level = 17
    fire("PLAYER_LEVEL_UP", 17)
    check(said("level 16 talent point") and said("level 17 talent point"), "two levels at once: both points told")
    FG.CDB.lastLevel = 50
    printed = {}
    level = 51
    fire("PLAYER_LEVEL_UP", 51)
    check(#printed == 1 and said("level 51 talent point: |cffffd100Inner Focus 1/1 (Discipline)"), "level 51: Inner Focus (plan to 60)")
    local plan, saved = ns.Data.talents.priest, {}
    for lv = 43, 60 do saved[lv], plan[lv] = plan[lv], nil end
    FG.CDB.lastLevel = 42
    printed = {}
    level = 43
    fire("PLAYER_LEVEL_UP", 43)
    check(#printed == 1 and said("level 43 talent point: the guide's plan stops at 42"), "past the end of a plan: told where it stops")
    for lv = 43, 60 do plan[lv] = saved[lv] end
    level = 12
    FG.CDB.lastLevel = 12
    -- points left at login
    UnitCharacterPoints = function() return 2 end
    printed = {}
    FG:SayUnspentTalents(12)
    check(said("level 11 talent point") and said("level 12 talent point"), "login: 2 points to spend, both told")
    UnitCharacterPoints = function() return 9 end
    printed = {}
    FG:SayUnspentTalents(20)
    check(said("9 talent points to spend"), "login: many points, one line pointing to the Overview")
    UnitCharacterPoints = nil
    -- other classes' plans
    login("Warrior", "WARRIOR", "Dwarf", 14)
    check(FG:TalentTip(14) == "Shield Specialization 5/5 (Protection)" and FG:OverviewPages()[1].lines[1].en:find("Protection", 1, true),
        "warrior: Shield Specialization 5/5 at 14, the spec on top of the talents page")
    login("Mage", "MAGE", "Gnome", 20)
    check(FG:TalentTip(20) == "Ice Lance 1/1 (Frost)" and FG:TalentTip(21) == "Ice Shards 1/5 (Frost)"
        and FG:TalentTip(41) == "Improved Cone of Cold 3/3 (Frost)" and FG:TalentTip(50) == "Improved Channeling 2/5 (Arcane)",
        "mage: ranks out of the talent's maximum, across rows and trees")
    login("Paladin", "PALADIN", "Human", 20)
    check(FG:TalentTip(23) == "Sanctified Judgement 3/3 (Retribution)" and FG:TalentTip(29) == "Improved Judgement 2/2 (Retribution)",
        "paladin: x3 after x2 is rank 3 of 3")
    login("Warlock", "WARLOCK", "Gnome", 20)
    check(FG:TalentTip(20) == "Unholy Power 2/5 (Demonology)" and FG:TalentTip(50) == "Suppression 5/5 (Affliction)",
        "warlock: Unholy Power 2/5 at 20, Suppression 5/5 at 50")
    login("Rogue", "ROGUE", "Human", 23)
    check(FG:TalentTip(22) == "Riposte 1/1 (Combat)" and FG:TalentTip(23) == "Precision 3/3 (Combat)" and FG:TalentTip(57) == "Flash of Steel 2/5 (Combat)",
        "rogue: levels 20–21, 23 and 41, 57–60 rows")
    login("Priest", "PRIEST", "Gnome", 40)
    check(FG:TalentTip(40):find("^Respec") and FG:TalentTip(25) == "Shadow Reach 1/2 (Shadow)"
        and FG:TalentTip(36) == "Silence 1/1 (Shadow)" and FG:TalentTip(39) == "Darkness 3/5 (Shadow)",
        "priest: one talent per level from 19 to 39, respec at 40")
    local plans = 0
    for cls, plan in pairs(ns.Data.talents) do
        local ok = true
        for lv = 10, 60 do if not plan[lv] or plan[lv]:find("points over", 1, true) then ok = false end end
        if ok then plans = plans + 1 end
    end
    check(plans == 9, "talents: every class has a point named for each level 10-60 (" .. plans .. "/9)")
    level = 1
    FG.CDB.chapter = nil
    login("Priest", "PRIEST", "Gnome")
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.done)
    realprint("ALL OK 0.9.3 overview and talents")
end

-- 0.9.5: XP of the quests ready to turn in, icon buttons, no options gear in the window
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.done)
    FG.CDB.prep, FG.CDB.chapter, FG.CDB.route = nil, nil, nil
    UnitClass = function() return "Priest", "PRIEST" end
    UnitRace = function() return "Gnome", "Gnome" end
    level = 10
    fire("PLAYER_LOGIN")
    if not FG.frame:IsShown() then FG:ToggleUI() end
    FG:HideOverview()
    -- the game's rule for quests below you, on QuestieDB's table
    ns.Data.questXP[999001] = { 10, 840 }
    ns.Data.questXP[999002] = { 4, 355 }
    check(FG:QuestXP(999001, 10) == 850 and FG:QuestXP(999001, 15) == 850 and FG:QuestXP(999001, 16) == 675
        and FG:QuestXP(999001, 19) == 170 and FG:QuestXP(999001, 25) == 85 and FG:QuestXP(999001, 60) == 0,
        "quest XP: full to 5 levels under, then 80/60/40/20/10%, rounded; none at 60")
    check(FG:QuestXP(999003) == nil, "quest XP: nil for a quest the table doesn't have")
    check(FG.FormatNumber(1234567) == "1,234,567" and FG.FormatNumber(850) == "850", "numbers with thousands commas")
    UnitXPMax = function() return 4500 end
    FG:RenderUI()
    local r0 = FG:XPRecap()
    check(#r0.ready.list == 0 and #r0.done.list == 0 and #r0.todo.list > 0 and FG.frame.ready:IsShown(),
        "XP recap: nothing to turn in yet, the chapter's quests to do (" .. tostring(r0.chapter) .. ")")
    local function add(id, title, complete)
        qlog[id] = { title = title, complete = complete }
        qorder[#qorder + 1] = id
    end
    add(999001, "Quest A", true)
    add(999002, "Quest B", true)
    add(999003, "Quest C", true)
    add(999004, "Quest D", false)
    local list, total, unknown = FG:ReadyQuests()
    check(#list == 3 and total == 850 + 280 and unknown == 1 and list[1].id == 999001 and list[1].src == "data",
        "ready quests: 3 complete, 1,130 XP, 1 unknown (no game API: QuestieDB's table)")
    -- the game's figure first, the table when the game gives 0 for a quest the table has
    GetQuestLogRewardXP = function(id) if id == 999001 then return 900, 840 elseif id == 999003 then return 120, 120 end return 0, 0 end
    list, total, unknown = FG:ReadyQuests()
    local by = {}
    for _, q in ipairs(list) do by[q.id] = q end
    check(by[999001].xp == 900 and by[999001].src == "game" and by[999002].xp == 280 and by[999002].src == "data"
        and by[999003].xp == 120 and by[999003].src == "game" and total == 1300 and unknown == 0,
        "ready quests: the game's XP (900, 120), the table where the game gives 0 (280)")
    GetQuestLogRewardXP = nil
    -- the 4 quests above aren't turned in by this chapter: outside its figures, on a line of their own
    local ro = FG:XPRecap()
    check(#ro.ready.list == 0 and #ro.other.list == 3 and ro.other.total == 1130 and ro.other.unknown == 1
        and ro.chapter == FG:ChapterTitle(FG:Chapter()),
        "XP recap: ready quests of other chapters are outside the chapter's figures (" .. tostring(ro.chapter) .. ")")
    -- a quest the chapter turns in, complete in the log: from To do to Ready
    local chKeys = {}
    for _, st in ipairs(FG:Chapter().steps) do
        if st.k == "T" and st.q and FG:IsVisible(st) and FG.idByKey[st.q[1]] then chKeys[#chKeys + 1] = st.q[1] end
    end
    local cid = FG.idByKey[chKeys[#chKeys]]
    add(cid, FG.titleByKey[chKeys[#chKeys]], true)
    FG:RenderUI()
    local txt = FG.frame.ready.text:GetText() or ""
    local r1 = FG:XPRecap()
    check(#r1.ready.list == 1 and r1.ready.list[1].id == cid and #r1.todo.list == #ro.todo.list - 1
        and #r1.other.list == 3, "XP recap: a chapter quest ready to turn in moves from To do to Ready")
    check(FG.frame.ready:IsShown() and txt:find("|cffffd100" .. FG.FormatNumber(r1.ready.total), 1, true)
        and txt:find("ReadyCheck-Ready", 1, true)
        and txt:find("|cffb0b0b0" .. FG.FormatNumber(r1.todo.total), 1, true) and not txt:find("turn in", 1, true),
        "XP line: three coloured figures, no words (" .. txt:gsub("|T.-|t", "#") .. ")")
    -- a collapsed header hides its quests from the log's rows, not from the guide
    local logRows = C_QuestLog.GetNumQuestLogEntries
    C_QuestLog.GetNumQuestLogEntries = function() return 0, #qorder end
    local rc = FG:XPRecap()
    check(#rc.ready.list == 1 and rc.ready.list[1].id == cid and #rc.todo.list == #r1.todo.list,
        "XP recap: a chapter quest under a collapsed header of the log is still Ready")
    C_QuestLog.GetNumQuestLogEntries = logRows
    -- another chapter: its own figures, the same ready quests outside it
    local here = FG.CDB.chapter
    FG:ShiftChapter(1)
    local rn = FG:XPRecap()
    check(FG.CDB.chapter ~= here and #rn.ready.list == 0 and #rn.other.list == 4 and rn.chapter ~= r1.chapter,
        "XP recap: next chapter, Ready 0, the 4 ready quests outside it (" .. tostring(rn.chapter) .. ")")
    FG:SetChapter(here)
    -- a quest to do whose step is checked by hand: not To do any more
    local tStep
    for _, st in ipairs(FG:Chapter().steps) do
        if st.k == "T" and st.q and #st.q == 1 and FG:IsVisible(st) and not FG:IsDone(st)
            and FG:QuestState(st.q[1]) == 0 and FG.idByKey[st.q[1]] ~= cid then
            tStep = st
            break
        end
    end
    local tid = tStep and FG.idByKey[tStep.q[1]]
    local function inTodo()
        for _, q in ipairs(FG:XPRecap().todo.list) do if q.id == tid then return true end end
        return false
    end
    check(tStep and inTodo(), "XP recap: a quest still to do is in To do (" .. tostring(tStep and tStep.id) .. ")")
    FG.CDB.done[tStep.id] = true
    check(not inTodo() and #FG:XPRecap().todo.list == #r1.todo.list - 1, "XP recap: a step checked by hand leaves To do")
    FG.CDB.done[tStep.id] = nil
    -- the recap panel: groups that fold, details inside
    FG.DB.ui.xpOpen = { ready = true }
    FG.frame.ready:GetScript("OnEnter")(FG.frame.ready)
    local p = FG.xpPanel
    local function rowsText()
        local out = {}
        for _, row in ipairs(p.rows) do if row:IsShown() then out[#out + 1] = (row.left:GetText() or "") .. " | " .. (row.right:GetText() or "") end end
        return table.concat(out, "\n")
    end
    local rt = rowsText()
    check(p:IsShown() and rt:find("Ready to turn in", 1, true) and rt:find(r1.ready.list[1].title, 1, true)
        and rt:find("3 more ready outside this chapter|r | |cffffd1001,130+ XP|r", 1, true) and not rt:find("Quest A", 1, true)
        and rt:find("Completed", 1, true) and rt:find("To do", 1, true),
        "XP panel: three groups, Ready open with its quest, the other ready quests on one line")
    check(not rt:find("Quest of the section", 1, true) and select(2, rt:gsub("\n", "")) < 12, "XP panel: Completed and To do folded")
    -- unfold To do with a click on its header
    local todoHead
    for _, row in ipairs(p.rows) do if row:IsShown() and (row.left:GetText() or ""):find("To do", 1, true) then todoHead = row end end
    todoHead:GetScript("OnClick")(todoHead)
    local rt2 = rowsText()
    check(FG.DB.ui.xpOpen.todo and select(2, rt2:gsub("\n", "")) > select(2, rt:gsub("\n", "")), "XP panel: a click unfolds To do")
    todoHead = nil
    for _, row in ipairs(p.rows) do if row:IsShown() and (row.left:GetText() or ""):find("To do", 1, true) then todoHead = row end end
    todoHead:GetScript("OnClick")(todoHead)
    check(not FG.DB.ui.xpOpen.todo, "XP panel: and folds it again")
    -- a quest of the chapter to do, turned in: to Completed with the XP the game gave
    local sid = tid
    FG.CDB.turned[sid] = true
    table.insert(FG.DB.log, { ev = "turnin", id = sid, xp = 777, t = 0 })
    local r2 = FG:XPRecap()
    local found
    for _, q in ipairs(r2.done.list) do if q.id == sid then found = q end end
    check(found and found.xp == 777 and found.src == "game" and #r2.todo.list == #r1.todo.list - 1,
        "XP recap: turned in -> Completed, with the XP the game sent (777)")
    FG.CDB.turned[sid] = nil
    table.remove(FG.DB.log)
    qlog[cid] = nil
    table.remove(qorder)
    FG:HideXPPanel()
    FG:ToggleXPPanel(true)
    check(p:IsShown() and FG.xpPinned, "a click on the line keeps the panel open")
    FG:ToggleXPPanel(true)
    check(not p:IsShown(), "another click closes it")
    FG.DB.ui.readyXP = false
    FG:RenderUI()
    check(not FG.frame.ready:IsShown(), "XP line: off in the options")
    FG.DB.ui.readyXP = true
    FG:RenderUI()
    FG:ToggleOverview()
    check(FG.frame.ready:IsShown() and FG.frame.ovBtn.active and rawget(FG.frame.ovBtn, "edge") == nil, "overview: the guide keeps its ready line, book button active, no frame around it")
    FG:ToggleOverview()
    check(not FG.frame.ovBtn.active, "back to the steps: book button not active")
    check(rawget(FG.frame, "optBtn") == nil and FG.frame.prepBtn.icon ~= nil and FG.frame.ovBtn.icon ~= nil, "header: icons for Overview and prep, no options gear")
    wipe(qlog) wipe(qorder)
    ns.Data.questXP[999001], ns.Data.questXP[999002] = nil, nil
    UnitXPMax = nil
    FG:RenderUI()
    -- Tanaris · Un'Goro Crater with every turn-in ready and the log's headers collapsed: all Ready
    do
        local here = FG.CDB.chapter
        FG:SetChapter("ungoro")
        local ids = {}
        for _, st in ipairs(FG:Chapter().steps) do
            if st.k == "T" and st.q and FG:IsVisible(st) then
                for _, key in ipairs(st.q) do
                    local id = FG.idByKey[key]
                    if id and not qlog[id] then
                        ids[#ids + 1] = id
                        qlog[id] = { title = FG.titleByKey[key], complete = true }
                        qorder[#qorder + 1] = id
                    end
                end
            end
        end
        local logRows = C_QuestLog.GetNumQuestLogEntries
        C_QuestLog.GetNumQuestLogEntries = function() return 0, #qorder end
        local r = FG:XPRecap()
        C_QuestLog.GetNumQuestLogEntries = logRows
        check(#ids > 10 and #r.ready.list == #ids and #r.todo.list == 0 and #r.other.list == 0,
            "XP recap: " .. tostring(r.chapter) .. ", " .. #ids .. " quests ready, " .. #r.ready.list .. " Ready")
        wipe(qlog) wipe(qorder)
        FG:SetChapter(here)
    end
    -- 0.9.8: where each ready quest is turned in, from the game's quest markers
    questPOIs[1432] = { { questID = 999001, x = 0.351, y = 0.482 }, { questID = 999005, x = 0.4, y = 0.3 } }
    questPOIs[1426] = { { questID = 999002, x = 0.226, y = 0.714 }, { questID = 999009, x = 0.5, y = 0.5 },
        { questID = 999005, x = 0.912, y = 0.25, mapID = 1432 }, { questID = 999006, x = 0.7, y = 0.1, mapID = 1455 } }
    nextWaypoint[999003] = { 1455, 0.181, 0.512 }
    C_QuestLog.GetNextWaypointText = function(id) if id == 999003 then return "Take the tram to Ironforge" end end
    local places = FG:TurnInPlaces({ [999001] = true, [999002] = true, [999003] = true, [999004] = true, [999005] = true, [999006] = true })
    check(places[999005] and places[999005].zone == "Loch Modan" and places[999005].x == 40 and places[999005].y == 30,
        "turn-in place: another zone's marker seen on your map gives way to the one on its own map")
    check(places[999006] and places[999006].zone == "Dun Morogh" and places[999006].x == 70 and places[999006].y == 10,
        "turn-in place: a marker seen only on a nearby map is named after that map")
    check(places[999001] and places[999001].zone == "Loch Modan" and places[999001].x == 35.1 and places[999001].y == 48.2
        and not places[999001].here, "turn-in place: the quest marker on another zone's map (Loch Modan 35.1, 48.2)")
    check(places[999002] and places[999002].zone == "Dun Morogh" and places[999002].here, "turn-in place: in your zone")
    check(places[999003] and places[999003].via == "Take the tram to Ironforge" and places[999003].zone == "Ironforge",
        "turn-in place: no marker, the game's next waypoint and its text")
    check(places[999004] == nil and places[999009] == nil, "turn-in place: nothing from the game, nothing made up")
    add(999001, "Quest A", true)
    add(999002, "Quest B", true)
    add(999003, "Quest C", true)
    FG.DB.ui.xpOpen = { ready = true, other = true }
    FG:HideXPPanel()
    FG.frame.ready:GetScript("OnEnter")(FG.frame.ready)
    local function shown()
        local t = {}
        for _, row in ipairs(FG.xpPanel.rows) do if row:IsShown() then t[#t + 1] = row.left:GetText() or "" end end
        return table.concat(t, "\n")
    end
    check(shown():find("3 more ready outside this chapter", 1, true) and not shown():find("Loch Modan 35.1", 1, true),
        "XP panel: the quests outside the chapter folded at first, even if saved open")
    FG.xpOtherOpen = true
    FG:RenderXPPanel()
    local lines = {}
    for _, row in ipairs(FG.xpPanel.rows) do if row:IsShown() then lines[#lines + 1] = row.left:GetText() or "" end end
    local all = table.concat(lines, "\n")
    check(all:find("Loch Modan 35.1, 48.2", 1, true) and all:find("Take the tram to Ironforge (Ironforge 18.1, 51.2)", 1, true)
        and not all:find("Keeneye", 1, true), "XP panel: the turn-in place under each ready quest, no NPC")
    FG.xpPanel:Hide()
    FG.xpPanel:Show()
    FG:RenderXPPanel()
    lines = {}
    for _, row in ipairs(FG.xpPanel.rows) do if row:IsShown() then lines[#lines + 1] = row.left:GetText() or "" end end
    all = table.concat(lines, "\n")
    check(all:find("3 more ready outside this chapter", 1, true) and not all:find("Loch Modan 35.1", 1, true),
        "XP panel: the quests outside the chapter fold again when the panel closes")
    FG:HideXPPanel()
    wipe(questPOIs) wipe(nextWaypoint) wipe(qlog) wipe(qorder)
    C_QuestLog.GetNextWaypointText = nil
    -- text size
    FG:SetFontScale(1.2)
    check(FG.DB.ui.fontScale == 1.15, "text size: 120% snaps to 115%")
    SlashCmdList.STEPWISE("font 130")
    check(FG.DB.ui.fontScale == 1.3, "/fg font 130")
    FG:ToggleOptions()
    local fc = FG.optionsFrame.controls.font
    local sel
    for _, b in ipairs(fc.buttons) do if b.selected then sel = b.value end end
    check(sel == 1.3, "options: Text size 130% selected")
    fc.buttons[2]:GetScript("OnClick")(fc.buttons[2])
    check(FG.DB.ui.fontScale == 1, "options: 100% clicked")
    FG:ToggleOptions()
    realprint("ALL OK 0.9.5 ready XP and header icons")
end

-- 0.9.9: scroll bar, resize grip, dungeon prep XP, no flight chat lines
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.done)
    FG.CDB.prep, FG.CDB.chapter, FG.CDB.route, FG.CDB.collapsed = nil, nil, nil, false
    UnitClass = function() return "Priest", "PRIEST" end
    UnitRace = function() return "Gnome", "Gnome" end
    level = 1
    fire("PLAYER_LOGIN")
    if not FG.frame:IsShown() then FG:ToggleUI() end
    FG:HideOverview()
    FG:SetWindowSize("small")
    FG:RenderUI()
    local sb = FG.frame.sb
    check(sb:IsShown() and FG.sbState.mode == "steps" and FG.sbState.n > FG.rowsShown and sb.frac == 0,
        "scroll bar: shown at the top of a chapter longer than the window")
    FG:ScrollTo(1)
    local last = FG.sbState
    check(FG.scroll > 0 and sb.frac == 1, "scroll bar: dragged to the bottom, the chapter's last steps")
    FG:ScrollPage(-1)
    check(sb.frac < 1, "scroll bar: a click above the thumb pages up")
    FG.scroll = 0
    FG:SetCompact(true)
    check(not sb:IsShown(), "scroll bar: hidden in compact mode")
    FG:SetCompact(false)
    FG:OpenOverviewPage("leveling-talents")
    check(FG.sbState.mode == "steps" and sb:IsShown(), "scroll bar: the guide's steps keep it while the Overview is open")
    FG:HideOverview()
    -- resize by hand, back to a preset from the options
    FG.sizing = true
    FG.frame:GetScript("OnSizeChanged")(FG.frame, 377.4, 401)
    FG:StopSizing()
    local w, h = FG:WindowSize()
    check(FG.DB.ui.w == 377 and FG.DB.ui.h == 401 and w == 377 and h == 401, "resize grip: the window keeps the size dragged (377x401)")
    FG:ToggleOptions()
    local sel
    for _, bt in ipairs(FG.optionsFrame.controls.size.buttons) do if bt.selected then sel = bt.value end end
    check(sel == nil, "options: no preset selected with a size dragged by hand")
    FG.optionsFrame.controls.size.buttons[2]:GetScript("OnClick")(FG.optionsFrame.controls.size.buttons[2])
    w, h = FG:WindowSize()
    check(FG.DB.ui.w == nil and w == FG.SIZES.medium[1] and h == FG.SIZES.medium[2], "options: Medium clicked, back to 340x330")
    FG:ToggleOptions()
    FG:ToggleOptions()
    local lockBox = FG.optionsFrame.controls.locked
    -- unlocked by default: a drag on a row or on the title moves the window, until the button is up
    check(FG.DB.ui.locked == false, "the window is unlocked by default")
    local dragRow
    for _, r in ipairs(FG.frame.rows) do if r:IsShown() and r.step then dragRow = r break end end
    local mouseDown = true
    IsMouseButtonDown = function() return mouseDown end
    for _, src in ipairs({ dragRow, FG.frame.titleBtn }) do
        src:GetScript("OnDragStart")(src)
        check(FG.windowDragging and FG.targetsMoving, "drag from a row or the title: the window moves")
        FG.frame:GetScript("OnUpdate")(FG.frame, 0.1)
        check(FG.windowDragging, "the button still down: the window keeps moving")
        mouseDown = false
        FG.frame:GetScript("OnUpdate")(FG.frame, 0.1)
        check(not FG.windowDragging and not FG.targetsMoving and FG.frame:GetScript("OnUpdate") == nil,
            "the button released: the drag ends")
        mouseDown = true
    end
    lockBox:GetScript("OnClick")(lockBox)
    dragRow:GetScript("OnDragStart")(dragRow)
    check(not FG.windowDragging, "locked: a drag doesn't move the window")
    IsMouseButtonDown = nil
    check(FG.DB.ui.locked and not FG.frame.grip:IsShown(), "lock in the options: the resize grip goes at once")
    lockBox:GetScript("OnClick")(lockBox)
    check(not FG.DB.ui.locked and FG.frame.grip:IsShown() and #FG.frame.grip.dots == 6,
        "unlock in the options: the grip comes back at once, drawn with its own dots")
    FG:ToggleOptions()
    -- dungeon prep: quest XP per dungeon
    level = 18
    local dm = ns.Data.chapters["deadmines"] and "deadmines"
    for _, cid in ipairs(FG.prepOrder) do if not dm and cid:find("deadmines") then dm = cid end end
    local xp, count = FG:PrepXP(ns.Data.chapters[dm])
    check(xp > 0 and count > 0, "prep XP: The Deadmines gives " .. FG.FormatNumber(xp) .. " XP in " .. count .. " quests at level 18")
    level = 40
    local xp40 = FG:PrepXP(ns.Data.chapters[dm])
    check(xp40 < xp, "prep XP: less at 40 (" .. FG.FormatNumber(xp40) .. ")")
    level = 18
    FG:ShowPrepMenu()
    local rowXP
    for _, r in ipairs(FG.prepMenu.rows) do if r.cid == dm then rowXP = r.xp:GetText() end end
    check(rowXP and rowXP:find(FG.FormatNumber(xp) .. " XP", 1, true), "prep menu: the dungeon's XP on its line")
    check(rawget(FG.prepMenu, "hint") == nil, "prep menu: no subtitle")
    FG.prepMenu:Hide()
    -- the game says 0 XP for a quest not in the log: unknown, not 0 (Alcaz Island's quests with
    -- no XP in QuestieDB)
    local nox
    for key, q2 in pairs(ns.Data.quests) do
        if q2.id and not (ns.Data.questXP and ns.Data.questXP[q2.id]) then nox = q2.id break end
    end
    GetQuestLogRewardXP = function(id) return qlog[id] and 1234 or 0 end
    local x1, s1 = FG:LogQuestXP(nox)
    check(x1 == nil and s1 == nil, "not in the log and no XP in the data: unknown, not the game's 0")
    qlog[nox] = { title = "x", complete = false }; qorder[#qorder + 1] = nox
    check(FG:LogQuestXP(nox) == 1234, "in the log: the game's figure")
    qlog[nox] = nil; qorder[#qorder] = nil
    local lv0 = level
    level = 60
    check(FG:LogQuestXP(nox) == 0, "level 60: no XP, not unknown")
    level = lv0
    GetQuestLogRewardXP = nil
    level = 1
    FG:SetWindowSize("medium")
    realprint("ALL OK 0.9.9 scroll bar, resize, prep XP")
end

-- 0.9.0: two styles, a guide window of fixed size, options window, minimap button
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.done)
    local D = ns.Data
    local f = StepwiseFrame
    local function said(pat)
        for _, l in ipairs(printed) do if l:find(pat) then return true end end
        return false
    end
    if not f:IsShown() then SlashCmdList.STEPWISE("show") end
    check(FG.DB.ui.style == "classic" and FG.DB.ui.size == "medium" and FG.DB.ui.minimap.hide == false,
        "defaults: classic, medium, minimap button shown")
    local W, H = FG.SIZES.medium[1], FG.SIZES.medium[2]
    -- fixed height whatever the chapter, the prep or the content
    local heights = {}
    for _, cid in ipairs({ "dun-morogh", "loch-modan", "silithus" }) do
        FG:SetChapter(cid)
        heights[#heights + 1] = f._h
    end
    FG:StartPrep("dg-deadmines")
    heights[#heights + 1] = f._h
    FG:EndPrep("left")
    local same = true
    for _, h in ipairs(heights) do if h ~= H then same = false end end
    check(same, "guide window: always " .. H .. " px high (chapters, prep)")
    check(f.contentBottom <= H, string.format("rows end inside the window (%d of %d)", f.contentBottom, H))
    -- long steps: fewer rows, same size
    FG:SetChapter("loch-modan")
    local before = FG.rowsShown
    for _, row in ipairs(f.rows) do row.text.GetStringHeight = function() return 40 end end
    FG:RenderUI()
    check(f._h == H and FG.rowsShown < before and f.contentBottom <= H,
        string.format("three-line steps: %d rows instead of %d, the window keeps its size", FG.rowsShown, before))
    for _, row in ipairs(f.rows) do row.text.GetStringHeight = function() return 12 end end
    FG:RenderUI()
    -- compact: one row, shown whole (the window takes the height it needs, 120 px at least)
    FG:SetCompact(true)
    local function fits() return f.contentBottom - 2 + 8 <= f._h end
    check(f._h >= FG.COMPACT_HEIGHT and f._h <= FG.COMPACT_HEIGHT + 10 and FG.rowsShown == 1 and fits(),
        string.format("compact: %d px, current step only, inside the window", f._h))
    for _, row in ipairs(f.rows) do row.text.GetStringHeight = function() return 80 end end
    FG:RenderUI()
    check(f._h > FG.COMPACT_HEIGHT + 40 and FG.rowsShown == 1 and fits(),
        string.format("compact: a long current step is shown whole, the window grows to %d px", f._h))
    FG:SetStyle("modern")
    check(FG.rowsShown == 1 and fits(), "compact, modern: the step and its tag inside the window")
    FG:SetStyle("classic")
    for _, row in ipairs(f.rows) do row.text.GetStringHeight = function() return 12 end end
    FG:RenderUI()
    FG:SetCompact(false)
    check(f._h == H, "back to medium")
    -- size presets
    SlashCmdList.STEPWISE("size large")
    check(FG.DB.ui.size == "large" and f._h == FG.SIZES.large[2], "/fg size large")
    SlashCmdList.STEPWISE("size medium")

    -- styles
    printed = {}
    SlashCmdList.STEPWISE("style modern")
    check(FG.DB.ui.style == "modern" and said("style: modern"), "/fg style modern")
    local row = f.rows[1]
    check(row.stripe:IsShown() and f._h == H, "modern: colour stripe on the rows, same window size")
    local cur = FG:CurrentStep()
    local curRow
    for _, r in ipairs(f.rows) do if r.step == cur and r:IsShown() then curRow = r end end
    check(curRow and curRow.tag:IsShown() and curRow.tag:GetText():find("current"), "modern: the current step has its tag")
    SlashCmdList.STEPWISE("style")
    check(FG.DB.ui.style == "classic" and not curRow.tag:IsShown(), "/fg style with no name switches back to classic")
    printed = {}
    SlashCmdList.STEPWISE("style shiny")
    check(FG.DB.ui.style == "classic" and said("styles: classic, modern"), "unknown style: list of styles")

    -- /fg opens the options
    SlashCmdList.STEPWISE("")
    local o = StepwiseOptions
    check(o and o:IsShown(), "/fg opens the options")
    check(o.controls.style.buttons[1].selected and not o.controls.style.buttons[2].selected, "options: classic selected")
    o.controls.style.buttons[2]:GetScript("OnClick")(o.controls.style.buttons[2])
    check(FG.DB.ui.style == "modern" and o.controls.style.buttons[2].selected, "options: click Modern")
    o.controls.size.buttons[1]:GetScript("OnClick")(o.controls.size.buttons[1])
    check(FG.DB.ui.size == "small" and f._h == FG.SIZES.small[2], "options: Small window")
    o.controls.size.buttons[2]:GetScript("OnClick")(o.controls.size.buttons[2])
    o.controls.compact:GetScript("OnClick")(o.controls.compact)
    check(FG.CDB.collapsed and o.controls.compact.box:GetChecked(), "options: compact on")
    o.controls.compact:GetScript("OnClick")(o.controls.compact)
    check(not FG.CDB.collapsed, "options: compact off")
    -- guide language: the game client's (auto), English or a translation
    local lc = o.controls.lang
    local function langSel() for _, bt in ipairs(lc.buttons) do if bt.selected then return bt.value end end end
    check(lc and langSel() == "auto" and FG:Lang() == (CLIENT_LANG[LOCALE] or "en"), "options: language follows the game client")
    local realLocale = GetLocale
    GetLocale = function() return "esES" end
    check(FG:Lang() == "en", "a client the guide has no translation for: English")
    GetLocale = realLocale
    check(#lc.buttons == #FG.LANGS + 1, "options: a button for each language")
    lc.buttons[3]:GetScript("OnClick")(lc.buttons[3])
    local cur = FG:CurrentStep()
    check(FG:Lang() == "it" and langSel() == "it" and FG:StepText(cur) == cur.it and cur.it ~= cur.en,
        "options: Italiano, the steps in Italian (" .. tostring(cur.id) .. ")")
    local ch = FG:Chapter()
    check(FG:Sections(ch) == ch.sections.it, "Italian: chapter sections in Italian")
    local pr = FG.classToken
    FG.classToken = "priest"
    check(FG:TalentTip(40):find("^Respec: Sposta") and FG:TalentTip(13) == "Spirit Tap 2/5 (Shadow)",
        "Italian: the respec told in Italian, talent names as the game has them")
    local pages = FG:OverviewPages()
    check(pages[1].id == "leveling-talents" and pages[1].title == "Talenti di leveling", "Italian: Overview pages in Italian, same order")
    -- the other translations, the same way
    for i = 3, #FG.LANGS do
        local l = FG.LANGS[i]
        lc.buttons[i + 1]:GetScript("OnClick")(lc.buttons[i + 1])
        check(FG:Lang() == l and langSel() == l and FG:StepText(cur) == cur[l] and cur[l] ~= cur.en and cur[l] ~= cur.it,
            "options: " .. FG.LANG_NAMES[l] .. ", the steps translated (" .. tostring(cur.id) .. ")")
        check(FG:Sections(ch) == ch.sections[l] and FG:ChapterTitle(ch) == ch.title[l], FG.LANG_NAMES[l] .. ": chapter sections and title translated")
        check(FG:TalentTip(13) == "Spirit Tap 2/5 (Shadow)" and FG:TalentTip(40) ~= ns.Data.talents.priest[40],
            FG.LANG_NAMES[l] .. ": the respec translated, talent names as the game has them")
        pages = FG:OverviewPages()
        check(pages[1].id == "leveling-talents" and pages[1].title == ns.Data.overview[l][1].title
            and pages[1].title ~= "Leveling talents", FG.LANG_NAMES[l] .. ": Overview pages translated, same order")
        SlashCmdList.STEPWISE("lang " .. l)
        check(FG:Lang() == l and FG.DB.ui.lang == l, "/fg lang " .. l)
    end
    FG.classToken = pr
    SlashCmdList.STEPWISE("lang en")
    check(FG:Lang() == "en" and FG:StepText(cur) == cur.en and langSel() == "en", "/fg lang en")
    SlashCmdList.STEPWISE("lang auto")
    check(FG.DB.ui.lang == nil and langSel() == "auto", "/fg lang auto: back to the game client's")
    o.controls.shown:GetScript("OnClick")(o.controls.shown)
    check(not f:IsShown() and not o.controls.shown.box:GetChecked(), "options: hide the guide window")
    o.controls.shown:GetScript("OnClick")(o.controls.shown)
    check(f:IsShown(), "options: show it again")

    -- minimap button
    local mb = StepwiseMinimapButton
    check(mb and mb:IsShown(), "minimap button shown")
    o.controls.minimap:GetScript("OnClick")(o.controls.minimap)
    check(not mb:IsShown() and FG.DB.ui.minimap.hide and not o.controls.minimap.box:GetChecked(), "options: minimap button hidden")
    SlashCmdList.STEPWISE("minimap")
    check(mb:IsShown() and not FG.DB.ui.minimap.hide, "/fg minimap shows it again")
    SlashCmdList.STEPWISE("")
    check(not StepwiseOverview:IsShown(), "/fg again closes the options")
    mb:GetScript("OnClick")(mb, "LeftButton")
    check(StepwiseOverview:IsShown() and o:IsShown(), "minimap left-click: options")
    mb:GetScript("OnClick")(mb, "RightButton")
    check(not f:IsShown(), "minimap right-click: hides the guide")
    mb:GetScript("OnClick")(mb, "RightButton")
    check(f:IsShown(), "minimap right-click: shows it")
    mb:GetScript("OnClick")(mb, "LeftButton")
    -- popups follow the style
    FG:ShowPopup("issues", nil, "Quest log check", "", "x")
    check(StepwiseNote:IsShown(), "popup window in the modern style")
    StepwiseNote:Hide()
    SlashCmdList.STEPWISE("style classic")
    -- every chapter of the route renders in both styles at every size
    for _, style in ipairs(FG.STYLE_ORDER) do
        FG:SetStyle(style)
        for _, size in ipairs(FG.SIZE_ORDER) do
            FG:SetWindowSize(size)
            local ok = true
            for _, cid in ipairs(D.route) do
                FG:SetChapter(cid)
                if f._h ~= FG.SIZES[size][2] or f.contentBottom > FG.SIZES[size][2] then ok = false end
            end
            check(ok, string.format("%s, %s: every chapter fits a %d px window", style, size, FG.SIZES[size][2]))
        end
    end
    FG:SetStyle("classic")
    FG:SetWindowSize("medium")
    wipe(FG.CDB.done)
    realprint("ALL OK styles and options")
end

-- First start mid-route: the section of your level; TomTom at login; icons and options
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done)
    FG.CDB.prep, FG.CDB.route, FG.CDB.collapsed, FG.CDB.startAt = nil, nil, false, nil
    UnitClass = function() return "Priest", "PRIEST" end
    UnitRace = function() return "Gnome", "Gnome" end
    local D = ns.Data
    local function said(pat)
        for _, l in ipairs(printed) do if l:find(pat) then return true end end
        return false
    end
    local function firstLogin(lvl)
        level = lvl
        FG.CDB.chapter, FG.CDB.startAt = nil, nil
        wipe(FG.CDB.done)
        printed = {}
        fire("PLAYER_LOGIN")
    end
    local function secTitle(step) return FG:Sections(D.chapters[step.chapter])[step.sec] or "" end

    check(select(1, FG.LevelRange("33")) == 33 and select(2, FG.LevelRange("33")) == 33
        and select(2, FG.LevelRange("11–16")) == 16, "level ranges: \"33\" is 33-33, not 1-60")

    firstLogin(1)
    check(FG.CDB.chapter == "dun-morogh" and FG.CDB.startAt == nil and FG:CurrentStep().id == "dm001",
        "level 1: Dun Morogh from its first step")
    check(not said("the guide starts at"), "level 1: no message")

    firstLogin(7)
    local cur = FG:CurrentStep()
    check(FG.CDB.chapter == "dun-morogh" and cur and secTitle(cur):find("%(7–9%)"),
        "level 7: Dun Morogh, section " .. secTitle(cur or {}))
    check(FG.CDB.startAt == cur.id and said("the guide starts at"), "level 7: starts at the section's first step, told in chat")
    local dm001 = FG.stepById["dm001"]
    check(FG:IsDone(dm001) and FG.CDB.done["dm001"] == nil, "steps before the section count as done, not checked by hand")
    FG:ToggleStep(dm001)
    check(not FG:IsDone(dm001) and FG.CDB.done["dm001"] == false, "a skipped step can be unchecked by hand")
    FG:ToggleStep(dm001)
    check(FG:IsDone(dm001) and FG.CDB.done["dm001"] == nil, "and checked again")
    local r = FG:XPRecap()
    local skipped = false
    for _, q in ipairs(r.todo.list) do
        for _, st in ipairs(D.chapters["dun-morogh"].steps) do
            if st.k == "T" and st.q and FG.idByKey[st.q[1]] == q.id and FG:BeforeStart(st) then skipped = true end
        end
    end
    check(r.chapter == FG:ChapterTitle(D.chapters["dun-morogh"]) and #r.todo.list > 0 and not skipped,
        "XP recap: the chapter's quests, without the ones before your level's section")

    firstLogin(10)
    cur = FG:CurrentStep()
    check(FG.CDB.chapter == "dun-morogh" and secTitle(cur):find("%(10–11%)"), "level 10: Dun Morogh, " .. secTitle(cur))

    firstLogin(11)
    cur = FG:CurrentStep()
    check(FG.CDB.chapter == "loch-modan" and cur.chapter == "loch-modan" and cur.index == 1,
        "level 11: Loch Modan from its start (section 11–12)")
    check(FG:IsDone(FG.stepById["dm001"]), "level 11: Dun Morogh counts as done")

    firstLogin(33)
    local ch = FG:Chapter()
    check(ch.levels == "33" and ch.minLevel == 33 and ch.maxLevel == 33, "level 33: the chapter of level 33 (" .. ch.id .. ")")
    firstLogin(34)
    ch = FG:Chapter()
    check(ch.levels == "33–35", "level 34: the 33–35 chapter (" .. ch.id .. ")")
    firstLogin(40)
    ch = FG:Chapter()
    check(ch.minLevel <= 40 and 40 < ch.maxLevel, "level 40: " .. ch.id .. " (" .. ch.levels .. ")")
    cur = FG:CurrentStep()
    local secs = FG:SectionLevels(ch)
    local want
    for _, s in ipairs(secs) do if 40 < s.hi or (s.lo == s.hi and s.lo == 40) then want = s.sec break end end
    check(cur.sec == (want or secs[#secs].sec), "level 40: the section of level 40, " .. secTitle(cur))

    -- the saved chapter is kept on the next logins, whatever the level
    level = 45
    fire("PLAYER_LOGIN")
    check(FG:Chapter() == ch, "later logins keep the chapter")
    -- /sw reset confirm: back to the section of your level
    level = 7
    printed = {}
    SlashCmdList.STEPWISE("reset confirm")
    cur = FG:CurrentStep()
    check(FG.CDB.chapter == "dun-morogh" and secTitle(cur):find("%(7–9%)") and said("checks cleared"),
        "/sw reset confirm: the section of your level")

    -- TomTom refuses the waypoint at login (not ready): the game's waypoint meanwhile, TomTom once it works
    firstLogin(1)
    local ready, live, seq = false, {}, 0
    TomTom = {
        AddWaypoint = function(_, m, x, y, o)
            if not ready then error("TomTom not ready") end
            seq = seq + 1; live[seq] = { m, x, y } return seq
        end,
        RemoveWaypoint = function(_, uid) live[uid] = nil end,
        IsValidWaypoint = function(_, uid) return live[uid] ~= nil end,
    }
    FG:ClearWaypoint(); FG.lastCurrent = nil; FG:Refresh()
    check(FG.nativeSet and not FG.tomtomArrow and lastWaypoint, "TomTom not ready: the game's waypoint")
    FG:Refresh()
    check(not FG.tomtomArrow and FG.nativeSet, "TomTom still refusing: the game's waypoint stays, no retry at every refresh")
    ready = true
    for _ = 1, 200 do GetTime() end            -- a few seconds later
    FG:Refresh()
    check(FG.tomtomArrow and next(live) ~= nil and not FG.nativeSet and lastWaypoint == nil,
        "TomTom ready: the waypoint moves to TomTom without completing a step")
    -- a click on the step sets it again, even on the same spot
    local before = seq
    FG:SetWaypoint(FG:CurrentStep(), 1, true)
    check(seq == before + 1 and next(live) ~= nil, "click on the step: the waypoint is set again")
    -- after a loading screen the waypoint is set again
    before = seq
    fire("PLAYER_ENTERING_WORLD")
    check(seq == before + 1 and FG.tomtomArrow == seq, "loading screen: the waypoint is set again")
    TomTom = nil
    FG:ClearWaypoint()

    -- step icons: left of the text in both styles, where the check box used to be (the current
    -- step's edge doesn't run under the icon)
    if not FG.frame:IsShown() then FG:ToggleUI() end
    FG:HideOverview()
    FG:SetStyle("classic")
    local row = FG.frame.rows[1]
    check(row.icon:IsShown() and row.textX == 24 and rawget(row, "check") == nil, "classic: the icon left of the text, no check box")
    FG:SetStyle("modern")
    row = FG.frame.rows[1]
    check(row.icon:IsShown() and row.stripe:IsShown() and row.textX == 27 and rawget(row, "check") == nil,
        "modern: the step kind's icon left of the text too, no check box")
    FG:SetStyle("classic")

    -- options: Overview, Dungeon prep and Quest log check are not in the footer any more
    FG:ToggleOptions()
    local labels = {}
    for _, b in ipairs(FG.optionsFrame.buttons) do labels[b.label:GetText()] = true end
    check(labels["Reset position"] and not labels["Overview"] and not labels["Dungeon prep"] and not labels["Quest log check"],
        "options: only Reset position in the footer")
    FG:ToggleOptions()

    level = 1
    firstLogin(1)
    realprint("ALL OK first start for your level, TomTom at login, icons, options")
end

-- Train steps: your class's trainer as the spot and the target; done only at a class trainer of
-- yours, having learned something or with nothing left
do
    wipe(qlog) wipe(qorder) wipe(qdone) wipe(FG.CDB.turned) wipe(FG.CDB.done)
    local ts
    for _, cid in ipairs(ns.Data.route) do
        for _, s2 in ipairs(ns.Data.chapters[cid].steps) do
            if not ts and s2.k == "TR" and s2.trainSpot and FG:IsVisible(s2) then ts = s2 end
        end
    end
    check(ts, "a priest's Train step with no written spot")
    local t = ts.tc.priest
    check(ts.c and ts.c[1][1] == t[1] and ts.c[1][3] == t[3], "the step points to the trainer: " .. ts.id .. " " .. t[3])
    local names = FG:StepTargets(ts)
    check(names and names[1] == FG:NpcName(t[4]), "the row targets the trainer: " .. tostring(names and names[1]))
    FG:SetChapter(ts.chapter)
    for _, s2 in ipairs(ns.Data.chapters[ts.chapter].steps) do if s2.index < ts.index then FG.CDB.done[s2.id] = true end end
    FG:Refresh()
    check(FG:CurrentStep() == ts, "the Train step is current")
    local services, trade = {}, false
    GetNumTrainerServices = function() return #services end
    GetTrainerServiceInfo = function(i) return "Spell " .. i, "", services[i] end
    IsTradeskillTrainer = function() return trade end
    local function visit(npc, before, after, learnedEvent)
        npcGuid = npc and ("Creature-0-1-2-3-" .. npc .. "-0") or nil
        services = before
        fire("TRAINER_SHOW")
        if after then services = after fire("TRAINER_UPDATE") end
        if learnedEvent then fire("LEARNED_SPELL_IN_TAB") end
        fire("TRAINER_CLOSED")
        fire("TRAINER_CLOSED")
        return FG:IsDone(ts)
    end
    local other
    for cls, ids in pairs(ns.Data.trainers) do if cls == "warrior" then other = ids[1] end end
    trade = true
    check(not visit(4000001, { "available" }, {}, true), "a profession trainer: not done")
    trade = false
    check(not visit(other, { "available" }, {}, true), "a warrior trainer: not done")
    check(not visit(t[4], { "available", "available", "unavailable" }), "your trainer, nothing learned: not done")
    check(not visit(4000002, { "available" }), "a trainer QuestieDB doesn't know, nothing learned: not done")
    check(visit(t[4], { "available", "available" }, { "available", "used" }), "your trainer, a spell learned: done")
    FG.CDB.done[ts.id] = nil
    check(visit(t[4], { "unavailable", "used" }), "your trainer with nothing left to learn: done")
    FG.CDB.done[ts.id] = nil
    check(visit(4000002, { "available" }, nil, true), "a trainer QuestieDB doesn't know, a spell learned: done")
    GetNumTrainerServices, GetTrainerServiceInfo, IsTradeskillTrainer, npcGuid = nil, nil, nil, nil
    wipe(FG.CDB.done)
    realprint("ALL OK train steps")
end
