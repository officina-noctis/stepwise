-- Stepwise: check every quest ID of the guide against the server.
-- One ID per second. For each ID the client asks the server for the quest data (C_QuestLog.RequestLoadQuestByID,
-- answered by QUEST_DATA_LOAD_RESULT) and reads the official title. On an English client the
-- title must match the guide; on other clients the localized title is listed for a manual check
-- and only IDs the server doesn't know are flagged.

local _, ns = ...
local FG = ns.FG
local format = string.format
local tinsert = table.insert

FG.VERIFY_DELAY = 1       -- seconds between two checks: one quest at a time, gently on the server
FG.VERIFY_TIMEOUT = 10    -- seconds before an ID counts as unanswered

local function now()
    return GetTime and GetTime() or time()
end

local function englishClient()
    local loc = GetLocale()
    return loc == "enUS" or loc == "enGB"
end

function FG:StartVerify()
    local v = self.verify
    if v and v.running then
        self:Print("verify already running: %d/%d", v.done, #v.list)
        return
    end
    if not (C_QuestLog.RequestLoadQuestByID and C_QuestLog.GetTitleForQuestID) then
        self:Print("this client can't ask the server for quest data")
        return
    end
    local list = {}
    -- the quests of your route and of the dungeon prep guides (not the other starting zones)
    for key, id in pairs(self.idByKey) do
        if self.keyPos[key] then tinsert(list, { key = key, id = id, expected = self.titleByKey[key] }) end
    end
    table.sort(list, function(a, b) return (self.keyPos[a.key] or 0) < (self.keyPos[b.key] or 0) end)
    -- one check per quest ID (the guide can name the same quest twice, e.g. a second chance to take it)
    local seen, unique = {}, {}
    for _, e in ipairs(list) do
        if not seen[e.id] then seen[e.id] = true; unique[#unique + 1] = e end
    end
    list = unique
    v = { list = list, pos = 0, done = 0, inFlight = 0, pending = {}, running = true,
          english = englishClient(), started = now(), lastSent = nil }
    self.verify = v
    self:Print("checking %d quest IDs with the server, one per second: about %d minutes", #list,
        math.ceil(#list * self.VERIFY_DELAY / 60))
    self:VerifyPump()
end

function FG:VerifyResult(e, title)
    local v = self.verify
    if e.result then return end
    e.got = title
    if not title or title == "" then
        e.result = "missing"
    elseif not v.english then
        e.result = "localized"
    elseif self.norm(title) == self.norm(e.expected) then
        e.result = "ok"
    else
        e.result = "mismatch"
    end
    v.done = v.done + 1
end

function FG:VerifyPump()
    local v = self.verify
    if not v or not v.running then return end
    -- unanswered requests
    local t = now()
    for id, e in pairs(v.pending) do
        if t - e.sent > self.VERIFY_TIMEOUT then
            v.pending[id] = nil
            v.inFlight = v.inFlight - 1
            -- the answer may have arrived without the event
            self:VerifyResult(e, C_QuestLog.GetTitleForQuestID(id))
        end
    end
    -- next check: one at a time, VERIFY_DELAY seconds after the previous one
    if v.pos < #v.list and v.inFlight == 0 and (not v.lastSent or t - v.lastSent >= self.VERIFY_DELAY) then
        v.pos = v.pos + 1
        v.lastSent = t
        local e = v.list[v.pos]
        local title = C_QuestLog.GetTitleForQuestID(e.id)
        if title and title ~= "" then
            self:VerifyResult(e, title)
        else
            e.sent = t
            v.pending[e.id] = e
            v.inFlight = v.inFlight + 1
            pcall(C_QuestLog.RequestLoadQuestByID, e.id)
        end
        if v.pos % 50 == 0 and v.pos < #v.list then self:Print("verify: %d/%d", v.pos, #v.list) end
    end
    if v.done >= #v.list then
        self:FinishVerify()
    else
        C_Timer.After(0.25, function() self:VerifyPump() end)
    end
end

function FG:OnQuestDataLoaded(id, success)
    local v = self.verify
    if not v or not v.running then return end
    local e = v.pending[id]
    if not e then return end   -- someone else's request (e.g. Questie)
    v.pending[id] = nil
    v.inFlight = v.inFlight - 1
    self:VerifyResult(e, success and C_QuestLog.GetTitleForQuestID(id) or nil)
end

function FG:FinishVerify()
    local v = self.verify
    v.running = false
    local count = { ok = 0, mismatch = 0, missing = 0, localized = 0 }
    for _, e in ipairs(v.list) do count[e.result] = (count[e.result] or 0) + 1 end
    v.count = count
    -- kept in SavedVariables so the result can be sent back with the log
    local saved = { t = time(), locale = GetLocale(), checked = #v.list, ok = count.ok,
                    localized = count.localized, problems = {} }
    for _, e in ipairs(v.list) do
        if e.result == "mismatch" or e.result == "missing" then
            tinsert(saved.problems, { key = e.key, id = e.id, expected = e.expected, got = e.got, result = e.result })
        end
    end
    self.DB.verify = saved
    local bad = count.mismatch + count.missing
    if v.english then
        self:Print("%d quest IDs checked: %s%d ok|r, %s%d wrong title|r, %s%d unknown to the server|r",
            #v.list, "|cff40ff40", count.ok, bad > 0 and "|cffff6060" or "", count.mismatch,
            count.missing > 0 and "|cffff6060" or "", count.missing)
    else
        self:Print("%d quest IDs checked: %d known to the server, %s%d unknown|r (titles are localized: see the list)",
            #v.list, count.localized, count.missing > 0 and "|cffff6060" or "", count.missing)
    end
    if self.ShowExport and (bad > 0 or not v.english) then self:ShowExport(self:VerifyReport()) end
end

function FG:VerifyReport()
    local v = self.verify
    if not v then return "No check yet: /sw verify" end
    local lines = { format("# Stepwise quest ID check  %s  locale %s", date("%Y-%m-%d %H:%M"), GetLocale()), "" }
    local function list(title, result, fmt)
        local any = false
        for _, e in ipairs(v.list) do
            if e.result == result then
                if not any then tinsert(lines, title); any = true end
                tinsert(lines, fmt(e))
            end
        end
        if any then tinsert(lines, "") end
    end
    list("# wrong title: the guide expects another quest", "mismatch", function(e)
        return format("%s = %d  expected \"%s\", server says \"%s\"", e.key, e.id, e.expected or "?", e.got or "?")
    end)
    list("# unknown to the server", "missing", function(e)
        return format("%s = %d  \"%s\"", e.key, e.id, e.expected or "?")
    end)
    list("# localized titles (check by eye)", "localized", function(e)
        return format("%s = %d  %s  ->  %s", e.key, e.id, e.expected or "?", e.got or "?")
    end)
    if v.count and v.count.ok > 0 then tinsert(lines, format("# %d IDs with the expected title", v.count.ok)) end
    return table.concat(lines, "\n")
end
