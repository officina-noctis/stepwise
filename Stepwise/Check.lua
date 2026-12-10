-- Stepwise: quest log checks against the route.
--   * quests the guide says to abandon, still in the log
--   * turn-ins left behind (the guide has moved past the Turn in step, the quest is still in the log)
--   * quests not picked up (the Accept step is behind you but the quest was never taken)
--   * quests in the log that the guide doesn't use
--   * quest log almost full

local _, ns = ...
local FG = ns.FG
local Data = ns.Data
local format = string.format
local tinsert = table.insert

FG.LOG_FULL_MARGIN = 2

-- key -> { A = {steps}, C = {steps}, T = {steps}, S = {steps}, abandon = bool }
function FG:BuildKeySteps()
    self.keySteps = {}
    for _, step in ipairs(self.order) do
        if step.q then
            for _, key in ipairs(step.q) do
                local ks = self.keySteps[key]
                if not ks then
                    ks = { A = {}, C = {}, T = {}, S = {} }
                    self.keySteps[key] = ks
                end
                if ks[step.k] then tinsert(ks[step.k], step) end
                if step.k == "S" and (step.en or ""):lower():find("abandon") then ks.abandon = true end
            end
        end
    end
end

local function chapterIndex(step)
    return Data.chapters[step.chapter].index
end

-- Has the player reached the chapter of this step?
-- (always the route: a dungeon prep guide open as a detour doesn't move it)
function FG:ChapterReached(step)
    return chapterIndex(step) <= self:MainChapter().index
end

-- Is this step behind the player's position in the route?
function FG:IsBehind(step)
    local ch = self:MainChapter()
    local ci = chapterIndex(step)
    if ci ~= ch.index then return ci < ch.index end
    local cur = self:CurrentStep(ch)
    return cur == nil or step.index < cur.index
end

local function questLogEntries()
    local out = {}
    local n = C_QuestLog.GetNumQuestLogEntries() or 0
    for i = 1, n do
        local info = C_QuestLog.GetInfo(i)
        if info and not info.isHeader and info.questID and info.questID > 0 then
            tinsert(out, { id = info.questID, title = info.title })
        end
    end
    return out
end

local function stepLine(self, step)
    local ch = Data.chapters[step.chapter]
    local text = self:StepText(step):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    if #text > 90 then text = text:sub(1, 88) .. "…" end
    return format("|cffffd100%s|r %s  |cff888888(%s, %s)|r", FG.KindLetter(step.k), text, FG:ChapterTitle(ch), step.id)
end

function FG:CheckLog()
    if not self.keySteps then self:BuildKeySteps() end
    local issues = { abandon = {}, behind = {}, notpicked = {}, optional = {}, offroute = {}, full = nil }
    local inLog = {}
    for _, q in ipairs(questLogEntries()) do
        inLog[q.id] = true
        local key = self.keyById[q.id]
        local ks = key and self.keySteps[key]
        if not key then
            tinsert(issues.offroute, { id = q.id, title = q.title })
        elseif not ks then
            -- a quest of a dungeon prep guide only: not the route's business
        elseif ks.abandon then
            -- held until the chapter that says to abandon it
            if self:ChapterReached(ks.S[1]) then
                tinsert(issues.abandon, { key = key, title = self.titleByKey[key], step = ks.S[1] })
            end
        elseif #ks.A == 0 and #ks.C == 0 and #ks.T == 0 then
            -- only mentioned in a Skip step: optional, e.g. group quests
            tinsert(issues.optional, { key = key, title = self.titleByKey[key], step = ks.S[1] })
        else
            -- the last Turn in step of this quest is behind the player
            local t = ks.T[#ks.T]
            if t and self:IsVisible(t) and self:IsBehind(t) and not self:AutoDone(t) then
                tinsert(issues.behind, { key = key, title = self.titleByKey[key], step = t })
            end
        end
    end
    -- Accept steps behind the player whose quest was never taken, with the Turn in still ahead.
    -- Usually an Accept checked by hand, or a quest abandoned after the guide moved on: the Turn in
    -- will block the guide later. Only chains that matter now (Accept or Turn in in this chapter).
    local curIndex = self:MainChapter().index
    for key, ks in pairs(self.keySteps) do
        local a = ks.A[1]
        local id = self.idByKey[key]
        if a and id and not inLog[id] and not ks.abandon
            and self:IsVisible(a) and self:IsBehind(a) then
            local st = self:QuestState(key)
            local t = ks.T[#ks.T]
            if st == 0 and t and not self:IsBehind(t)
                and (chapterIndex(a) == curIndex or chapterIndex(t) == curIndex) then
                tinsert(issues.notpicked, { key = key, title = self.titleByKey[key], step = a })
            end
        end
    end
    table.sort(issues.notpicked, function(x, y) return x.step.gi < y.step.gi end)
    -- quest log size
    local _, numQuests = C_QuestLog.GetNumQuestLogEntries()
    local maxQuests = C_QuestLog.GetMaxNumQuestsCanAccept and C_QuestLog.GetMaxNumQuestsCanAccept() or nil
    numQuests = numQuests or #questLogEntries()
    if maxQuests and maxQuests > 0 then
        issues.count, issues.max = numQuests, maxQuests
        if numQuests >= maxQuests - self.LOG_FULL_MARGIN then issues.full = true end
    end
    self.issues = issues
    return issues
end

-- One line for the guide window; nil when there's nothing to say.
function FG:IssueSummary()
    local i = self.issues
    if not i then return nil end
    local parts = {}
    if #i.abandon > 0 then tinsert(parts, format("|cffff6060%d to abandon|r", #i.abandon)) end
    if #i.behind > 0 then tinsert(parts, format("|cffff9933%d turn-in left behind|r", #i.behind)) end
    if #i.notpicked > 0 then tinsert(parts, format("|cffffd100%d not picked up|r", #i.notpicked)) end
    if i.full then tinsert(parts, format("|cffff6060log %d/%d|r", i.count, i.max)) end
    if #parts == 0 then return nil end
    local extra = #i.offroute + #i.optional
    if extra > 0 then tinsert(parts, format("|cff9d9d9d%d off-route|r", extra)) end
    return "! " .. table.concat(parts, " · ")
end

function FG:IssueReport()
    local i = self.issues or self:CheckLog()
    local out = {}
    local function section(title, list, fmt)
        if #list == 0 then return end
        tinsert(out, "|cffffd100" .. title .. "|r")
        for _, e in ipairs(list) do tinsert(out, "  " .. fmt(e)) end
        tinsert(out, "")
    end
    section("Abandon: the guide skips these", i.abandon, function(e)
        return format("%s  |cff888888(%s)|r", e.title or "?", e.step and e.step.id or "")
    end)
    section("Turn-ins left behind: the guide has moved on", i.behind, function(e)
        return stepLine(self, e.step)
    end)
    section("Not picked up: the guide needs them later", i.notpicked, function(e)
        return stepLine(self, e.step)
    end)
    if i.max then
        tinsert(out, format("%sQuest log: %d/%d|r", i.full and "|cffff6060" or "|cffbbbbbb", i.count, i.max))
        tinsert(out, "")
    end
    section("Optional in the guide (see the Skip step)", i.optional, function(e)
        return format("%s  |cff888888(%s)|r", e.title or "?", e.step and e.step.id or "")
    end)
    section("Not in the guide (keep them only if you want them)", i.offroute, function(e)
        return format("%s  |cff888888(%d)|r", e.title or "?", e.id)
    end)
    if #out == 0 then return "Quest log matches the route." end
    return table.concat(out, "\n")
end

